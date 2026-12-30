import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Standard Xbox 360 (XInput) button bitmask constants matching `crates/protocol`.
class GpBtn {
  GpBtn._();
  static const int dpadUp = 0x0001;
  static const int dpadDown = 0x0002;
  static const int dpadLeft = 0x0004;
  static const int dpadRight = 0x0008;
  static const int start = 0x0010; // Menu
  static const int back = 0x0020; // View
  static const int leftThumb = 0x0040; // L3
  static const int rightThumb = 0x0080; // R3
  static const int leftShoulder = 0x0100; // LB
  static const int rightShoulder = 0x0200; // RB
  static const int guide = 0x0400; // Xbox logo
  static const int a = 0x1000;
  static const int b = 0x2000;
  static const int x = 0x4000;
  static const int y = 0x8000;

  static const int flagTiltActive = 0x01;
}

/// Complete Xbox 360 controller state sent to the PC.
@immutable
class GamepadInputState {
  const GamepadInputState({
    this.buttons = 0,
    this.leftTrigger = 0,
    this.rightTrigger = 0,
    this.leftX = 0,
    this.leftY = 0,
    this.rightX = 0,
    this.rightY = 0,
    this.flags = 0,
  });

  static const GamepadInputState neutral = GamepadInputState();

  final int buttons;
  final int leftTrigger;
  final int rightTrigger;
  final int leftX;
  final int leftY;
  final int rightX;
  final int rightY;
  final int flags;

  bool get isNeutral =>
      buttons == 0 &&
      leftTrigger == 0 &&
      rightTrigger == 0 &&
      leftX == 0 &&
      leftY == 0 &&
      rightX == 0 &&
      rightY == 0;

  @override
  bool operator ==(Object other) =>
      other is GamepadInputState &&
      other.buttons == buttons &&
      other.leftTrigger == leftTrigger &&
      other.rightTrigger == rightTrigger &&
      other.leftX == leftX &&
      other.leftY == leftY &&
      other.rightX == rightX &&
      other.rightY == rightY &&
      other.flags == flags;

  @override
  int get hashCode => Object.hash(
    buttons,
    leftTrigger,
    rightTrigger,
    leftX,
    leftY,
    rightX,
    rightY,
    flags,
  );
}

/// Result of radial dead-zone & circular clamping for an analog thumbstick.
@immutable
class StickOutput {
  const StickOutput({
    required this.normX,
    required this.normY,
    required this.x,
    required this.y,
  });

  /// Normalized `-1..1` (right positive, down positive — for UI rendering).
  final double normX;
  final double normY;

  /// XInput signed 16-bit values (`-32768..32767`, right positive, **up positive**).
  final int x;
  final int y;
}

/// Applies circular clamping and radial dead zone to a raw pointer offset from
/// a thumbstick center. `y` is inverted to XInput convention (up = positive).
StickOutput applyRadialDeadZone(
  Offset delta, {
  required double radius,
  double deadZone = 0.08,
}) {
  if (radius <= 0) {
    return const StickOutput(normX: 0, normY: 0, x: 0, y: 0);
  }
  final dist = delta.distance;
  final rawNorm = (dist / radius).clamp(0.0, 1.0);
  if (rawNorm <= deadZone || dist == 0) {
    return const StickOutput(normX: 0, normY: 0, x: 0, y: 0);
  }
  final dirX = delta.dx / dist;
  final dirY = delta.dy / dist;
  final scaled = ((rawNorm - deadZone) / (1.0 - deadZone)).clamp(0.0, 1.0);
  final uiX = dirX * scaled;
  final uiY = dirY * scaled;
  final clampedDrawX = dirX * rawNorm;
  final clampedDrawY = dirY * rawNorm;
  return StickOutput(
    normX: clampedDrawX,
    normY: clampedDrawY,
    x: (uiX * 32767.0).round().clamp(-32768, 32767),
    y: (-uiY * 32767.0).round().clamp(-32768, 32767),
  );
}

/// Converts relative tilt angle (degrees from calibrated center) into XInput
/// steering axis value (`-32768..32767`).
int computeTiltSteering({
  required double angleDeg,
  required double deadZoneDeg,
  required double maxAngleDeg,
  required double sensitivity,
  bool invert = false,
}) {
  final dz = deadZoneDeg.clamp(0.0, 20.0);
  final maxA = maxAngleDeg.clamp(dz + 5.0, 85.0);
  final sens = sensitivity.clamp(0.5, 2.5);
  final absA = angleDeg.abs();
  if (absA <= dz) return 0;

  final sign = (angleDeg >= 0 ? 1.0 : -1.0) * (invert ? -1.0 : 1.0);
  final normalized = ((absA - dz) / (maxA - dz)).clamp(0.0, 1.0);
  final curved = (normalized * sens).clamp(0.0, 1.0);
  return (sign * curved * 32767.0).round().clamp(-32768, 32767);
}

