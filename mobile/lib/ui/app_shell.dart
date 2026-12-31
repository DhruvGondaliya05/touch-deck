import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

enum HubTab { home, controllers, share, settings }

enum ActiveController {
  trackpad,
  presentation,
  tablet,
  decks,
  blender,
  gamepad,
}

/// Top-level 4-tab navigation bar for Touch Deck's v2.0 App Shell.
/// Renders as a flexible bottom bar in Portrait (`minHeight: 68 dp`) and a
/// slim left rail in Landscape so short screens keep full vertical room.
class AppShellNavBar extends StatelessWidget {
  const AppShellNavBar({
    super.key,
    required this.current,
    required this.palette,
    required this.isLandscape,
    required this.connected,
    required this.haptics,
    required this.onSelect,
  });

  final HubTab current;
  final TouchDeckPalette palette;
  final bool isLandscape;
  final bool connected;
  final bool haptics;
  final ValueChanged<HubTab> onSelect;

  Widget _item(
    HubTab tab,
    IconData icon,
    IconData activeIcon,
    String label, {
    bool showOkDot = false,
  }) {
    final p = palette;
    final active = current == tab;
    final fg = active ? p.signalText : p.textSecondary;

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: TouchDeckMetrics.transitionDuration,
              curve: TouchDeckMetrics.motionCurve,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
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
              child: Icon(active ? activeIcon : icon, size: 21, color: fg),
            ),
            if (showOkDot)
              Positioned(
                right: 7,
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
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: body,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final items = [
      _item(
        HubTab.home,
        Icons.home_outlined,
        Icons.home_rounded,
        'Home',
        showOkDot: connected,
      ),
      _item(
        HubTab.controllers,
        Icons.grid_view_outlined,
        Icons.grid_view_rounded,
        'Controllers',
      ),
      _item(
        HubTab.share,
        Icons.swap_horiz_rounded,
        Icons.swap_horiz_rounded,
        'Share',
      ),
      _item(
        HubTab.settings,
        Icons.tune_outlined,
        Icons.tune_rounded,
        'Settings',
      ),
    ];

    if (isLandscape) {
      return Container(
        width: 78,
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(children: items),
    );
  }
}
