import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

enum ControllerTab { trackpad, decks, blender, gamepad }

/// Single unified Navigation Bar for switching between Trackpad, Custom Decks,
/// and the ONE Blender 5.2 controller screen (bottom bar in Portrait, slim left
/// rail in Landscape so short screens keep full vertical height).
class ControllerNavBar extends StatelessWidget {
  const ControllerNavBar({
    super.key,
    required this.current,
    required this.palette,
    required this.isLandscape,
    required this.blenderConnected,
    required this.haptics,
    required this.onSelect,
  });

  final ControllerTab current;
  final TouchDeckPalette palette;
  final bool isLandscape;
  final bool blenderConnected;
  final bool haptics;
  final ValueChanged<ControllerTab> onSelect;

  Widget _item(
    ControllerTab tab,
    IconData icon,
    String label, {
    bool showDot = false,
  }) {
    final p = palette;
    final active = current == tab;
    final fg = active ? p.signalText : p.textSecondary;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: TouchDeckMetrics.transitionDuration,
              curve: TouchDeckMetrics.motionCurve,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: active
                  ? BoxDecoration(
                      color: p.signal.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(p.buttonRadius),
                      border: Border.all(
                        color: p.signal.withValues(alpha: 0.42),
                        width: 1.0,
                      ),
                    )
                  : BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(p.buttonRadius),
                    ),
              child: Icon(icon, size: 20, color: fg),
            ),
            if (showDot)
              Positioned(
                right: 8,
                top: 2,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: p.ok,
                    shape: BoxShape.circle,
                    border: Border.all(color: p.surface, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ],
    );

    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(p.controlRadius),
        onTap: () {
          if (haptics) HapticFeedback.selectionClick();
          onSelect(tab);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: content,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final items = [
      _item(ControllerTab.trackpad, Icons.touch_app_outlined, 'Trackpad'),
      _item(ControllerTab.decks, Icons.grid_view_rounded, 'Decks'),
      _item(
        ControllerTab.blender,
        Icons.view_in_ar_rounded,
        'Blender',
        showDot: blenderConnected,
      ),
      _item(ControllerTab.gamepad, Icons.sports_esports_rounded, 'Gamepad'),
    ];

    if (isLandscape) {
      return Container(
        width: 72,
        decoration: BoxDecoration(
          color: p.surface,
          border: Border(right: BorderSide(color: p.hairline)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: items,
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.hairline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(children: items),
    );
  }
}
