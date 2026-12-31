import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';
import '../pointer_epochs.dart';
import '../src/rust/api.dart' as rust;
import 'keys.dart';
import 'pad_motif.dart';
import 'tactile.dart';

/// Full-screen blind-usable Presentation Remote (Milestone 10).
///
/// Reuses existing reliable key events (`ArrowRight`, `ArrowLeft`, `F5`, `Esc`,
/// `B`, `W`) and running-total pointer deltas for the optional spotlight strip —
/// zero new protocol tags required.
class PresentationScreen extends StatefulWidget {
  const PresentationScreen({
    super.key,
    required this.pcName,
    required this.palette,
    required this.rttMedianUs,
    required this.haptics,
    required this.onBackToHome,
    required this.onToggleOrientation,
    this.onKeyTapOverride,
    this.onPointerMoveOverride,
    this.onPointerEndOverride,
  });

  final String pcName;
  final TouchDeckPalette palette;
  final int rttMedianUs;
  final bool haptics;
  final VoidCallback onBackToHome;
  final ValueChanged<bool> onToggleOrientation;

  /// Optional test hooks so widget tests verify keys/spotlight without FFI.
  final ValueChanged<int>? onKeyTapOverride;
  final void Function(int epoch, int seq, int totalDx, int totalDy)?
  onPointerMoveOverride;
  final void Function(int epoch, int seq, int totalDx, int totalDy)?
  onPointerEndOverride;

  @override
  State<PresentationScreen> createState() => _PresentationScreenState();
}

class _PresentationScreenState extends State<PresentationScreen> {
  static const _presets = <int>[0, 5, 10, 15, 30];

  int _presetMinutes = 0; // 0 = Free stopwatch counting up
  int _elapsedSecs = 0;
  bool _timerRunning = false;
  bool _warnedOneMin = false;
  bool _warnedDone = false;
  Timer? _timer;

  int _slidesTouched = 0;
  bool _blackActive = false;
  bool _whiteActive = false;
  bool _spotlightOpen = false;

