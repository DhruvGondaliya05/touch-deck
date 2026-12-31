import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';
import 'tactile.dart';

/// Measured Android `MotionEvent` statistics for the Phase 12a pressure gate.
class PenProbeStats {
  const PenProbeStats({
    this.sampleCount = 0,
    this.fingerCount = 0,
    this.stylusCount = 0,
    this.eraserCount = 0,
    this.mouseCount = 0,
    this.lastTool = 'none',
    this.pressureMin = 0,
    this.pressureMax = 0,
    this.pressureLast = 0,
    this.pressureDistinct = 0,
    this.sizeMin = 0,
    this.sizeMax = 0,
    this.sizeLast = 0,
    this.sizeDistinct = 0,
    this.hasTilt = false,
    this.tiltMin = 0,
    this.tiltMax = 0,
    this.orientationLast = 0,
    this.avgIntervalMs = 0,
    this.estimatedHz = 0,
  });

  final int sampleCount;
  final int fingerCount;
  final int stylusCount;
  final int eraserCount;
  final int mouseCount;
  final String lastTool;
  final double pressureMin;
  final double pressureMax;
  final double pressureLast;
  final int pressureDistinct;
  final double sizeMin;
  final double sizeMax;
  final double sizeLast;
  final int sizeDistinct;
  final bool hasTilt;
  final double tiltMin;
  final double tiltMax;
  final double orientationLast;
  final double avgIntervalMs;
  final double estimatedHz;

  /// Plain-English verdict guiding Phase 12b's pressure curve design.
  String get verdict {
    if (sampleCount == 0) {
      return 'Draw light-to-heavy strokes in the pad to measure your screen.';
    }
    if (stylusCount > 0 && pressureDistinct >= 6) {
      return 'Active stylus pressure ready ($pressureDistinct levels detected).';
    }
    if (pressureDistinct >= 6) {
      return 'Finger pressure varies ($pressureDistinct levels detected).';
    }
    if (sizeDistinct >= 6) {
      return 'Constant pressure — contact size varies ($sizeDistinct levels). Phase 12b can use size or speed curve.';
    }
    return 'Constant pressure only (${pressureLast.toStringAsFixed(2)}). Phase 12b should offer a speed/constant fallback.';
  }

  String toReportText() {
    return [
      'Touch Deck M12a Android Pressure Probe',
      'Samples: $sampleCount (${estimatedHz.toStringAsFixed(0)} Hz, avg ${avgIntervalMs.toStringAsFixed(1)} ms)',
      'Tools: finger=$fingerCount stylus=$stylusCount eraser=$eraserCount mouse=$mouseCount (last=$lastTool)',
      'Pressure: ${pressureMin.toStringAsFixed(3)} – ${pressureMax.toStringAsFixed(3)} (last ${pressureLast.toStringAsFixed(3)}, distinct=$pressureDistinct)',
      'Size: ${sizeMin.toStringAsFixed(3)} – ${sizeMax.toStringAsFixed(3)} (last ${sizeLast.toStringAsFixed(3)}, distinct=$sizeDistinct)',
      'Tilt: ${hasTilt ? '${tiltMin.toStringAsFixed(2)} – ${tiltMax.toStringAsFixed(2)} rad' : 'not reported'}',
      'Verdict: $verdict',
    ].join('\n');
  }

  static PenProbeStats fromMap(Map<dynamic, dynamic> m) {
    double d(String k) => (m[k] as num?)?.toDouble() ?? 0.0;
    int i(String k) => (m[k] as num?)?.toInt() ?? 0;
    return PenProbeStats(
      sampleCount: i('sampleCount'),
      fingerCount: i('fingerCount'),
      stylusCount: i('stylusCount'),
      eraserCount: i('eraserCount'),
      mouseCount: i('mouseCount'),
      lastTool: m['lastTool']?.toString() ?? 'none',
      pressureMin: d('pressureMin'),
      pressureMax: d('pressureMax'),
      pressureLast: d('pressureLast'),
      pressureDistinct: i('pressureDistinct'),
      sizeMin: d('sizeMin'),
      sizeMax: d('sizeMax'),
      sizeLast: d('sizeLast'),
      sizeDistinct: i('sizeDistinct'),
      hasTilt: m['hasTilt'] == true,
      tiltMin: d('tiltMin'),
      tiltMax: d('tiltMax'),
      orientationLast: d('orientationLast'),
      avgIntervalMs: d('avgIntervalMs'),
      estimatedHz: d('estimatedHz'),
    );
  }
}

