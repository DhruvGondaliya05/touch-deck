import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';
import '../settings_store.dart';
import '../src/rust/api.dart' as rust;
import 'keys.dart';
import 'tactile.dart';

/// Bitmask constants matching `crates/protocol/src/codec.rs`.
class TdPenFlag {
  const TdPenFlag._();
  static const int inRange = 0x01;
  static const int inContact = 0x02;
  static const int barrel = 0x04;
  static const int eraser = 0x08;
}

enum TabletPressureMode {
  speed('speed', 'Speed'),
  slider('slider', 'Slider'),
  autoStylus('autoStylus', 'Auto / Pen'),
  size('size', 'Size');

  const TabletPressureMode(this.id, this.label);
  final String id;
  final String label;

  static TabletPressureMode fromId(String id) {
    return TabletPressureMode.values.firstWhere(
      (m) => m.id == id,
      orElse: () => TabletPressureMode.speed,
    );
  }
}

enum TabletPressureCurve {
  soft('soft', 'Soft', 0.65),
  linear('linear', 'Linear', 1.0),
  firm('firm', 'Firm', 1.65);

  const TabletPressureCurve(this.id, this.label, this.exponent);
  final String id;
  final String label;
  final double exponent;

  static TabletPressureCurve fromId(String id) {
    return TabletPressureCurve.values.firstWhere(
      (c) => c.id == id,
      orElse: () => TabletPressureCurve.linear,
    );
  }
}

/// Pure pressure engine converting touch/stylus inputs into Win32 `0..=1024`.
class PenPressureEngine {
  static double applyCurve(double normalized, TabletPressureCurve curve) {
    final c = normalized.clamp(0.0, 1.0);
    return math.pow(c, curve.exponent).toDouble().clamp(0.0, 1.0);
  }

  /// Compute normalized pressure (`0.0..=1.0`) from the active mode.
  static double computeNormalized({
    required TabletPressureMode mode,
    required TabletPressureCurve curve,
    required double constantPressure,
    required bool heavyHold,
    required bool isStylus,
    required bool sawVariablePressure,
    required double rawPressure,
    required double rawSize,
    required double velocityDpPerSec,
    required double prevSmoothed,
  }) {
    if (heavyHold) {
      return 1.0;
    }
    double base;
    switch (mode) {
      case TabletPressureMode.slider:
        base = constantPressure.clamp(0.1, 1.0);
      case TabletPressureMode.speed:
        // Slow calligraphy strokes press heavy; fast flicks taper light.
        const slowSpeed = 90.0;
        const fastSpeed = 950.0;
        final t = ((velocityDpPerSec - slowSpeed) / (fastSpeed - slowSpeed))
            .clamp(0.0, 1.0);
        final target = 1.0 - t * 0.86;
        base = prevSmoothed + (target - prevSmoothed) * 0.28;
      case TabletPressureMode.autoStylus:
        if (isStylus || sawVariablePressure) {
          base = rawPressure.clamp(0.04, 1.0);
        } else {
          // Honest fallback when phone sends constant 1.0 on finger touch.
          base = constantPressure.clamp(0.1, 1.0);
        }
      case TabletPressureMode.size:
        // Calibrated for Android finger contact ranges (~0.015..0.10).
        const minSize = 0.015;
        const maxSize = 0.085;
        base = ((rawSize - minSize) / (maxSize - minSize)).clamp(0.12, 1.0);
    }
    return applyCurve(base, curve);
  }

  static int toWin32Pressure(double normalized) {
    return (normalized.clamp(0.0, 1.0) * 1024.0).round().clamp(0, 1024);
  }
}

/// Computes the centered 16:9 guide rectangle inside a canvas when aspect lock
/// is active so circles drawn on the phone stay round on a 16:9 monitor.
Rect computeTabletGuideRect(Size canvasSize, bool aspectGuide) {
  if (!aspectGuide || canvasSize.width <= 1 || canvasSize.height <= 1) {
    return Offset.zero & canvasSize;
  }
  const targetAspect = 16.0 / 9.0;
  final canvasAspect = canvasSize.width / canvasSize.height;
  if (canvasAspect > targetAspect) {
    final w = canvasSize.height * targetAspect;
    return Rect.fromLTWH((canvasSize.width - w) * 0.5, 0, w, canvasSize.height);
  } else {
    final h = canvasSize.width / targetAspect;
    return Rect.fromLTWH(0, (canvasSize.height - h) * 0.5, canvasSize.width, h);
  }
}

