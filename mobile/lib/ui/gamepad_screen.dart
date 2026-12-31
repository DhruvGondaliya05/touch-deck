import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';
import '../gamepad_models.dart';
import '../src/rust/api.dart' as rust;
import 'brand_mark.dart';
import 'tactile.dart';

/// Monotonic across tab switches so re-entering Gamepad never collides with
/// an in-flight datagram sequence number (`0` is reserved for neutral reset).
int _nextGamepadSeq = 1;

/// Ergonomic virtual Xbox 360 gamepad with multitouch, tilt steering, rumble
/// feedback, and an editable layout saved locally on the phone.
///
/// Landscape mirrors a real **asymmetric Xbox 360 controller**:
/// - Left grip: wide outer `LT` + `LB`, **`LS` upper-outer**, **`+` D-pad lower-inner**, `L3` corner pill.
/// - Right grip: `RB` + wide outer `RT`, **`ABXY` upper-outer**, **`RS` lower-inner**, `R3` corner pill.
/// - Quiet center column: tilt gauge strip, `View / Guide / Menu`, and `Tabs / Edit / Labels`.
class GamepadScreen extends StatefulWidget {
  const GamepadScreen({
    super.key,
    required this.pcName,
    required this.palette,
    required this.rttMedianUs,
    required this.haptics,
    required this.rumbleLarge,
    required this.rumbleSmall,
    required this.onBackToHome,
    required this.onOpenTabs,
    required this.onToggleOrientation,
    this.onSendStateOverride,
  });

  final String pcName;
  final TouchDeckPalette palette;
  final int rttMedianUs;
  final bool haptics;
  final int rumbleLarge;
  final int rumbleSmall;
  final VoidCallback onBackToHome;

  /// Opens the compact tab switcher pill when Landscape hides the left rail.
  final VoidCallback onOpenTabs;
  final ValueChanged<bool> onToggleOrientation;

  /// Optional test hook so widget tests verify multitouch without native FFI.
  final void Function(int seq, GamepadInputState state, bool reliable)?
  onSendStateOverride;

  @override
  State<GamepadScreen> createState() => _GamepadScreenState();
}

class _GamepadScreenState extends State<GamepadScreen> {
  static const _platform = MethodChannel('touch_deck/platform');
  static const _sensors = EventChannel('touch_deck/sensors');
  final _layoutStore = GamepadLayoutStore();

  GamepadLayoutConfig _config = const GamepadLayoutConfig();
  bool _editMode = false;
  GamepadClusterId? _selectedCluster;
  bool _hasSensor = true;
  bool _landscapePromptShown = false;
  BuildContext? _landscapeDialogCtx;
  bool _lastIsLandscape = true;

  // Monotonic sequence number for out-of-order datagram protection (`0` = reliable reset).
  DateTime _lastContinuousSend = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _rumbleRefreshTimer;

  // Active multitouch state tracked per pointer ID.
  final Map<int, int> _btnPointers = {};
  final Map<int, bool> _triggerPointers = {};
  int _dpadMask = 0;
  final Map<int, int> _dpadPointers = {};

  int? _lsPointer;
  StickOutput _lsOut = const StickOutput(normX: 0, normY: 0, x: 0, y: 0);
  int? _rsPointer;
  StickOutput _rsOut = const StickOutput(normX: 0, normY: 0, x: 0, y: 0);

  StreamSubscription<dynamic>? _sensorSub;
  double _tiltAngleDeg = 0.0;
  int _tiltSteerX = 0;

  GamepadInputState _lastSent = GamepadInputState.neutral;

  int get _buttonsMask {
    var mask = _dpadMask;
    for (final bit in _btnPointers.values) {
      mask |= bit;
    }
    return mask;
  }

  int get _ltValue => _triggerPointers.values.any((isR) => !isR) ? 255 : 0;
  int get _rtValue => _triggerPointers.values.any((isR) => isR) ? 255 : 0;
  bool get _isRumbling => widget.rumbleLarge > 4 || widget.rumbleSmall > 4;

