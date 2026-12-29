import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';
import '../settings_store.dart';
import '../src/rust/api.dart' as rust;
import 'keys.dart';
import 'pad_motif.dart';
import 'sheets.dart';

/// Daily-use Touch Deck trackpad screen (Milestone 4, responsive Portrait + Landscape).
class TrackpadScreen extends StatefulWidget {
  const TrackpadScreen({
    super.key,
    required this.pcName,
    required this.pcFpShort,
    required this.palette,
    required this.settings,
    required this.metrics,
    required this.nativeProbe,
    required this.onSettingsChanged,
    required this.onDisconnect,
    required this.onResetProbes,
    required this.onToggleOrientation,
    this.onOpenDecks,
  });

  final String pcName;
  final String pcFpShort;
  final TouchDeckPalette palette;
  final TouchDeckSettings settings;
  final rust.MetricsSnapshot? metrics;
  final Map<String, num> nativeProbe;
  final ValueChanged<TouchDeckSettings> onSettingsChanged;
  final VoidCallback onDisconnect;
  final VoidCallback onResetProbes;
  final ValueChanged<bool> onToggleOrientation;
  final VoidCallback? onOpenDecks;

  @override
  State<TrackpadScreen> createState() => _TrackpadScreenState();
}

class _TrackpadScreenState extends State<TrackpadScreen> {
  final Map<int, Offset> _pointers = {};
  final Map<int, Offset> _startPos = {};
  DateTime? _gestureStartTime;
  DateTime? _lastTapTime;
  int _epoch = 1;
  int _seq = 0;
  double _accumX = 0;
  double _accumY = 0;
  int _lastSentDx = 0;
  int _lastSentDy = 0;
  bool _isDragging = false;
  int? _lastFlutterMoveUs;
  final List<int> _flutterIntervalsUs = [];

  int _scrollEpoch = 1;
  int _scrollSeq = 0;
  double _scrollAccumX = 0;
  double _scrollAccumY = 0;
  double? _prevPinchDist;
  double _pinchAccum = 0;
  int _maxPointersInGesture = 0;
  bool _twoFingerMoved = false;
  Offset? _lastTwoCenter;

  double _railAccumY = 0;
  int _railSeq = 0;

  // Held modifier keys currently pressed on the PC.
  final Set<int> _heldMods = {};
  bool _showDiagnostics = false;
  bool _leftBtnDown = false;
  bool _rightBtnDown = false;

  @override
  void dispose() {
    _releaseAllLocal();
    super.dispose();
  }

  void _releaseAllLocal() {
    if (_isDragging) {
      rust.sendMouseButton(right: false, down: false);
      _isDragging = false;
    }
    if (_leftBtnDown) {
      rust.sendMouseButton(right: false, down: false);
      _leftBtnDown = false;
    }
    if (_rightBtnDown) {
      rust.sendMouseButton(right: true, down: false);
      _rightBtnDown = false;
    }
    _releaseAllModifiers(updateState: false);
  }

  void _releaseAllModifiers({bool updateState = true}) {
    for (final mod in List<int>.from(_heldMods)) {
      rust.sendKeyEvent(keyCode: mod, down: false);
    }
    if (updateState && mounted) {
      setState(_heldMods.clear);
    } else {
      _heldMods.clear();
    }
  }