(int, int) mapOffsetToPenU16(Offset local, Rect guideRect) {
  final w = math.max(1.0, guideRect.width);
  final h = math.max(1.0, guideRect.height);
  final nx = ((local.dx - guideRect.left) / w).clamp(0.0, 1.0);
  final ny = ((local.dy - guideRect.top) / h).clamp(0.0, 1.0);
  return ((nx * 65535.0).round(), (ny * 65535.0).round());
}

typedef PenSendFn = void Function({
  required int seq,
  required int flags,
  required int x,
  required int y,
  required int pressure,
  required int tiltX,
  required int tiltY,
});

typedef PenKeyFn = void Function({required int keyCode, required bool down});

class _InkSegment {
  const _InkSegment(this.a, this.b, this.width, this.eraser);
  final Offset a;
  final Offset b;
  final double width;
  final bool eraser;
}

/// Full-screen landscape-first Drawing Tablet controller (`PT_PEN` over UDP +
/// reliable Stream B lift safety).
class TabletScreen extends StatefulWidget {
  const TabletScreen({
    super.key,
    required this.pcName,
    required this.palette,
    required this.settings,
    required this.onSettingsChanged,
    required this.onBackToHome,
    required this.onToggleOrientation,
    required this.onOpenProbe,
    this.rttMedianUs = 0,
    this.onPenStateOverride,
    this.onPenReliableOverride,
    this.onKeyEventOverride,
  });

  final String pcName;
  final TouchDeckPalette palette;
  final TouchDeckSettings settings;
  final ValueChanged<TouchDeckSettings> onSettingsChanged;
  final VoidCallback onBackToHome;
  final ValueChanged<bool> onToggleOrientation;
  final VoidCallback onOpenProbe;
  final int rttMedianUs;
  final PenSendFn? onPenStateOverride;
  final PenSendFn? onPenReliableOverride;
  final PenKeyFn? onKeyEventOverride;

  @override
  State<TabletScreen> createState() => _TabletScreenState();
}

class _TabletScreenState extends State<TabletScreen> {
  int _seq = 1;
  int? _activePointerId;
  Offset? _lastPos;
  Duration? _lastTime;
  double _smoothedPressure = 0.6;
  int _lastPressureU16 = 0;
  bool _sawVariablePressure = false;
  DateTime? _lastStylusAt;

  bool _eraserToggle = false;
  bool _heavyHold = false;
  final Set<int> _heldMods = {};
  final List<_InkSegment> _trail = [];

  bool _landscapePromptShown = false;
  bool _lastIsLandscape = false;
  BuildContext? _landscapeDialogCtx;

  TabletPressureMode get _mode =>
      TabletPressureMode.fromId(widget.settings.tabletPressureMode);
  TabletPressureCurve get _curve =>
      TabletPressureCurve.fromId(widget.settings.tabletPressureCurve);

  @override
  void dispose() {
    _sendReliableLift();
    for (final k in _heldMods.toList()) {
      _sendKey(k, false);
    }
    _heldMods.clear();
    super.dispose();
  }

  void _haptic() {
    if (widget.settings.haptics) HapticFeedback.selectionClick();
  }

  void _sendPen({
    required bool reliable,
    required int seq,
    required int flags,
    required int x,
    required int y,
    required int pressure,
    int tiltX = 0,
    int tiltY = 0,
  }) {
    final ov = reliable
        ? widget.onPenReliableOverride
        : widget.onPenStateOverride;
    if (ov != null) {
      ov(
        seq: seq,
        flags: flags,
        x: x,
        y: y,
        pressure: pressure,
        tiltX: tiltX,
        tiltY: tiltY,
      );
      return;
    }
    if (reliable) {
      rust.sendPenStateReliable(
        seq: seq,
        flags: flags,
        x: x,
        y: y,
        pressure: pressure,
        tiltX: tiltX,
        tiltY: tiltY,
      );
    } else {
      rust.sendPenState(
        seq: seq,
        flags: flags,
        x: x,
        y: y,
        pressure: pressure,
        tiltX: tiltX,
        tiltY: tiltY,
      );
    }
  }

