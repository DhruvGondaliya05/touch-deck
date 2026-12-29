import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

/// User preferences stored locally in Android SharedPreferences (zero extra packages).
@immutable
class TouchDeckSettings {
  const TouchDeckSettings({
    this.themeId = TouchDeckThemeId.fieldStudio,
    this.themeMode = ThemeMode.dark,
    this.sensitivity = 1.6,
    this.acceleration = true,
    this.naturalScroll = true,
    this.leftHanded = false,
    this.haptics = true,
  });

  final TouchDeckThemeId themeId;
  final ThemeMode themeMode;
  final double sensitivity;
  final bool acceleration;
  final bool naturalScroll;
  final bool leftHanded;
  final bool haptics;

  TouchDeckSettings copyWith({
    TouchDeckThemeId? themeId,
    ThemeMode? themeMode,
    double? sensitivity,
    bool? acceleration,
    bool? naturalScroll,
    bool? leftHanded,
    bool? haptics,
  }) {
    return TouchDeckSettings(
      themeId: themeId ?? this.themeId,
      themeMode: themeMode ?? this.themeMode,
      sensitivity: sensitivity ?? this.sensitivity,
      acceleration: acceleration ?? this.acceleration,
      naturalScroll: naturalScroll ?? this.naturalScroll,
      leftHanded: leftHanded ?? this.leftHanded,
      haptics: haptics ?? this.haptics,
    );
  }

  Map<String, dynamic> toJson() => {
    'themeId': themeId.id,
    'themeMode': themeMode == ThemeMode.light ? 'light' : 'dark',
    'sensitivity': sensitivity,
    'acceleration': acceleration,
    'naturalScroll': naturalScroll,
    'leftHanded': leftHanded,
    'haptics': haptics,
  };

  factory TouchDeckSettings.fromJson(Map<String, dynamic> json) {
    final rawId = json['themeId']?.toString() ?? 'field-studio';
    final themeId = TouchDeckThemeId.values.firstWhere(
      (t) => t.id == rawId,
      orElse: () => TouchDeckThemeId.defaultTheme,
    );
    final rawMode = json['themeMode']?.toString() ?? 'dark';
    final rawSens = (json['sensitivity'] is num)
        ? (json['sensitivity'] as num).toDouble()
        : 1.6;
    return TouchDeckSettings(
      themeId: themeId,
      themeMode: rawMode == 'light' ? ThemeMode.light : ThemeMode.dark,
      sensitivity: rawSens.clamp(0.6, 3.0),
      acceleration: json['acceleration'] is bool
          ? json['acceleration'] as bool
          : true,
      naturalScroll: json['naturalScroll'] is bool
          ? json['naturalScroll'] as bool
          : true,
      leftHanded: json['leftHanded'] is bool
          ? json['leftHanded'] as bool
          : false,
      haptics: json['haptics'] is bool ? json['haptics'] as bool : true,
    );
  }
}

class SettingsStore {
  static const _channel = MethodChannel('touch_deck/platform');
  static const _prefKey = 'settings_v1';

  Future<TouchDeckSettings> load() async {
    try {
      final raw = await _channel.invokeMethod<String>('loadPref', {
        'key': _prefKey,
      });
      if (raw == null || raw.isEmpty) return const TouchDeckSettings();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return TouchDeckSettings.fromJson(decoded);
      }
      return const TouchDeckSettings();
    } catch (_) {
      return const TouchDeckSettings();
    }
  }

  Future<void> save(TouchDeckSettings settings) async {
    try {
      await _channel.invokeMethod<void>('savePref', {
        'key': _prefKey,
        'value': jsonEncode(settings.toJson()),
      });
    } catch (_) {
      // Ignored in tests or desktop preview.
    }
  }
}