  @override
  void initState() {
    super.initState();
    _loadConfig();
    _checkSensor();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowLandscapePrompt();
    });
  }

  void _maybeShowLandscapePrompt() {
    if (!mounted || _landscapePromptShown || _lastIsLandscape) return;
    _landscapePromptShown = true;
    final p = widget.palette;
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        _landscapeDialogCtx = ctx;
        return AlertDialog(
          key: const Key('gp_landscape_dialog'),
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.panelRadius),
            side: BorderSide(color: p.hairline),
          ),
          icon: Container(
            width: 52,
            height: 52,
            decoration: TdDecor.well(p, circle: true),
            child: Icon(
              Icons.screen_rotation_rounded,
              size: 26,
              color: p.signalText,
            ),
          ),
          title: Text(
            'Best in landscape mode',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          content: Text(
            'Turn your phone sideways for the full Xbox 360 grip layout — sticks, triggers, and buttons are much easier to reach.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 13.5,
              color: p.textSecondary,
              height: 1.4,
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actionsOverflowButtonSpacing: 8,
          actions: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const Key('gp_rotate_landscape_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.signal,
                    foregroundColor: p.onSignal,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    widget.onToggleOrientation(true);
                  },
                  icon: const Icon(
                    Icons.screen_lock_landscape_rounded,
                    size: 18,
                  ),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Rotate to landscape', maxLines: 1),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const Key('gp_stay_portrait_btn'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    'Stay in portrait',
                    style: TextStyle(color: p.textSecondary),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ).whenComplete(() {
      _landscapeDialogCtx = null;
    });
  }

  @override
  void didUpdateWidget(covariant GamepadScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rumbleLarge != widget.rumbleLarge ||
        oldWidget.rumbleSmall != widget.rumbleSmall) {
      _syncRumbleMotor();
    }
  }

  @override
  void dispose() {
    _stopSensor();
    _stopRumble();
    _rumbleRefreshTimer?.cancel();
    _sendNeutralReset();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final loaded = await _layoutStore.load();
    if (!mounted) return;
    setState(() => _config = loaded);
    try {
      await _platform.invokeMethod<void>('setTiltPosture', {
        'posture': loaded.tiltPosture,
      });
    } catch (_) {}
    if (loaded.tiltEnabled) {
      _startSensor();
    }
  }

  Future<void> _checkSensor() async {
    try {
      final ok = await _platform.invokeMethod<bool>('hasRotationSensor');
      if (mounted && ok != null) setState(() => _hasSensor = ok);
    } catch (_) {}
  }

  void _updateConfig(GamepadLayoutConfig next) {
    final tiltChanged = next.tiltEnabled != _config.tiltEnabled;
    final postureChanged = next.tiltPosture != _config.tiltPosture;
    setState(() => _config = next);
    _layoutStore.save(next);
    if (postureChanged) {
      _platform
          .invokeMethod<void>('setTiltPosture', {'posture': next.tiltPosture})
          .catchError((_) {});
    }
    if (tiltChanged) {
      if (next.tiltEnabled) {
        _startSensor();
      } else {
        _stopSensor();
        _tiltSteerX = 0;
        _tiltAngleDeg = 0;
        _emitState(forceReliable: true);
      }
    } else if (next.tiltEnabled) {
      _tiltSteerX = computeTiltSteering(
        angleDeg: _tiltAngleDeg,
        deadZoneDeg: next.tiltDeadZoneDeg,
        maxAngleDeg: next.tiltMaxAngleDeg,
        sensitivity: next.tiltSensitivity,
        invert: next.tiltInvert,
      );
      _emitState(forceReliable: false);
    }
    if (!next.rumbleEnabled) {
      _stopRumble();
    }
  }

  void _startSensor() {
    _stopSensor();
    if (!_hasSensor) return;
    try {
      _sensorSub = _sensors.receiveBroadcastStream().listen(
        (event) {
          if (event is num && mounted && _config.tiltEnabled) {
            final deg = event.toDouble();
            final steer = computeTiltSteering(
              angleDeg: deg,
              deadZoneDeg: _config.tiltDeadZoneDeg,
              maxAngleDeg: _config.tiltMaxAngleDeg,
              sensitivity: _config.tiltSensitivity,
              invert: _config.tiltInvert,
            );
            final changed =
                (deg - _tiltAngleDeg).abs() >= 0.4 || steer != _tiltSteerX;
            if (changed) {
              setState(() {
                _tiltAngleDeg = deg;
                _tiltSteerX = steer;
              });
              _emitState(forceReliable: false);
            }
          }
        },
        onError: (_) {
          if (mounted) setState(() => _hasSensor = false);
        },
      );
    } catch (_) {}
  }

  void _stopSensor() {
    _sensorSub?.cancel();
    _sensorSub = null;
  }

  Future<void> _recenterTilt() async {
    _haptic(heavy: true);
    try {
      await _platform.invokeMethod<double>('recenterTilt');
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _tiltAngleDeg = 0.0;
      _tiltSteerX = 0;
    });
    _emitState(forceReliable: false);
  }

  void _syncRumbleMotor() {
    _rumbleRefreshTimer?.cancel();
    if (!_config.rumbleEnabled || !_isRumbling) {
      _stopRumble();
      return;
    }
    _pushRumbleOnce();
    _rumbleRefreshTimer = Timer.periodic(
      const Duration(milliseconds: 140),
      (_) => _pushRumbleOnce(),
    );
  }

  void _pushRumbleOnce() {
    if (!_config.rumbleEnabled || !_isRumbling) {
      _rumbleRefreshTimer?.cancel();
      _stopRumble();
      return;
    }
    _platform
        .invokeMethod<void>('setRumble', {
          'large': widget.rumbleLarge,
          'small': widget.rumbleSmall,
          'strength': _config.rumbleStrength,
        })
        .catchError((_) {});
  }

  void _stopRumble() {
    _platform.invokeMethod<void>('stopRumble').catchError((_) {});
  }

  void _haptic({bool heavy = false}) {
    if (!widget.haptics) return;
    if (heavy) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  GamepadInputState _buildState() {
    final lx = _config.tiltEnabled
        ? (_lsPointer != null ? _lsOut.x : _tiltSteerX)
        : _lsOut.x;
    return GamepadInputState(
      buttons: _buttonsMask,
      leftTrigger: _ltValue,
      rightTrigger: _rtValue,
      leftX: lx,
      leftY: _lsOut.y,
      rightX: _rsOut.x,
      rightY: _rsOut.y,
      flags: _config.tiltEnabled ? GpBtn.flagTiltActive : 0,
    );
  }

  void _emitState({required bool forceReliable}) {
    final state = _buildState();
    if (!forceReliable && state == _lastSent) return;

    final now = DateTime.now();
    if (!forceReliable &&
        now.difference(_lastContinuousSend).inMilliseconds < 8) {
      return;
    }
    _lastContinuousSend = now;
    _lastSent = state;
    final seq = _nextGamepadSeq;
    _nextGamepadSeq = (_nextGamepadSeq >= 0x7FFFFFFF) ? 1 : _nextGamepadSeq + 1;

    final override = widget.onSendStateOverride;
    if (override != null) {
      override(seq, state, forceReliable);
      return;
    }
    if (forceReliable) {
      rust.sendGamepadStateReliable(
        seq: seq,
        buttons: state.buttons,
        leftTrigger: state.leftTrigger,
        rightTrigger: state.rightTrigger,
        leftX: state.leftX,
        leftY: state.leftY,
        rightX: state.rightX,
        rightY: state.rightY,
        flags: state.flags,
      );
    } else {
      rust.sendGamepadState(
        seq: seq,
        buttons: state.buttons,
        leftTrigger: state.leftTrigger,
        rightTrigger: state.rightTrigger,
        leftX: state.leftX,
        leftY: state.leftY,
        rightX: state.rightX,
        rightY: state.rightY,
        flags: state.flags,
      );
    }
  }

  void _sendNeutralReset() {
    _lastSent = GamepadInputState.neutral;
    final override = widget.onSendStateOverride;
    if (override != null) {
      override(0, GamepadInputState.neutral, true);
      return;
    }
    try {
      rust.sendGamepadStateReliable(
        seq: 0,
        buttons: 0,
        leftTrigger: 0,
        rightTrigger: 0,
        leftX: 0,
        leftY: 0,
        rightX: 0,
        rightY: 0,
        flags: 0,
      );
    } catch (_) {}
  }

  void _clearAllHeld() {
    setState(() {
      _btnPointers.clear();
      _triggerPointers.clear();
      _dpadPointers.clear();
      _dpadMask = 0;
      _lsPointer = null;
      _rsPointer = null;
      _lsOut = const StickOutput(normX: 0, normY: 0, x: 0, y: 0);
      _rsOut = const StickOutput(normX: 0, normY: 0, x: 0, y: 0);
    });
    _sendNeutralReset();
  }

  void _pressBtn(int pointerId, int bit) {
    if (_editMode) return;
    _haptic();
    setState(() => _btnPointers[pointerId] = bit);
    _emitState(forceReliable: false);
  }

  void _releaseBtn(int pointerId) {
    if (_btnPointers.remove(pointerId) == null) return;
    setState(() {});
    _emitState(forceReliable: true);
  }

  void _pressTrigger(int pointerId, {required bool isRight}) {
    if (_editMode) return;
    _haptic(heavy: true);
    setState(() => _triggerPointers[pointerId] = isRight);
    _emitState(forceReliable: false);
  }

  void _releaseTrigger(int pointerId) {
    if (_triggerPointers.remove(pointerId) == null) return;
    setState(() {});
    _emitState(forceReliable: true);
  }

  void _updateDpadPointer(int pointerId, Offset local, Size size) {
    if (_editMode) return;
    final center = Offset(size.width / 2, size.height / 2);
    final d = local - center;
    var mask = 0;
    final thresh = size.width * 0.13;
    if (d.dy < -thresh) mask |= GpBtn.dpadUp;
    if (d.dy > thresh) mask |= GpBtn.dpadDown;
    if (d.dx < -thresh) mask |= GpBtn.dpadLeft;
    if (d.dx > thresh) mask |= GpBtn.dpadRight;
    final prev = _dpadPointers[pointerId];
    if (prev == mask) return;
    _dpadPointers[pointerId] = mask;
    var combined = 0;
    for (final m in _dpadPointers.values) {
      combined |= m;
    }
    if (combined != _dpadMask) {
      if (prev == null) _haptic();
      setState(() => _dpadMask = combined);
      _emitState(forceReliable: mask == 0);
    }
  }

  void _releaseDpadPointer(int pointerId) {
    if (_dpadPointers.remove(pointerId) == null) return;
    var combined = 0;
    for (final m in _dpadPointers.values) {
      combined |= m;
    }
    setState(() => _dpadMask = combined);
    _emitState(forceReliable: true);
  }

  void _updateStick({
    required bool isRight,
    required Offset local,
    required double wellSize,
  }) {
    final radius = wellSize * 0.34;
    final center = Offset(wellSize / 2, wellSize / 2);
    final out = applyRadialDeadZone(
      local - center,
      radius: radius,
      deadZone: _config.stickDeadZone,
    );
    setState(() {
      if (isRight) {
        _rsOut = out;
      } else {
        _lsOut = out;
      }
    });
    _emitState(forceReliable: false);
  }

  void _releaseStick({required bool isRight}) {
    setState(() {
      if (isRight) {
        _rsPointer = null;
        _rsOut = const StickOutput(normX: 0, normY: 0, x: 0, y: 0);
      } else {
        _lsPointer = null;
        _lsOut = const StickOutput(normX: 0, normY: 0, x: 0, y: 0);
      }
    });
    _emitState(forceReliable: true);
  }

  void _openCalibrationSheet(TouchDeckPalette p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(p.panelRadius),
        ),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void apply(GamepadLayoutConfig next) {
            _updateConfig(next);
            setSheetState(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Tilt Steering & Gamepad',
                          style: TextStyle(
                            fontFamily: p.displayFont,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Show beginner helper labels',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      'Shows Move, Look, Aim, and Shoot hints next to controls.',
                      style: TextStyle(color: p.textSecondary, fontSize: 12),
                    ),
                    value: _config.showLabels,
                    onChanged: (v) => apply(_config.copyWith(showLabels: v)),
                  ),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Tilt steering (Left Stick X)',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      _hasSensor
                          ? 'Turn phone like a wheel. Touching LS overrides temporarily.'
                          : 'No rotation sensor detected on this phone.',
                      style: TextStyle(color: p.textSecondary, fontSize: 12),
                    ),
                    value: _config.tiltEnabled,
                    onChanged: _hasSensor
                        ? (v) => apply(_config.copyWith(tiltEnabled: v))
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Upright (wheel)'),
                          selected: _config.tiltPosture == 'upright',
                          onSelected: (_) =>
                              apply(_config.copyWith(tiltPosture: 'upright')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Flat (tabletop)'),
                          selected: _config.tiltPosture == 'flat',
                          onSelected: (_) =>
                              apply(_config.copyWith(tiltPosture: 'flat')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _sliderRow(
                    p,
                    'Dead zone',
                    '${_config.tiltDeadZoneDeg.toStringAsFixed(1)}°',
                    _config.tiltDeadZoneDeg,
                    0,
                    15,
                    (v) => apply(_config.copyWith(tiltDeadZoneDeg: v)),
                  ),
                  _sliderRow(
                    p,
                    'Max steering angle',
                    '${_config.tiltMaxAngleDeg.round()}°',
                    _config.tiltMaxAngleDeg,
                    15,
                    75,
                    (v) => apply(_config.copyWith(tiltMaxAngleDeg: v)),
                  ),
                  _sliderRow(
                    p,
                    'Tilt sensitivity',
                    '${_config.tiltSensitivity.toStringAsFixed(2)}×',
                    _config.tiltSensitivity,
                    0.5,
                    2.5,
                    (v) => apply(_config.copyWith(tiltSensitivity: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Invert tilt direction',
                      style: TextStyle(color: p.textPrimary),
                    ),
                    value: _config.tiltInvert,
                    onChanged: (v) => apply(_config.copyWith(tiltInvert: v)),
                  ),
                  const Divider(),
                  _sliderRow(
                    p,
                    'Stick dead zone',
                    '${(_config.stickDeadZone * 100).round()}%',
                    _config.stickDeadZone,
                    0,
                    0.25,
                    (v) => apply(_config.copyWith(stickDeadZone: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Game vibration (rumble)',
                      style: TextStyle(color: p.textPrimary),
                    ),
                    value: _config.rumbleEnabled,
                    onChanged: (v) => apply(_config.copyWith(rumbleEnabled: v)),
                  ),
                  if (_config.rumbleEnabled)
                    _sliderRow(
                      p,
                      'Rumble strength',
                      '${(_config.rumbleStrength * 100).round()}%',
                      _config.rumbleStrength,
                      0.1,
                      1.0,
                      (v) => apply(_config.copyWith(rumbleStrength: v)),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _recenterTilt,
                          icon: const Icon(Icons.my_location_rounded, size: 18),
                          label: const Text('Recenter tilt'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _enterEditMode();
                          },
                          icon: const Icon(Icons.open_with_rounded, size: 18),
                          label: const Text('Edit layout'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Note: Some competitive multiplayer games with anti-cheat systems reject virtual controllers. Single-player and co-op games work automatically with ViGEmBus v1.22.',
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 11.5,
                      color: p.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _sliderRow(
    TouchDeckPalette p,
    String label,
    String value,
    double current,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 13,
                color: p.textPrimary,
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontFamily: p.monoFont,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
        Slider(
          value: current.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }

  void _enterEditMode() {
    _clearAllHeld();
    setState(() {
      _editMode = true;
      _selectedCluster = GamepadClusterId.leftStick;
    });
  }

  Widget _wrapEditable(
    GamepadClusterId id,
    Size canvasSize,
    TouchDeckPalette p,
    Widget child,
  ) {
    final placement = _config.placementFor(id);
    final selected = _editMode && _selectedCluster == id;
    final scaled = Transform.scale(scale: placement.scale, child: child);
    return Transform.translate(
      offset: Offset(
        placement.dx * canvasSize.width,
        placement.dy * canvasSize.height,
      ),
      child: _editMode
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _selectedCluster = id),
              onPanUpdate: (d) {
                final cur = _config.placementFor(id);
                _updateConfig(
                  _config.withPlacement(
                    id,
                    cur.copyWith(
                      dx: cur.dx + d.delta.dx / math.max(1.0, canvasSize.width),
                      dy:
                          cur.dy +
                          d.delta.dy / math.max(1.0, canvasSize.height),
                    ),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(p.controlRadius + 4),
                  border: Border.all(
                    color: selected ? p.signal : p.borderControl,
                    width: selected ? 2.0 : 1.0,
                  ),
                ),
                child: scaled,
              ),
            )
          : scaled,
    );
  }

  /// Ergonomic contoured shoulder pair: outer analog trigger (`LT`/`RT`) is
  /// wider (`58%`) for natural index-finger comfort, inner bumper is `42%`.
  Widget _shoulderPair(
    TouchDeckPalette p, {
    required bool isRight,
    required double height,
  }) {
    final trigActive = isRight ? _rtValue > 0 : _ltValue > 0;
    final bumpBit = isRight ? GpBtn.rightShoulder : GpBtn.leftShoulder;
    final bumpActive = (_buttonsMask & bumpBit) != 0;

    final trigBtn = _RawHoldButton(
      key: Key(isRight ? 'gp_rt' : 'gp_lt'),
      label: isRight ? 'RT' : 'LT',
      sub: _config.showLabels
          ? (isRight ? 'Shoot / Gas' : 'Aim / Brake')
          : null,
      active: trigActive,
      palette: p,
      minHeight: height,
      onDown: (pid) => _pressTrigger(pid, isRight: isRight),
      onUp: _releaseTrigger,
    );
    final bumpBtn = _RawHoldButton(
      key: Key(isRight ? 'gp_rb' : 'gp_lb'),
      label: isRight ? 'RB' : 'LB',
      active: bumpActive,
      palette: p,
      minHeight: height,
      onDown: (pid) => _pressBtn(pid, bumpBit),
      onUp: _releaseBtn,
    );

    return Row(
      children: isRight
          ? [
              Expanded(flex: 42, child: bumpBtn),
              const SizedBox(width: 8),
              Expanded(flex: 58, child: trigBtn),
            ]
          : [
              Expanded(flex: 58, child: trigBtn),
              const SizedBox(width: 8),
              Expanded(flex: 42, child: bumpBtn),
            ],
    );
  }

  Widget _tiltStrip(TouchDeckPalette p, {required bool compact}) {
    final steerFrac = (_tiltAngleDeg / math.max(1.0, _config.tiltMaxAngleDeg))
        .clamp(-1.0, 1.0);
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: 4),
      decoration: BoxDecoration(
        color: p.well,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: _config.tiltEnabled
              ? p.signal.withValues(alpha: 0.65)
              : p.hairline,
        ),
      ),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _openCalibrationSheet(p),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _config.tiltEnabled ? p.ok : p.textSecondary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _config.tiltEnabled ? 'Tilt ON' : 'Tilt',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  if (!compact && _config.tiltEnabled) ...[
                    const SizedBox(width: 6),
                    Text(
                      '${_tiltAngleDeg.toStringAsFixed(0)}°',
                      style: TextStyle(
                        fontFamily: p.monoFont,
                        fontSize: 11,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                final w = box.maxWidth;
                final needleX = ((steerFrac + 1.0) / 2.0) * (w - 4.0);
                return SizedBox(
                  height: 14,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(
                        width: w,
                        height: 5,
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Positioned(
                        left: needleX.clamp(0.0, math.max(0.0, w - 4.0)),
                        child: Container(
                          width: 4,
                          height: 12,
                          decoration: BoxDecoration(
                            color: _config.tiltEnabled
                                ? p.signal
                                : p.borderControl,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            height: 32,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                minimumSize: const Size(0, 32),
                side: BorderSide(color: p.borderControl),
              ),
              onPressed: _config.tiltEnabled
                  ? _recenterTilt
                  : () => _openCalibrationSheet(p),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _config.tiltEnabled ? 'Zero' : 'Tune',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumbStick(
    TouchDeckPalette p, {
    required bool isRight,
    required double wellSize,
  }) {
    final out = isRight ? _rsOut : _lsOut;
    final deflected = (isRight ? _rsPointer : _lsPointer) != null;
    final capSize = wellSize * 0.48;
    final maxShift = (wellSize - capSize) * 0.46;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Listener(
          key: Key(isRight ? 'gp_rs' : 'gp_ls'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_editMode) return;
            if (isRight) {
              if (_rsPointer != null) return;
              _rsPointer = e.pointer;
            } else {
              if (_lsPointer != null) return;
              _lsPointer = e.pointer;
            }
            _updateStick(
              isRight: isRight,
              local: e.localPosition,
              wellSize: wellSize,
            );
          },
          onPointerMove: (e) {
            if (_editMode) return;
            if (e.pointer != (isRight ? _rsPointer : _lsPointer)) return;
            _updateStick(
              isRight: isRight,
              local: e.localPosition,
              wellSize: wellSize,
            );
          },
          onPointerUp: (e) {
            if (e.pointer == (isRight ? _rsPointer : _lsPointer)) {
              _releaseStick(isRight: isRight);
            }
          },
          onPointerCancel: (e) {
            if (e.pointer == (isRight ? _rsPointer : _lsPointer)) {
              _releaseStick(isRight: isRight);
            }
          },
          child: Container(
            width: wellSize,
            height: wellSize,
            decoration: TdDecor.well(
              p,
              circle: true,
              borderColor: deflected ? p.signal : null,
              borderWidth: deflected ? 1.8 : 1.0,
            ),
            child: CustomPaint(
              painter: _StickGuidePainter(palette: p, active: deflected),
              child: Center(
                child: Transform.translate(
                  offset: Offset(out.normX * maxShift, out.normY * maxShift),
                  child: Container(
                    width: capSize,
                    height: capSize,
                    alignment: Alignment.center,
                    decoration: TdDecor.key(
                      p,
                      circle: true,
                      pressed: deflected,
                      borderColor: deflected ? p.signal : null,
                      borderWidth: deflected ? 1.8 : 1.0,
                    ),
                    child: Text(
                      isRight ? 'RS' : 'LS',
                      style: TextStyle(
                        fontFamily: p.monoFont,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: deflected ? p.signalText : p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_config.showLabels) ...[
          const SizedBox(height: 3),
          Text(
            isRight ? 'Look' : 'Move',
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _stickClickPill(TouchDeckPalette p, {required bool isRight}) {
    final bit = isRight ? GpBtn.rightThumb : GpBtn.leftThumb;
    final active = (_buttonsMask & bit) != 0;
    return SizedBox(
      width: 56,
      height: 36,
      child: _RawHoldButton(
        label: isRight ? 'R3' : 'L3',
        active: active,
        palette: p,
        minHeight: 36,
        onDown: (pid) => _pressBtn(pid, bit),
        onUp: _releaseBtn,
      ),
    );
  }

  /// Unified physical `+` cross D-pad with smooth diagonal thumb rolling.
  Widget _dpadCluster(TouchDeckPalette p, {required double size}) {
    final arm = size * 0.34;
    final up = (_dpadMask & GpBtn.dpadUp) != 0;
    final down = (_dpadMask & GpBtn.dpadDown) != 0;
    final left = (_dpadMask & GpBtn.dpadLeft) != 0;
    final right = (_dpadMask & GpBtn.dpadRight) != 0;

    return Listener(
      key: const Key('gp_dpad'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) =>
          _updateDpadPointer(e.pointer, e.localPosition, Size(size, size)),
      onPointerMove: (e) =>
          _updateDpadPointer(e.pointer, e.localPosition, Size(size, size)),
      onPointerUp: (e) => _releaseDpadPointer(e.pointer),
      onPointerCancel: (e) => _releaseDpadPointer(e.pointer),
      child: Container(
        width: size,
        height: size,
        decoration: TdDecor.well(p, circle: true),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: _dpadArm(
                p,
                Icons.keyboard_arrow_up_rounded,
                arm * 0.92,
                size * 0.32,
                up,
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _dpadArm(
                p,
                Icons.keyboard_arrow_down_rounded,
                arm * 0.92,
                size * 0.32,
                down,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: _dpadArm(
                p,
                Icons.keyboard_arrow_left_rounded,
                size * 0.32,
                arm * 0.92,
                left,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: _dpadArm(
                p,
                Icons.keyboard_arrow_right_rounded,
                size * 0.32,
                arm * 0.92,
                right,
              ),
            ),
            Container(
              width: arm * 0.62,
              height: arm * 0.62,
              decoration: BoxDecoration(shape: BoxShape.circle, color: p.bg),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dpadArm(
    TouchDeckPalette p,
    IconData icon,
    double w,
    double h,
    bool active,
  ) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 70),
      transform: Matrix4.translationValues(0, active ? 1.0 : 0.0, 0),
      width: w,
      height: h,
      margin: const EdgeInsets.all(6),
      alignment: Alignment.center,
      decoration: TdDecor.key(p, active: active, pressed: active, radius: 8),
      child: Icon(icon, size: 18, color: active ? p.onSignal : p.textPrimary),
    );
  }

  Widget _abxyCluster(TouchDeckPalette p, {required double size}) {
    final cell = (size * 0.36).clamp(38.0, 50.0);
    Widget face(String keyName, String letter, int bit) {
      final active = (_buttonsMask & bit) != 0;
      return Listener(
        key: Key(keyName),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _pressBtn(e.pointer, bit),
        onPointerUp: (e) => _releaseBtn(e.pointer),
        onPointerCancel: (e) => _releaseBtn(e.pointer),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          transform: Matrix4.translationValues(0, active ? 1.5 : 0.0, 0),
          width: cell,
          height: cell,
          alignment: Alignment.center,
          decoration: TdDecor.key(
            p,
            active: active,
            pressed: active,
            circle: true,
          ),
          child: Text(
            letter,
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: math.max(15, cell * 0.38),
              fontWeight: FontWeight.w700,
              color: active ? p.onSignal : p.textPrimary,
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: face('gp_y', 'Y', GpBtn.y),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: face('gp_x', 'X', GpBtn.x),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: face('gp_b', 'B', GpBtn.b),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: face('gp_a', 'A', GpBtn.a),
          ),
        ],
      ),
    );
  }

  Widget _systemCluster(TouchDeckPalette p, {required bool isLandscape}) {
    final rttLabel = widget.rttMedianUs > 0
        ? '${(widget.rttMedianUs / 1000.0).toStringAsFixed(1)} ms · Xbox 360'
        : 'Xbox 360';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: p.well,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _isRumbling ? p.signal : p.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: _isRumbling ? p.signal : p.ok,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    rttLabel,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.monoFont,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _pillHoldBtn(p, 'View', GpBtn.back),
            const SizedBox(width: 8),
            Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _pressBtn(e.pointer, GpBtn.guide),
              onPointerUp: (e) => _releaseBtn(e.pointer),
              onPointerCancel: (e) => _releaseBtn(e.pointer),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 80),
                transform: Matrix4.translationValues(
                  0,
                  (_buttonsMask & GpBtn.guide) != 0 ? 1.0 : 0.0,
                  0,
                ),
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: TdDecor.key(
                  p,
                  active: (_buttonsMask & GpBtn.guide) != 0,
                  pressed: (_buttonsMask & GpBtn.guide) != 0,
                  circle: true,
                ),
                child: TouchDeckBrandMark(palette: p, size: 22),
              ),
            ),
            const SizedBox(width: 8),
            _pillHoldBtn(p, 'Menu', GpBtn.start),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            if (isLandscape)
              _miniActionChip(
                p,
                Icons.grid_view_rounded,
                'Tabs',
                widget.onOpenTabs,
              ),
            _miniActionChip(
              p,
              Icons.open_with_rounded,
              _editMode ? 'Done' : 'Edit',
              () {
                if (_editMode) {
                  setState(() {
                    _editMode = false;
                    _selectedCluster = null;
                  });
                } else {
                  _enterEditMode();
                }
              },
              highlight: _editMode,
            ),
            _miniActionChip(
              p,
              Icons.label_outline_rounded,
              'Labels',
              () => _updateConfig(
                _config.copyWith(showLabels: !_config.showLabels),
              ),
              activeDot: _config.showLabels,
            ),
            if (!isLandscape)
              _miniActionChip(
                p,
                Icons.screen_rotation_rounded,
                'Rotate',
                () => widget.onToggleOrientation(true),
              ),
          ],
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _isRumbling
                ? 'Vibrating…'
                : 'Rumble ${_config.rumbleEnabled ? "ready" : "off"} · Multitouch',
            maxLines: 1,
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 11,
              color: _isRumbling ? p.signalText : p.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _pillHoldBtn(TouchDeckPalette p, String label, int bit) {
    final active = (_buttonsMask & bit) != 0;
    return SizedBox(
      width: 50,
      height: 44,
      child: _RawHoldButton(
        label: label,
        active: active,
        palette: p,
        minHeight: 44,
        onDown: (pid) => _pressBtn(pid, bit),
        onUp: _releaseBtn,
      ),
    );
  }

  Widget _miniActionChip(
    TouchDeckPalette p,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool highlight = false,
    bool activeDot = false,
  }) {
    return TdKeyCap(
      palette: p,
      active: highlight,
      radius: 999,
      haptics: widget.haptics,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (activeDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: p.signal,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ] else ...[
            Icon(icon, size: 13, color: highlight ? p.onSignal : p.textPrimary),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: highlight ? p.onSignal : p.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _editBar(TouchDeckPalette p) {
    final sel = _selectedCluster ?? GamepadClusterId.leftStick;
    final place = _config.placementFor(sel);
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(p.controlRadius),
        border: Border.all(color: p.signal),
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              'Drag ${sel.displayName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: p.signalText,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${(place.scale * 100).round()}%',
            style: TextStyle(
              fontFamily: p.monoFont,
              fontSize: 11.5,
              color: p.textSecondary,
            ),
          ),
          SizedBox(
            width: 110,
            child: Slider(
              value: place.scale,
              min: 0.75,
              max: 1.35,
              onChanged: (v) => _updateConfig(
                _config.withPlacement(sel, place.copyWith(scale: v)),
              ),
            ),
          ),
          TextButton(
            onPressed: () => _updateConfig(_config.resetLayoutOnly()),
            child: const Text('Reset'),
          ),
          FilledButton(
            onPressed: () => setState(() {
              _editMode = false;
              _selectedCluster = null;
            }),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _backButton(TouchDeckPalette p, {bool showLabel = false}) {
    return Semantics(
      button: true,
      label: 'Back to Hub',
      child: TdKeyCap(
        key: const Key('gp_back_btn'),
        palette: p,
        radius: p.buttonRadius,
        haptics: widget.haptics,
        padding: EdgeInsets.symmetric(
          horizontal: showLabel ? 12 : 0,
          vertical: 0,
        ),
        onTap: () {
          _clearAllHeld();
          widget.onBackToHome();
        },
        child: SizedBox(
          width: showLabel ? null : 48,
          height: 48,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.arrow_back_rounded, size: 20, color: p.textPrimary),
              if (showLabel) ...[
                const SizedBox(width: 6),
                Text(
                  'Back',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// True asymmetric Xbox 360 Landscape ergonomics with contoured grip arcs:
  /// Left hand: `LS` upper-outer, `+` D-pad lower-inner, `L3` tucked bottom-left.
  /// Right hand: `ABXY` upper-outer, `RS` lower-inner, `R3` tucked bottom-right.
  Widget _buildLandscape(TouchDeckPalette p, Size size) {
    final playH = math.max(
      210.0,
      size.height - 76.0 - (_editMode ? 52.0 : 0.0),
    );
    final stickSize = (playH * 0.43).clamp(104.0, 138.0);
    final padSize = (playH * 0.41).clamp(104.0, 136.0);
    final abxySize = (playH * 0.46).clamp(116.0, 146.0);
    final centerW = (size.width * 0.24).clamp(172.0, 206.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              _backButton(p),
              const SizedBox(width: 8),
              Expanded(
                child: _wrapEditable(
                  GamepadClusterId.ltLb,
                  size,
                  p,
                  _shoulderPair(p, isRight: false, height: 48),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: centerW,
                child: _tiltStrip(p, compact: size.width < 860),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _wrapEditable(
                  GamepadClusterId.rbRt,
                  size,
                  p,
                  _shoulderPair(p, isRight: true, height: 48),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // LEFT ERGONOMIC GRIP (LS upper-outer, D-pad lower-inner)
                Expanded(
                  child: Container(
                    decoration: TdDecor.surfaceCard(p, radius: 28),
                    padding: const EdgeInsets.all(10),
                    child: Stack(
                      children: [
                        Align(
                          alignment: Alignment.topLeft,
                          child: _wrapEditable(
                            GamepadClusterId.leftStick,
                            size,
                            p,
                            _thumbStick(p, isRight: false, wellSize: stickSize),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: _stickClickPill(p, isRight: false),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: _wrapEditable(
                            GamepadClusterId.dpad,
                            size,
                            p,
                            _dpadCluster(p, size: padSize),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // QUIET CENTER COLUMN
                SizedBox(
                  width: centerW,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Center(
                      child: _wrapEditable(
                        GamepadClusterId.system,
                        size,
                        p,
                        _systemCluster(p, isLandscape: true),
                      ),
                    ),
                  ),
                ),
                // RIGHT ERGONOMIC GRIP (ABXY upper-outer, RS lower-inner)
                Expanded(
                  child: Container(
                    decoration: TdDecor.surfaceCard(p, radius: 28),
                    padding: const EdgeInsets.all(10),
                    child: Stack(
                      children: [
                        Align(
                          alignment: Alignment.topRight,
                          child: _wrapEditable(
                            GamepadClusterId.abxy,
                            size,
                            p,
                            _abxyCluster(p, size: abxySize),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: _wrapEditable(
                            GamepadClusterId.rightStick,
                            size,
                            p,
                            _thumbStick(p, isRight: true, wellSize: stickSize),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: _stickClickPill(p, isRight: true),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_editMode) _editBar(p),
        ],
      ),
    );
  }

  Widget _buildPortrait(TouchDeckPalette p, Size size) {
    final stickSize = ((size.width - 60) / 2).clamp(112.0, 148.0);
    final padSize = ((size.width - 48) / 2).clamp(118.0, 148.0);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _backButton(p, showLabel: true),
              const SizedBox(width: 10),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Gamepad · ${widget.pcName}',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.displayFont,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TdKeyCap(
                palette: p,
                radius: p.buttonRadius,
                haptics: widget.haptics,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                onTap: () => widget.onToggleOrientation(true),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.screen_rotation_rounded,
                        size: 18,
                        color: p.signalText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Rotate',
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.signalText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _shoulderPair(p, isRight: false, height: 48)),
              const SizedBox(width: 10),
              Expanded(child: _shoulderPair(p, isRight: true, height: 48)),
            ],
          ),
          const SizedBox(height: 10),
          _tiltStrip(p, compact: true),
          const SizedBox(height: 12),
          _systemCluster(p, isLandscape: false),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _dpadCluster(p, size: padSize),
              _abxyCluster(p, size: padSize),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Column(
                children: [
                  _thumbStick(p, isRight: false, wellSize: stickSize),
                  const SizedBox(height: 6),
                  _stickClickPill(p, isRight: false),
                ],
              ),
              Column(
                children: [
                  _thumbStick(p, isRight: true, wellSize: stickSize),
                  const SizedBox(height: 6),
                  _stickClickPill(p, isRight: true),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final isLandscape = size.width > size.height;
        _lastIsLandscape = isLandscape;
        final dialogCtx = _landscapeDialogCtx;
        if (isLandscape && dialogCtx != null) {
          _landscapeDialogCtx = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
          });
        }
        return ColoredBox(
          color: p.bg,
          child: isLandscape
              ? _buildLandscape(p, size)
              : _buildPortrait(p, size),
        );
      },
    );
  }
}

class _StickGuidePainter extends CustomPainter {
  const _StickGuidePainter({required this.palette, required this.active});

  final TouchDeckPalette palette;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.40;
    final tickPaint = Paint()
      ..color = active
          ? palette.signal.withValues(alpha: 0.45)
          : palette.borderControl.withValues(alpha: 0.25)
      ..strokeWidth = 1.2;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = palette.borderControl.withValues(alpha: 0.30)
        ..strokeWidth = 1.0,
    );
    // Cardinal N/S/E/W notch ticks for crisp blind thumb orientation.
    canvas.drawLine(
      Offset(c.dx, c.dy - r - 4),
      Offset(c.dx, c.dy - r + 5),
      tickPaint,
    );
    canvas.drawLine(
      Offset(c.dx, c.dy + r - 5),
      Offset(c.dx, c.dy + r + 4),
      tickPaint,
    );
    canvas.drawLine(
      Offset(c.dx - r - 4, c.dy),
      Offset(c.dx - r + 5, c.dy),
      tickPaint,
    );
    canvas.drawLine(
      Offset(c.dx + r - 5, c.dy),
      Offset(c.dx + r + 4, c.dy),
      tickPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _StickGuidePainter oldDelegate) =>
      oldDelegate.active != active || oldDelegate.palette != palette;
}

class _RawHoldButton extends StatelessWidget {
  const _RawHoldButton({
    super.key,
    required this.label,
    this.sub,
    required this.active,
    required this.palette,
    required this.minHeight,
    required this.onDown,
    required this.onUp,
  });

  final String label;
  final String? sub;
  final bool active;
  final TouchDeckPalette palette;
  final double minHeight;
  final void Function(int pointerId) onDown;
  final void Function(int pointerId) onUp;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => onDown(e.pointer),
      onPointerUp: (e) => onUp(e.pointer),
      onPointerCancel: (e) => onUp(e.pointer),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        transform: Matrix4.translationValues(
          0,
          active ? (p.keyLip > 0 ? 2.0 : 1.0) : 0.0,
          0,
        ),
        constraints: BoxConstraints(minHeight: minHeight),
        alignment: Alignment.center,
        decoration: TdDecor.key(
          p,
          active: active,
          pressed: active,
          radius: p.controlRadius,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                    color: active ? p.onSignal : p.textPrimary,
                  ),
                ),
                if (sub != null)
                  Text(
                    sub!,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: active
                          ? p.onSignal.withValues(alpha: 0.85)
                          : p.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
