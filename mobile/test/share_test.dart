import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/share_models.dart';
import 'package:touch_deck_mobile/ui/share_screen.dart';

void main() {
  test('ShareSnapshot parses JSON cleanly and formats bytes', () {
    expect(formatByteSize(512), '512 B');
    expect(formatByteSize(2048), '2.0 KB');
    expect(formatByteSize(5 * 1024 * 1024), '5.0 MB');

    final snap = ShareSnapshot.tryParse('''
      {
        "streamReady": true,
        "autoAccept": false,
        "items": [
          {
            "transferId": "abc123",
            "direction": "receiving",
            "fileName": "demo.mp4",
            "sizeBytes": 1000,
            "bytesDone": 500,
            "speedBps": 250,
            "status": "waiting_decision",
            "mime": "video/mp4",
            "verifiedSha256": false,
            "needsAndroidCommit": false
          }
        ]
      }
    ''');
    expect(snap.streamReady, isTrue);
    expect(snap.items.length, 1);
    expect(snap.items.first.isWaitingDecision, isTrue);
    expect(snap.items.first.progress, closeTo(0.5, 0.001));
  });

  for (final sz in const [Size(360, 780), Size(800, 360)]) {
    testWidgets(
      'ShareScreen renders cleanly at ${sz.width}x${sz.height} with 1.3x scale',
      (tester) async {
        tester.view.physicalSize = sz;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final p = TouchDeckTheme.paletteFor(
          TouchDeckThemeId.fieldStudio,
          Brightness.dark,
        );
        final snap = ShareSnapshot(
          streamReady: true,
          autoAccept: false,
          items: const [
            ShareItem(
              transferId: 'id1',
              sending: false,
              fileName: 'project_final_render.mp4',
              sizeBytes: 150 * 1024 * 1024,
              bytesDone: 0,
              speedBps: 0,
              status: 'waiting_decision',
              mime: 'video/mp4',
            ),
            ShareItem(
              transferId: 'id2',
              sending: true,
              fileName: 'notes.pdf',
              sizeBytes: 4 * 1024 * 1024,
              bytesDone: 2 * 1024 * 1024,
              speedBps: 18 * 1024 * 1024,
              status: 'active',
              mime: 'application/pdf',
            ),
          ],
        );

        String? decision;
        String? cancelled;
        await tester.pumpWidget(
          MaterialApp(
            theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: Scaffold(
                body: ShareScreen(
                  palette: p,
                  connected: true,
                  pcName: 'THUNDER',
                  rttMedianUs: 8100,
                  haptics: false,
                  snapshot: snap,
                  pendingShares: const [
                    PendingSharedEntry(
                      isText: false,
                      uri: 'content://sample/1',
                      name: 'IMG_2026.jpg',
                      sizeBytes: 3 * 1024 * 1024,
                    ),
                  ],
                  onOpenDoctor: () {},
                  onSendClipboard: () {},
                  onPullClipboard: () {},
                  onPickFiles: () {},
                  onSendPendingShares: () {},
                  onClearPendingShares: () {},
                  onRespondOffer: (id, acc) => decision = '$id:$acc',
                  onCancelTransfer: (id) => cancelled = id,
                  onToggleAutoAccept: (_) {},
                  onGoHome: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Clipboard Sync'), findsOneWidget);
        expect(find.text('Accept'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('share_accept_id1')));
        await tester.tap(find.byKey(const Key('share_accept_id1')));
        expect(decision, 'id1:true');

        await tester.ensureVisible(find.byKey(const Key('share_cancel_id2')));
        await tester.tap(find.byKey(const Key('share_cancel_id2')));
        expect(cancelled, 'id2');
      },
    );
  }
}
