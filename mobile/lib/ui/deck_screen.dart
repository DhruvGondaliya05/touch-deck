import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../deck_models.dart';
import '../design/tokens.dart';
import '../src/rust/api.dart' as rust;
import 'deck_controls.dart';

/// Responsive custom deck controller supporting both Portrait and Landscape
/// without forcing unwanted screen rotation (Milestone 5+).
class DeckScreen extends StatefulWidget {
  const DeckScreen({
    super.key,
    required this.pcName,
    required this.palette,
    required this.bundle,
    required this.activeDeckId,
    required this.activeApp,
    required this.rttMedianUs,
    required this.haptics,
    required this.onBackToHome,
    required this.onSwitchToTrackpad,
    required this.onToggleOrientation,
    this.onOpenBlender,
    this.onTriggerOverride,
  });

  final String pcName;
  final TouchDeckPalette palette;
  final PhoneDeckBundle? bundle;
  final String? activeDeckId;
  final String? activeApp;
  final int rttMedianUs;
  final bool haptics;
  final VoidCallback onBackToHome;
  final VoidCallback onSwitchToTrackpad;
  final ValueChanged<bool> onToggleOrientation;
  final VoidCallback? onOpenBlender;

  /// Test hook so widget tests can verify taps without invoking native Rust FFI.
  final void Function(String deckId, String controlId, int phase, int value)?
  onTriggerOverride;

  @override
  State<DeckScreen> createState() => _DeckScreenState();
}

class _DeckScreenState extends State<DeckScreen> {
  bool _locked = false;
  String? _manualDeckId;
  final Set<String> _toggledOn = {};
  PhoneDeckControl? _showMeControl;
  bool _draggingContinuous = false;

