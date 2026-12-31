import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../share_models.dart';
import 'hub_tabs.dart';
import 'tactile.dart';

/// Live encrypted File & Clipboard sharing screen (Milestone 11).
class ShareScreen extends StatelessWidget {
  const ShareScreen({
    super.key,
    required this.palette,
    required this.connected,
    required this.pcName,
    required this.rttMedianUs,
    required this.haptics,
    required this.snapshot,
    required this.pendingShares,
    this.notice,
    this.error,
    required this.onOpenDoctor,
    required this.onSendClipboard,
    required this.onPullClipboard,
    required this.onPickFiles,
    required this.onSendPendingShares,
    required this.onClearPendingShares,
    required this.onRespondOffer,
    required this.onCancelTransfer,
    required this.onToggleAutoAccept,
    required this.onGoHome,
  });

  final TouchDeckPalette palette;
  final bool connected;
  final String pcName;
  final int rttMedianUs;
  final bool haptics;
  final ShareSnapshot snapshot;
  final List<PendingSharedEntry> pendingShares;
  final String? notice;
  final String? error;
  final VoidCallback onOpenDoctor;
  final VoidCallback onSendClipboard;
  final VoidCallback onPullClipboard;
  final VoidCallback onPickFiles;
  final VoidCallback onSendPendingShares;
  final VoidCallback onClearPendingShares;
  final void Function(String transferId, bool accepted) onRespondOffer;
  final ValueChanged<String> onCancelTransfer;
  final ValueChanged<bool> onToggleAutoAccept;
  final VoidCallback onGoHome;

