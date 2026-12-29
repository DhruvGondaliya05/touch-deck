import 'dart:convert';

/// Matches `BlenderNavKind` in `crates/protocol/src/codec.rs`.
class BlNavKind {
  const BlNavKind._();
  static const int orbit = 0;
  static const int pan = 1;
  static const int zoom = 2;
  static const int transform = 3;
}

/// Matches `BlenderCmd` in `crates/protocol/src/codec.rs`.
class BlCmd {
  const BlCmd._();
  static const int setMode = 1;
  static const int transformBegin = 2;
  static const int transformEnd = 3;
  static const int transformCancel = 4;
  static const int setAxis = 5;
  static const int setPrecision = 6;
  static const int brushSizeDelta = 7;
  static const int brushStrengthDelta = 8;
  static const int brushSymmetryX = 9;
  static const int frameDelta = 10;
  static const int togglePlay = 11;
  static const int jumpStart = 12;
  static const int jumpEnd = 13;
  static const int viewPreset = 14;
  static const int saveViewSlot = 15;
  static const int loadViewSlot = 16;
  static const int undo = 17;
  static const int redo = 18;
  static const int toolMenu = 19;
  static const int addCube = 20;
  static const int extrudeRegion = 21;
  static const int subdivide = 22;
  static const int shadeSmoothToggle = 23;
  static const int xrayToggle = 24;
}

/// Axis lock IDs matching `transform_ops.py`.
class BlAxis {
  const BlAxis._();
  static const int free = 0;
  static const int x = 1;
  static const int y = 2;
  static const int z = 3;
}

/// Live Blender 5.2 LTS state synced from PC over Stream C.
class BlenderState {
  const BlenderState({
    this.connected = false,
    this.version = '',
    this.mode = 'OBJECT',
    this.workspace = '',
    this.brushSize = 50,
    this.brushStrength = 0.5,
    this.symmetryX = false,
    this.frame = 1,
    this.frameStart = 1,
    this.frameEnd = 250,
    this.playing = false,
    this.activeObject = '',
    this.selectedCount = 0,
    this.transformKind = '',
    this.axisLock = 'FREE',
    this.savedViewsMask = 0,
  });

  final bool connected;
  final String version;
  final String mode;
  final String workspace;
  final int brushSize;
  final double brushStrength;
  final bool symmetryX;
  final int frame;
  final int frameStart;
  final int frameEnd;
  final bool playing;
  final String activeObject;
  final int selectedCount;
  final String transformKind;
  final String axisLock;
  final int savedViewsMask;

  bool get isAnimWorkspace => workspace.toLowerCase().contains('anim');

  static BlenderState tryParse(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return const BlenderState();
    try {
      final j = jsonDecode(rawJson);
      if (j is! Map<String, dynamic>) return const BlenderState();
      return BlenderState(
        connected: j['connected'] == true,
        version: (j['version'] ?? '').toString(),
        mode: (j['mode'] ?? 'OBJECT').toString(),
        workspace: (j['workspace'] ?? '').toString(),
        brushSize: (j['brushSize'] as num?)?.toInt() ?? 50,
        brushStrength: (j['brushStrength'] as num?)?.toDouble() ?? 0.5,
        symmetryX: j['symmetryX'] == true,
        frame: (j['frame'] as num?)?.toInt() ?? 1,
        frameStart: (j['frameStart'] as num?)?.toInt() ?? 1,
        frameEnd: (j['frameEnd'] as num?)?.toInt() ?? 250,
        playing: j['playing'] == true,
        activeObject: (j['activeObject'] ?? '').toString(),
        selectedCount: (j['selectedCount'] as num?)?.toInt() ?? 0,
        transformKind: (j['transformKind'] ?? '').toString(),
        axisLock: (j['axisLock'] ?? 'FREE').toString(),
        savedViewsMask: (j['savedViewsMask'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const BlenderState();
    }
  }
}