class _StrokePoint {
  const _StrokePoint(this.offset, this.weight, this.breakAfter);
  final Offset offset;
  final double weight;
  final bool breakAfter;
}

/// Phase 12a diagnostic screen — works offline (no PC pairing needed).
class PenProbeScreen extends StatefulWidget {
  const PenProbeScreen({
    super.key,
    required this.palette,
    required this.haptics,
    required this.onBack,
    this.statsOverride,
  });

  final TouchDeckPalette palette;
  final bool haptics;
  final VoidCallback onBack;
  final PenProbeStats? statsOverride;

  @override
  State<PenProbeScreen> createState() => _PenProbeScreenState();
}

class _PenProbeScreenState extends State<PenProbeScreen> {
  static const _platform = MethodChannel('touch_deck/platform');

  PenProbeStats _stats = const PenProbeStats();
  bool _widthFromSize = false;
  final List<_StrokePoint> _points = [];
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    if (widget.statsOverride != null) {
      _stats = widget.statsOverride!;
    } else {
      _enableProbe();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (widget.statsOverride == null) {
      _platform
          .invokeMethod<void>('setPenProbeEnabled', {'enabled': false})
          .catchError((_) {});
    }
    super.dispose();
  }

  Future<void> _enableProbe() async {
    try {
      await _platform.invokeMethod<void>('setPenProbeEnabled', {
        'enabled': true,
      });
      await _platform.invokeMethod<void>('resetPenProbe');
    } catch (_) {}
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 180),
      (_) => _fetchStats(),
    );
  }

  Future<void> _fetchStats() async {
    try {
      final raw = await _platform.invokeMapMethod<dynamic, dynamic>(
        'getPenProbeStats',
      );
      if (raw != null && mounted) {
        setState(() => _stats = PenProbeStats.fromMap(raw));
      }
    } catch (_) {}
  }

  Future<void> _reset() async {
    if (widget.haptics) HapticFeedback.selectionClick();
    setState(() {
      _points.clear();
      _stats = const PenProbeStats();
    });
    if (widget.statsOverride == null) {
      try {
        await _platform.invokeMethod<void>('resetPenProbe');
      } catch (_) {}
    }
  }

  Future<void> _copyReport() async {
    if (widget.haptics) HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: _stats.toReportText()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pressure probe report copied to clipboard.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _addPoint(PointerEvent e, {bool end = false}) {
    final w = _widthFromSize
        ? (e.size * 38.0).clamp(2.0, 26.0)
        : (e.pressure * 14.0).clamp(2.0, 24.0);
    setState(() {
      if (_points.length > 1200) _points.removeAt(0);
      _points.add(_StrokePoint(e.localPosition, w, end));
    });
  }

  Widget _statRow(TouchDeckPalette p, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Flexible(
            flex: 11,
            fit: FlexFit.tight,
            child: Text(
              label,
              maxLines: 2,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 12.5,
                color: p.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 10,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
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
    );
  }

  Widget _canvasCard(TouchDeckPalette p, double height) {
    return Container(
      height: height,
      decoration: TdDecor.well(
        p,
        radius: p.panelRadius,
        borderColor: p.signal.withValues(alpha: 0.45),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(p.panelRadius - 1),
        child: Listener(
          key: const Key('pen_probe_canvas'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _addPoint(e),
          onPointerMove: (e) => _addPoint(e),
          onPointerUp: (e) => _addPoint(e, end: true),
          onPointerCancel: (e) => _addPoint(e, end: true),
          child: CustomPaint(
            painter: _StrokePreviewPainter(points: _points, color: p.signal),
            child: _points.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Draw light & heavy strokes here with your finger (or stylus)',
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
        ),
      ),
    );
  }

  Widget _statsCard(TouchDeckPalette p, {bool compact = false}) {
    final s = _stats;
    final gap = compact ? 8.0 : 12.0;
    return Container(
      padding: EdgeInsets.all(compact ? 11 : 14),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: 10,
              vertical: compact ? 7 : 10,
            ),
            decoration: TdDecor.well(
              p,
              radius: p.controlRadius,
              borderColor: s.pressureDistinct >= 6 ? p.ok : p.signal,
            ),
            child: Text(
              s.verdict,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
                height: 1.3,
              ),
            ),
          ),
          SizedBox(height: gap),
          _statRow(p, 'Tool type', s.lastTool),
          _statRow(
            p,
            'Samples / rate',
            '${s.sampleCount} · ${s.estimatedHz.toStringAsFixed(0)} Hz',
          ),
          _statRow(
            p,
            'Pressure (min–max)',
            '${s.pressureMin.toStringAsFixed(2)}–${s.pressureMax.toStringAsFixed(2)} (${s.pressureDistinct} lvls)',
          ),
          _statRow(
            p,
            'Contact size',
            '${s.sizeMin.toStringAsFixed(2)}–${s.sizeMax.toStringAsFixed(2)} (${s.sizeDistinct} lvls)',
          ),
          _statRow(
            p,
            'Tilt (AXIS_TILT)',
            s.hasTilt
                ? '${s.tiltMin.toStringAsFixed(2)}–${s.tiltMax.toStringAsFixed(2)}'
                : 'Not reported',
          ),
          SizedBox(height: compact ? 4 : 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                materialTapTargetSize: compact
                    ? MaterialTapTargetSize.shrinkWrap
                    : null,
                label: Text(
                  'Width: pressure',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: !_widthFromSize ? p.textPrimary : p.textSecondary,
                  ),
                ),
                selected: !_widthFromSize,
                selectedColor: p.signal.withValues(alpha: 0.22),
                backgroundColor: p.key,
                side: BorderSide(
                  color: !_widthFromSize ? p.signal : p.borderControl,
                ),
                checkmarkColor: p.signal,
                onSelected: (_) => setState(() => _widthFromSize = false),
              ),
              ChoiceChip(
                materialTapTargetSize: compact
                    ? MaterialTapTargetSize.shrinkWrap
                    : null,
                label: Text(
                  'Width: size',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _widthFromSize ? p.textPrimary : p.textSecondary,
                  ),
                ),
                selected: _widthFromSize,
                selectedColor: p.signal.withValues(alpha: 0.22),
                backgroundColor: p.key,
                side: BorderSide(
                  color: _widthFromSize ? p.signal : p.borderControl,
                ),
                checkmarkColor: p.signal,
                onSelected: (_) => setState(() => _widthFromSize = true),
              ),
            ],
          ),
          SizedBox(height: gap),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    key: const Key('pen_probe_reset_btn'),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: p.borderControl),
                      foregroundColor: p.textPrimary,
                      textStyle: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: _reset,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Reset', maxLines: 1),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TdSignalButton(
                  key: const Key('pen_probe_copy_btn'),
                  palette: p,
                  label: 'Copy report',
                  icon: Icons.copy_rounded,
                  height: 48,
                  onPressed: _copyReport,
                ),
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
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final header = Row(
          children: [
            TdKeyCap(
              key: const Key('pen_probe_back_btn'),
              palette: p,
              radius: p.buttonRadius,
              haptics: widget.haptics,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onTap: widget.onBack,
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
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Pressure Probe (12a)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: p.displayFont,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
          ],
        );

        return ColoredBox(
          color: p.bg,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, isLandscape ? 8 : 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                SizedBox(height: isLandscape ? 8 : 12),
                if (isLandscape)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _canvasCard(
                          p,
                          (constraints.maxHeight - 82).clamp(180.0, 320.0),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: _statsCard(p, compact: true)),
                    ],
                  )
                else ...[
                  _canvasCard(p, 240),
                  const SizedBox(height: 12),
                  _statsCard(p),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StrokePreviewPainter extends CustomPainter {
  const _StrokePreviewPainter({required this.points, required this.color});
  final List<_StrokePoint> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i];
      if (a.breakAfter) continue;
      final b = points[i + 1];
      paint.strokeWidth = (a.weight + b.weight) * 0.5;
      canvas.drawLine(a.offset, b.offset, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePreviewPainter old) => true;
}
