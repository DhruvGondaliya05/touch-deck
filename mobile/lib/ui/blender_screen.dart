import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../blender_models.dart';
import '../design/tokens.dart';
import '../src/rust/api.dart' as rust;
import 'deck_controls.dart';
import 'pad_motif.dart';
import 'tactile.dart';

/// Monotonic across tab switches so re-mounting BlenderScreen never sends
/// stale `epoch <= closed_epoch` datagrams to the PC's trackers.
int _nextBlOrbitEpoch = 1;
int _nextBlPanEpoch = 1;
int _nextBlZoomEpoch = 1;
int _nextBlXformEpoch = 1;

enum _BlTab { object, edit, sculpt, anim }

enum _PadNavMode { orbit, pan, zoom }

/// Responsive Blender 5.2 LTS live API controller (Portrait & Landscape, no
/// forced rotation). Uses Blender's Python API over 127.0.0.1 token bridge.
class BlenderScreen extends StatefulWidget {
  const BlenderScreen({
    super.key,
    required this.pcName,
    required this.palette,
    required this.state,
    required this.rttMedianUs,
    required this.haptics,
    required this.onBackToHome,
    required this.onSwitchToTrackpad,
    required this.onToggleOrientation,
    this.onNavOverride,
    this.onCmdOverride,
  });

  final String pcName;
  final TouchDeckPalette palette;
  final BlenderState state;
  final int rttMedianUs;
  final bool haptics;
  final VoidCallback onBackToHome;
  final VoidCallback onSwitchToTrackpad;
  final ValueChanged<bool> onToggleOrientation;

  /// Optional test hooks so widget tests never invoke native Rust FFI.
  final void Function(int kind, int epoch, int seq, int totalA, int totalB)?
  onNavOverride;
  final void Function(int cmd, int argI16, int argU8)? onCmdOverride;

  @override
  State<BlenderScreen> createState() => _BlenderScreenState();
}

class _BlenderScreenState extends State<BlenderScreen> {
  _BlTab _tab = _BlTab.object;
  _PadNavMode _padNavMode = _PadNavMode.orbit;
  bool _lockMode = false;
  int? _armedTransform; // null | 0=Move | 1=Rotate | 2=Scale
  int _axis = BlAxis.free;
  double _precision = 1.0;

  final Map<int, Offset> _pointers = {};
  Offset? _lastTwoCenter;
  double? _prevPinchDist;

  // Independent running-total trackers so Orbit, Pan, Zoom, and Transform never collide.
  int _orbitEpoch = _nextBlOrbitEpoch;
  int _orbitSeq = 0;
  double _orbitA = 0;
  double _orbitB = 0;

  int _panEpoch = _nextBlPanEpoch;
  int _panSeq = 0;
  double _panA = 0;
  double _panB = 0;

  int _zoomEpoch = _nextBlZoomEpoch;
  int _zoomSeq = 0;
  double _zoomA = 0;

  int _xformEpoch = _nextBlXformEpoch;
  int _xformSeq = 0;
  double _xformA = 0;
  double _xformB = 0;

  bool _transformDragging = false;
  bool _scrollLocked = false;
  double _dialAccum = 0;
  double _faderAccum = 0;
  double _timelineAccum = 0;

  @override
  void initState() {
    super.initState();
    _syncTabFromState(widget.state, notify: false);
  }