  int? _spotPointerId;
  int _spotEpoch = TdEpochs.currentPointer();
  int _spotSeq = 0;
  double _spotAccumX = 0;
  double _spotAccumY = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _endSpotlightIfActive();
    super.dispose();
  }

  void _haptic({bool heavy = false}) {
    if (!widget.haptics) return;
    if (heavy) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  void _tapKey(int keyCode) {
    final override = widget.onKeyTapOverride;
    if (override != null) {
      override(keyCode);
      return;
    }
    rust.sendKeyEvent(keyCode: keyCode, down: true);
    rust.sendKeyEvent(keyCode: keyCode, down: false);
  }

  void _sendMove(int epoch, int seq, int dx, int dy) {
    final override = widget.onPointerMoveOverride;
    if (override != null) {
      override(epoch, seq, dx, dy);
      return;
    }
    rust.sendPointerMove(epoch: epoch, seq: seq, totalDx: dx, totalDy: dy);
  }

  void _sendEnd(int epoch, int seq, int dx, int dy) {
    final override = widget.onPointerEndOverride;
    if (override != null) {
      override(epoch, seq, dx, dy);
      return;
    }
    rust.sendPointerEnd(epoch: epoch, seq: seq, totalDx: dx, totalDy: dy);
  }

  void _endSpotlightIfActive() {
    if (_spotPointerId != null || _spotSeq > 0) {
      _spotSeq += 1;
      _sendEnd(_spotEpoch, _spotSeq, _spotAccumX.round(), _spotAccumY.round());
      _spotEpoch = TdEpochs.nextPointer();
      _spotSeq = 0;
      _spotPointerId = null;
      _spotAccumX = 0;
      _spotAccumY = 0;
    }
  }

  void _selectPreset(int minutes) {
    _haptic();
    _timer?.cancel();
    setState(() {
      _presetMinutes = minutes;
      _elapsedSecs = 0;
      _timerRunning = false;
      _warnedOneMin = false;
      _warnedDone = false;
    });
  }

  void _toggleTimer() {
    _haptic();
    if (_timerRunning) {
      _timer?.cancel();
      setState(() => _timerRunning = false);
      return;
    }
    setState(() => _timerRunning = true);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsedSecs += 1);
      if (_presetMinutes > 0) {
        final remaining = _presetMinutes * 60 - _elapsedSecs;
        if (remaining == 60 && !_warnedOneMin) {
          _warnedOneMin = true;
          _haptic(heavy: true);
        } else if (remaining <= 0 && !_warnedDone) {
          _warnedDone = true;
          _timer?.cancel();
          _timerRunning = false;
          _haptic(heavy: true);
          Future<void>.delayed(
            const Duration(milliseconds: 180),
            () => _haptic(heavy: true),
          );
        }
      }
    });
  }

  void _resetTimer() {
    _haptic();
    _timer?.cancel();
    setState(() {
      _elapsedSecs = 0;
      _timerRunning = false;
      _warnedOneMin = false;
      _warnedDone = false;
    });
  }

  String _formatClock() {
    final total = _presetMinutes > 0
        ? (_presetMinutes * 60 - _elapsedSecs).clamp(0, 99 * 60)
        : _elapsedSecs;
    final mins = (total ~/ 60).toString().padLeft(2, '0');
    final secs = (total % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  void _nextSlide() {
    _haptic(heavy: true);
    setState(() {
      _slidesTouched += 1;
      _blackActive = false;
      _whiteActive = false;
    });
    _tapKey(TdKey.arrowRight);
  }

  void _prevSlide() {
    _haptic();
    setState(() {
      _slidesTouched = (_slidesTouched - 1).clamp(0, 9999);
      _blackActive = false;
      _whiteActive = false;
    });
    _tapKey(TdKey.arrowLeft);
  }

  void _toggleBlank({required bool black}) {
    _haptic();
    setState(() {
      if (black) {
        _blackActive = !_blackActive;
        _whiteActive = false;
      } else {
        _whiteActive = !_whiteActive;
        _blackActive = false;
      }
    });
    _tapKey(black ? TdKey.keyB : TdKey.keyW);
  }

  Widget _topBar(TouchDeckPalette p, bool isLandscape) {
    final rttLabel = widget.rttMedianUs > 0
        ? '${(widget.rttMedianUs / 1000.0).toStringAsFixed(1)} ms'
        : 'Live';
    return Row(
      children: [
        Semantics(
          button: true,
          label: 'Back to Hub',
          child: TdKeyCap(
            key: const Key('pres_back_btn'),
            palette: p,
            radius: p.buttonRadius,
            haptics: widget.haptics,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            onTap: () {
              _endSpotlightIfActive();
              widget.onBackToHome();
            },
            child: SizedBox(
              height: 48,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_back_rounded,
                    size: 20,
                    color: p.textPrimary,
                  ),
                  const SizedBox(width: 4),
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
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: TdDecor.well(p, radius: 999),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: p.ok,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${widget.pcName} · $rttLabel',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: p.monoFont,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        TdKeyCap(
          palette: p,
          radius: p.buttonRadius,
          haptics: widget.haptics,
          onTap: () => widget.onToggleOrientation(!isLandscape),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(
              Icons.screen_rotation_rounded,
              size: 19,
              color: p.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _timerCard(TouchDeckPalette p) {
    final remaining = _presetMinutes > 0
        ? _presetMinutes * 60 - _elapsedSecs
        : null;
    final clockColor = remaining != null
        ? (remaining <= 0
              ? p.danger
              : (remaining <= 60 ? p.warn : p.textPrimary))
        : p.textPrimary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _presetMinutes > 0 ? 'COUNTDOWN' : 'SESSION TIMER',
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: p.monoFont,
                          fontSize: 10.5,
                          letterSpacing: 0.9,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formatClock(),
                        key: const Key('pres_timer_text'),
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: p.monoFont,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          color: clockColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              TdKeyCap(
                key: const Key('pres_timer_toggle'),
                palette: p,
                active: _timerRunning,
                radius: p.buttonRadius,
                haptics: widget.haptics,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onTap: _toggleTimer,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _timerRunning
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 18,
                      color: _timerRunning ? p.onSignal : p.textPrimary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _timerRunning ? 'Pause' : 'Start',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _timerRunning ? p.onSignal : p.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TdKeyCap(
                palette: p,
                radius: p.buttonRadius,
                haptics: widget.haptics,
                onTap: _resetTimer,
                child: SizedBox(
                  width: 46,
                  height: 46,
                  child: Icon(
                    Icons.restart_alt_rounded,
                    size: 19,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final m in _presets) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(m == 0 ? 'Free' : '${m}m'),
                      selected: _presetMinutes == m,
                      onSelected: (_) => _selectPreset(m),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton(
    TouchDeckPalette p, {
    required Key key,
    required IconData icon,
    required String label,
    required String shortcut,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Expanded(
      child: TdKeyCap(
        key: key,
        palette: p,
        active: active,
        radius: p.controlRadius,
        haptics: widget.haptics,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: active ? p.onSignal : p.textPrimary),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: active ? p.onSignal : p.textPrimary,
                ),
              ),
            ),
            Text(
              shortcut,
              style: TextStyle(
                fontFamily: p.monoFont,
                fontSize: 11,
                color: active
                    ? p.onSignal.withValues(alpha: 0.85)
                    : p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slideControls(TouchDeckPalette p, {required double mainHeight}) {
    final prevPad = TdKeyCap(
      key: const Key('pres_prev_btn'),
      palette: p,
      radius: p.panelRadius,
      haptics: false,
      padding: const EdgeInsets.all(14),
      onTap: _prevSlide,
      child: SizedBox(
        height: mainHeight,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.arrow_back_rounded, size: 32, color: p.textPrimary),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Previous',
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.displayFont,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
            Text(
              '← Arrow',
              style: TextStyle(
                fontFamily: p.monoFont,
                fontSize: 11.5,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );

    final nextPad = TdKeyCap(
      key: const Key('pres_next_btn'),
      palette: p,
      active: true,
      radius: p.panelRadius,
      haptics: false,
      padding: const EdgeInsets.all(14),
      onTap: _nextSlide,
      child: SizedBox(
        height: mainHeight,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.arrow_forward_rounded, size: 40, color: p.onSignal),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Next slide',
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.displayFont,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: p.onSignal,
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '→ Arrow · Step $_slidesTouched',
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.monoFont,
                  fontSize: 11.5,
                  color: p.onSignal.withValues(alpha: 0.88),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Row(
      children: [
        Expanded(flex: 38, child: prevPad),
        const SizedBox(width: 12),
        Expanded(flex: 62, child: nextPad),
      ],
    );
  }

  Widget _spotlightStrip(TouchDeckPalette p, {required double height}) {
    if (!_spotlightOpen) {
      return SizedBox(
        height: 50,
        child: OutlinedButton.icon(
          key: const Key('pres_spot_toggle'),
          onPressed: () {
            _haptic();
            setState(() => _spotlightOpen = true);
          },
          icon: Icon(Icons.radar_rounded, size: 19, color: p.signalText),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'Show spotlight pad',
              maxLines: 1,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontWeight: FontWeight.w600,
                color: p.signalText,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'POINTER / SPOTLIGHT PAD',
              style: TextStyle(
                fontFamily: p.monoFont,
                fontSize: 11,
                letterSpacing: 0.8,
                color: p.textSecondary,
              ),
            ),
            TextButton(
              key: const Key('pres_spot_toggle'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () {
                _haptic();
                _endSpotlightIfActive();
                setState(() => _spotlightOpen = false);
              },
              child: Text(
                'Hide',
                style: TextStyle(color: p.signalText, fontSize: 12.5),
              ),
            ),
          ],
        ),
        Listener(
          key: const Key('pres_spot_pad'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_spotPointerId != null) return;
            _spotPointerId = e.pointer;
            _spotSeq = 0;
            _spotAccumX = 0;
            _spotAccumY = 0;
          },
          onPointerMove: (e) {
            if (e.pointer != _spotPointerId) return;
            _spotAccumX += e.delta.dx * 1.9;
            _spotAccumY += e.delta.dy * 1.9;
            _spotSeq += 1;
            _sendMove(
              _spotEpoch,
              _spotSeq,
              _spotAccumX.round(),
              _spotAccumY.round(),
            );
          },
          onPointerUp: (e) {
            if (e.pointer == _spotPointerId) {
              _endSpotlightIfActive();
            }
          },
          onPointerCancel: (e) {
            if (e.pointer == _spotPointerId) {
              _endSpotlightIfActive();
            }
          },
          child: Container(
            height: height,
            decoration: TdDecor.well(
              p,
              radius: p.panelRadius,
              borderColor: p.signal.withValues(alpha: 0.45),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(p.panelRadius - 1),
              child: CustomPaint(
                painter: PadMotifPainter(palette: p),
                child: Center(
                  child: Text(
                    'Drag to move cursor on your slide',
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12.5,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _quickActionsRow(TouchDeckPalette p) {
    return Row(
      children: [
        _actionButton(
          p,
          key: const Key('pres_start_btn'),
          icon: Icons.present_to_all_rounded,
          label: 'Start',
          shortcut: 'F5',
          onTap: () {
            _haptic();
            _tapKey(TdKey.f5);
          },
        ),
        const SizedBox(width: 8),
        _actionButton(
          p,
          key: const Key('pres_esc_btn'),
          icon: Icons.close_fullscreen_rounded,
          label: 'Exit',
          shortcut: 'Esc',
          onTap: () {
            _haptic();
            setState(() {
              _blackActive = false;
              _whiteActive = false;
            });
            _tapKey(TdKey.escape);
          },
        ),
        const SizedBox(width: 8),
        _actionButton(
          p,
          key: const Key('pres_black_btn'),
          icon: Icons.brightness_2_rounded,
          label: 'Black',
          shortcut: 'B',
          active: _blackActive,
          onTap: () => _toggleBlank(black: true),
        ),
        const SizedBox(width: 8),
        _actionButton(
          p,
          key: const Key('pres_white_btn'),
          icon: Icons.light_mode_outlined,
          label: 'White',
          shortcut: 'W',
          active: _whiteActive,
          onTap: () => _toggleBlank(black: false),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        return ColoredBox(
          color: p.bg,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _topBar(p, isLandscape),
                const SizedBox(height: 12),
                if (isLandscape)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 44,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _timerCard(p),
                            const SizedBox(height: 10),
                            _quickActionsRow(p),
                            const SizedBox(height: 10),
                            _spotlightStrip(p, height: 112),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 56,
                        child: _slideControls(
                          p,
                          mainHeight: (constraints.maxHeight - 86).clamp(
                            180.0,
                            300.0,
                          ),
                        ),
                      ),
                    ],
                  )
                else ...[
                  _timerCard(p),
                  const SizedBox(height: 12),
                  _slideControls(p, mainHeight: _spotlightOpen ? 168 : 230),
                  const SizedBox(height: 12),
                  _quickActionsRow(p),
                  const SizedBox(height: 12),
                  _spotlightStrip(p, height: 148),
                  const SizedBox(height: 10),
                  Text(
                    'Works with PowerPoint, Google Slides, Keynote, and PDF viewers. Tip: keep your slideshow window focused on Windows.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 11.5,
                      color: p.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
