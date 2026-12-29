import 'dart:convert';

import 'package:flutter/services.dart';

/// Matches `TriggerPhase` in `crates/protocol/src/codec.rs`.
class TdTriggerPhase {
  const TdTriggerPhase._();
  static const int tap = 0;
  static const int down = 1;
  static const int up = 2;
  static const int toggle = 3;
  static const int delta = 4;
}

enum DeckControlKind {
  button,
  toggle,
  dial,
  slider;

  static DeckControlKind fromString(String raw) => switch (raw) {
    'toggle' => DeckControlKind.toggle,
    'dial' => DeckControlKind.dial,
    'slider' => DeckControlKind.slider,
    _ => DeckControlKind.button,
  };
}

/// Sanitized deck control synced over Stream C (never contains PC paths or URLs).
class PhoneDeckControl {
  const PhoneDeckControl({
    required this.id,
    required this.label,
    required this.description,
    required this.shortcutLabel,
    required this.actionKind,
    required this.kind,
    required this.col,
    required this.row,
    required this.colSpan,
    required this.rowSpan,
    required this.unit,
  });

  final String id;
  final String label;
  final String description;
  final String shortcutLabel;
  final String actionKind;
  final DeckControlKind kind;
  final int col;
  final int row;
  final int colSpan;
  final int rowSpan;
  final String unit;

  bool get needsApproval =>
      actionKind == 'app' || actionKind == 'url' || actionKind == 'sequence';

  factory PhoneDeckControl.fromJson(Map<String, dynamic> j) => PhoneDeckControl(
    id: (j['id'] ?? '').toString(),
    label: (j['label'] ?? '').toString(),
    description: (j['description'] ?? '').toString(),
    shortcutLabel: (j['shortcutLabel'] ?? '').toString(),
    actionKind: (j['actionKind'] ?? 'key').toString(),
    kind: DeckControlKind.fromString((j['kind'] ?? 'button').toString()),
    col: ((j['col'] as num?)?.toInt() ?? 0).clamp(0, 3),
    row: ((j['row'] as num?)?.toInt() ?? 0).clamp(0, 2),
    colSpan: ((j['colSpan'] as num?)?.toInt() ?? 1).clamp(1, 2),
    rowSpan: ((j['rowSpan'] as num?)?.toInt() ?? 1).clamp(1, 3),
    unit: (j['unit'] ?? '').toString(),
  );
}

class PhoneDeckDefinition {
  const PhoneDeckDefinition({
    required this.id,
    required this.name,
    required this.appMatch,
    required this.autoSwitch,
    required this.approved,
    required this.controls,
  });

  final String id;
  final String name;
  final String? appMatch;
  final bool autoSwitch;
  final bool approved;
  final List<PhoneDeckControl> controls;

  factory PhoneDeckDefinition.fromJson(Map<String, dynamic> j) {
    final rawCtls = j['controls'];
    final controls = rawCtls is List
        ? rawCtls
              .whereType<Map<String, dynamic>>()
              .map(PhoneDeckControl.fromJson)
              .toList()
        : const <PhoneDeckControl>[];
    return PhoneDeckDefinition(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? 'Deck').toString(),
      appMatch: j['appMatch']?.toString(),
      autoSwitch: j['autoSwitch'] == true,
      approved: j['approved'] != false,
      controls: controls,
    );
  }
}

class PhoneDeckBundle {
  const PhoneDeckBundle({
    required this.schemaVersion,
    required this.defaultDeckId,
    required this.decks,
  });

  final int schemaVersion;
  final String defaultDeckId;
  final List<PhoneDeckDefinition> decks;

  static PhoneDeckBundle? tryParse(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return null;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final rawDecks = decoded['decks'];
      if (rawDecks is! List || rawDecks.isEmpty) return null;
      final decks = rawDecks
          .whereType<Map<String, dynamic>>()
          .map(PhoneDeckDefinition.fromJson)
          .toList();
      if (decks.isEmpty) return null;
      return PhoneDeckBundle(
        schemaVersion: (decoded['schemaVersion'] as num?)?.toInt() ?? 1,
        defaultDeckId: (decoded['defaultDeckId'] ?? decks.first.id).toString(),
        decks: decks,
      );
    } catch (_) {
      return null;
    }
  }
}

class DeckCacheStore {
  static const _channel = MethodChannel('touch_deck/platform');
  static const _prefKey = 'decks_cache_v1';

  Future<PhoneDeckBundle?> load() async {
    try {
      final raw = await _channel.invokeMethod<String>('loadPref', {
        'key': _prefKey,
      });
      return PhoneDeckBundle.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRaw(String json) async {
    try {
      await _channel.invokeMethod<void>('savePref', {
        'key': _prefKey,
        'value': json,
      });
    } catch (_) {
      // Ignored in tests.
    }
  }
}
