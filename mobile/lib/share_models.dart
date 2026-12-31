import 'dart:convert';

String formatByteSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

class ShareItem {
  const ShareItem({
    required this.transferId,
    required this.sending,
    required this.fileName,
    required this.sizeBytes,
    required this.bytesDone,
    required this.speedBps,
    required this.status,
    required this.mime,
    this.savedPath,
    this.verifiedSha256 = false,
    this.needsAndroidCommit = false,
    this.error,
  });

  final String transferId;
  final bool sending;
  final String fileName;
  final int sizeBytes;
  final int bytesDone;
  final int speedBps;
  final String status;
  final String mime;
  final String? savedPath;
  final bool verifiedSha256;
  final bool needsAndroidCommit;
  final String? error;

  bool get isWaitingDecision => status == 'waiting_decision';
  bool get isCompleted => status == 'completed';
  bool get isActive =>
      status == 'offered' ||
      status == 'waiting_decision' ||
      status == 'active' ||
      status == 'verifying';

  double get progress {
    if (sizeBytes <= 0) return isCompleted ? 1.0 : 0.0;
    return (bytesDone / sizeBytes).clamp(0.0, 1.0);
  }

  static ShareItem? tryFromJson(Map<String, dynamic> m) {
    final id = m['transferId']?.toString() ?? '';
    if (id.isEmpty) return null;
    return ShareItem(
      transferId: id,
      sending: m['direction'] == 'sending',
      fileName: m['fileName']?.toString() ?? 'file',
      sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
      bytesDone: (m['bytesDone'] as num?)?.toInt() ?? 0,
      speedBps: (m['speedBps'] as num?)?.toInt() ?? 0,
      status: m['status']?.toString() ?? 'offered',
      mime: m['mime']?.toString() ?? 'application/octet-stream',
      savedPath: m['savedPath']?.toString(),
      verifiedSha256: m['verifiedSha256'] == true,
      needsAndroidCommit: m['needsAndroidCommit'] == true,
      error: m['error']?.toString(),
    );
  }
}

class ShareSnapshot {
  const ShareSnapshot({
    this.streamReady = false,
    this.autoAccept = false,
    this.items = const [],
    this.lastError,
  });

  final bool streamReady;
  final bool autoAccept;
  final List<ShareItem> items;
  final String? lastError;

  static ShareSnapshot tryParse(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return const ShareSnapshot();
    try {
      final map = jsonDecode(rawJson);
      if (map is! Map<String, dynamic>) return const ShareSnapshot();
      final rawItems = map['items'];
      final parsed = <ShareItem>[];
      if (rawItems is List) {
        for (final entry in rawItems) {
          if (entry is Map<String, dynamic>) {
            final item = ShareItem.tryFromJson(entry);
            if (item != null) parsed.add(item);
          }
        }
      }
      return ShareSnapshot(
        streamReady: map['streamReady'] == true,
        autoAccept: map['autoAccept'] == true,
        items: parsed,
        lastError: map['lastError']?.toString(),
      );
    } catch (_) {
      return const ShareSnapshot();
    }
  }
}

/// Queued item delivered from Android's `ACTION_SEND` / `ACTION_SEND_MULTIPLE`.
class PendingSharedEntry {
  const PendingSharedEntry({
    required this.isText,
    this.text,
    this.uri,
    this.name,
    this.sizeBytes,
    this.mime,
  });

  final bool isText;
  final String? text;
  final String? uri;
  final String? name;
  final int? sizeBytes;
  final String? mime;

  String get displayLabel =>
      isText ? 'Shared text (${text?.length ?? 0} chars)' : (name ?? 'File');

  static PendingSharedEntry? fromMap(Map<dynamic, dynamic> m) {
    if (m['kind'] == 'text') {
      final t = m['text']?.toString() ?? '';
      if (t.isEmpty) return null;
      return PendingSharedEntry(isText: true, text: t);
    }
    final uri = m['uri']?.toString() ?? '';
    if (uri.isEmpty) return null;
    return PendingSharedEntry(
      isText: false,
      uri: uri,
      name: m['name']?.toString() ?? 'shared-file',
      sizeBytes: (m['size'] as num?)?.toInt(),
      mime: m['mime']?.toString() ?? 'application/octet-stream',
    );
  }
}