  @override
  void didUpdateWidget(covariant BlenderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_lockMode &&
        (oldWidget.state.mode != widget.state.mode ||
            oldWidget.state.workspace != widget.state.workspace)) {
      _syncTabFromState(widget.state);
    }
  }

  @override
  void dispose() {
    if (_transformDragging) {
      _sendCmd(BlCmd.transformCancel, 0, 0);
      _transformDragging = false;
      _xformEpoch = ++_nextBlXformEpoch;
    }
    _orbitEpoch = ++_nextBlOrbitEpoch;
    _panEpoch = ++_nextBlPanEpoch;
    _zoomEpoch = ++_nextBlZoomEpoch;
    super.dispose();
  }

  void _syncTabFromState(BlenderState st, {bool notify = true}) {
    if (!st.connected) return;
    final next = st.isAnimWorkspace
        ? _BlTab.anim
        : switch (st.mode.toUpperCase()) {
            'EDIT' => _BlTab.edit,
            'SCULPT' => _BlTab.sculpt,
            _ => _BlTab.object,
          };
    if (next != _tab) {
      if (notify) {
        setState(() => _tab = next);
      } else {
        _tab = next;
      }
    }
  }

  void _haptic({bool heavy = false}) {
    if (!widget.haptics) return;
    if (heavy) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  void _sendNav(int kind, int epoch, int seq, int totalA, int totalB) {
    if (widget.onNavOverride != null) {
      widget.onNavOverride!(kind, epoch, seq, totalA, totalB);
      return;
    }
    rust.sendBlenderNav(
      kind: kind,
      epoch: epoch,
      seq: seq,
      totalA: totalA,
      totalB: totalB,
    );
  }

  void _sendCmd(int cmd, int argI16, int argU8) {
    if (widget.onCmdOverride != null) {
      widget.onCmdOverride!(cmd, argI16, argU8);
      return;
    }
    rust.sendBlenderCommand(cmdCode: cmd, argI16: argI16, argU8: argU8);
  }

  void _onSelectTab(_BlTab tab) {
    _haptic();
    setState(() => _tab = tab);
    if (tab == _BlTab.object) _sendCmd(BlCmd.setMode, 0, 0);
    if (tab == _BlTab.edit) _sendCmd(BlCmd.setMode, 0, 1);
    if (tab == _BlTab.sculpt) _sendCmd(BlCmd.setMode, 0, 2);
  }

  double _pinchDistance() {
    if (_pointers.length < 2) return 0;
    final pts = _pointers.values.toList();
    return (pts[0] - pts[1]).distance;
  }

  Offset _twoCenter() {
    final pts = _pointers.values.toList();
    return Offset((pts[0].dx + pts[1].dx) / 2, (pts[0].dy + pts[1].dy) / 2);
  }

  void _onPadDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 1) {
      _orbitSeq = 0;
      _orbitA = 0;
      _orbitB = 0;
      _panSeq = 0;
      _panA = 0;
      _panB = 0;
      _zoomSeq = 0;
      _zoomA = 0;
      _xformSeq = 0;
      _xformA = 0;
      _xformB = 0;
      if (_armedTransform != null) {
        _transformDragging = true;
        _sendCmd(
          BlCmd.transformBegin,
          (_precision * 100).round(),
          _armedTransform!,
        );
        _sendCmd(BlCmd.setAxis, 0, _axis);
        setState(() {});
      }
    } else if (_pointers.length == 2) {
      if (_transformDragging) {
        _sendCmd(BlCmd.transformCancel, 0, 0);
        _transformDragging = false;
        _xformEpoch = ++_nextBlXformEpoch;
        setState(() {});
      }
      _prevPinchDist = _pinchDistance();
      _lastTwoCenter = _twoCenter();
      _panEpoch = ++_nextBlPanEpoch;
      _panSeq = 0;
      _panA = 0;
      _panB = 0;
      _zoomEpoch = ++_nextBlZoomEpoch;
      _zoomSeq = 0;
      _zoomA = 0;
    }
  }

  void _onPadMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;

    if (_pointers.length == 1) {
      if (_transformDragging) {
        _xformA += e.delta.dx;
        _xformB += e.delta.dy;
        _xformSeq += 1;
        _sendNav(
          BlNavKind.transform,
          _xformEpoch,
          _xformSeq,
          _xformA.round(),
          _xformB.round(),
        );
      } else if (_padNavMode == _PadNavMode.pan) {
        _panA += e.delta.dx;
        _panB += e.delta.dy;
        _panSeq += 1;
        _sendNav(
          BlNavKind.pan,
          _panEpoch,
          _panSeq,
          _panA.round(),
          _panB.round(),
        );
      } else if (_padNavMode == _PadNavMode.zoom) {
        _zoomA += -e.delta.dy;
        _zoomSeq += 1;
        _sendNav(BlNavKind.zoom, _zoomEpoch, _zoomSeq, _zoomA.round(), 0);
      } else {
        _orbitA += e.delta.dx;
        _orbitB += e.delta.dy;
        _orbitSeq += 1;
        _sendNav(
          BlNavKind.orbit,
          _orbitEpoch,
          _orbitSeq,
          _orbitA.round(),
          _orbitB.round(),
        );
      }
    } else if (_pointers.length == 2) {
      final dist = _pinchDistance();
      final center = _twoCenter();
      if (_prevPinchDist != null) {
        final dDist = dist - _prevPinchDist!;
        if (dDist.abs() > 0.7) {
          _zoomA += dDist;
          _zoomSeq += 1;
          _sendNav(BlNavKind.zoom, _zoomEpoch, _zoomSeq, _zoomA.round(), 0);
        }
        _prevPinchDist = dist;
      }
      if (_lastTwoCenter != null) {
        final d = center - _lastTwoCenter!;
        if (d.distance > 0.7) {
          _panA += d.dx;
          _panB += d.dy;
          _panSeq += 1;
          _sendNav(
            BlNavKind.pan,
            _panEpoch,
            _panSeq,
            _panA.round(),
            _panB.round(),
          );
        }
      }
      _lastTwoCenter = center;
    }
  }

  void _onPadUp(PointerEvent e, {required bool cancelled}) {
    _pointers.remove(e.pointer);
    if (_pointers.isNotEmpty) {
      _lastTwoCenter = null;
      _prevPinchDist = null;
      return;
    }
    if (_transformDragging) {
      _sendCmd(cancelled ? BlCmd.transformCancel : BlCmd.transformEnd, 0, 0);
      _transformDragging = false;
      _xformEpoch = ++_nextBlXformEpoch;
      setState(() {});
    }
    _orbitEpoch = ++_nextBlOrbitEpoch;
    _panEpoch = ++_nextBlPanEpoch;
    _zoomEpoch = ++_nextBlZoomEpoch;
    _orbitSeq = 0;
    _panSeq = 0;
    _zoomSeq = 0;
    _xformSeq = 0;
    _lastTwoCenter = null;
    _prevPinchDist = null;
  }

  String _transformLabel(int? k) => switch (k) {
    0 => 'Move',
    1 => 'Rotate',
    2 => 'Scale',
    _ => '',
  };

  String _axisLabel(int a) => switch (a) {
    BlAxis.x => 'X',
    BlAxis.y => 'Y',
    BlAxis.z => 'Z',
    _ => 'Free',
  };

  Widget _iconBtn(
    TouchDeckPalette p, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    String? label,
  }) => Tooltip(
    message: tooltip,
    child: SizedBox(
      height: 48,
      width: label == null ? 48 : null,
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
            onTap();
          },
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 19, color: p.textPrimary),
                if (label != null) ...[
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _chip(
    TouchDeckPalette p,
    String label, {
    required bool active,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) => TdKeyCap(
    palette: p,
    active: active,
    radius: p.controlRadius,
    haptics: widget.haptics,
    onTap: onTap,
    onLongPress: onLongPress,
    child: Container(
      constraints: const BoxConstraints(minHeight: 42, minWidth: 38),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      alignment: Alignment.center,
      child: FittedBox(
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
    ),
  );

  Widget _buildModeTabs(TouchDeckPalette p) {
    final items = const [
      (_BlTab.object, 'Object'),
      (_BlTab.edit, 'Edit'),
      (_BlTab.sculpt, 'Sculpt'),
      (_BlTab.anim, 'Anim'),
    ];
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: TdDecor.well(p, radius: 999),
      child: Row(
        children: items.map((entry) {
          final active = _tab == entry.$1;
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => _onSelectTab(entry.$1),
              child: AnimatedContainer(
                duration: TouchDeckMetrics.pressDuration,
                curve: TouchDeckMetrics.motionCurve,
                decoration: active
                    ? TdDecor.key(p, radius: 999)
                    : const BoxDecoration(),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    entry.$2,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: active ? p.textPrimary : p.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildViewportPad(TouchDeckPalette p) {
    final st = widget.state;
    final armed = _armedTransform != null;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPadDown,
      onPointerMove: _onPadMove,
      onPointerUp: (e) => _onPadUp(e, cancelled: false),
      onPointerCancel: (e) => _onPadUp(e, cancelled: true),
      child: Container(
        decoration: TdDecor.well(
          p,
          radius: p.panelRadius,
          borderColor: _transformDragging
              ? p.signal
              : (armed ? p.signal.withValues(alpha: 0.7) : null),
          borderWidth: _transformDragging ? 2 : 1,
        ),
        clipBehavior: Clip.antiAlias,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: PadMotifPainter(palette: p),
            foregroundPainter: TdInnerRimPainter(
              radius: p.panelRadius,
              isDark: p.brightness == Brightness.dark,
              recessed: true,
            ),
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          !st.connected
                              ? 'Blender 5.2 Offline'
                              : (armed
                                    ? '${_transformLabel(_armedTransform)} (${_axisLabel(_axis)})'
                                    : '3D Viewport'),
                          style: TextStyle(
                            fontFamily: p.displayFont,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: armed ? p.signalText : p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          !st.connected
                              ? 'Install touch_deck_blender-0.3.0.zip in Blender\nEdit → Preferences → Extensions → Install from Disk'
                              : (armed
                                    ? 'Drag with 1 finger · Release commits 1 undo step'
                                    : (_padNavMode == _PadNavMode.pan
                                          ? '1-finger Pan · Pinch zooms · Direct Blender API'
                                          : (_padNavMode == _PadNavMode.zoom
                                                ? '1-finger vertical Zoom · 2-finger pan'
                                                : '1-finger Orbit · 2-finger pan · Pinch zoom'))),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 12,
                            color: p.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // One-handed Orbit / Pan / Zoom pills on the dedicated 3D pad
                Positioned(
                  left: 10,
                  top: 10,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _chip(
                        p,
                        'Orbit',
                        active: !armed && _padNavMode == _PadNavMode.orbit,
                        onTap: () => setState(() {
                          _armedTransform = null;
                          _padNavMode = _PadNavMode.orbit;
                        }),
                      ),
                      const SizedBox(width: 6),
                      _chip(
                        p,
                        'Pan',
                        active: !armed && _padNavMode == _PadNavMode.pan,
                        onTap: () => setState(() {
                          _armedTransform = null;
                          _padNavMode = _PadNavMode.pan;
                        }),
                      ),
                      const SizedBox(width: 6),
                      _chip(
                        p,
                        'Zoom',
                        active: !armed && _padNavMode == _PadNavMode.zoom,
                        onTap: () => setState(() {
                          _armedTransform = null;
                          _padNavMode = _PadNavMode.zoom;
                        }),
                      ),
                    ],
                  ),
                ),
                if (armed)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: _chip(
                      p,
                      'Done',
                      active: true,
                      onTap: () => setState(() => _armedTransform = null),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSavedViews(TouchDeckPalette p) {
    final mask = widget.state.savedViewsMask;
    return Row(
      children: List.generate(4, (idx) {
        final hasView = (mask & (1 << idx)) != 0;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: idx < 3 ? 6 : 0),
            child: _chip(
              p,
              hasView ? 'V${idx + 1} •' : 'V${idx + 1}',
              active: false,
              onTap: () => _sendCmd(BlCmd.loadViewSlot, 0, idx),
              onLongPress: () => _sendCmd(BlCmd.saveViewSlot, 0, idx),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildTransformTools(TouchDeckPalette p) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Expanded(
            child: _chip(
              p,
              'Move',
              active: _armedTransform == 0,
              onTap: () => setState(
                () => _armedTransform = _armedTransform == 0 ? null : 0,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _chip(
              p,
              'Rotate',
              active: _armedTransform == 1,
              onTap: () => setState(
                () => _armedTransform = _armedTransform == 1 ? null : 1,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _chip(
              p,
              'Scale',
              active: _armedTransform == 2,
              onTap: () => setState(
                () => _armedTransform = _armedTransform == 2 ? null : 2,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          for (final entry in const [
            (BlAxis.free, 'Free'),
            (BlAxis.x, 'X'),
            (BlAxis.y, 'Y'),
            (BlAxis.z, 'Z'),
          ]) ...[
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: entry.$1 != BlAxis.z ? 6 : 0),
                child: _chip(
                  p,
                  entry.$2,
                  active: _axis == entry.$1,
                  onTap: () {
                    setState(() => _axis = entry.$1);
                    _sendCmd(BlCmd.setAxis, 0, entry.$1);
                  },
                ),
              ),
            ),
          ],
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Text(
            'Precision ${_precision.toStringAsFixed(1)}×',
            style: TextStyle(
              fontFamily: p.monoFont,
              fontSize: 11,
              color: p.textSecondary,
            ),
          ),
          Expanded(
            child: Slider(
              value: _precision,
              min: 0.1,
              max: 2.0,
              divisions: 19,
              activeColor: p.signal,
              onChanged: (v) {
                setState(() => _precision = v);
                _sendCmd(BlCmd.setPrecision, (v * 100).round(), 0);
              },
            ),
          ),
        ],
      ),
    ],
  );

  Widget _buildPanelContent(TouchDeckPalette p) {
    final st = widget.state;
    final commonFooter = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _chip(
                p,
                'Undo',
                active: false,
                onTap: () => _sendCmd(BlCmd.undo, 0, 0),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _chip(
                p,
                'Redo',
                active: false,
                onTap: () => _sendCmd(BlCmd.redo, 0, 0),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _chip(
                p,
                'Tools',
                active: false,
                onTap: () => _sendCmd(BlCmd.toolMenu, 0, 0),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _buildSavedViews(p),
      ],
    );

    if (_tab == _BlTab.sculpt) {
      final sizeFrac = (st.brushSize / 250.0).clamp(0.0, 1.0);
      final strPct = (st.brushStrength * 100).round().clamp(0, 100);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) =>
                      setState(() => _scrollLocked = true),
                  onVerticalDragUpdate: (d) {
                    _dialAccum += -d.delta.dy;
                    if (_dialAccum.abs() >= 10) {
                      final steps = (_dialAccum / 10).truncate();
                      _dialAccum -= steps * 10;
                      _haptic();
                      _sendCmd(BlCmd.brushSizeDelta, steps * 4, 0);
                    }
                  },
                  onVerticalDragEnd: (_) {
                    _dialAccum = 0;
                    setState(() => _scrollLocked = false);
                  },
                  child: Container(
                    height: 146,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.well,
                      borderRadius: BorderRadius.circular(p.panelRadius),
                      border: Border.all(color: p.hairline),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Brush Size',
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                        Expanded(
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: CustomPaint(
                              painter: ThemeDialPainter(
                                palette: p,
                                fraction: sizeFrac,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          '${st.brushSize} px',
                          style: TextStyle(
                            fontFamily: p.monoFont,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) =>
                      setState(() => _scrollLocked = true),
                  onVerticalDragUpdate: (d) {
                    _faderAccum += -d.delta.dy;
                    if (_faderAccum.abs() >= 10) {
                      final steps = (_faderAccum / 10).truncate();
                      _faderAccum -= steps * 10;
                      _haptic();
                      _sendCmd(BlCmd.brushStrengthDelta, steps * 4, 0);
                    }
                  },
                  onVerticalDragEnd: (_) {
                    _faderAccum = 0;
                    setState(() => _scrollLocked = false);
                  },
                  child: Container(
                    height: 146,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.well,
                      borderRadius: BorderRadius.circular(p.panelRadius),
                      border: Border.all(color: p.hairline),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Strength',
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (ctx, c) {
                              final h = c.maxHeight;
                              final fillH = (h * (strPct / 100.0)).clamp(
                                4.0,
                                h,
                              );
                              return Stack(
                                alignment: Alignment.bottomCenter,
                                children: [
                                  Container(
                                    width: 10,
                                    height: h,
                                    decoration: BoxDecoration(
                                      color: p.bg,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                  Container(
                                    width: 10,
                                    height: fillH,
                                    decoration: BoxDecoration(
                                      color: p.signal,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '$strPct%',
                          style: TextStyle(
                            fontFamily: p.monoFont,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _chip(
                  p,
                  'Sym X',
                  active: st.symmetryX,
                  onTap: () => _sendCmd(BlCmd.brushSymmetryX, 0, 0),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _chip(
                  p,
                  'Frame',
                  active: false,
                  onTap: () => _sendCmd(BlCmd.viewPreset, 0, 8),
                ),
              ),
            ],
          ),
          commonFooter,
        ],
      );
    }

    if (_tab == _BlTab.anim) {
      final span = math.max(1, st.frameEnd - st.frameStart);
      final frac = ((st.frame - st.frameStart) / span).clamp(0.0, 1.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) => setState(() => _scrollLocked = true),
            onVerticalDragUpdate: (d) {
              _timelineAccum += -d.delta.dy;
              if (_timelineAccum.abs() >= 10) {
                final steps = (_timelineAccum / 10).truncate();
                _timelineAccum -= steps * 10;
                _haptic();
                _sendCmd(BlCmd.frameDelta, steps, 0);
              }
            },
            onVerticalDragEnd: (_) {
              _timelineAccum = 0;
              setState(() => _scrollLocked = false);
            },
            child: Container(
              height: 140,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.well,
                borderRadius: BorderRadius.circular(p.panelRadius),
                border: Border.all(color: p.hairline),
              ),
              child: Column(
                children: [
                  Text(
                    'Timeline Wheel',
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12,
                      color: p.textSecondary,
                    ),
                  ),
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: CustomPaint(
                        painter: ThemeDialPainter(palette: p, fraction: frac),
                      ),
                    ),
                  ),
                  Text(
                    'Frame ${st.frame} / ${st.frameEnd}',
                    style: TextStyle(
                      fontFamily: p.monoFont,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _chip(
                  p,
                  '|<',
                  active: false,
                  onTap: () => _sendCmd(BlCmd.jumpStart, 0, 0),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: _chip(
                  p,
                  st.playing ? 'Pause' : 'Play',
                  active: st.playing,
                  onTap: () => _sendCmd(BlCmd.togglePlay, 0, 0),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _chip(
                  p,
                  '>|',
                  active: false,
                  onTap: () => _sendCmd(BlCmd.jumpEnd, 0, 0),
                ),
              ),
            ],
          ),
          commonFooter,
        ],
      );
    }

    // Object / Edit modes
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildTransformTools(p),
        Row(
          children: [
            for (final entry in const [
              (0, 'Front'),
              (2, 'Right'),
              (4, 'Top'),
              (6, 'Cam'),
            ]) ...[
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: entry.$1 != 6 ? 6 : 0),
                  child: _chip(
                    p,
                    entry.$2,
                    active: false,
                    onTap: () => _sendCmd(BlCmd.viewPreset, 0, entry.$1),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: _tab == _BlTab.edit
              ? [
                  Expanded(
                    child: _chip(
                      p,
                      'Extrude',
                      active: false,
                      onTap: () => _sendCmd(BlCmd.extrudeRegion, 0, 0),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _chip(
                      p,
                      'Subdiv',
                      active: false,
                      onTap: () => _sendCmd(BlCmd.subdivide, 0, 0),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _chip(
                      p,
                      'X-Ray',
                      active: false,
                      onTap: () => _sendCmd(BlCmd.xrayToggle, 0, 0),
                    ),
                  ),
                ]
              : [
                  Expanded(
                    child: _chip(
                      p,
                      'Add Cube',
                      active: false,
                      onTap: () => _sendCmd(BlCmd.addCube, 0, 0),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _chip(
                      p,
                      'Smooth',
                      active: false,
                      onTap: () => _sendCmd(BlCmd.shadeSmoothToggle, 0, 0),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _chip(
                      p,
                      'Frame',
                      active: false,
                      onTap: () => _sendCmd(BlCmd.viewPreset, 0, 8),
                    ),
                  ),
                ],
        ),
        commonFooter,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final st = widget.state;
    final rttLabel = widget.rttMedianUs > 0
        ? '${(widget.rttMedianUs / 1000.0).toStringAsFixed(1)} ms'
        : '—';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final statusPill = Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: p.well,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: p.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: st.connected ? p.ok : p.warn,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    st.connected
                        ? (st.activeObject.isNotEmpty
                              ? st.activeObject
                              : 'Blender ${st.version}')
                        : 'Blender offline',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                rttLabel,
                style: TextStyle(
                  fontFamily: p.monoFont,
                  fontSize: 11.5,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        );

        final lockBtn = _iconBtn(
          p,
          icon: _lockMode ? Icons.lock_rounded : Icons.lock_open_rounded,
          tooltip: _lockMode
              ? 'Unlock mode switching'
              : 'Lock current mode tab',
          label: isLandscape ? (_lockMode ? 'Locked' : 'Lock') : null,
          onTap: () => setState(() => _lockMode = !_lockMode),
        );

        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isLandscape)
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      _iconBtn(
                        p,
                        icon: Icons.chevron_left_rounded,
                        tooltip: 'Back to home',
                        onTap: widget.onBackToHome,
                      ),
                      const SizedBox(width: 8),
                      statusPill,
                      const SizedBox(width: 8),
                      lockBtn,
                      const SizedBox(width: 8),
                      Expanded(child: _buildModeTabs(p)),
                      const SizedBox(width: 8),
                      _iconBtn(
                        p,
                        icon: Icons.stay_current_portrait_rounded,
                        tooltip: 'Switch to portrait',
                        onTap: () => widget.onToggleOrientation(false),
                      ),
                    ],
                  ),
                )
              else ...[
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      _iconBtn(
                        p,
                        icon: Icons.chevron_left_rounded,
                        tooltip: 'Back to home',
                        onTap: widget.onBackToHome,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: statusPill),
                      const SizedBox(width: 6),
                      _iconBtn(
                        p,
                        icon: Icons.screen_rotation_rounded,
                        tooltip: 'Rotate to wide landscape',
                        onTap: () => widget.onToggleOrientation(true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      lockBtn,
                      const SizedBox(width: 8),
                      Expanded(child: _buildModeTabs(p)),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: isLandscape
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _buildViewportPad(p)),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 268,
                            child: SingleChildScrollView(
                              physics: _scrollLocked
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              child: _buildPanelContent(p),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 5, child: _buildViewportPad(p)),
                          const SizedBox(height: 10),
                          Expanded(
                            flex: 6,
                            child: SingleChildScrollView(
                              physics: _scrollLocked
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              child: _buildPanelContent(p),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