  Widget _pendingShareCard(TouchDeckPalette p, bool ready) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(p.panelRadius),
        border: Border.all(color: p.signal),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ready to share (${pendingShares.length})',
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          for (final entry in pendingShares.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                entry.isText
                    ? '• ${entry.displayLabel}'
                    : '• ${entry.displayLabel}${entry.sizeBytes != null && entry.sizeBytes! >= 0 ? ' (${formatByteSize(entry.sizeBytes!)})' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 12.5,
                  color: p.textSecondary,
                ),
              ),
            ),
          if (pendingShares.length > 4)
            Text(
              '+ ${pendingShares.length - 4} more item(s)',
              style: TextStyle(
                fontFamily: p.monoFont,
                fontSize: 11,
                color: p.textSecondary,
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TdSignalButton(
                  key: const Key('share_send_pending_btn'),
                  palette: p,
                  label: ready ? 'Send to $pcName' : 'Connect on Home',
                  icon: ready ? Icons.send_rounded : Icons.home_rounded,
                  height: 46,
                  onPressed: ready ? onSendPendingShares : onGoHome,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 1,
                child: SizedBox(
                  height: 46,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: onClearPendingShares,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Clear', maxLines: 1),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _offerCard(TouchDeckPalette p, ShareItem item) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(p.panelRadius),
        border: Border.all(color: p.signal),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Incoming from $pcName',
            style: TextStyle(
              fontFamily: p.monoFont,
              fontSize: 11,
              letterSpacing: 0.6,
              color: p.signalText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.fileName,
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${formatByteSize(item.sizeBytes)} · Saves to Downloads/Touch Deck',
            style: TextStyle(
              fontFamily: p.monoFont,
              fontSize: 11.5,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: OutlinedButton(
                    key: Key('share_decline_${item.transferId}'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => onRespondOffer(item.transferId, false),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Decline', maxLines: 1),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TdSignalButton(
                  key: Key('share_accept_${item.transferId}'),
                  palette: p,
                  label: 'Accept',
                  height: 46,
                  onPressed: () => onRespondOffer(item.transferId, true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _clipboardCard(TouchDeckPalette p, bool ready) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Clipboard Sync',
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '1-tap text & link sharing (max 128 KB). Never read in the background or logged.',
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 12,
              color: p.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TdKeyCap(
                  key: const Key('share_send_clip_btn'),
                  palette: p,
                  active: ready,
                  radius: p.controlRadius,
                  haptics: haptics,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 12,
                  ),
                  onTap: ready ? onSendClipboard : null,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.upload_rounded,
                          size: 17,
                          color: ready ? p.onSignal : p.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Send clip',
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ready ? p.onSignal : p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TdKeyCap(
                  key: const Key('share_pull_clip_btn'),
                  palette: p,
                  radius: p.controlRadius,
                  haptics: haptics,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 12,
                  ),
                  onTap: ready ? onPullClipboard : null,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.download_rounded,
                          size: 17,
                          color: ready ? p.textPrimary : p.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Pull from PC',
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: p.bodyFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: ready ? p.textPrimary : p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filesCard(TouchDeckPalette p, bool ready) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Send Files',
            style: TextStyle(
              fontFamily: p.displayFont,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Photos, videos, PDFs, ZIPs, or .blend files. You can also share straight from any app via Share → Touch Deck.',
            style: TextStyle(
              fontFamily: p.bodyFont,
              fontSize: 12,
              color: p.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          TdSignalButton(
            key: const Key('share_pick_files_btn'),
            palette: p,
            label: ready ? 'Pick files to send' : 'Connect to PC first',
            icon: Icons.folder_open_rounded,
            height: 48,
            onPressed: ready ? onPickFiles : onGoHome,
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Auto-save incoming files',
              style: TextStyle(color: p.textPrimary, fontSize: 13.5),
            ),
            subtitle: Text(
              'Skips Accept prompt for your paired PC.',
              style: TextStyle(color: p.textSecondary, fontSize: 11.5),
            ),
            value: snapshot.autoAccept,
            onChanged: onToggleAutoAccept,
          ),
        ],
      ),
    );
  }

  Widget _historyCard(TouchDeckPalette p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Transfers',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: p.displayFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${snapshot.items.length} recent',
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.monoFont,
                  fontSize: 11.5,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (snapshot.items.isEmpty)
            Text(
              'No file transfers yet in this session.',
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 12.5,
                color: p.textSecondary,
              ),
            )
          else
            for (final item in snapshot.items) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: TdDecor.well(p, radius: p.controlRadius),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${item.sending ? '↑' : '↓'} ${item.fileName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: p.bodyFont,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${formatByteSize(item.bytesDone)} / ${formatByteSize(item.sizeBytes)}'
                                '${item.status == 'active' && item.speedBps > 0 ? ' · ${formatByteSize(item.speedBps)}/s' : ''}'
                                '${item.isCompleted && item.verifiedSha256 ? ' · SHA-256 ok' : ''}'
                                '${item.isCompleted ? '' : ' · ${item.status.replaceAll('_', ' ')}'}',
                                style: TextStyle(
                                  fontFamily: p.monoFont,
                                  fontSize: 11,
                                  color: p.textSecondary,
                                ),
                              ),
                              if (!item.sending &&
                                  item.isCompleted &&
                                  item.savedPath != null &&
                                  !item.needsAndroidCommit)
                                Text(
                                  item.savedPath!,
                                  style: TextStyle(
                                    fontFamily: p.bodyFont,
                                    fontSize: 11,
                                    color: p.ok,
                                  ),
                                ),
                              if (item.error != null)
                                Text(
                                  item.error!,
                                  style: TextStyle(
                                    fontFamily: p.bodyFont,
                                    fontSize: 11.5,
                                    color: p.danger,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (item.isActive)
                          TextButton(
                            key: Key('share_cancel_${item.transferId}'),
                            onPressed: () => onCancelTransfer(item.transferId),
                            child: Text(
                              'Cancel',
                              style: TextStyle(color: p.danger),
                            ),
                          ),
                      ],
                    ),
                    if (item.isActive || item.isCompleted) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: item.progress,
                          minHeight: 6,
                          backgroundColor: p.bg,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            item.isCompleted ? p.ok : p.signal,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final ready = connected && snapshot.streamReady;
    final waitingOffers = snapshot.items
        .where((i) => i.isWaitingDecision)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final notices = <Widget>[
          if (error != null || snapshot.lastError != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.well,
                borderRadius: BorderRadius.circular(p.controlRadius),
                border: Border.all(color: p.danger),
              ),
              child: Text(
                error ?? snapshot.lastError!,
                style: TextStyle(color: p.danger, fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (notice != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.well,
                borderRadius: BorderRadius.circular(p.controlRadius),
                border: Border.all(color: p.ok),
              ),
              child: Text(
                notice!,
                style: TextStyle(color: p.textPrimary, fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (pendingShares.isNotEmpty) ...[
            _pendingShareCard(p, ready),
            const SizedBox(height: 12),
          ],
          for (final offer in waitingOffers) ...[
            _offerCard(p, offer),
            const SizedBox(height: 12),
          ],
        ];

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
              const SizedBox(height: 12),
              ...notices,
              if (isLandscape)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          _clipboardCard(p, ready),
                          const SizedBox(height: 12),
                          _filesCard(p, ready),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: _historyCard(p)),
                  ],
                )
              else ...[
                _clipboardCard(p, ready),
                const SizedBox(height: 12),
                _filesCard(p, ready),
                const SizedBox(height: 12),
                _historyCard(p),
              ],
            ],
          ),
        );
      },
    );
  }
}