/// Identifiers for movable/resizable gamepad control clusters.
enum GamepadClusterId { ltLb, rbRt, leftStick, rightStick, dpad, abxy, system }

extension GamepadClusterIdExt on GamepadClusterId {
  String get key => switch (this) {
    GamepadClusterId.ltLb => 'lt_lb',
    GamepadClusterId.rbRt => 'rb_rt',
    GamepadClusterId.leftStick => 'ls',
    GamepadClusterId.rightStick => 'rs',
    GamepadClusterId.dpad => 'dpad',
    GamepadClusterId.abxy => 'abxy',
    GamepadClusterId.system => 'system',
  };

  String get displayName => switch (this) {
    GamepadClusterId.ltLb => 'LT / LB',
    GamepadClusterId.rbRt => 'RB / RT',
    GamepadClusterId.leftStick => 'Left Stick',
    GamepadClusterId.rightStick => 'Right Stick',
    GamepadClusterId.dpad => 'D-pad',
    GamepadClusterId.abxy => 'A B X Y',
    GamepadClusterId.system => 'View / Guide / Menu',
  };
}

/// Saved per-cluster offset (normalized fraction of screen) and scale multiplier.
@immutable
class ClusterPlacement {
  const ClusterPlacement({this.dx = 0.0, this.dy = 0.0, this.scale = 1.0});

  final double dx; // fraction of canvas width (-0.28..0.28)
  final double dy; // fraction of canvas height (-0.28..0.28)
  final double scale; // multiplier (0.75..1.35)

  ClusterPlacement copyWith({double? dx, double? dy, double? scale}) {
    return ClusterPlacement(
      dx: (dx ?? this.dx).clamp(-0.28, 0.28),
      dy: (dy ?? this.dy).clamp(-0.28, 0.28),
      scale: (scale ?? this.scale).clamp(0.75, 1.35),
    );
  }

  Map<String, dynamic> toJson() => {'dx': dx, 'dy': dy, 'scale': scale};

  factory ClusterPlacement.fromJson(Map<String, dynamic> json) {
    double numOr(String k, double fallback) {
      final v = json[k];
      return v is num ? v.toDouble() : fallback;
    }

    return ClusterPlacement(
      dx: numOr('dx', 0.0).clamp(-0.28, 0.28),
      dy: numOr('dy', 0.0).clamp(-0.28, 0.28),
      scale: numOr('scale', 1.0).clamp(0.75, 1.35),
    );
  }
}

/// Editable gamepad layout and tilt/rumble calibration persisted locally.
@immutable
class GamepadLayoutConfig {
  const GamepadLayoutConfig({
    this.tiltEnabled = false,
    this.tiltPosture = 'upright',
    this.tiltDeadZoneDeg = 4.0,
    this.tiltMaxAngleDeg = 40.0,
    this.tiltSensitivity = 1.0,
    this.tiltInvert = false,
    this.rumbleEnabled = true,
    this.rumbleStrength = 0.85,
    this.stickDeadZone = 0.08,
    this.showLabels = true,
    this.placements = const {},
  });

  final bool tiltEnabled;
  final String tiltPosture; // 'upright' | 'flat'
  final double tiltDeadZoneDeg;
  final double tiltMaxAngleDeg;
  final double tiltSensitivity;
  final bool tiltInvert;
  final bool rumbleEnabled;
  final double rumbleStrength;
  final double stickDeadZone;
  final bool showLabels;
  final Map<String, ClusterPlacement> placements;

  ClusterPlacement placementFor(GamepadClusterId id) =>
      placements[id.key] ?? const ClusterPlacement();

  GamepadLayoutConfig withPlacement(
    GamepadClusterId id,
    ClusterPlacement next,
  ) {
    final map = Map<String, ClusterPlacement>.from(placements);
    map[id.key] = next;
    return copyWith(placements: map);
  }

  GamepadLayoutConfig resetLayoutOnly() => copyWith(placements: const {});

