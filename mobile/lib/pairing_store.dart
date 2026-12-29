import 'dart:convert';

import 'package:flutter/services.dart';

class PairedPcRecord {
  final String pcName;
  final String pcFpHex;
  final String pcFpShort;
  final String lastAddr;

  const PairedPcRecord({
    required this.pcName,
    required this.pcFpHex,
    required this.pcFpShort,
    required this.lastAddr,
  });

  Map<String, dynamic> toJson() => {
    'pcName': pcName,
    'pcFpHex': pcFpHex,
    'pcFpShort': pcFpShort,
    'lastAddr': lastAddr,
  };

  factory PairedPcRecord.fromJson(Map<String, dynamic> json) => PairedPcRecord(
    pcName: (json['pcName'] ?? 'PC') as String,
    pcFpHex: (json['pcFpHex'] ?? '') as String,
    pcFpShort: (json['pcFpShort'] ?? '') as String,
    lastAddr: (json['lastAddr'] ?? '') as String,
  );
}

/// Persists the phone's TLS private key and paired PC fingerprint inside
/// AndroidKeyStore AES-256-GCM encrypted app files.
class PairingStore {
  static const _platform = MethodChannel('touch_deck/platform');
  static const _identityKey = 'phone_identity_blob';
  static const _pairedPcKey = 'paired_pc_record';

  Future<String> getDeviceName() async {
    try {
      final name = await _platform.invokeMethod<String>('getDeviceName');
      if (name != null && name.trim().isNotEmpty) return name.trim();
    } on MissingPluginException {
      // Ignored in desktop widget tests.
    }
    return 'Android Phone';
  }

  Future<String?> loadIdentityBlob() async {
    try {
      return await _platform.invokeMethod<String>('loadSecret', {
        'key': _identityKey,
      });
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> saveIdentityBlob(String blob) async {
    try {
      await _platform.invokeMethod<void>('saveSecret', {
        'key': _identityKey,
        'value': blob,
      });
    } on MissingPluginException {
      // Ignored in desktop widget tests.
    }
  }

  Future<PairedPcRecord?> loadPairedPc() async {
    try {
      final raw = await _platform.invokeMethod<String>('loadSecret', {
        'key': _pairedPcKey,
      });
      if (raw == null || raw.isEmpty) return null;
      return PairedPcRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> savePairedPc(PairedPcRecord pc) async {
    try {
      await _platform.invokeMethod<void>('saveSecret', {
        'key': _pairedPcKey,
        'value': jsonEncode(pc.toJson()),
      });
    } on MissingPluginException {
      // Ignored in desktop widget tests.
    }
  }

  Future<void> clearPairedPc() async {
    try {
      await _platform.invokeMethod<void>('deleteSecret', {'key': _pairedPcKey});
    } on MissingPluginException {
      // Ignored in desktop widget tests.
    }
  }
}
