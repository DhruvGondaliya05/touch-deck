import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design/tokens.dart';
import 'ui/tactile.dart';

enum DoctorCheckStatus { ok, warn, fail }

class DoctorCheckItem {
  const DoctorCheckItem({
    required this.title,
    required this.status,
    required this.detail,
    this.fix = '',
  });

  final String title;
  final DoctorCheckStatus status;
  final String detail;
  final String fix;
}

class PhoneNetworkInfo {
  const PhoneNetworkInfo({
    this.wifiEnabled = true,
    this.onWifi = true,
    this.onCellular = false,
    this.ipv4,
    this.prefixLen,
    this.mdnsErrorCode,
  });

  final bool wifiEnabled;
  final bool onWifi;
  final bool onCellular;
  final String? ipv4;
  final int? prefixLen;
  final int? mdnsErrorCode;

  factory PhoneNetworkInfo.fromMap(Map<dynamic, dynamic>? raw) {
    if (raw == null) return const PhoneNetworkInfo();
    return PhoneNetworkInfo(
      wifiEnabled: raw['wifiEnabled'] == true,
      onWifi: raw['onWifi'] == true,
      onCellular: raw['onCellular'] == true,
      ipv4: raw['ipv4']?.toString(),
      prefixLen: (raw['prefixLen'] as num?)?.toInt(),
      mdnsErrorCode: (raw['mdnsErrorCode'] as num?)?.toInt(),
    );
  }
}

class PhoneDoctorReport {
  const PhoneDoctorReport({
    required this.headline,
    required this.checks,
    required this.summaryText,
  });

  final String headline;
  final List<DoctorCheckItem> checks;
  final String summaryText;
}

String? _extractIpv4(String? addr) {
  if (addr == null || addr.trim().isEmpty) return null;
  final host = addr.trim().split(':').first.trim();
  final parts = host.split('.');
  if (parts.length != 4) return null;
  for (final part in parts) {
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) return null;
  }
  return host;
}

bool _sameSubnet24(String a, String b) {
  final pa = a.split('.');
  final pb = b.split('.');
  if (pa.length != 4 || pb.length != 4) return true;
  return pa[0] == pb[0] && pa[1] == pb[1] && pa[2] == pb[2];
}

