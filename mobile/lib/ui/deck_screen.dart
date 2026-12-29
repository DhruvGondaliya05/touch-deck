import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../deck_models.dart';
import '../design/tokens.dart';
import '../src/rust/api.dart' as rust;
import 'deck_controls.dart';

/// Landscape custom deck controller (Milestone 5 — matches `phone-deck.html`).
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

  @override
  void didUpdateWidget(covariant DeckScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // When unlocked and PC switches apps, follow activeDeckId automatically.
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

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final deck = _currentDeck();
    final decks = widget.bundle?.decks ?? const <PhoneDeckDefinition>[];
    final rttLabel = widget.rttMedianUs > 0
        ? '${(widget.rttMedianUs / 1000.0).toStringAsFixed(1)} ms'
        : '—';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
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
                      onTap: widget.onBackToHome,
                      child: Icon(
                        Icons.chevron_left_rounded,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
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
                          color: p.ok,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.activeApp ?? widget.pcName,
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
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
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 44,
                  child: Material(
                    color: _locked ? p.signal : p.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(p.buttonRadius),
                      side: BorderSide(
                        color: _locked ? p.signal : p.borderControl,
                      ),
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
                              _locked
                                  ? Icons.lock_rounded
                                  : Icons.lock_open_rounded,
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
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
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
                        final active = deck?.id == item.id;
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            if (widget.haptics) {
                              HapticFeedback.selectionClick();
                            }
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
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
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
                              Icon(
                                Icons.touch_app_outlined,
                                size: 17,
                                color: p.textPrimary,
                              ),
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
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: deck == null
                ? Center(
                    child: Text(
                      'Waiting for decks to sync from your Windows PC…',
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 14,
                        color: p.textSecondary,
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      const cols = 4;
                      const rows = 3;
                      const gap = 8.0;
                      final cellW =
                          (constraints.maxWidth - gap * (cols - 1)) / cols;
                      final cellH =
                          (constraints.maxHeight - gap * (rows - 1)) / rows;

                      return Stack(
                        children: deck.controls.map((c) {
                          final left = c.col * (cellW + gap);
                          final top = c.row * (cellH + gap);
                          final width =
                              c.colSpan * cellW + (c.colSpan - 1) * gap;
                          final height =
                              c.rowSpan * cellH + (c.rowSpan - 1) * gap;
                          final blocked = !deck.approved && c.needsApproval;
                          final keyStr = '${deck.id}:${c.id}';

                          Widget child;
                          if (c.kind == DeckControlKind.dial) {
                            child = RotaryDialWidget(
                              control: c,
                              palette: p,
                              haptics: widget.haptics,
                              onStep: (steps) {
                                if (blocked) return;
                                _trigger(
                                  deck.id,
                                  c.id,
                                  TdTriggerPhase.delta,
                                  steps,
                                );
                              },
                              onShowMeStart: () =>
                                  setState(() => _showMeControl = c),
                              onShowMeEnd: () =>
                                  setState(() => _showMeControl = null),
                            );
                          } else if (c.kind == DeckControlKind.slider) {
                            child = VerticalFaderWidget(
                              control: c,
                              palette: p,
                              haptics: widget.haptics,
                              onStep: (steps) {
                                if (blocked) return;
                                _trigger(
                                  deck.id,
                                  c.id,
                                  TdTriggerPhase.delta,
                                  steps,
                                );
                              },
                              onShowMeStart: () =>
                                  setState(() => _showMeControl = c),
                              onShowMeEnd: () =>
                                  setState(() => _showMeControl = null),
                            );
                          } else {
                            final active = _toggledOn.contains(keyStr);
                            child = DeckKeyTile(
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
                                  _trigger(
                                    deck.id,
                                    c.id,
                                    TdTriggerPhase.toggle,
                                    active ? 0 : 1,
                                  );
                                } else {
                                  _trigger(
                                    deck.id,
                                    c.id,
                                    TdTriggerPhase.tap,
                                    0,
                                  );
                                }
                              },
                              onShowMeStart: () =>
                                  setState(() => _showMeControl = c),
                              onShowMeEnd: () =>
                                  setState(() => _showMeControl = null),
                            );
                          }

                          return Positioned(
                            left: left,
                            top: top,
                            width: width,
                            height: height,
                            child: child,
                          );
                        }).toList(),
                      );
                    },
                  ),
          ),
          // Non-overlapping "Show me" long-press shortcut bar — never covers any tile.
          if (_showMeControl != null) ...[
            const SizedBox(height: 8),
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(p.controlRadius),
                border: Border.all(color: p.signal),
              ),
              child: Row(
                children: [
                  Text(
                    'Show me · ${_showMeControl!.label}',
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
                      _showMeControl!.shortcutLabel,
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
                      _showMeControl!.description.isEmpty
                          ? 'Configured on your Windows PC'
                          : _showMeControl!.description,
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
            ),
          ],
        ],
      ),
    );
  }
}
