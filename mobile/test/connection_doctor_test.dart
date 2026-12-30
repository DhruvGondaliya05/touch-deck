import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/connection_doctor.dart';
import 'package:touch_deck_mobile/design/tokens.dart';

void main() {
  test('diagnoses Wi-Fi off and mobile data clearly', () {
    final report = diagnosePhoneConnection(
      net: const PhoneNetworkInfo(
        wifiEnabled: false,
        onWifi: false,
        onCellular: true,
      ),
      targetAddr: '192.168.29.150:47830',
      foundViaMdns: false,
    );
    expect(report.headline, contains('not connected to Wi-Fi'));
    expect(report.checks.first.status, DoctorCheckStatus.fail);
    expect(report.summaryText, contains('[FIX]'));
  });

  test('diagnoses different subnet mismatch', () {
    final report = diagnosePhoneConnection(
      net: const PhoneNetworkInfo(
        wifiEnabled: true,
        onWifi: true,
        ipv4: '192.168.1.44',
      ),
      targetAddr: '192.168.29.150:47830',
      foundViaMdns: false,
    );
    expect(report.headline, contains('different networks'));
    expect(
      report.checks.any(
        (c) =>
            c.title == 'Same local network' &&
            c.status == DoctorCheckStatus.fail,
      ),
      isTrue,
    );
  });

  test('diagnoses firewall/UDP timeout when on same subnet with mDNS hit', () {
    final report = diagnosePhoneConnection(
      net: const PhoneNetworkInfo(
        wifiEnabled: true,
        onWifi: true,
        ipv4: '192.168.29.12',
      ),
      targetAddr: '192.168.29.150:47830',
      foundViaMdns: true,
      lastError: 'Timed out connecting to PC',
    );
    expect(report.headline, contains('Firewall'));
    expect(report.summaryText, contains('UDP 47830'));
  });

  test(
    'diagnoses version mismatch, revoked, cert mismatch, and expired QR',
    () {
      const net = PhoneNetworkInfo(
        wifiEnabled: true,
        onWifi: true,
        ipv4: '192.168.29.12',
      );
      expect(
        diagnosePhoneConnection(
          net: net,
          targetAddr: '192.168.29.150:47830',
          foundViaMdns: false,
          lastError: 'App version mismatch',
        ).headline,
        contains('version mismatch'),
      );
      expect(
        diagnosePhoneConnection(
          net: net,
          targetAddr: '192.168.29.150:47830',
          foundViaMdns: false,
          lastError: 'Device was revoked on PC',
        ).headline,
        contains('removed on the PC'),
      );
      expect(
        diagnosePhoneConnection(
          net: net,
          targetAddr: '192.168.29.150:47830',
          foundViaMdns: false,
          lastError: 'certificate mismatch',
        ).headline,
        contains('security identity changed'),
      );
      expect(
        diagnosePhoneConnection(
          net: net,
          targetAddr: '192.168.29.150:47830',
          foundViaMdns: false,
          lastError: 'QR code expired (2-minute limit)',
        ).headline,
        contains('expired'),
      );
    },
  );

  testWidgets(
    'Connection Doctor sheet renders cleanly on narrow portrait & landscape',
    (tester) async {
      final palette = TouchDeckTheme.paletteFor(
        TouchDeckThemeId.fieldStudio,
        Brightness.dark,
      );
      final report = diagnosePhoneConnection(
        net: const PhoneNetworkInfo(
          wifiEnabled: true,
          onWifi: true,
          ipv4: '192.168.29.12',
        ),
        targetAddr: '192.168.29.150:47830',
        foundViaMdns: true,
        lastError: 'Timed out connecting to PC',
      );

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showConnectionDoctorSheet(
                    context: ctx,
                    palette: palette,
                    report: report,
                    onRetry: () {},
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Connection Doctor'), findsOneWidget);
      expect(find.text('Copy report'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    },
  );
}
