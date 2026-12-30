import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';
import '../gamepad_models.dart';
import '../src/rust/api.dart' as rust;
import 'brand_mark.dart';

/// Responsive Xbox 360 virtual gamepad with multitouch, live tilt steering,
/// rumble feedback, and an editable layout saved locally on the phone.
///
/// Honors no-forced-rotation: renders full-width Landscape matching
/// `design/mockups/phone-gamepad.html` when sideways and a playable Portrait
/// fallback with a manual Rotate button when upright.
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

  // Monotonic sequence number for out-of-order datagram protection (`0` = reliable reset).
  int _seq = 1;
  DateTime _lastContinuousSend = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _rumbleRefreshTimer;

  // Active multitouch state tracked per pointer ID.
  final Map<int, int> _btnPointers = {}; // pointerId -> single button bit
  final Map<int, bool> _triggerPointers = {}; // pointerId -> isRightTrigger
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
    } catch (_) {
      // Non-Android / unit tests.
    }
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
    } catch (_) {
      // Ignored in tests.
    }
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
    final seq = _seq;
    _seq = (_seq >= 0x7FFFFFFF) ? 1 : _seq + 1;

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
    } catch (_) {
      // Ignored in tests when Rust FFI isn't initialized.
    }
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
    final thresh = size.width * 0.14;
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
                  const SizedBox(height: 8),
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
    final translated = Transform.translate(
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
    return translated;
  }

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
              Expanded(child: bumpBtn),
              const SizedBox(width: 8),
              Expanded(child: trigBtn),
            ]
          : [
              Expanded(child: trigBtn),
              const SizedBox(width: 8),
              Expanded(child: bumpBtn),
            ],
    );
  }

  Widget _tiltStrip(TouchDeckPalette p, {required bool compact}) {
    final steerFrac = (_tiltAngleDeg / math.max(1.0, _config.tiltMaxAngleDeg))
        .clamp(-1.0, 1.0);
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12, vertical: 4),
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
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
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
                  const SizedBox(width: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _config.tiltEnabled ? 'Tilt ON' : 'Tilt OFF',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${_tiltAngleDeg.toStringAsFixed(1)}° · DZ ${_config.tiltDeadZoneDeg.round()}°',
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: p.monoFont,
                            fontSize: 11.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                final w = box.maxWidth;
                final needleX = ((steerFrac + 1.0) / 2.0) * (w - 4.0);
                return SizedBox(
                  height: 16,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(
                        width: w,
                        height: 6,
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
            height: 36,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 36),
                side: BorderSide(color: p.borderControl),
              ),
              onPressed: _config.tiltEnabled
                  ? _recenterTilt
                  : () => _openCalibrationSheet(p),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _config.tiltEnabled ? 'Recenter' : 'Tune',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 11.5,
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
    final capSize = wellSize * 0.49;
    final maxShift = (wellSize - capSize) * 0.46;
    final clickBit = isRight ? GpBtn.rightThumb : GpBtn.leftThumb;
    final clickActive = (_buttonsMask & clickBit) != 0;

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
            final activePtr = isRight ? _rsPointer : _lsPointer;
            if (e.pointer != activePtr) return;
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
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.well,
              border: Border.all(
                color: deflected ? p.signal : p.hairline,
                width: deflected ? 1.5 : 1.0,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: wellSize * 0.80,
                  height: wellSize * 0.80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: p.borderControl.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                ),
                Transform.translate(
                  offset: Offset(out.normX * maxShift, out.normY * maxShift),
                  child: Container(
                    width: capSize,
                    height: capSize,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: deflected ? p.keyPressed : p.key,
                      border: Border.all(
                        color: deflected ? p.signal : p.borderControl,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      isRight ? 'RS' : 'LS',
                      style: TextStyle(
                        fontFamily: p.monoFont,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: deflected ? p.textPrimary : p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: math.max(54, wellSize * 0.50),
          height: 32,
          child: _RawHoldButton(
            label: isRight ? 'R3' : 'L3',
            active: clickActive,
            palette: p,
            minHeight: 32,
            onDown: (pid) => _pressBtn(pid, clickBit),
            onUp: _releaseBtn,
          ),
        ),
      ],
    );
  }

  Widget _dpadCluster(TouchDeckPalette p, {required double cell}) {
    final total = cell * 3 + 6;
    Widget arrowCell(IconData icon, int bit) {
      final lit = (_dpadMask & bit) != 0;
      return Container(
        width: cell,
        height: cell,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: lit ? p.signal : p.key,
          borderRadius: BorderRadius.circular(p.controlRadius),
          border: Border.all(color: lit ? p.signal : p.borderControl),
        ),
        child: Icon(
          icon,
          size: math.max(16, cell * 0.42),
          color: lit ? p.onSignal : p.textPrimary,
        ),
      );
    }

    return Listener(
      key: const Key('gp_dpad'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) =>
          _updateDpadPointer(e.pointer, e.localPosition, Size(total, total)),
      onPointerMove: (e) =>
          _updateDpadPointer(e.pointer, e.localPosition, Size(total, total)),
      onPointerUp: (e) => _releaseDpadPointer(e.pointer),
      onPointerCancel: (e) => _releaseDpadPointer(e.pointer),
      child: SizedBox(
        width: total,
        height: total,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                arrowCell(Icons.keyboard_arrow_up_rounded, GpBtn.dpadUp),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                arrowCell(Icons.keyboard_arrow_left_rounded, GpBtn.dpadLeft),
                Container(
                  width: cell * 0.85,
                  height: cell * 0.85,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.well,
                  ),
                ),
                arrowCell(Icons.keyboard_arrow_right_rounded, GpBtn.dpadRight),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                arrowCell(Icons.keyboard_arrow_down_rounded, GpBtn.dpadDown),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _abxyCluster(TouchDeckPalette p, {required double cell}) {
    final total = cell * 3 + 6;
    Widget face(String keyName, String letter, int bit) {
      final active = (_buttonsMask & bit) != 0;
      return Listener(
        key: Key(keyName),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _pressBtn(e.pointer, bit),
        onPointerUp: (e) => _releaseBtn(e.pointer),
        onPointerCancel: (e) => _releaseBtn(e.pointer),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: cell,
          height: cell,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? p.signal : p.key,
            border: Border.all(
              color: active ? p.signal : p.borderControl,
              width: 1.5,
            ),
          ),
          child: Text(
            letter,
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: math.max(15, cell * 0.36),
              fontWeight: FontWeight.w700,
              color: active ? p.onSignal : p.textPrimary,
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: total,
      height: total,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [face('gp_y', 'Y', GpBtn.y)],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [face('gp_x', 'X', GpBtn.x), face('gp_b', 'B', GpBtn.b)],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [face('gp_a', 'A', GpBtn.a)],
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
        const SizedBox(height: 10),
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
              child: Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (_buttonsMask & GpBtn.guide) != 0 ? p.signal : p.key,
                  border: Border.all(color: p.borderControl, width: 1.5),
                ),
                child: TouchDeckBrandMark(palette: p, size: 22),
              ),
            ),
            const SizedBox(width: 8),
            _pillHoldBtn(p, 'Menu', GpBtn.start),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLandscape)
              _miniActionChip(
                p,
                Icons.grid_view_rounded,
                'Tabs',
                widget.onOpenTabs,
              ),
            if (isLandscape) const SizedBox(width: 6),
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
            if (!isLandscape) ...[
              const SizedBox(width: 6),
              _miniActionChip(
                p,
                Icons.screen_rotation_rounded,
                'Rotate',
                () => widget.onToggleOrientation(true),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _isRumbling
                ? 'Vibrating…'
                : 'Rumble ${_config.rumbleEnabled ? "ready" : "off"} · Multitouch ON',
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
      width: 52,
      height: 48,
      child: _RawHoldButton(
        label: label,
        active: active,
        palette: p,
        minHeight: 48,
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
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        _haptic();
        onTap();
      },
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: highlight ? p.signal : p.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: highlight ? p.signal : p.borderControl),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: highlight ? p.onSignal : p.textPrimary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: highlight ? p.onSignal : p.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editBar(TouchDeckPalette p) {
    final sel = _selectedCluster ?? GamepadClusterId.leftStick;
    final place = _config.placementFor(sel);
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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

  Widget _buildLandscape(TouchDeckPalette p, Size size) {
    final stickSize = (size.height * 0.34).clamp(96.0, 148.0);
    final dpadCell = (size.height * 0.115).clamp(38.0, 48.0);
    final abxyCell = (size.height * 0.12).clamp(40.0, 52.0);
    final shoulderWidth = (size.width * 0.21).clamp(140.0, 200.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: shoulderWidth,
                child: _wrapEditable(
                  GamepadClusterId.ltLb,
                  size,
                  p,
                  _shoulderPair(p, isRight: false, height: 48),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: _tiltStrip(p, compact: size.width < 760)),
              const SizedBox(width: 10),
              SizedBox(
                width: shoulderWidth,
                child: _wrapEditable(
                  GamepadClusterId.rbRt,
                  size,
                  p,
                  _shoulderPair(p, isRight: true, height: 48),
                ),
              ),
            ],
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _wrapEditable(
                        GamepadClusterId.leftStick,
                        size,
                        p,
                        _thumbStick(p, isRight: false, wellSize: stickSize),
                      ),
                      _wrapEditable(
                        GamepadClusterId.dpad,
                        size,
                        p,
                        _dpadCluster(p, cell: dpadCell),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 186,
                  child: Center(
                    child: _wrapEditable(
                      GamepadClusterId.system,
                      size,
                      p,
                      _systemCluster(p, isLandscape: true),
                    ),
                  ),
                ),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _wrapEditable(
                        GamepadClusterId.abxy,
                        size,
                        p,
                        _abxyCluster(p, cell: abxyCell),
                      ),
                      _wrapEditable(
                        GamepadClusterId.rightStick,
                        size,
                        p,
                        _thumbStick(p, isRight: true, wellSize: stickSize),
                      ),
                    ],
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
    final stickSize = ((size.width - 56) / 2).clamp(112.0, 152.0);
    final cell = ((size.width - 76) / 6).clamp(38.0, 48.0);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
              _dpadCluster(p, cell: cell),
              _abxyCluster(p, cell: cell),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _thumbStick(p, isRight: false, wellSize: stickSize),
              _thumbStick(p, isRight: true, wellSize: stickSize),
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

class _RawHoldButton extends StatelessWidget {
  const _RawHoldButton({
    super.key,
    required this.label,
    required this.active,
    required this.palette,
    required this.minHeight,
    required this.onDown,
    required this.onUp,
  });

  final String label;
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
        duration: const Duration(milliseconds: 90),
        constraints: BoxConstraints(minHeight: minHeight),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? p.signal : p.key,
          borderRadius: BorderRadius.circular(p.controlRadius),
          border: Border.all(
            color: active ? p.signal : p.borderControl,
            width: 1.2,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
                color: active ? p.onSignal : p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