  void _sendReliableLift() {
    _sendPen(reliable: true, seq: 0, flags: 0, x: 0, y: 0, pressure: 0);
  }

  void _sendKey(int keyCode, bool down) {
    final ov = widget.onKeyEventOverride;
    if (ov != null) {
      ov(keyCode: keyCode, down: down);
      return;
    }
    rust.sendKeyEvent(keyCode: keyCode, down: down);
  }

  void _tapCombo(List<int> mods, int key) {
    _haptic();
    for (final m in mods) {
      _sendKey(m, true);
    }
    _sendKey(key, true);
    _sendKey(key, false);
    for (final m in mods.reversed) {
      _sendKey(m, false);
    }
  }

  bool _isStylusEvent(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;

  bool _shouldRejectPalm(PointerEvent e) {
    if (!widget.settings.tabletPalmRejection) return false;
    if (_isStylusEvent(e)) return false;
    final last = _lastStylusAt;
    return last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 5);
  }

  int _flagsForEvent(PointerEvent e, {required bool inContact}) {
    var flags = TdPenFlag.inRange;
    if (inContact) flags |= TdPenFlag.inContact;
    if (_eraserToggle || e.kind == PointerDeviceKind.invertedStylus) {
      flags |= TdPenFlag.eraser;
    }
    return flags;
  }

  int _tiltDeg(double radians) {
    if (radians == 0) return 0;
    return (radians * 180.0 / math.pi).round().clamp(-90, 90);
  }

  void _onPointerDown(PointerDownEvent e, Rect guideRect) {
    if (_shouldRejectPalm(e)) return;
    if (_activePointerId != null) return;
    if (_isStylusEvent(e)) _lastStylusAt = DateTime.now();
    if (e.pressure > 0.01 && e.pressure < 0.999) _sawVariablePressure = true;

    _activePointerId = e.pointer;
    _lastPos = e.localPosition;
    _lastTime = e.timeStamp;
    _smoothedPressure = _mode == TabletPressureMode.speed
        ? 0.55
        : widget.settings.tabletConstantPressure;

    final pNorm = PenPressureEngine.computeNormalized(
      mode: _mode,
      curve: _curve,
      constantPressure: widget.settings.tabletConstantPressure,
      heavyHold: _heavyHold,
      isStylus: _isStylusEvent(e),
      sawVariablePressure: _sawVariablePressure,
      rawPressure: e.pressure,
      rawSize: e.size,
      velocityDpPerSec: 120.0,
      prevSmoothed: _smoothedPressure,
    );
    _smoothedPressure = pNorm;
    final pU16 = PenPressureEngine.toWin32Pressure(pNorm);
    final (xu, yu) = mapOffsetToPenU16(e.localPosition, guideRect);
    final tiltX = _isStylusEvent(e) ? _tiltDeg(e.tilt) : 0;

    setState(() {
      _trail.clear();
      _lastPressureU16 = pU16;
    });
    _sendPen(
      reliable: true,
      seq: _seq++,
      flags: _flagsForEvent(e, inContact: true),
      x: xu,
      y: yu,
      pressure: pU16,
      tiltX: tiltX,
    );
  }