  void _haptic({bool heavy = false}) {
    if (!widget.settings.haptics) return;
    if (heavy) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  double _accelFactor(double dist) {
    if (!widget.settings.acceleration) return 1.0;
    return 1.0 + (dist / 16.0).clamp(0.0, 1.35);
  }

  double _pointerDistance() {
    if (_pointers.length < 2) return 0;
    final pts = _pointers.values.toList();
    return (pts[0] - pts[1]).distance;
  }

  Offset _twoFingerCenter() {
    final pts = _pointers.values.toList();
    return Offset((pts[0].dx + pts[1].dx) / 2, (pts[0].dy + pts[1].dy) / 2);
  }

  void _onPadDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    _startPos[e.pointer] = e.position;
    _maxPointersInGesture = math.max(_maxPointersInGesture, _pointers.length);

    if (_pointers.length == 1) {
      _gestureStartTime = DateTime.now();
      _twoFingerMoved = false;
      _seq = 0;
      _accumX = 0;
      _accumY = 0;
      _lastSentDx = 0;
      _lastSentDy = 0;
      _lastFlutterMoveUs = e.timeStamp.inMicroseconds;

      if (_lastTapTime != null &&
          DateTime.now().difference(_lastTapTime!).inMilliseconds < 280) {
        _isDragging = true;
        _lastTapTime = null;
        _haptic(heavy: true);
        rust.sendMouseButton(right: false, down: true);
      }
    } else if (_pointers.length == 2) {
      if (_isDragging) {
        rust.sendMouseButton(right: false, down: false);
        _isDragging = false;
      }
      _prevPinchDist = _pointerDistance();
      _pinchAccum = 0;
      _scrollSeq = 0;
      _scrollAccumX = 0;
      _scrollAccumY = 0;
      _lastTwoCenter = _twoFingerCenter();
    }
  }

  void _onPadMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;