/// Pure diagnostic classifier matching `SPEC.md` §6 (zero secrets or keys).
PhoneDoctorReport diagnosePhoneConnection({
  required PhoneNetworkInfo net,
  required String? targetAddr,
  required bool foundViaMdns,
  String? lastError,
}) {
  final checks = <DoctorCheckItem>[];
  final err = (lastError ?? '').toLowerCase();
  final pcIp = _extractIpv4(targetAddr);
  final phoneIp = _extractIpv4(net.ipv4);

  String headline = 'Ready to connect on local Wi-Fi';

  // 1. Wi-Fi / Mobile data check
  if (!net.wifiEnabled || (!net.onWifi && net.onCellular)) {
    headline = 'Phone is not connected to Wi-Fi';
    checks.add(
      DoctorCheckItem(
        title: 'Phone Wi-Fi connection',
        status: DoctorCheckStatus.fail,
        detail: !net.wifiEnabled
            ? 'Wi-Fi is turned off on this phone.'
            : 'Phone is using mobile data instead of Wi-Fi.',
        fix: 'Turn on Wi-Fi and join the same home network as your PC (or turn on a phone hotspot and connect the PC to it).',
      ),
    );
  } else if (!net.onWifi) {
    headline = 'No active Wi-Fi network detected';
    checks.add(
      const DoctorCheckItem(
        title: 'Phone Wi-Fi connection',
        status: DoctorCheckStatus.warn,
        detail: 'Could not confirm an active Wi-Fi link.',
        fix: 'Check that your phone is joined to the same Wi-Fi as your PC.',
      ),
    );
  } else {
    checks.add(
      DoctorCheckItem(
        title: 'Phone Wi-Fi connection',
        status: DoctorCheckStatus.ok,
        detail: phoneIp != null ? 'Connected ($phoneIp).' : 'Connected.',
      ),
    );
  }

  // 2. Same subnet / network check
  if (net.onWifi && phoneIp != null && pcIp != null) {
    if (_sameSubnet24(phoneIp, pcIp)) {
      checks.add(
        DoctorCheckItem(
          title: 'Same local network',
          status: DoctorCheckStatus.ok,
          detail: 'Phone ($phoneIp) and PC ($pcIp) are on the same subnet.',
        ),
      );
    } else {
      headline = 'Phone and PC appear to be on different networks';
      checks.add(
        DoctorCheckItem(
          title: 'Same local network',
          status: DoctorCheckStatus.fail,
          detail: 'Phone IP is $phoneIp, but saved PC IP is $pcIp.',
          fix: 'Connect both devices to the same Wi-Fi band/router (avoid Guest Wi-Fi), or update the PC address manually. If your PC changed IP, check PC Settings → Local Wi-Fi server.',
        ),
      );
    }
  }

  // 3. mDNS discovery check
  if (foundViaMdns) {
    checks.add(
      const DoctorCheckItem(
        title: 'Automatic PC discovery (mDNS)',
        status: DoctorCheckStatus.ok,
        detail: 'Found your paired PC advertising _touchdeck._udp.',
      ),
    );
  } else if (net.mdnsErrorCode != null && net.mdnsErrorCode != 0) {
    checks.add(
      DoctorCheckItem(
        title: 'Automatic PC discovery (mDNS)',
        status: DoctorCheckStatus.warn,
        detail: 'Android discovery reported error code ${net.mdnsErrorCode}.',
        fix: 'Your router or phone may restrict local discovery. Tap “Enter IP address manually” and copy the IP shown in Touch Deck PC Settings.',
      ),
    );
  } else {
    checks.add(
      const DoctorCheckItem(
        title: 'Automatic PC discovery (mDNS)',
        status: DoctorCheckStatus.warn,
        detail: 'Your paired PC has not answered auto-discovery yet.',
        fix: 'Make sure Touch Deck is open on your PC and not stopped. On guest/college Wi-Fi, device-to-device discovery is often blocked (use a phone hotspot as fallback).',
      ),
    );
  }

  // 4. Specific last-error diagnosis (never dumps raw Rust internals)
  if (err.isNotEmpty) {
    if (err.contains('version')) {
      headline = 'App version mismatch';
      checks.add(
        const DoctorCheckItem(
          title: 'Protocol compatibility',
          status: DoctorCheckStatus.fail,
          detail: 'Phone and PC are running incompatible Touch Deck versions.',
          fix: 'Update both the Windows PC app and the Android APK to v1.0.0.',
        ),
      );
    } else if (err.contains('revoked')) {
      headline = 'This phone was removed on the PC';
      checks.add(
        const DoctorCheckItem(
          title: 'Device pairing status',
          status: DoctorCheckStatus.fail,
          detail: 'This phone is no longer in the PC’s Paired Devices list.',
          fix: 'Tap “Pair a different PC with QR” and scan a fresh QR code from your PC.',
        ),
      );
    } else if (err.contains('certificate') || err.contains('mismatch')) {
      headline = 'PC security identity changed';
      checks.add(
        const DoctorCheckItem(
          title: 'Security verification',
          status: DoctorCheckStatus.fail,
          detail: 'The device answering at that address does not match your paired PC’s certificate.',
          fix: 'Confirm you are on your own Wi-Fi and pointing at your PC. If you reinstalled Touch Deck on Windows, tap “Pair a different PC with QR” to pair again.',
        ),
      );
    } else if (err.contains('rate limit') || err.contains('too many')) {
      headline = 'Paused after too many failed attempts';
      checks.add(
        const DoctorCheckItem(
          title: 'Pairing protection',
          status: DoctorCheckStatus.warn,
          detail: 'The PC temporarily paused pairing attempts for 30 seconds.',
          fix: 'Wait 30 seconds, click “Show pairing QR code” on the PC, and scan once.',
        ),
      );
    } else if (err.contains('expired') ||
        err.contains('already used') ||
        err.contains('invalid')) {
      headline = 'QR code expired or already used';
      checks.add(
        const DoctorCheckItem(
          title: 'Pairing code',
          status: DoctorCheckStatus.warn,
          detail: 'Each pairing QR works once and expires after 2 minutes.',
          fix: 'Click “Show pairing QR code” on the PC to generate a fresh code.',
        ),
      );
    } else if (err.contains('denied')) {
      headline = 'Pairing was denied on the PC';
      checks.add(
        const DoctorCheckItem(
          title: 'PC approval',
          status: DoctorCheckStatus.warn,
          detail: 'The pairing request was cancelled or denied on Windows.',
          fix: 'Generate a new QR code on the PC, verify the 6-digit code matches, and click Allow.',
        ),
      );
    } else if (err.contains('timed out') || err.contains('unreachable')) {
      if (net.onWifi &&
          phoneIp != null &&
          pcIp != null &&
          _sameSubnet24(phoneIp, pcIp)) {
        headline = foundViaMdns
            ? 'Windows Firewall or router is blocking UDP 47830'
            : 'PC unreachable — closed, Firewall, or isolated Wi-Fi';
        checks.add(
          DoctorCheckItem(
            title: 'Direct connection (UDP 47830)',
            status: DoctorCheckStatus.fail,
            detail: foundViaMdns
                ? 'PC was found on Wi-Fi, but UDP packets timed out.'
                : 'No reply from $targetAddr.',
            fix: '1) Confirm Touch Deck is running on your PC. 2) Open PC Settings → Connection Doctor and verify the UDP 47830 Firewall rule (Windows blocks “Public” Wi-Fi by default). 3) On guest/college Wi-Fi, router isolation may block devices — try a phone hotspot.',
          ),
        );
      } else {
        headline = 'Connection timed out';
        checks.add(
          const DoctorCheckItem(
            title: 'Direct connection (UDP 47830)',
            status: DoctorCheckStatus.fail,
            detail: 'Could not reach the PC over UDP.',
            fix: 'Check that both devices are on the same home Wi-Fi, Touch Deck is running on PC, and Windows Firewall allows UDP 47830.',
          ),
        );
      }
    }
  }

  final buf = StringBuffer()
    ..writeln('Touch Deck Phone Connection Doctor (v1.0.0)')
    ..writeln('Summary: $headline');
  for (final c in checks) {
    final tag = switch (c.status) {
      DoctorCheckStatus.ok => 'OK',
      DoctorCheckStatus.warn => 'CHECK',
      DoctorCheckStatus.fail => 'FIX',
    };
    buf.writeln('[$tag] ${c.title}: ${c.detail}');
    if (c.fix.isNotEmpty) {
      buf.writeln('       Fix: ${c.fix}');
    }
  }

  return PhoneDoctorReport(
    headline: headline,
    checks: checks,
    summaryText: buf.toString().trimRight(),
  );
}