  void _onPointerMove(PointerMoveEvent e, Rect guideRect) {
    if (e.pointer != _activePointerId) return;
    if (_isStylusEvent(e)) _lastStylusAt = DateTime.now();
    if (e.pressure > 0.01 && e.pressure < 0.999) _sawVariablePressure = true;

    final prevPos = _lastPos ?? e.localPosition;
    final prevTime = _lastTime ?? e.timeStamp;
    final dtSec = math.max(
      0.002,
      (e.timeStamp - prevTime).inMicroseconds / 1e6,
    );
    final dist = (e.localPosition - prevPos).distance;
    final speed = dist / dtSec;

    final pNorm = PenPressureEngine.computeNormalized(
      mode: _mode,
      curve: _curve,
      constantPressure: widget.settings.tabletConstantPressure,
      heavyHold: _heavyHold,
      isStylus: _isStylusEvent(e),
      sawVariablePressure: _sawVariablePressure,
      rawPressure: e.pressure,
      rawSize: e.size,
      velocityDpPerSec: speed,
      prevSmoothed: _smoothedPressure,
    );
    _smoothedPressure = pNorm;
    final pU16 = PenPressureEngine.toWin32Pressure(pNorm);
    final (xu, yu) = mapOffsetToPenU16(e.localPosition, guideRect);
    final tiltX = _isStylusEvent(e) ? _tiltDeg(e.tilt) : 0;

    setState(() {
      if (_trail.length > 500) _trail.removeAt(0);
      _trail.add(
        _InkSegment(
          prevPos,
          e.localPosition,
          1.5 + pNorm * 11.5,
          _eraserToggle || e.kind == PointerDeviceKind.invertedStylus,
        ),
      );
      _lastPressureU16 = pU16;
    });
    _lastPos = e.localPosition;
    _lastTime = e.timeStamp;

    _sendPen(
      reliable: false,
      seq: _seq++,
      flags: _flagsForEvent(e, inContact: true),
      x: xu,
      y: yu,
      pressure: pU16,
      tiltX: tiltX,
    );
  }