  GamepadLayoutConfig copyWith({
    bool? tiltEnabled,
    String? tiltPosture,
    double? tiltDeadZoneDeg,
    double? tiltMaxAngleDeg,
    double? tiltSensitivity,
    bool? tiltInvert,
    bool? rumbleEnabled,
    double? rumbleStrength,
    double? stickDeadZone,
    bool? showLabels,
    Map<String, ClusterPlacement>? placements,
  }) {
    return GamepadLayoutConfig(
      tiltEnabled: tiltEnabled ?? this.tiltEnabled,
      tiltPosture: tiltPosture ?? this.tiltPosture,
      tiltDeadZoneDeg: (tiltDeadZoneDeg ?? this.tiltDeadZoneDeg).clamp(
        0.0,
        20.0,
      ),
      tiltMaxAngleDeg: (tiltMaxAngleDeg ?? this.tiltMaxAngleDeg).clamp(
        15.0,
        80.0,
      ),
      tiltSensitivity: (tiltSensitivity ?? this.tiltSensitivity).clamp(
        0.5,
        2.5,
      ),
      tiltInvert: tiltInvert ?? this.tiltInvert,
      rumbleEnabled: rumbleEnabled ?? this.rumbleEnabled,
      rumbleStrength: (rumbleStrength ?? this.rumbleStrength).clamp(0.1, 1.0),
      stickDeadZone: (stickDeadZone ?? this.stickDeadZone).clamp(0.0, 0.25),
      showLabels: showLabels ?? this.showLabels,
      placements: placements ?? this.placements,
    );
  }

  Map<String, dynamic> toJson() => {
    'tiltEnabled': tiltEnabled,
    'tiltPosture': tiltPosture,
    'tiltDeadZoneDeg': tiltDeadZoneDeg,
    'tiltMaxAngleDeg': tiltMaxAngleDeg,
    'tiltSensitivity': tiltSensitivity,
    'tiltInvert': tiltInvert,
    'rumbleEnabled': rumbleEnabled,
    'rumbleStrength': rumbleStrength,
    'stickDeadZone': stickDeadZone,
    'showLabels': showLabels,
    'placements': placements.map((k, v) => MapEntry(k, v.toJson())),
  };

  factory GamepadLayoutConfig.fromJson(Map<String, dynamic> json) {
    double numOr(String k, double fallback) {
      final v = json[k];
      return v is num ? v.toDouble() : fallback;
    }

    final rawPlacements = json['placements'];
    final parsed = <String, ClusterPlacement>{};
    if (rawPlacements is Map) {
      for (final entry in rawPlacements.entries) {
        if (entry.value is Map) {
          parsed[entry.key.toString()] = ClusterPlacement.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    return GamepadLayoutConfig(
      tiltEnabled: json['tiltEnabled'] is bool
          ? json['tiltEnabled'] as bool
          : false,
      tiltPosture: json['tiltPosture'] == 'flat' ? 'flat' : 'upright',
      tiltDeadZoneDeg: numOr('tiltDeadZoneDeg', 4.0).clamp(0.0, 20.0),
      tiltMaxAngleDeg: numOr('tiltMaxAngleDeg', 40.0).clamp(15.0, 80.0),
      tiltSensitivity: numOr('tiltSensitivity', 1.0).clamp(0.5, 2.5),
      tiltInvert: json['tiltInvert'] is bool
          ? json['tiltInvert'] as bool
          : false,
      rumbleEnabled: json['rumbleEnabled'] is bool
          ? json['rumbleEnabled'] as bool
          : true,
      rumbleStrength: numOr('rumbleStrength', 0.85).clamp(0.1, 1.0),
      stickDeadZone: numOr('stickDeadZone', 0.08).clamp(0.0, 0.25),
      showLabels: json['showLabels'] is bool
          ? json['showLabels'] as bool
          : true,
      placements: parsed,
    );
  }
}

class GamepadLayoutStore {
  static const _channel = MethodChannel('touch_deck/platform');
  static const _prefKey = 'gamepad_layout_v1';

  Future<GamepadLayoutConfig> load() async {
    try {
      final raw = await _channel.invokeMethod<String>('loadPref', {
        'key': _prefKey,
      });
      if (raw == null || raw.isEmpty) return const GamepadLayoutConfig();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return GamepadLayoutConfig.fromJson(decoded);
      }
      return const GamepadLayoutConfig();
    } catch (_) {
      return const GamepadLayoutConfig();
    }
  }

  Future<void> save(GamepadLayoutConfig config) async {
    try {
      await _channel.invokeMethod<void>('savePref', {
        'key': _prefKey,
        'value': jsonEncode(config.toJson()),
      });
    } catch (_) {
      // Ignored in tests.
    }
  }
}

/// Ensures scaled interactive control size never drops below the 48 dp minimum.
double safeScaledSize(double base, double scale, {double minFloor = 48.0}) {
  return math.max(minFloor, base * scale.clamp(0.75, 1.35));
}