Future<PhoneNetworkInfo> fetchPhoneNetworkInfo(MethodChannel platform) async {
  try {
    final raw = await platform.invokeMapMethod<dynamic, dynamic>(
      'getNetworkInfo',
    );
    return PhoneNetworkInfo.fromMap(raw);
  } on MissingPluginException {
    return const PhoneNetworkInfo();
  } catch (_) {
    return const PhoneNetworkInfo();
  }
}

Future<void> showConnectionDoctorSheet({
  required BuildContext context,
  required TouchDeckPalette palette,
  required PhoneDoctorReport report,
  VoidCallback? onRetry,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: palette.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(palette.panelRadius),
      ),
    ),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Connection Doctor',
                      style: TextStyle(
                        fontFamily: palette.displayFont,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: Icon(Icons.close_rounded, color: palette.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                report.headline,
                style: TextStyle(
                  fontFamily: palette.bodyFont,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              for (final item in report.checks) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: TdDecor.well(
                    palette,
                    radius: palette.controlRadius,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: switch (item.status) {
                                DoctorCheckStatus.ok => palette.ok,
                                DoctorCheckStatus.warn => palette.warn,
                                DoctorCheckStatus.fail => palette.danger,
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                fontFamily: palette.bodyFont,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: palette.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            switch (item.status) {
                              DoctorCheckStatus.ok => 'OK',
                              DoctorCheckStatus.warn => 'Check',
                              DoctorCheckStatus.fail => 'Fix',
                            },
                            style: TextStyle(
                              fontFamily: palette.monoFont,
                              fontSize: 11,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.detail,
                        style: TextStyle(
                          fontFamily: palette.bodyFont,
                          fontSize: 12.5,
                          color: palette.textSecondary,
                          height: 1.35,
                        ),
                      ),
                      if (item.fix.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          'Fix: ${item.fix}',
                          style: TextStyle(
                            fontFamily: palette.bodyFont,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: item.status == DoctorCheckStatus.fail
                                ? palette.danger
                                : palette.textPrimary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: report.summaryText),
                          );
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text('Safe diagnostic summary copied.'),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: const Text('Copy report'),
                      ),
                    ),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: TdSignalButton(
                        palette: palette,
                        label: 'Try again',
                        height: 48,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onRetry();
                        },
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'This report contains no passwords, keys, tokens, or typed text.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: palette.bodyFont,
                  fontSize: 11.5,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
