import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../blender_models.dart';
import '../design/tokens.dart';
import '../pairing_store.dart';
import '../settings_store.dart';
import 'app_shell.dart';
import 'brand_mark.dart';
import 'tactile.dart';

/// Shared calm top header for all 4 App Shell tabs.
class HubTopBar extends StatelessWidget {
  const HubTopBar({
    super.key,
    required this.palette,
    required this.title,
    this.connected = false,
    this.rttMedianUs = 0,
    this.onOpenDoctor,
  });

  final TouchDeckPalette palette;
  final String title;
  final bool connected;
  final int rttMedianUs;
  final VoidCallback? onOpenDoctor;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final statusLabel = connected
        ? (rttMedianUs > 0
              ? '${(rttMedianUs / 1000.0).toStringAsFixed(1)} ms'
              : 'Live')
        : 'Offline';
    return Row(
      children: [
        TouchDeckBrandMark(palette: p, size: 22),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: p.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onOpenDoctor,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: TdDecor.well(p, radius: 999),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: connected ? p.ok : p.textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  statusLabel,
                  style: TextStyle(
                    fontFamily: p.monoFont,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: connected ? p.ok : p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Home tab: connection hub, Quick Launch tiles, and recent share status.
class HubHomeTab extends StatelessWidget {
  const HubHomeTab({
    super.key,
    required this.palette,
    required this.settings,
    required this.pairedPc,
    required this.connected,
    required this.connecting,
    required this.mdnsAddr,
    required this.rttMedianUs,
    required this.blenderState,
    required this.error,
    required this.initError,
    required this.showManual,
    required this.manualAddrController,
    required this.onScanQr,
    required this.onPasteQr,
    required this.onConnect,
    required this.onDisconnect,
    required this.onLaunchController,
    required this.onOpenDoctor,
    required this.onToggleManual,
    required this.onGoToTab,
  });

  final TouchDeckPalette palette;
  final TouchDeckSettings settings;
  final PairedPcRecord? pairedPc;
  final bool connected;
  final bool connecting;
  final String? mdnsAddr;
  final int rttMedianUs;
  final BlenderState blenderState;
  final String? error;
  final String? initError;
  final bool showManual;
  final TextEditingController manualAddrController;
  final VoidCallback onScanQr;
  final VoidCallback onPasteQr;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final ValueChanged<ActiveController> onLaunchController;
  final VoidCallback onOpenDoctor;
  final VoidCallback onToggleManual;
  final ValueChanged<HubTab> onGoToTab;

  Widget _errorCard(TouchDeckPalette p) {
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.well,
          borderRadius: BorderRadius.circular(p.controlRadius),
          border: Border.all(color: p.danger),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              error!,
              style: TextStyle(
                color: p.danger,
                fontFamily: p.bodyFont,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: const Size(48, 36),
                ),
                onPressed: onOpenDoctor,
                icon: Icon(
                  Icons.troubleshoot_rounded,
                  size: 17,
                  color: p.signalText,
                ),
                label: Text(
                  'Run Connection Doctor',
                  style: TextStyle(
                    color: p.signalText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickTile(
    TouchDeckPalette p, {
    required IconData icon,
    required String label,
    required String sub,
    required ActiveController target,
    bool showLiveDot = false,
  }) {
    return Expanded(
      child: TdKeyCap(
        palette: p,
        radius: p.controlRadius,
        haptics: settings.haptics,
        padding: const EdgeInsets.all(14),
        onTap: connecting ? null : () => onLaunchController(target),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: TdDecor.well(
                    p,
                    circle: p.buttonRadius > 50,
                    radius: p.controlRadius - 2,
                  ),
                  child: Icon(icon, size: 19, color: p.signalText),
                ),
                const Spacer(),
                if (showLiveDot)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: p.ok,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 11.5,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnpairedCard(TouchDeckPalette p) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Pair your PC',
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Open Touch Deck on Windows and click “Show pairing QR code”. Each code expires in 2 minutes and works once.',
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 13.5,
              color: p.textSecondary,
              height: 1.45,
            ),
          ),
          _errorCard(p),
          const SizedBox(height: 20),
          TdSignalButton(
            palette: p,
            label: 'Scan QR Code',
            icon: Icons.qr_code_scanner_rounded,
            height: 52,
            onPressed: initError != null ? null : onScanQr,
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: initError != null ? null : onPasteQr,
              child: const Text('Paste pairing text (fallback)'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPairedCard(TouchDeckPalette p, PairedPcRecord pc) {
    final foundViaMdns = mdnsAddr != null;
    final statusColor = connected
        ? p.ok
        : (foundViaMdns ? p.ok : p.textSecondary);
    final addrLine = connected
        ? 'Connected · ${rttMedianUs > 0 ? '${(rttMedianUs / 1000.0).toStringAsFixed(1)} ms RTT' : 'Encrypted mTLS'}'
        : (foundViaMdns
              ? 'Found on Wi-Fi · $mdnsAddr'
              : 'Saved address · ${pc.lastAddr}');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pc.pcName,
                      style: TextStyle(
                        fontFamily: p.displayFont,
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: p.textPrimary,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            addrLine,
                            maxLines: 2,
                            style: TextStyle(
                              fontFamily: p.bodyFont,
                              fontSize: 12.5,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    connected ? 'Live' : (foundViaMdns ? 'Ready' : 'Saved'),
                    style: TextStyle(
                      fontFamily: p.monoFont,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                  Text(
                    pc.pcFpShort,
                    style: TextStyle(
                      fontFamily: p.monoFont,
                      fontSize: 11,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          TdLinkRail(
            palette: p,
            label: connected
                ? 'Active QUIC'
                : (foundViaMdns ? 'Local Wi-Fi' : 'Last IP'),
            connected: connected || foundViaMdns,
          ),
          if (showManual && !connected) ...[
            const SizedBox(height: 12),
            TextField(
              controller: manualAddrController,
              keyboardType: TextInputType.url,
              style: TextStyle(color: p.textPrimary, fontFamily: p.monoFont),
              decoration: InputDecoration(
                labelText: 'Manual PC Address',
                hintText: '192.168.29.150:47830',
                filled: true,
                fillColor: p.well,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(p.controlRadius),
                ),
              ),
            ),
          ],
          _errorCard(p),
          const SizedBox(height: 16),
          if (connected)
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TdSignalButton(
                    palette: p,
                    label: 'Open Trackpad',
                    icon: Icons.touch_app_outlined,
                    height: 50,
                    onPressed: () =>
                        onLaunchController(ActiveController.trackpad),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: onDisconnect,
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Disconnect', maxLines: 1),
                      ),
                    ),
                  ),
                ),
              ],
            )
          else
            TdSignalButton(
              palette: p,
              label: connecting ? 'Connecting…' : 'Connect to ${pc.pcName}',
              loading: connecting,
              height: 50,
              onPressed: connecting ? null : onConnect,
            ),
          if (!connected) ...[
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: onToggleManual,
                  child: Text(
                    showManual ? 'Auto-discover PC' : 'Manual IP',
                    style: TextStyle(color: p.signalText, fontSize: 12.5),
                  ),
                ),
                TextButton(
                  onPressed: onOpenDoctor,
                  child: Text(
                    'Connection Doctor',
                    style: TextStyle(color: p.signalText, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final pc = pairedPc;

    final primarySection = pc == null
        ? _buildUnpairedCard(p)
        : _buildPairedCard(p, pc);

    final launchGrid = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Quick launch',
              style: TextStyle(
                fontFamily: p.displayFont,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => onGoToTab(HubTab.controllers),
              child: Text(
                'See all',
                style: TextStyle(color: p.signalText, fontSize: 12.5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _quickTile(
              p,
              icon: Icons.touch_app_outlined,
              label: 'Trackpad',
              sub: 'Cursor & keys',
              target: ActiveController.trackpad,
            ),
            const SizedBox(width: 10),
            _quickTile(
              p,
              icon: Icons.grid_view_rounded,
              label: 'Decks',
              sub: 'Custom buttons',
              target: ActiveController.decks,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _quickTile(
              p,
              icon: Icons.view_in_ar_rounded,
              label: 'Blender 5.2',
              sub: blenderState.connected ? blenderState.mode : '3D live API',
              target: ActiveController.blender,
              showLiveDot: blenderState.connected,
            ),
            const SizedBox(width: 10),
            _quickTile(
              p,
              icon: Icons.sports_esports_rounded,
              label: 'Gamepad',
              sub: 'Xbox 360 & tilt',
              target: ActiveController.gamepad,
            ),
          ],
        ),
        const SizedBox(height: 12),
        InkWell(
          borderRadius: BorderRadius.circular(p.controlRadius),
          onTap: () => onLaunchController(ActiveController.presentation),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: TdDecor.well(p, radius: p.controlRadius),
            child: Row(
              children: [
                Icon(Icons.slideshow_rounded, size: 20, color: p.signalText),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Presentation Remote',
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        'Slides, timer alerts, blank screen & spotlight',
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 11.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: p.textSecondary,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        InkWell(
          borderRadius: BorderRadius.circular(p.controlRadius),
          onTap: () => onGoToTab(HubTab.share),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: TdDecor.well(p, radius: p.controlRadius),
            child: Row(
              children: [
                Icon(Icons.swap_horiz_rounded, size: 20, color: p.signalText),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'File & Clipboard Share',
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        'Direct local Wi-Fi file & clipboard sharing',
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 11.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: p.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HubTopBar(
                palette: p,
                title: 'Touch Deck',
                connected: connected,
                rttMedianUs: rttMedianUs,
                onOpenDoctor: onOpenDoctor,
              ),
              const SizedBox(height: 14),
              if (isLandscape)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: primarySection),
                    const SizedBox(width: 14),
                    Expanded(child: pc == null ? const SizedBox() : launchGrid),
                  ],
                )
              else ...[
                primarySection,
                if (pc != null) ...[const SizedBox(height: 14), launchGrid],
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Controllers tab: grouped catalog of all live and upcoming v2.0 modes.
class HubControllersTab extends StatelessWidget {
  const HubControllersTab({
    super.key,
    required this.palette,
    required this.connected,
    required this.rttMedianUs,
    required this.paired,
    required this.haptics,
    required this.blenderState,
    required this.onLaunch,
    required this.onOpenPenProbe,
    required this.onOpenDoctor,
  });

  final TouchDeckPalette palette;
  final bool connected;
  final int rttMedianUs;
  final bool paired;
  final bool haptics;
  final BlenderState blenderState;
  final ValueChanged<ActiveController> onLaunch;
  final VoidCallback onOpenPenProbe;
  final VoidCallback onOpenDoctor;

  Widget _groupHeader(TouchDeckPalette p, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontFamily: p.monoFont,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.9,
          color: p.textSecondary,
        ),
      ),
    );
  }

  void _showDeckLibrarySheet(BuildContext context, TouchDeckPalette p) {
    const curated = <(String, String)>[
      ('OBS Studio', 'Stream, Record, Pause, Mic/Desktop Mute, Scenes 1–4'),
      (
        'DaVinci Resolve',
        'J/K/L shuttle, Blade, Ripple Delete, Mark I/O, Zoom',
      ),
      ('Premiere Pro', 'J/K/L shuttle, Razor, Ripple, Mark I/O, Zoom'),
      ('VS Code', 'Palette, Terminal, Search, Toggle Sidebar, Comment'),
      ('Spotify / Media', 'Play/Pause, Skip, Shuffle, Vol dial, Mute'),
      ('Figma', 'Frames, Hand, Comment, Auto-Layout, Zoom dial'),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(p.panelRadius),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Presets & Community Gallery',
                  style: TextStyle(
                    fontFamily: p.displayFont,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Add any of these 6 verified offline decks in one click on your PC: Deck Editor → Templates & Community. Changes sync here automatically.',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12.5,
                    color: p.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final item in curated)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: TdDecor.well(
                                p,
                                radius: p.controlRadius,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.$1,
                                    style: TextStyle(
                                      fontFamily: p.bodyFont,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.$2,
                                    style: TextStyle(
                                      fontFamily: p.bodyFont,
                                      fontSize: 11.5,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Close'),
                      ),
                    ),
                    if (paired) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: p.signal,
                            foregroundColor: p.onSignal,
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            onLaunch(ActiveController.decks);
                          },
                          child: const Text('Open My Decks'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cardRow(
    BuildContext context,
    TouchDeckPalette p, {
    required IconData icon,
    required String title,
    required String subtitle,
    ActiveController? target,
    VoidCallback? onCustomTap,
    String? badge,
    bool showLiveDot = false,
  }) {
    final enabled = (target != null && paired) || onCustomTap != null;
    final comingSoon = target == null && onCustomTap == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TdKeyCap(
        palette: p,
        radius: p.controlRadius,
        haptics: haptics,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        onTap: () {
          if (onCustomTap != null) {
            onCustomTap();
            return;
          }
          if (target != null && paired) {
            onLaunch(target);
            return;
          }
          final msg = target == null
              ? '$title arrives in $badge.'
              : 'Pair your PC on the Home tab first to open $title.';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
          );
        },
        child: Opacity(
          opacity: comingSoon ? 0.68 : (enabled ? 1.0 : 0.8),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: TdDecor.well(
                  p,
                  circle: p.buttonRadius > 50,
                  radius: p.controlRadius - 2,
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: comingSoon ? p.textSecondary : p.signalText,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: p.bodyFont,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        if (showLiveDot) ...[
                          const SizedBox(width: 6),
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: p.ok,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: p.bodyFont,
                        fontSize: 12,
                        color: p.textSecondary,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.well,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.hairline),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontFamily: p.monoFont,
                      fontSize: 11,
                      color: p.textSecondary,
                    ),
                  ),
                )
              else
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: p.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HubTopBar(
            palette: p,
            title: 'Controllers',
            connected: connected,
            rttMedianUs: rttMedianUs,
            onOpenDoctor: onOpenDoctor,
          ),
          _groupHeader(p, 'Everyday'),
          _cardRow(
            context,
            p,
            icon: Icons.touch_app_outlined,
            title: 'Trackpad & Keyboard',
            subtitle: 'Cursor, scroll, pinch zoom, Unicode typing & media',
            target: ActiveController.trackpad,
          ),
          _cardRow(
            context,
            p,
            icon: Icons.slideshow_rounded,
            title: 'Presentation Remote',
            subtitle: 'Slides, black/white screen, timer & spotlight cursor',
            target: ActiveController.presentation,
          ),
          _cardRow(
            context,
            p,
            icon: Icons.draw_outlined,
            title: 'Drawing Tablet',
            subtitle: 'Pressure Probe (12a) — works offline with finger or pen',
            onCustomTap: onOpenPenProbe,
          ),
          _groupHeader(p, 'Decks'),
          _cardRow(
            context,
            p,
            icon: Icons.grid_view_rounded,
            title: 'My Custom Decks',
            subtitle: 'Portrait or landscape buttons, dials, sliders & sync',
            target: ActiveController.decks,
          ),
          _cardRow(
            context,
            p,
            icon: Icons.video_settings_rounded,
            title: 'OBS & Video Presets',
            subtitle: 'OBS Studio, DaVinci Resolve & Premiere Pro (add on PC)',
            onCustomTap: () => _showDeckLibrarySheet(context, p),
          ),
          _cardRow(
            context,
            p,
            icon: Icons.explore_outlined,
            title: 'Community Gallery',
            subtitle: '6 verified offline JSON decks with PC safety approval',
            onCustomTap: () => _showDeckLibrarySheet(context, p),
          ),
          _groupHeader(p, 'Pro & Play'),
          _cardRow(
            context,
            p,
            icon: Icons.view_in_ar_rounded,
            title: 'Blender 5.2 Control',
            subtitle: blenderState.connected
                ? 'Connected · ${blenderState.mode} · Direct 3D API'
                : 'Orbit, pan, zoom, sculpt dials, transforms & undo',
            target: ActiveController.blender,
            showLiveDot: blenderState.connected,
          ),
          _cardRow(
            context,
            p,
            icon: Icons.sports_esports_rounded,
            title: 'Gamepad & Tilt Steering',
            subtitle: 'Xbox 360 layout, rumble & rotation-sensor steering',
            target: ActiveController.gamepad,
          ),
        ],
      ),
    );
  }
}

/// Share tab: honest preview placeholder until Milestone 11 wires Stream D.
class HubShareTab extends StatelessWidget {
  const HubShareTab({
    super.key,
    required this.palette,
    required this.connected,
    required this.rttMedianUs,
    required this.onOpenDoctor,
  });

  final TouchDeckPalette palette;
  final bool connected;
  final int rttMedianUs;
  final VoidCallback onOpenDoctor;

  Widget _featureCard(
    TouchDeckPalette p, {
    required IconData icon,
    required String title,
    required String desc,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: TdDecor.well(
              p,
              circle: p.buttonRadius > 50,
              radius: p.controlRadius - 2,
            ),
            child: Icon(icon, size: 20, color: p.signalText),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12.5,
                    color: p.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HubTopBar(
            palette: p,
            title: 'Share',
            connected: connected,
            rttMedianUs: rttMedianUs,
            onOpenDoctor: onOpenDoctor,
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: TdDecor.well(p, radius: p.panelRadius),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: p.signal,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Direct encrypted file & clipboard sharing arrives in Milestone 11.',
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
          const SizedBox(height: 14),
          _featureCard(
            p,
            icon: Icons.content_paste_go_rounded,
            title: '1-Tap Clipboard Sync',
            desc: 'Send text and links both ways with explicit Send/Pull buttons. Respects Android 10+ privacy (never reads clipboard silently in the background or logs text).',
          ),
          const SizedBox(height: 12),
          _featureCard(
            p,
            icon: Icons.folder_copy_outlined,
            title: 'Any File over Local Wi-Fi',
            desc: 'Stream photos, videos, PDFs, ZIPs, and .blend files in chunks on a dedicated low-priority QUIC lane so trackpad delay stays flat.',
          ),
          const SizedBox(height: 12),
          _featureCard(
            p,
            icon: Icons.share_outlined,
            title: 'Android Share Sheet',
            desc: 'Send straight from Gallery or Files via Share → Touch Deck, saved safely to Downloads/Touch Deck with SHA-256 verification.',
          ),
        ],
      ),
    );
  }
}

/// Settings tab: live 6-theme switcher, trackpad tuning, PC info & limits.
class HubSettingsTab extends StatelessWidget {
  const HubSettingsTab({
    super.key,
    required this.palette,
    required this.settings,
    required this.pairedPc,
    required this.connected,
    required this.rttMedianUs,
    required this.onSettingsChanged,
    required this.onOpenDoctor,
    required this.onForgetPc,
  });

  final TouchDeckPalette palette;
  final TouchDeckSettings settings;
  final PairedPcRecord? pairedPc;
  final bool connected;
  final int rttMedianUs;
  final ValueChanged<TouchDeckSettings> onSettingsChanged;
  final VoidCallback onOpenDoctor;
  final VoidCallback onForgetPc;

  void _update(TouchDeckSettings next) {
    if (next.haptics) HapticFeedback.selectionClick();
    onSettingsChanged(next);
  }

  Widget _themeTile(TouchDeckThemeId id, TouchDeckPalette p, bool isDark) {
    final tp = TouchDeckTheme.paletteFor(
      id,
      isDark ? Brightness.dark : Brightness.light,
    );
    final active = settings.themeId == id;
    return Expanded(
      child: SizedBox(
        height: 48,
        child: TdKeyCap(
          palette: p,
          radius: p.controlRadius,
          active: active,
          haptics: settings.haptics,
          borderColor: active ? p.signal : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          onTap: () => _update(settings.copyWith(themeId: id)),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: active ? p.onSignal : tp.signal,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    id.displayName,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: active ? p.onSignal : p.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final isDark = settings.themeMode == ThemeMode.dark;
    final ids = TouchDeckThemeId.values;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HubTopBar(
            palette: p,
            title: 'Settings',
            connected: connected,
            rttMedianUs: rttMedianUs,
            onOpenDoctor: onOpenDoctor,
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Appearance',
                  style: TextStyle(
                    fontFamily: p.displayFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: TdKeyCap(
                          palette: p,
                          active: isDark,
                          radius: p.controlRadius,
                          haptics: settings.haptics,
                          onTap: () => _update(
                            settings.copyWith(themeMode: ThemeMode.dark),
                          ),
                          child: Center(
                            child: Text(
                              'Dark',
                              style: TextStyle(
                                fontFamily: p.bodyFont,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: isDark ? p.onSignal : p.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: TdKeyCap(
                          palette: p,
                          active: !isDark,
                          radius: p.controlRadius,
                          haptics: settings.haptics,
                          onTap: () => _update(
                            settings.copyWith(themeMode: ThemeMode.light),
                          ),
                          child: Center(
                            child: Text(
                              'Light',
                              style: TextStyle(
                                fontFamily: p.bodyFont,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: !isDark ? p.onSignal : p.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < ids.length; i += 2) ...[
                  Row(
                    children: [
                      _themeTile(ids[i], p, isDark),
                      const SizedBox(width: 8),
                      if (i + 1 < ids.length)
                        _themeTile(ids[i + 1], p, isDark)
                      else
                        const Expanded(child: SizedBox()),
                    ],
                  ),
                  if (i + 2 < ids.length) const SizedBox(height: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Trackpad & Feel',
                  style: TextStyle(
                    fontFamily: p.displayFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Cursor speed',
                      style: TextStyle(color: p.textPrimary, fontSize: 13.5),
                    ),
                    Text(
                      '${settings.sensitivity.toStringAsFixed(1)}×',
                      style: TextStyle(
                        fontFamily: p.monoFont,
                        fontSize: 12.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: settings.sensitivity.clamp(0.6, 3.0),
                  min: 0.6,
                  max: 3.0,
                  divisions: 24,
                  onChanged: (v) =>
                      onSettingsChanged(settings.copyWith(sensitivity: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Pointer acceleration',
                    style: TextStyle(color: p.textPrimary, fontSize: 14),
                  ),
                  value: settings.acceleration,
                  onChanged: (v) => _update(settings.copyWith(acceleration: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Natural scrolling',
                    style: TextStyle(color: p.textPrimary, fontSize: 14),
                  ),
                  value: settings.naturalScroll,
                  onChanged: (v) =>
                      _update(settings.copyWith(naturalScroll: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Left-handed scroll rail',
                    style: TextStyle(color: p.textPrimary, fontSize: 14),
                  ),
                  value: settings.leftHanded,
                  onChanged: (v) => _update(settings.copyWith(leftHanded: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Haptic clicks',
                    style: TextStyle(color: p.textPrimary, fontSize: 14),
                  ),
                  value: settings.haptics,
                  onChanged: (v) => _update(settings.copyWith(haptics: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Connection & Safety',
                  style: TextStyle(
                    fontFamily: p.displayFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: onOpenDoctor,
                    icon: const Icon(Icons.troubleshoot_rounded, size: 18),
                    label: const Text('Run Connection Doctor'),
                  ),
                ),
                if (pairedPc != null) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.danger,
                        side: BorderSide(color: p.danger),
                      ),
                      onPressed: onForgetPc,
                      icon: const Icon(Icons.link_off_rounded, size: 18),
                      label: Text('Forget ${pairedPc!.pcName} & pair new PC'),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Touch Deck v2.0.0-dev (Milestone 12a Probe) · Protocol v1\nMIT License — Copyright (c) 2026 Dhruv Gondaliya.\nLocal Wi-Fi only · No accounts, cloud, or analytics.',
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12,
                    color: p.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
