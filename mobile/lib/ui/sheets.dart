import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';
import '../settings_store.dart';
import 'keys.dart';

/// Shared settings & 6-theme switcher bottom sheet.
Future<void> showSettingsSheet({
  required BuildContext context,
  required TouchDeckSettings initial,
  required ValueChanged<TouchDeckSettings> onChanged,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) =>
        _SettingsSheetBody(initial: initial, onChanged: onChanged),
  );
}

class _SettingsSheetBody extends StatefulWidget {
  const _SettingsSheetBody({required this.initial, required this.onChanged});

  final TouchDeckSettings initial;
  final ValueChanged<TouchDeckSettings> onChanged;

  @override
  State<_SettingsSheetBody> createState() => _SettingsSheetBodyState();
}

class _SettingsSheetBodyState extends State<_SettingsSheetBody> {
  late TouchDeckSettings _s = widget.initial;

  void _update(TouchDeckSettings next) {
    if (next.haptics) HapticFeedback.selectionClick();
    setState(() => _s = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = _s.themeMode == ThemeMode.dark;
    final p = TouchDeckTheme.paletteFor(
      _s.themeId,
      isDark ? Brightness.dark : Brightness.light,
    );

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(p.shellRadius),
        ),
        border: Border(top: BorderSide(color: p.hairline)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: p.borderControl,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Appearance & Trackpad',
                  style: TextStyle(
                    fontFamily: p.displayFont,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: p.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ModeChoice(
                    label: 'Dark',
                    active: isDark,
                    palette: p,
                    onTap: () =>
                        _update(_s.copyWith(themeMode: ThemeMode.dark)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ModeChoice(
                    label: 'Light',
                    active: !isDark,
                    palette: p,
                    onTap: () =>
                        _update(_s.copyWith(themeMode: ThemeMode.light)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 3.1,
              children: TouchDeckThemeId.values.map((id) {
                final tp = TouchDeckTheme.paletteFor(
                  id,
                  isDark ? Brightness.dark : Brightness.light,
                );
                final active = _s.themeId == id;
                return InkWell(
                  borderRadius: BorderRadius.circular(p.controlRadius),
                  onTap: () => _update(_s.copyWith(themeId: id)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: active ? p.key : p.bg,
                      borderRadius: BorderRadius.circular(p.controlRadius),
                      border: Border.all(
                        color: active ? p.signal : p.hairline,
                        width: active ? 1.6 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: tp.signal,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            id.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: p.bodyFont,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Text(
              'Pointer speed (${_s.sensitivity.toStringAsFixed(1)}×)',
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            Slider(
              value: _s.sensitivity,
              min: 0.6,
              max: 3.0,
              divisions: 24,
              activeColor: p.signal,
              onChanged: (v) => _update(_s.copyWith(sensitivity: v)),
            ),
            _SwitchRow(
              label: 'Pointer acceleration',
              subtitle: 'Faster flicks travel farther across the screen',
              value: _s.acceleration,
              palette: p,
              onChanged: (v) => _update(_s.copyWith(acceleration: v)),
            ),
            _SwitchRow(
              label: 'Natural scrolling',
              subtitle: 'Content follows your fingers like a laptop pad',
              value: _s.naturalScroll,
              palette: p,
              onChanged: (v) => _update(_s.copyWith(naturalScroll: v)),
            ),
            _SwitchRow(
              label: 'Left-handed layout',
              subtitle: 'Moves scroll rail left and swaps click buttons',
              value: _s.leftHanded,
              palette: p,
              onChanged: (v) => _update(_s.copyWith(leftHanded: v)),
            ),
            _SwitchRow(
              label: 'Haptic feedback',
              subtitle: 'Light tap vibration on clicks and modifiers',
              value: _s.haptics,
              palette: p,
              onChanged: (v) => _update(_s.copyWith(haptics: v)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeChoice extends StatelessWidget {
  const _ModeChoice({
    required this.label,
    required this.active,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool active;
  final TouchDeckPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Material(
        color: active ? palette.signal : palette.well,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: palette.bodyFont,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: active ? palette.onSignal : palette.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.palette,
    required this.onChanged,
  });

  final String label;
  final String subtitle;
  final bool value;
  final TouchDeckPalette palette;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: palette.bodyFont,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: palette.bodyFont,
                    fontSize: 12,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            activeTrackColor: palette.signal,
            activeThumbColor: palette.onSignal,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Safe live Unicode keyboard & desktop shortcuts sheet.
Future<void> showKeyboardSheet({
  required BuildContext context,
  required TouchDeckPalette palette,
  required bool haptics,
  required ValueChanged<String> onTypeUnicode,
  required void Function(int keyCode) onTapKey,
  required void Function(int modifierCode, int keyCode) onShortcut,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _KeyboardSheetBody(
      palette: palette,
      haptics: haptics,
      onTypeUnicode: onTypeUnicode,
      onTapKey: onTapKey,
      onShortcut: onShortcut,
    ),
  );
}

class _KeyboardSheetBody extends StatefulWidget {
  const _KeyboardSheetBody({
    required this.palette,
    required this.haptics,
    required this.onTypeUnicode,
    required this.onTapKey,
    required this.onShortcut,
  });

  final TouchDeckPalette palette;
  final bool haptics;
  final ValueChanged<String> onTypeUnicode;
  final void Function(int keyCode) onTapKey;
  final void Function(int modifierCode, int keyCode) onShortcut;

  @override
  State<_KeyboardSheetBody> createState() => _KeyboardSheetBodyState();
}

class _KeyboardSheetBodyState extends State<_KeyboardSheetBody> {
  // Sentinel space lets Backspace always fire cleanly even when empty.
  static const _sentinel = '\u200B';
  late final TextEditingController _ctrl = TextEditingController(
    text: _sentinel,
  )..selection = const TextSelection.collapsed(offset: 1);
  String _prev = _sentinel;

  void _onChanged(String val) {
    if (val == _prev) return;
    if (val.isEmpty) {
      widget.onTapKey(TdKey.backspace);
      _ctrl.value = const TextEditingValue(
        text: _sentinel,
        selection: TextSelection.collapsed(offset: 1),
      );
      _prev = _sentinel;
      return;
    }

    // Strip sentinel if still present at index 0.
    final cleanPrev = _prev.startsWith(_sentinel) ? _prev.substring(1) : _prev;
    final cleanVal = val.startsWith(_sentinel) ? val.substring(1) : val;

    int common = 0;
    while (common < cleanPrev.length &&
        common < cleanVal.length &&
        cleanPrev.codeUnitAt(common) == cleanVal.codeUnitAt(common)) {
      common++;
    }
    final deletes = cleanPrev.length - common;
    for (int i = 0; i < deletes; i++) {
      widget.onTapKey(TdKey.backspace);
    }
    if (common < cleanVal.length) {
      // Never log typed text.
      widget.onTypeUnicode(cleanVal.substring(common));
    }

    if (cleanVal.length > 24) {
      _ctrl.value = const TextEditingValue(
        text: _sentinel,
        selection: TextSelection.collapsed(offset: 1),
      );
      _prev = _sentinel;
    } else {
      _prev = val;
    }
  }

  void _tapKey(int code) {
    if (widget.haptics) HapticFeedback.selectionClick();
    widget.onTapKey(code);
  }

  void _shortcut(int mod, int code) {
    if (widget.haptics) HapticFeedback.lightImpact();
    widget.onShortcut(mod, code);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(p.shellRadius),
          ),
          border: Border(top: BorderSide(color: p.hairline)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Keyboard & Shortcuts',
                  style: TextStyle(
                    fontFamily: p.displayFont,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: p.textSecondary),
                ),
              ],
            ),
            TextField(
              controller: _ctrl,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: _onChanged,
              onSubmitted: (_) => _tapKey(TdKey.enter),
              style: TextStyle(color: p.textPrimary, fontFamily: p.bodyFont),
              decoration: InputDecoration(
                filled: true,
                fillColor: p.well,
                hintText: 'Type here — sent live (never logged)',
                hintStyle: TextStyle(color: p.textSecondary),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(p.controlRadius),
                  borderSide: BorderSide(color: p.borderControl),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MiniKey(
                  label: 'Copy',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyC),
                ),
                _MiniKey(
                  label: 'Paste',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyV),
                ),
                _MiniKey(
                  label: 'Cut',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyX),
                ),
                _MiniKey(
                  label: 'Undo',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyZ),
                ),
                _MiniKey(
                  label: 'Redo',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyY),
                ),
                _MiniKey(
                  label: 'Select All',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyA),
                ),
                _MiniKey(
                  label: 'Save',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyS),
                ),
                _MiniKey(
                  label: 'Find',
                  palette: p,
                  onTap: () => _shortcut(TdKey.ctrl, TdKey.keyF),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MiniKey(
                  label: 'Esc',
                  palette: p,
                  onTap: () => _tapKey(TdKey.escape),
                ),
                _MiniKey(
                  label: 'Tab',
                  palette: p,
                  onTap: () => _tapKey(TdKey.tab),
                ),
                _MiniKey(
                  label: 'Enter',
                  palette: p,
                  onTap: () => _tapKey(TdKey.enter),
                ),
                _MiniKey(
                  label: 'Bksp',
                  palette: p,
                  onTap: () => _tapKey(TdKey.backspace),
                ),
                _MiniKey(
                  label: 'Del',
                  palette: p,
                  onTap: () => _tapKey(TdKey.delete),
                ),
                _MiniKey(
                  label: 'Home',
                  palette: p,
                  onTap: () => _tapKey(TdKey.home),
                ),
                _MiniKey(
                  label: 'End',
                  palette: p,
                  onTap: () => _tapKey(TdKey.end),
                ),
                _MiniKey(
                  label: '↑',
                  palette: p,
                  onTap: () => _tapKey(TdKey.arrowUp),
                ),
                _MiniKey(
                  label: '←',
                  palette: p,
                  onTap: () => _tapKey(TdKey.arrowLeft),
                ),
                _MiniKey(
                  label: '↓',
                  palette: p,
                  onTap: () => _tapKey(TdKey.arrowDown),
                ),
                _MiniKey(
                  label: '→',
                  palette: p,
                  onTap: () => _tapKey(TdKey.arrowRight),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniKey extends StatelessWidget {
  const _MiniKey({
    required this.label,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final TouchDeckPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Material(
        color: palette.key,
        borderRadius: BorderRadius.circular(palette.controlRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(palette.controlRadius),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: palette.bodyFont,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Media playback & volume controls bottom sheet.
Future<void> showMediaSheet({
  required BuildContext context,
  required TouchDeckPalette palette,
  required bool haptics,
  required ValueChanged<int> onMedia,
}) async {
  void trigger(int code) {
    if (haptics) HapticFeedback.lightImpact();
    onMedia(code);
  }

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(palette.shellRadius),
        ),
        border: Border(top: BorderSide(color: palette.hairline)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Media & Volume',
            style: TextStyle(
              fontFamily: palette.displayFont,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MediaBigBtn(
                  icon: Icons.skip_previous_rounded,
                  label: 'Prev',
                  palette: palette,
                  onTap: () => trigger(TdMedia.previous),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MediaBigBtn(
                  icon: Icons.play_arrow_rounded,
                  label: 'Play / Pause',
                  palette: palette,
                  primary: true,
                  onTap: () => trigger(TdMedia.playPause),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MediaBigBtn(
                  icon: Icons.skip_next_rounded,
                  label: 'Next',
                  palette: palette,
                  onTap: () => trigger(TdMedia.next),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MediaBigBtn(
                  icon: Icons.volume_down_rounded,
                  label: 'Vol −',
                  palette: palette,
                  onTap: () => trigger(TdMedia.volumeDown),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MediaBigBtn(
                  icon: Icons.volume_off_rounded,
                  label: 'Mute',
                  palette: palette,
                  onTap: () => trigger(TdMedia.mute),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MediaBigBtn(
                  icon: Icons.volume_up_rounded,
                  label: 'Vol +',
                  palette: palette,
                  onTap: () => trigger(TdMedia.volumeUp),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _MediaBigBtn extends StatelessWidget {
  const _MediaBigBtn({
    required this.icon,
    required this.label,
    required this.palette,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final TouchDeckPalette palette;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 76,
      child: Material(
        color: primary ? palette.signal : palette.key,
        borderRadius: BorderRadius.circular(palette.controlRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(palette.controlRadius),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 28,
                color: primary ? palette.onSignal : palette.textPrimary,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontFamily: palette.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: primary ? palette.onSignal : palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