  void _onPointerEnd(PointerEvent e, Rect guideRect) {
    if (e.pointer != _activePointerId) return;
    final (xu, yu) = mapOffsetToPenU16(e.localPosition, guideRect);
    _activePointerId = null;
    _lastPos = null;
    _lastTime = null;
    setState(() {
      _lastPressureU16 = 0;
    });
    _sendPen(reliable: true, seq: _seq++, flags: 0, x: xu, y: yu, pressure: 0);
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
          key: const Key('tablet_landscape_dialog'),
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.panelRadius),
            side: BorderSide(color: p.hairline),
          ),
          icon: Container(
            width: 50,
            height: 50,
            decoration: TdDecor.well(p, circle: true),
            child: Icon(
              Icons.screen_rotation_rounded,
              size: 24,
              color: p.signalText,
            ),
          ),
          title: Text(
            'Best in landscape mode',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          content: Text(
            'Turn your phone sideways for a wide 16:9 canvas with Express Keys along the edge.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 13,
              color: p.textSecondary,
              height: 1.4,
            ),
          ),
          actions: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const Key('tablet_rotate_landscape_btn'),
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
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Rotate to landscape',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: p.textSecondary,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    'Stay in portrait',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ).then((_) => _landscapeDialogCtx = null);
  }

  void _openSettingsSheet() {
    final p = widget.palette;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(p.panelRadius),
        ),
        side: BorderSide(color: p.hairline),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final s = widget.settings;
          void update(TouchDeckSettings next) {
            widget.onSettingsChanged(next);
            setSheet(() {});
            if (mounted) setState(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Drawing Tablet Settings',
                    style: TextStyle(
                      fontFamily: p.displayFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Pressure mode',
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final m in TabletPressureMode.values)
                        ChoiceChip(
                          label: Text(
                            m.label,
                            style: TextStyle(
                              fontFamily: p.bodyFont,
                              fontWeight: FontWeight.w600,
                              color: s.tabletPressureMode == m.id
                                  ? p.textPrimary
                                  : p.textSecondary,
                            ),
                          ),
                          selected: s.tabletPressureMode == m.id,
                          selectedColor: p.signal.withValues(alpha: 0.22),
                          backgroundColor: p.key,
                          side: BorderSide(
                            color: s.tabletPressureMode == m.id
                                ? p.signal
                                : p.borderControl,
                          ),
                          checkmarkColor: p.signal,
                          onSelected: (_) =>
                              update(s.copyWith(tabletPressureMode: m.id)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Pressure curve',
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final c in TabletPressureCurve.values)
                        ChoiceChip(
                          label: Text(
                            c.label,
                            style: TextStyle(
                              fontFamily: p.bodyFont,
                              fontWeight: FontWeight.w600,
                              color: s.tabletPressureCurve == c.id
                                  ? p.textPrimary
                                  : p.textSecondary,
                            ),
                          ),
                          selected: s.tabletPressureCurve == c.id,
                          selectedColor: p.signal.withValues(alpha: 0.22),
                          backgroundColor: p.key,
                          side: BorderSide(
                            color: s.tabletPressureCurve == c.id
                                ? p.signal
                                : p.borderControl,
                          ),
                          checkmarkColor: p.signal,
                          onSelected: (_) =>
                              update(s.copyWith(tabletPressureCurve: c.id)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'Slider pressure',
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${(s.tabletConstantPressure * 100).round()}%',
                        style: TextStyle(
                          fontFamily: p.monoFont,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: s.tabletConstantPressure,
                    min: 0.1,
                    max: 1.0,
                    activeColor: p.signal,
                    onChanged: (v) =>
                        update(s.copyWith(tabletConstantPressure: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Express Keys on right side',
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 13.5,
                        color: p.textPrimary,
                      ),
                    ),
                    value: s.tabletRailOnRight,
                    activeThumbColor: p.signal,
                    onChanged: (v) => update(s.copyWith(tabletRailOnRight: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '16:9 aspect-ratio guide',
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 13.5,
                        color: p.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Keeps circles round on a widescreen monitor',
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 11.5,
                        color: p.textSecondary,
                      ),
                    ),
                    value: s.tabletAspectGuide,
                    activeThumbColor: p.signal,
                    onChanged: (v) => update(s.copyWith(tabletAspectGuide: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Stylus palm rejection',
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 13.5,
                        color: p.textPrimary,
                      ),
                    ),
                    value: s.tabletPalmRejection,
                    activeThumbColor: p.signal,
                    onChanged: (v) =>
                        update(s.copyWith(tabletPalmRejection: v)),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      side: BorderSide(color: p.borderControl),
                      foregroundColor: p.textPrimary,
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      widget.onOpenProbe();
                    },
                    icon: const Icon(Icons.analytics_outlined, size: 18),
                    label: const Text('Open Hardware Pressure Probe (12a)'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _railBtn(
    TouchDeckPalette p, {
    required Key key,
    required String label,
    IconData? icon,
    bool active = false,
    VoidCallback? onTap,
    VoidCallback? onHoldDown,
    VoidCallback? onHoldUp,
  }) {
    final fg = active ? p.onSignal : p.textPrimary;
    final bg = active ? p.signal : p.key;
    final child = Container(
      height: 48,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(p.controlRadius),
        border: Border.all(color: active ? p.signal : p.borderControl),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, size: 18, color: fg)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
    );
    if (onHoldDown != null && onHoldUp != null) {
      return Listener(
        key: key,
        onPointerDown: (_) {
          _haptic();
          onHoldDown();
        },
        onPointerUp: (_) => onHoldUp(),
        onPointerCancel: (_) => onHoldUp(),
        child: child,
      );
    }
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(p.controlRadius),
      onTap: () {
        _haptic();
        onTap?.call();
      },
      child: child,
    );
  }

  Widget _buildExpressRail(TouchDeckPalette p, {required bool vertical}) {
    final items = <Widget>[
      _railBtn(
        p,
        key: const Key('tablet_undo_btn'),
        label: 'Undo',
        icon: Icons.undo_rounded,
        onTap: () => _tapCombo(const [TdKey.ctrl], TdKey.keyZ),
      ),
      _railBtn(
        p,
        key: const Key('tablet_redo_btn'),
        label: 'Redo',
        icon: Icons.redo_rounded,
        onTap: () => _tapCombo(const [TdKey.ctrl], TdKey.keyY),
      ),
      _railBtn(
        p,
        key: const Key('tablet_brush_dec_btn'),
        label: 'Size −',
        onTap: () => _tapCombo(const [], TdKey.bracketLeft),
      ),
      _railBtn(
        p,
        key: const Key('tablet_brush_inc_btn'),
        label: 'Size +',
        onTap: () => _tapCombo(const [], TdKey.bracketRight),
      ),
      _railBtn(
        p,
        key: const Key('tablet_eraser_btn'),
        label: 'Eraser',
        active: _eraserToggle,
        onTap: () => setState(() => _eraserToggle = !_eraserToggle),
      ),
      _railBtn(
        p,
        key: const Key('tablet_heavy_btn'),
        label: 'Heavy',
        active: _heavyHold,
        onHoldDown: () => setState(() => _heavyHold = true),
        onHoldUp: () => setState(() => _heavyHold = false),
      ),
      for (final m in const [
        (TdKey.shift, 'Shift'),
        (TdKey.ctrl, 'Ctrl'),
        (TdKey.alt, 'Alt'),
        (TdKey.space, 'Pan'),
      ])
        _railBtn(
          p,
          key: Key('tablet_mod_${m.$2.toLowerCase()}'),
          label: m.$2,
          active: _heldMods.contains(m.$1),
          onHoldDown: () {
            setState(() => _heldMods.add(m.$1));
            _sendKey(m.$1, true);
          },
          onHoldUp: () {
            if (_heldMods.remove(m.$1)) {
              setState(() {});
              _sendKey(m.$1, false);
            }
          },
        ),
    ];

    if (vertical) {
      return SizedBox(
        width: 64,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 2),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (_, i) => items[i],
        ),
      );
    }
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) => SizedBox(width: 58, child: items[i]),
      ),
    );
  }

  Widget _buildCanvas(TouchDeckPalette p) {
    return Container(
      decoration: TdDecor.well(
        p,
        radius: p.panelRadius,
        borderColor: _eraserToggle
            ? p.warn.withValues(alpha: 0.65)
            : p.signal.withValues(alpha: 0.4),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(p.panelRadius - 1),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final guide = computeTabletGuideRect(
              size,
              widget.settings.tabletAspectGuide,
            );
            return Listener(
              key: const Key('tablet_canvas'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _onPointerDown(e, guide),
              onPointerMove: (e) => _onPointerMove(e, guide),
              onPointerUp: (e) => _onPointerEnd(e, guide),
              onPointerCancel: (e) => _onPointerEnd(e, guide),
              child: CustomPaint(
                painter: _TabletCanvasPainter(
                  guideRect: guide,
                  trail: _trail,
                  activePos: _lastPos,
                  activePressureU16: _lastPressureU16,
                  signal: p.signal,
                  warn: p.warn,
                  hairline: p.hairline,
                  eraser: _eraserToggle,
                ),
                child: _trail.isEmpty && _activePointerId == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            _mode == TabletPressureMode.speed
                                ? 'Slow strokes = thick · Fast flicks = thin'
                                : _mode == TabletPressureMode.autoStylus
                                ? 'Active stylus ready · slider fallback for finger'
                                : _mode == TabletPressureMode.size
                                ? 'Fingertip = thin · Flat pad = thick'
                                : 'Steady ${(widget.settings.tabletConstantPressure * 100).round()}% · hold Heavy for 100%',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: p.bodyFont,
                              fontSize: 13,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.expand(),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        if (isLandscape && _landscapeDialogCtx != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final dCtx = _landscapeDialogCtx;
            if (dCtx != null && dCtx.mounted) Navigator.of(dCtx).pop();
          });
        }
        if (!_landscapePromptShown && !isLandscape) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _maybeShowLandscapePrompt(),
          );
        }
        _lastIsLandscape = isLandscape;

        final header = SizedBox(
          height: 48,
          child: Row(
            children: [
              TdKeyCap(
                key: const Key('tablet_back_btn'),
                palette: p,
                radius: p.buttonRadius,
                haptics: widget.settings.haptics,
                padding: EdgeInsets.symmetric(horizontal: isLandscape ? 10 : 8),
                onTap: widget.onBackToHome,
                child: SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.arrow_back_rounded,
                        size: 18,
                        color: p.textPrimary,
                      ),
                      if (isLandscape) ...[
                        const SizedBox(width: 4),
                        Text(
                          'Back',
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isLandscape ? 'Drawing Tablet' : 'Tablet',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.displayFont,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: TdDecor.well(p, radius: p.buttonRadius),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${_mode.label} · $_lastPressureU16',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: p.monoFont,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.signalText,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                key: const Key('tablet_rotate_btn'),
                tooltip: isLandscape ? 'Portrait' : 'Landscape',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => widget.onToggleOrientation(!isLandscape),
                icon: Icon(
                  Icons.screen_rotation_rounded,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
              IconButton(
                key: const Key('tablet_settings_btn'),
                tooltip: 'Tablet settings',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _openSettingsSheet,
                icon: Icon(Icons.tune_rounded, size: 20, color: p.textPrimary),
              ),
            ],
          ),
        );

        final railOnRight = widget.settings.tabletRailOnRight;
        return ColoredBox(
          color: p.bg,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 6),
                Expanded(
                  child: isLandscape
                      ? Row(
                          children: railOnRight
                              ? [
                                  Expanded(child: _buildCanvas(p)),
                                  const SizedBox(width: 8),
                                  _buildExpressRail(p, vertical: true),
                                ]
                              : [
                                  _buildExpressRail(p, vertical: true),
                                  const SizedBox(width: 8),
                                  Expanded(child: _buildCanvas(p)),
                                ],
                        )
                      : Column(
                          children: [
                            Expanded(child: _buildCanvas(p)),
                            const SizedBox(height: 8),
                            _buildExpressRail(p, vertical: false),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TabletCanvasPainter extends CustomPainter {
  const _TabletCanvasPainter({
    required this.guideRect,
    required this.trail,
    required this.activePos,
    required this.activePressureU16,
    required this.signal,
    required this.warn,
    required this.hairline,
    required this.eraser,
  });

  final Rect guideRect;
  final List<_InkSegment> trail;
  final Offset? activePos;
  final int activePressureU16;
  final Color signal;
  final Color warn;
  final Color hairline;
  final bool eraser;

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = hairline.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRect(guideRect.deflate(1), borderPaint);

    // Subtle corner ticks indicating the exact monitor active frame.
    final tickPaint = Paint()
      ..color = (eraser ? warn : signal).withValues(alpha: 0.55)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    const t = 12.0;
    final l = guideRect.left + 2;
    final r = guideRect.right - 2;
    final top = guideRect.top + 2;
    final b = guideRect.bottom - 2;
    canvas.drawLine(Offset(l, top), Offset(l + t, top), tickPaint);
    canvas.drawLine(Offset(l, top), Offset(l, top + t), tickPaint);
    canvas.drawLine(Offset(r, top), Offset(r - t, top), tickPaint);
    canvas.drawLine(Offset(r, top), Offset(r, top + t), tickPaint);
    canvas.drawLine(Offset(l, b), Offset(l + t, b), tickPaint);
    canvas.drawLine(Offset(l, b), Offset(l, b - t), tickPaint);
    canvas.drawLine(Offset(r, b), Offset(r - t, b), tickPaint);
    canvas.drawLine(Offset(r, b), Offset(r, b - t), tickPaint);

    final ink = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < trail.length; i++) {
      final seg = trail[i];
      final age = (i + 1) / math.max(1, trail.length);
      ink.color = (seg.eraser ? warn : signal).withValues(
        alpha: (0.20 + age * 0.72).clamp(0.2, 0.92),
      );
      ink.strokeWidth = seg.width;
      canvas.drawLine(seg.a, seg.b, ink);
    }

    if (activePos != null) {
      final radius = 8.0 + (activePressureU16 / 1024.0) * 18.0;
      canvas.drawCircle(
        activePos!,
        radius,
        Paint()
          ..color = (eraser ? warn : signal).withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TabletCanvasPainter old) => true;
}