  @override
  void didUpdateWidget(covariant DeckScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_locked &&
        widget.activeDeckId != null &&
        widget.activeDeckId != oldWidget.activeDeckId) {
      setState(() => _manualDeckId = null);
    }
  }

  void _trigger(String deckId, String controlId, int phase, int value) {
    if (widget.onTriggerOverride != null) {
      widget.onTriggerOverride!(deckId, controlId, phase, value);
      return;
    }
    rust.sendDeckTrigger(
      deckId: deckId,
      controlId: controlId,
      phase: phase,
      value: value,
    );
  }

  PhoneDeckDefinition? _currentDeck() {
    final b = widget.bundle;
    if (b == null || b.decks.isEmpty) return null;
    final desired = _locked
        ? (_manualDeckId ?? widget.activeDeckId ?? b.defaultDeckId)
        : (_manualDeckId ?? widget.activeDeckId ?? b.defaultDeckId);
    return b.decks.firstWhere(
      (d) => d.id == desired,
      orElse: () => b.decks.firstWhere(
        (d) => d.id == b.defaultDeckId,
        orElse: () => b.decks.first,
      ),
    );
  }

  Widget _buildControlWidget(PhoneDeckDefinition deck, PhoneDeckControl c) {
    final p = widget.palette;
    final blocked = !deck.approved && c.needsApproval;
    final keyStr = '${deck.id}:${c.id}';

    if (c.kind == DeckControlKind.dial) {
      return RotaryDialWidget(
        control: c,
        palette: p,
        haptics: widget.haptics,
        onDragActive: (active) => setState(() => _draggingContinuous = active),
        onStep: (steps) {
          if (blocked) return;
          _trigger(deck.id, c.id, TdTriggerPhase.delta, steps);
        },
        onShowMeStart: () => setState(() => _showMeControl = c),
        onShowMeEnd: () => setState(() => _showMeControl = null),
      );
    }
    if (c.kind == DeckControlKind.slider) {
      return VerticalFaderWidget(
        control: c,
        palette: p,
        haptics: widget.haptics,
        onDragActive: (active) => setState(() => _draggingContinuous = active),
        onStep: (steps) {
          if (blocked) return;
          _trigger(deck.id, c.id, TdTriggerPhase.delta, steps);
        },
        onShowMeStart: () => setState(() => _showMeControl = c),
        onShowMeEnd: () => setState(() => _showMeControl = null),
      );
    }
    final active = _toggledOn.contains(keyStr);
    return DeckKeyTile(
      control: c,
      palette: p,
      active: active,
      blocked: blocked,
      haptics: widget.haptics,
      onTrigger: () {
        if (blocked) return;
        if (c.kind == DeckControlKind.toggle) {
          setState(() {
            if (active) {
              _toggledOn.remove(keyStr);
            } else {
              _toggledOn.add(keyStr);
            }
          });
          _trigger(deck.id, c.id, TdTriggerPhase.toggle, active ? 0 : 1);
        } else {
          _trigger(deck.id, c.id, TdTriggerPhase.tap, 0);
        }
      },
      onShowMeStart: () => setState(() => _showMeControl = c),
      onShowMeEnd: () => setState(() => _showMeControl = null),
    );
  }

  Widget _buildBackBtn(TouchDeckPalette p) => SizedBox(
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
        onTap: widget.onBackToHome,
        child: Icon(Icons.chevron_left_rounded, color: p.textPrimary),
      ),
    ),
  );

  Widget _buildStatusPill(TouchDeckPalette p, String rttLabel) => Container(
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
          decoration: BoxDecoration(color: p.ok, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            widget.activeApp ?? widget.pcName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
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

  Widget _buildLockBtn(TouchDeckPalette p, PhoneDeckDefinition? deck) =>
      SizedBox(
        height: 44,
        child: Material(
          color: _locked ? p.signal : p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.buttonRadius),
            side: BorderSide(color: _locked ? p.signal : p.borderControl),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(p.buttonRadius),
            onTap: () {
              if (widget.haptics) HapticFeedback.selectionClick();
              setState(() {
                _locked = !_locked;
                if (_locked && deck != null) {
                  _manualDeckId = deck.id;
                } else if (!_locked) {
                  _manualDeckId = null;
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                    size: 16,
                    color: _locked ? p.onSignal : p.textPrimary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _locked ? 'Locked' : 'Lock deck',
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _locked ? p.onSignal : p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _buildRotateBtn(TouchDeckPalette p, bool isLandscape) => Tooltip(
    message: isLandscape ? 'Switch to portrait' : 'Rotate to wide landscape',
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
            if (widget.haptics) HapticFeedback.selectionClick();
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
  );

  Widget _buildBlenderBtn(TouchDeckPalette p) => Tooltip(
    message: 'Open Blender 3D Pad',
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
            if (widget.haptics) HapticFeedback.selectionClick();
            widget.onOpenBlender!();
          },
          child: Icon(Icons.view_in_ar_rounded, size: 19, color: p.signalText),
        ),
      ),
    ),
  );

  Widget _buildPadBtn(TouchDeckPalette p) => Tooltip(
    message: 'Switch to Trackpad',
    child: SizedBox(
      height: 48,
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.buttonRadius),
          side: BorderSide(color: p.borderControl),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(p.buttonRadius),
          onTap: widget.onSwitchToTrackpad,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.touch_app_outlined, size: 17, color: p.textPrimary),
                const SizedBox(width: 5),
                Text(
                  'Pad',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildDeckTabs(
    TouchDeckPalette p,
    List<PhoneDeckDefinition> decks,
    PhoneDeckDefinition? currentDeck,
  ) => Container(
    height: 40,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: p.well,
      borderRadius: BorderRadius.circular(999),
    ),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: decks.length,
      separatorBuilder: (_, _) => const SizedBox(width: 4),
      itemBuilder: (ctx, i) {
        final item = decks[i];
        final active = currentDeck?.id == item.id;
        return InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            if (widget.haptics) HapticFeedback.selectionClick();
            setState(() {
              _manualDeckId = item.id;
              _showMeControl = null;
            });
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: active ? p.key : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            alignment: Alignment.center,
            child: Text(
              item.name,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active ? p.textPrimary : p.textSecondary,
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _buildShowMeBar(TouchDeckPalette p, {required bool compact}) {
    final c = _showMeControl!;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(p.controlRadius),
        border: Border.all(color: p.signal),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Show me · ${c.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: p.well,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        c.shortcutLabel,
                        style: TextStyle(
                          fontFamily: p.monoFont,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.signalText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  c.description.isEmpty
                      ? 'Configured on your Windows PC · Release to dismiss'
                      : '${c.description} · Release to dismiss',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12,
                    color: p.textSecondary,
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Text(
                  'Show me · ${c.label}',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.well,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    c.shortcutLabel,
                    style: TextStyle(
                      fontFamily: p.monoFont,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.signalText,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    c.description.isEmpty
                        ? 'Configured on your Windows PC'
                        : c.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Release to dismiss',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 11.5,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
    );
  }

  /// Comfortable 2-column portrait grid keeping big touch targets, full dials,
  /// and zero vertical scroll conflict while dragging a dial or slider.
  Widget _buildPortraitGrid(PhoneDeckDefinition deck) {
    final sorted = List<PhoneDeckControl>.from(deck.controls)
      ..sort((a, b) {
        final r = a.row.compareTo(b.row);
        return r != 0 ? r : a.col.compareTo(b.col);
      });

    final keys = sorted
        .where(
          (c) =>
              c.kind == DeckControlKind.button ||
              c.kind == DeckControlKind.toggle,
        )
        .toList();
    final continuous = sorted
        .where(
          (c) =>
              c.kind == DeckControlKind.dial ||
              c.kind == DeckControlKind.slider,
        )
        .toList();

    final rows = <Widget>[];
    for (int i = 0; i < keys.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
      rows.add(
        SizedBox(
          height: 76,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildControlWidget(deck, keys[i])),
              const SizedBox(width: 10),
              Expanded(
                child: i + 1 < keys.length
                    ? _buildControlWidget(deck, keys[i + 1])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }

    for (int i = 0; i < continuous.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
      rows.add(
        SizedBox(
          height: 172,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildControlWidget(deck, continuous[i])),
              if (i + 1 < continuous.length) ...[
                const SizedBox(width: 10),
                Expanded(child: _buildControlWidget(deck, continuous[i + 1])),
              ],
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      physics: _draggingContinuous
          ? const NeverScrollableScrollPhysics()
          : null,
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }

  Widget _buildLandscapeGrid(PhoneDeckDefinition deck) => LayoutBuilder(
    builder: (context, constraints) {
      const cols = 4;
      const rows = 3;
      const gap = 8.0;
      final cellW = (constraints.maxWidth - gap * (cols - 1)) / cols;
      final cellH = (constraints.maxHeight - gap * (rows - 1)) / rows;

      return Stack(
        children: deck.controls.map((c) {
          final left = c.col * (cellW + gap);
          final top = c.row * (cellH + gap);
          final width = c.colSpan * cellW + (c.colSpan - 1) * gap;
          final height = c.rowSpan * cellH + (c.rowSpan - 1) * gap;

          return Positioned(
            left: left,
            top: top,
            width: width,
            height: height,
            child: _buildControlWidget(deck, c),
          );
        }).toList(),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final deck = _currentDeck();
    final decks = widget.bundle?.decks ?? const <PhoneDeckDefinition>[];
    final rttLabel = widget.rttMedianUs > 0
        ? '${(widget.rttMedianUs / 1000.0).toStringAsFixed(1)} ms'
        : '—';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            isLandscape ? 14 : 16,
            8,
            isLandscape ? 14 : 16,
            10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isLandscape)
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      _buildBackBtn(p),
                      const SizedBox(width: 8),
                      _buildStatusPill(p, rttLabel),
                      const SizedBox(width: 8),
                      _buildLockBtn(p, deck),
                      const SizedBox(width: 8),
                      Expanded(child: _buildDeckTabs(p, decks, deck)),
                      const SizedBox(width: 8),
                      if (widget.onOpenBlender != null) ...[
                        _buildBlenderBtn(p),
                        const SizedBox(width: 6),
                      ],
                      _buildRotateBtn(p, true),
                      const SizedBox(width: 6),
                      _buildPadBtn(p),
                    ],
                  ),
                )
              else ...[
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      _buildBackBtn(p),
                      const SizedBox(width: 8),
                      Expanded(child: _buildStatusPill(p, rttLabel)),
                      const SizedBox(width: 6),
                      if (widget.onOpenBlender != null) ...[
                        _buildBlenderBtn(p),
                        const SizedBox(width: 6),
                      ],
                      _buildRotateBtn(p, false),
                      const SizedBox(width: 6),
                      _buildPadBtn(p),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      _buildLockBtn(p, deck),
                      const SizedBox(width: 8),
                      Expanded(child: _buildDeckTabs(p, decks, deck)),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: deck == null
                    ? Center(
                        child: Text(
                          'Waiting for decks to sync from your Windows PC…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 14,
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    : (isLandscape
                          ? _buildLandscapeGrid(deck)
                          : _buildPortraitGrid(deck)),
              ),
              if (_showMeControl != null) ...[
                const SizedBox(height: 8),
                _buildShowMeBar(p, compact: !isLandscape),
              ],
            ],
          ),
        );
      },
    );
  }
}