    if (_pointers.length == 1 && _maxPointersInGesture == 1) {
      final nowUs = e.timeStamp.inMicroseconds;
      if (_lastFlutterMoveUs != null) {
        final dt = nowUs - _lastFlutterMoveUs!;
        if (dt >= 0 && dt < 250000) {
          _flutterIntervalsUs.add(dt);
          if (_flutterIntervalsUs.length > 256) {
            _flutterIntervalsUs.removeAt(0);
          }
        }
      }
      _lastFlutterMoveUs = nowUs;

      final scale =
          widget.settings.sensitivity * _accelFactor(e.delta.distance);
      _accumX += e.delta.dx * scale;
      _accumY += e.delta.dy * scale;
      final totalDx = _accumX.round();
      final totalDy = _accumY.round();
      if (totalDx != _lastSentDx || totalDy != _lastSentDy) {
        _seq += 1;
        _lastSentDx = totalDx;
        _lastSentDy = totalDy;
        rust.sendPointerMove(
          epoch: _epoch,
          seq: _seq,
          totalDx: totalDx,
          totalDy: totalDy,
        );
      }
    } else if (_pointers.length == 2) {
      final center = _twoFingerCenter();
      final dist = _pointerDistance();

      if (_prevPinchDist != null) {
        final dDist = dist - _prevPinchDist!;
        _pinchAccum += dDist;
        if (_pinchAccum.abs() >= 24) {
          _twoFingerMoved = true;
          final steps = (_pinchAccum / 24).truncate();
          _pinchAccum -= steps * 24;
          rust.sendZoomStep(delta: steps > 0 ? 120 : -120);
        }
        _prevPinchDist = dist;
      }

      if (_lastTwoCenter != null && _pinchAccum.abs() < 16) {
        final d = center - _lastTwoCenter!;
        if (d.distance > 0.5) {
          if (d.distance > 2.5) _twoFingerMoved = true;
          final sign = widget.settings.naturalScroll ? 1.0 : -1.0;
          _scrollAccumY += d.dy * 4.5 * sign;
          _scrollAccumX += d.dx * 3.8 * -sign;
          _scrollSeq += 1;
          rust.sendScrollMove(
            epoch: _scrollEpoch,
            seq: _scrollSeq,
            totalDx: _scrollAccumX.round(),
            totalDy: _scrollAccumY.round(),
          );
        }
      }
      _lastTwoCenter = center;
    }
  }

  void _onPadUpOrCancel(PointerEvent e, {required bool cancelled}) {
    final start = _startPos.remove(e.pointer);
    _pointers.remove(e.pointer);
    if (_pointers.isNotEmpty) {
      _lastTwoCenter = null;
      _prevPinchDist = null;
      return;
    }

    if (_maxPointersInGesture == 1) {
      final totalDx = _accumX.round();
      final totalDy = _accumY.round();
      _seq += 1;
      rust.sendPointerEnd(
        epoch: _epoch,
        seq: _seq,
        totalDx: totalDx,
        totalDy: totalDy,
      );
      _epoch += 1;

      if (_isDragging) {
        rust.sendMouseButton(right: false, down: false);
        _isDragging = false;
      } else if (!cancelled && start != null && _gestureStartTime != null) {
        final elapsed = DateTime.now()
            .difference(_gestureStartTime!)
            .inMilliseconds;
        final moved = (e.position - start).distance;
        if (elapsed < 220 && moved < 12) {
          _haptic();
          rust.sendMouseButton(right: false, down: true);
          rust.sendMouseButton(right: false, down: false);
          _lastTapTime = DateTime.now();
        }
      }
    } else if (_maxPointersInGesture == 2) {
      if (_scrollSeq > 0) {
        _scrollSeq += 1;
        rust.sendScrollEnd(
          epoch: _scrollEpoch,
          seq: _scrollSeq,
          totalDx: _scrollAccumX.round(),
          totalDy: _scrollAccumY.round(),
        );
        _scrollEpoch += 1;
      } else if (!cancelled &&
          !_twoFingerMoved &&
          _gestureStartTime != null &&
          DateTime.now().difference(_gestureStartTime!).inMilliseconds < 280) {
        _haptic(heavy: true);
        rust.sendMouseButton(right: true, down: true);
        rust.sendMouseButton(right: true, down: false);
      }
    }

    _seq = 0;
    _scrollSeq = 0;
    _maxPointersInGesture = 0;
    _prevPinchDist = null;
    _lastTwoCenter = null;
    _lastFlutterMoveUs = null;
  }

  void _onRailDown(PointerDownEvent e) {
    _railSeq = 0;
    _railAccumY = 0;
  }

  void _onRailMove(PointerMoveEvent e) {
    final sign = widget.settings.naturalScroll ? 1.0 : -1.0;
    _railAccumY += e.delta.dy * 6.0 * sign;
    _railSeq += 1;
    rust.sendScrollMove(
      epoch: _scrollEpoch,
      seq: _railSeq,
      totalDx: 0,
      totalDy: _railAccumY.round(),
    );
  }

  void _onRailEnd() {
    if (_railSeq > 0) {
      _railSeq += 1;
      rust.sendScrollEnd(
        epoch: _scrollEpoch,
        seq: _railSeq,
        totalDx: 0,
        totalDy: _railAccumY.round(),
      );
      _scrollEpoch += 1;
      _railSeq = 0;
    }
  }

  /// Smart modifier press:
  /// - `Win` single-tap immediately taps Start Menu (`down` + `up`) so it responds on the 1st tap!
  ///   Long-pressing `Win` holds it down (`Win+E`, `Win+D`, etc.).
  /// - `Ctrl`, `Shift`, `Alt` toggle Held ON/OFF on tap (for `Ctrl+Click`, `Shift+Select`, etc.)
  ///   with a clear `HELD` badge and one-tap Release chip.
  void _onModifierTap(int code) {
    if (_heldMods.contains(code)) {
      _haptic();
      setState(() => _heldMods.remove(code));
      rust.sendKeyEvent(keyCode: code, down: false);
      return;
    }
    if (code == TdKey.win) {
      _haptic(heavy: true);
      rust.sendKeyEvent(keyCode: TdKey.win, down: true);
      rust.sendKeyEvent(keyCode: TdKey.win, down: false);
      return;
    }
    _haptic();
    setState(() => _heldMods.add(code));
    rust.sendKeyEvent(keyCode: code, down: true);
  }

  void _onModifierLongPress(int code) {
    _haptic(heavy: true);
    final willHold = !_heldMods.contains(code);
    setState(() {
      if (willHold) {
        _heldMods.add(code);
      } else {
        _heldMods.remove(code);
      }
    });
    rust.sendKeyEvent(keyCode: code, down: willHold);
  }

  void _tapKey(int code) {
    rust.sendKeyEvent(keyCode: code, down: true);
    rust.sendKeyEvent(keyCode: code, down: false);
  }

  void _sendShortcut(int mod, int key) {
    final alreadyHeld = _heldMods.contains(mod);
    if (!alreadyHeld) rust.sendKeyEvent(keyCode: mod, down: true);
    rust.sendKeyEvent(keyCode: key, down: true);
    rust.sendKeyEvent(keyCode: key, down: false);
    if (!alreadyHeld) rust.sendKeyEvent(keyCode: mod, down: false);
  }

  void _sendMedia(int action) {
    _haptic();
    rust.sendMediaKey(actionCode: action);
  }

  String _modLabel(int code) => switch (code) {
    TdKey.ctrl => 'Ctrl',
    TdKey.shift => 'Shift',
    TdKey.alt => 'Alt',
    TdKey.win => 'Win',
    _ => '',
  };

  String _fmtMs(int us) =>
      us == 0 ? '—' : '${(us / 1000.0).toStringAsFixed(1)} ms';

  String _flutterIntervalSummary() {
    if (_flutterIntervalsUs.isEmpty) return 'Slide on pad';
    final sorted = List<int>.from(_flutterIntervalsUs)..sort();
    final minUs = sorted.first;
    final medUs = sorted[sorted.length ~/ 2];
    final p95Us = sorted[((sorted.length - 1) * 95) ~/ 100];
    return '${_fmtMs(minUs)} / ${_fmtMs(medUs)} / ${_fmtMs(p95Us)}';
  }

  Widget _buildHeader(TouchDeckPalette p, bool isLandscape) {
    final m = widget.metrics;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  _releaseAllLocal();
                  widget.onDisconnect();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.chevron_left_rounded,
                        color: p.textPrimary,
                        size: 22,
                      ),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(
                          widget.pcName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => setState(() => _showDiagnostics = !_showDiagnostics),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: p.well,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.hairline),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: p.ok,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    m == null ? '—' : _fmtMs(m.rttMedianUs.toInt()),
                    style: TextStyle(
                      fontFamily: p.monoFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.onOpenDecks != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: 'Open Custom Decks (landscape)',
              child: SizedBox(
                width: 48,
                height: 48,
                child: Material(
                  color: p.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(p.buttonRadius),
                    side: BorderSide(color: p.borderControl),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(p.buttonRadius),
                    onTap: () {
                      _haptic();
                      widget.onOpenDecks!();
                    },
                    child: Icon(
                      Icons.grid_view_rounded,
                      size: 19,
                      color: p.signalText,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          Tooltip(
            message: isLandscape
                ? 'Switch to portrait'
                : 'Rotate to wide landscape',
            child: SizedBox(
              width: 48,
              height: 48,
              child: Material(
                color: p.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(p.buttonRadius),
                  side: BorderSide(color: p.borderControl),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(p.buttonRadius),
                  onTap: () {
                    _haptic();
                    widget.onToggleOrientation(!isLandscape);
                  },
                  child: Icon(
                    isLandscape
                        ? Icons.stay_current_portrait_rounded
                        : Icons.screen_rotation_rounded,
                    size: 19,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 48,
            height: 48,
            child: Material(
              color: p.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(p.buttonRadius),
                side: BorderSide(color: p.borderControl),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(p.buttonRadius),
                onTap: () => showSettingsSheet(
                  context: context,
                  initial: widget.settings,
                  onChanged: widget.onSettingsChanged,
                ),
                child: Icon(Icons.tune_rounded, size: 20, color: p.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPadSurface(TouchDeckPalette p, bool isLandscape) {
    return Expanded(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onPadDown,
        onPointerMove: _onPadMove,
        onPointerUp: (e) => _onPadUpOrCancel(e, cancelled: false),
        onPointerCancel: (e) => _onPadUpOrCancel(e, cancelled: true),
        child: Container(
          decoration: BoxDecoration(
            color: p.well,
            borderRadius: BorderRadius.circular(p.panelRadius),
            border: Border.all(
              color: _isDragging ? p.signal : p.hairline,
              width: _isDragging ? 1.8 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: PadMotifPainter(palette: p),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _isDragging ? 'Dragging…' : 'Trackpad',
                        style: TextStyle(
                          fontFamily: p.displayFont,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: _isDragging
                              ? p.signalText
                              : p.textPrimary.withValues(alpha: 0.78),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isLandscape
                            ? 'Move · Tap · Double-tap hold drag · 2-finger scroll/right-click · Pinch zoom'
                            : 'Move · Tap · Double-tap hold to drag\n2-finger scroll / right-click · Pinch zooms\nTip: tap rotate above for wide landscape',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 12,
                          color: p.textSecondary.withValues(alpha: 0.85),
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRail(TouchDeckPalette p) {
    return SizedBox(
      width: 48,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onRailDown,
        onPointerMove: _onRailMove,
        onPointerUp: (_) => _onRailEnd(),
        onPointerCancel: (_) => _onRailEnd(),
        child: Container(
          decoration: BoxDecoration(
            color: p.well,
            borderRadius: BorderRadius.circular(p.panelRadius),
            border: Border.all(color: p.hairline),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 18,
                color: p.textSecondary,
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(
                    6,
                    (_) => Container(
                      width: 14,
                      height: 1.5,
                      color: p.borderControl.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: p.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClickBtn(TouchDeckPalette p, {required bool isRight}) {
    final active = isRight ? _rightBtnDown : _leftBtnDown;
    return Expanded(
      child: _HoldMouseBtn(
        label: isRight ? 'Right' : 'Left',
        active: active,
        palette: p,
        onDown: () {
          _haptic();
          setState(() {
            if (isRight) {
              _rightBtnDown = true;
            } else {
              _leftBtnDown = true;
            }
          });
          rust.sendMouseButton(right: isRight, down: true);
        },
        onUp: () {
          if (active || (isRight ? _rightBtnDown : _leftBtnDown)) {
            setState(() {
              if (isRight) {
                _rightBtnDown = false;
              } else {
                _leftBtnDown = false;
              }
            });
            rust.sendMouseButton(right: isRight, down: false);
          }
        },
      ),
    );
  }

  Widget _buildHeldBanner(TouchDeckPalette p) {
    if (_heldMods.isEmpty) return const SizedBox.shrink();
    final names = _heldMods
        .map(_modLabel)
        .where((s) => s.isNotEmpty)
        .join(' + ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(p.controlRadius),
          border: Border.all(color: p.signal),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Holding $names — click/type, or tap to release',
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.signalText,
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () {
                _haptic();
                _releaseAllModifiers();
              },
              child: Text(
                'Release',
                style: TextStyle(
                  color: p.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modKey(TouchDeckPalette p, int code, String label, String sub) {
    return _ModKey(
      label: label,
      sub: _heldMods.contains(code) ? 'HELD' : sub,
      active: _heldMods.contains(code),
      palette: p,
      onTap: () => _onModifierTap(code),
      onLongPress: () => _onModifierLongPress(code),
    );
  }

  void _openKeys(TouchDeckPalette p) {
    showKeyboardSheet(
      context: context,
      palette: p,
      haptics: widget.settings.haptics,
      onTypeUnicode: (text) => rust.sendUnicodeText(text: text),
      onTapKey: _tapKey,
      onShortcut: _sendShortcut,
    );
  }

  void _openMedia(TouchDeckPalette p) {
    showMediaSheet(
      context: context,
      palette: p,
      haptics: widget.settings.haptics,
      onMedia: _sendMedia,
    );
  }

  Widget _buildPortrait(TouchDeckPalette p) {
    final m = widget.metrics;
    final leftHanded = widget.settings.leftHanded;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(p, false),
          if (_showDiagnostics && m != null) ...[
            const SizedBox(height: 8),
            _buildDiagnosticsCard(p, m),
          ],
          const SizedBox(height: 10),
          Expanded(
            child: Row(
              children: leftHanded
                  ? [
                      _buildRail(p),
                      const SizedBox(width: 10),
                      _buildPadSurface(p, false),
                    ]
                  : [
                      _buildPadSurface(p, false),
                      const SizedBox(width: 10),
                      _buildRail(p),
                    ],
            ),
          ),
          const SizedBox(height: 10),
          _buildHeldBanner(p),
          SizedBox(
            height: 56,
            child: Row(
              children: leftHanded
                  ? [
                      _buildClickBtn(p, isRight: true),
                      const SizedBox(width: 10),
                      _buildClickBtn(p, isRight: false),
                    ]
                  : [
                      _buildClickBtn(p, isRight: false),
                      const SizedBox(width: 10),
                      _buildClickBtn(p, isRight: true),
                    ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _modKey(p, TdKey.ctrl, 'Ctrl', 'hold'),
              const SizedBox(width: 8),
              _modKey(p, TdKey.shift, 'Shift', 'hold'),
              const SizedBox(width: 8),
              _modKey(p, TdKey.alt, 'Alt', 'hold'),
              const SizedBox(width: 8),
              _modKey(p, TdKey.win, 'Win', 'tap'),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 14,
                  child: _QuickBtn(
                    label: 'Keys',
                    icon: Icons.keyboard_outlined,
                    palette: p,
                    onTap: () => _openKeys(p),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 9,
                  child: _QuickBtn(
                    icon: Icons.volume_down_rounded,
                    tooltip: 'Volume down',
                    palette: p,
                    onTap: () => _sendMedia(TdMedia.volumeDown),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 9,
                  child: _QuickBtn(
                    icon: Icons.volume_off_rounded,
                    tooltip: 'Mute',
                    palette: p,
                    onTap: () => _sendMedia(TdMedia.mute),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 9,
                  child: _QuickBtn(
                    icon: Icons.volume_up_rounded,
                    tooltip: 'Volume up',
                    palette: p,
                    onTap: () => _sendMedia(TdMedia.volumeUp),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 13,
                  child: _QuickBtn(
                    label: 'Media',
                    palette: p,
                    accentText: true,
                    onTap: () => _openMedia(p),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Ergonomic wide console for Landscape mode (zero vertical squishing).
  Widget _buildLandscape(TouchDeckPalette p) {
    final m = widget.metrics;
    final leftHanded = widget.settings.leftHanded;

    final padZone = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(p, true),
          if (_showDiagnostics && m != null) ...[
            const SizedBox(height: 6),
            _buildDiagnosticsCard(p, m),
          ],
          const SizedBox(height: 8),
          _buildHeldBanner(p),
          Expanded(
            child: Row(
              children: leftHanded
                  ? [
                      _buildRail(p),
                      const SizedBox(width: 10),
                      _buildPadSurface(p, true),
                    ]
                  : [
                      _buildPadSurface(p, true),
                      const SizedBox(width: 10),
                      _buildRail(p),
                    ],
            ),
          ),
        ],
      ),
    );

    final controlRail = SizedBox(
      width: 214,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Click buttons side by side
          SizedBox(
            height: 54,
            child: Row(
              children: leftHanded
                  ? [
                      _buildClickBtn(p, isRight: true),
                      const SizedBox(width: 8),
                      _buildClickBtn(p, isRight: false),
                    ]
                  : [
                      _buildClickBtn(p, isRight: false),
                      const SizedBox(width: 8),
                      _buildClickBtn(p, isRight: true),
                    ],
            ),
          ),
          const SizedBox(height: 10),
          // 2x2 modifiers
          Row(
            children: [
              _modKey(p, TdKey.ctrl, 'Ctrl', 'hold'),
              const SizedBox(width: 8),
              _modKey(p, TdKey.shift, 'Shift', 'hold'),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _modKey(p, TdKey.alt, 'Alt', 'hold'),
              const SizedBox(width: 8),
              _modKey(p, TdKey.win, 'Win', 'tap'),
            ],
          ),
          const Spacer(),
          // Quick volume row
          Row(
            children: [
              Expanded(
                child: _QuickBtn(
                  icon: Icons.volume_down_rounded,
                  tooltip: 'Volume down',
                  palette: p,
                  onTap: () => _sendMedia(TdMedia.volumeDown),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _QuickBtn(
                  icon: Icons.volume_off_rounded,
                  tooltip: 'Mute',
                  palette: p,
                  onTap: () => _sendMedia(TdMedia.mute),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _QuickBtn(
                  icon: Icons.volume_up_rounded,
                  tooltip: 'Volume up',
                  palette: p,
                  onTap: () => _sendMedia(TdMedia.volumeUp),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _QuickBtn(
                  label: 'Keys',
                  icon: Icons.keyboard_outlined,
                  palette: p,
                  onTap: () => _openKeys(p),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickBtn(
                  label: 'Media',
                  palette: p,
                  accentText: true,
                  onTap: () => _openMedia(p),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: leftHanded
            ? [controlRail, const SizedBox(width: 12), padZone]
            : [padZone, const SizedBox(width: 12), controlRail],
      ),
    );
  }

  Widget _buildDiagnosticsCard(TouchDeckPalette p, rust.MetricsSnapshot m) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(p.controlRadius),
        border: Border.all(color: p.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'RTT min / med / p95 / max: ${_fmtMs(m.rttMinUs.toInt())} / ${_fmtMs(m.rttMedianUs.toInt())} / ${_fmtMs(m.rttP95Us.toInt())} / ${_fmtMs(m.rttMaxUs.toInt())} (n=${m.pingCount})',
            style: TextStyle(
              fontFamily: p.monoFont,
              fontSize: 11.5,
              color: p.textPrimary,
            ),
          ),
          Text(
            'Flutter touch gap: ${_flutterIntervalSummary()} • mTLS ${widget.pcFpShort}',
            style: TextStyle(
              fontFamily: p.monoFont,
              fontSize: 11,
              color: p.textSecondary,
            ),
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
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        return isLandscape ? _buildLandscape(p) : _buildPortrait(p);
      },
    );
  }
}

class _HoldMouseBtn extends StatelessWidget {
  const _HoldMouseBtn({
    required this.label,
    required this.active,
    required this.palette,
    required this.onDown,
    required this.onUp,
  });

  final String label;
  final bool active;
  final TouchDeckPalette palette;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => onDown(),
      onPointerUp: (_) => onUp(),
      onPointerCancel: (_) => onUp(),
      child: AnimatedContainer(
        duration: TouchDeckMetrics.pressDuration,
        decoration: BoxDecoration(
          color: active ? palette.signal : palette.key,
          borderRadius: BorderRadius.circular(palette.controlRadius),
          border: Border.all(color: active ? palette.signal : palette.hairline),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontFamily: palette.bodyFont,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: active ? palette.onSignal : palette.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ModKey extends StatelessWidget {
  const _ModKey({
    required this.label,
    required this.sub,
    required this.active,
    required this.palette,
    required this.onTap,
    required this.onLongPress,
  });

  final String label;
  final String sub;
  final bool active;
  final TouchDeckPalette palette;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final radius = palette.id == TouchDeckThemeId.fieldStudio
        ? 999.0
        : palette.controlRadius;
    return Expanded(
      child: SizedBox(
        height: 52,
        child: Material(
          color: active ? palette.signal : palette.key,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(color: active ? palette.signal : palette.hairline),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: onTap,
            onLongPress: onLongPress,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: palette.bodyFont,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.05,
                    color: active ? palette.onSignal : palette.textPrimary,
                  ),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: palette.monoFont,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                    color: active ? palette.onSignal : palette.textSecondary,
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

class _QuickBtn extends StatelessWidget {
  const _QuickBtn({
    this.label,
    required this.palette,
    required this.onTap,
    this.icon,
    this.tooltip,
    this.accentText = false,
  });

  final String? label;
  final TouchDeckPalette palette;
  final VoidCallback onTap;
  final IconData? icon;
  final String? tooltip;
  final bool accentText;

  @override
  Widget build(BuildContext context) {
    final hasLabel = label != null && label!.isNotEmpty;
    final btn = SizedBox(
      height: 48,
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(palette.buttonRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(palette.buttonRadius),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: hasLabel ? 16 : 20,
                    color: palette.textPrimary,
                  ),
                  if (hasLabel) const SizedBox(width: 4),
                ],
                if (hasLabel)
                  Flexible(
                    child: Text(
                      label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: palette.bodyFont,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: accentText
                            ? palette.signalText
                            : palette.textPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}
