import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'blender_models.dart';
import 'connection_doctor.dart';
import 'deck_models.dart';
import 'design/tokens.dart';
import 'pairing_store.dart';
import 'qr_scanner_screen.dart';
import 'settings_store.dart';
import 'share_models.dart';
import 'src/rust/api.dart' as rust;
import 'src/rust/frb_generated.dart';
import 'ui/app_shell.dart';
import 'ui/blender_screen.dart';
import 'ui/deck_screen.dart';
import 'ui/gamepad_screen.dart';
import 'ui/hub_tabs.dart';
import 'ui/pen_probe_screen.dart';
import 'ui/presentation_screen.dart';
import 'ui/share_screen.dart';
import 'ui/tablet_screen.dart';
import 'ui/tactile.dart';
import 'ui/trackpad_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? initError;
  try {
    await RustLib.init();
  } catch (e) {
    initError = 'Could not load networking engine: $e';
  }
  runApp(TouchDeckApp(initError: initError));
}

class TouchDeckApp extends StatefulWidget {
  const TouchDeckApp({super.key, this.initError});

  final String? initError;

  @override
  State<TouchDeckApp> createState() => _TouchDeckAppState();
}

class _TouchDeckAppState extends State<TouchDeckApp> {
  final _settingsStore = SettingsStore();
  TouchDeckSettings _settings = const TouchDeckSettings();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final loaded = await _settingsStore.load();
    if (mounted) setState(() => _settings = loaded);
  }

  void _updateSettings(TouchDeckSettings next) {
    setState(() => _settings = next);
    _settingsStore.save(next);
  }

  @override
  Widget build(BuildContext context) {
    final lightPal = TouchDeckTheme.paletteFor(
      _settings.themeId,
      Brightness.light,
    );
    final darkPal = TouchDeckTheme.paletteFor(
      _settings.themeId,
      Brightness.dark,
    );
    return MaterialApp(
      title: 'Touch Deck',
      debugShowCheckedModeBanner: false,
      theme: TdDecor.decorateTheme(
        TouchDeckTheme.light(id: _settings.themeId),
        lightPal,
      ),
      darkTheme: TdDecor.decorateTheme(
        TouchDeckTheme.dark(id: _settings.themeId),
        darkPal,
      ),
      themeMode: _settings.themeMode,
      home: TouchDeckHome(
        initError: widget.initError,
        settings: _settings,
        onSettingsChanged: _updateSettings,
      ),
    );
  }
}

class TouchDeckHome extends StatefulWidget {
  const TouchDeckHome({
    super.key,
    this.initError,
    required this.settings,
    required this.onSettingsChanged,
  });

  final String? initError;
  final TouchDeckSettings settings;
  final ValueChanged<TouchDeckSettings> onSettingsChanged;

  @override
  State<TouchDeckHome> createState() => _TouchDeckHomeState();
}

class _TouchDeckHomeState extends State<TouchDeckHome>
    with WidgetsBindingObserver {
  static const _platform = MethodChannel('touch_deck/platform');
  final _store = PairingStore();
  final _deckCache = DeckCacheStore();
  final _manualAddrController = TextEditingController();

  bool _loading = true;
  bool _pairingInFlight = false;
  bool _connecting = false;
  bool _connected = false;
  HubTab _hubTab = HubTab.home;
  ActiveController? _activeController;
  bool _showManual = false;
  bool _showPenProbe = false;

  String _phoneName = 'Android Phone';
  String? _identityBlob;
  PairedPcRecord? _pairedPc;
  String? _mdnsAddr;
  String? _sasCode;
  String? _error;

  PhoneDeckBundle? _deckBundle;
  int _deckVersion = -1;
  String? _activeDeckId;
  String? _activeApp;

  BlenderState _blenderState = const BlenderState();
  int _blenderVersion = -1;

  int _rumbleLarge = 0;
  int _rumbleSmall = 0;
  int _rumbleVersion = -1;

  ShareSnapshot _shareSnapshot = const ShareSnapshot();
  int _shareVersion = -1;
  int _lastIncomingClipVer = 0;
  String? _shareNotice;
  String? _shareError;
  bool _pickingFiles = false;
  List<PendingSharedEntry> _pendingShares = const [];
  final Set<String> _committingIds = {};

  Map<String, num> _nativeProbe = const {};
  rust.MetricsSnapshot? _metrics;
  Timer? _pollTimer;
  Timer? _sasTimer;

  TouchDeckPalette get _palette => TouchDeckTheme.paletteFor(
    widget.settings.themeId,
    widget.settings.themeMode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light,
  );

  @override
  void initState() {
    super.initState();
    _error = widget.initError;
    WidgetsBinding.instance.addObserver(this);
    _platform.setMethodCallHandler(_onPlatformCallback);
    _bootstrap();
  }

  Future<void> _onPlatformCallback(MethodCall call) async {
    if (call.method == 'onMdnsService' && _pairedPc != null) {
      final map = call.arguments as Map<dynamic, dynamic>?;
      if (map == null) return;
      final fp = (map['fp'] ?? '').toString().toLowerCase();
      final host = (map['host'] ?? '').toString();
      final port = map['port'];
      if (fp.isNotEmpty &&
          fp == _pairedPc!.pcFpHex.toLowerCase() &&
          host.isNotEmpty &&
          port != null) {
        final found = '$host:$port';
        if (mounted && _mdnsAddr != found) {
          setState(() => _mdnsAddr = found);
        }
      }
    } else if (call.method == 'onPendingShares') {
      await _drainPendingShares();
    }
  }

  Future<void> _drainPendingShares() async {
    try {
      final raw = await _platform.invokeListMethod<dynamic>(
        'drainPendingShares',
      );
      if (raw == null || raw.isEmpty) return;
      final incoming = <PendingSharedEntry>[];
      for (final item in raw) {
        if (item is Map<dynamic, dynamic>) {
          final parsed = PendingSharedEntry.fromMap(item);
          if (parsed != null) incoming.add(parsed);
        }
      }
      if (incoming.isNotEmpty && mounted) {
        setState(() {
          _pendingShares = [..._pendingShares, ...incoming];
          _activeController = null;
          _hubTab = HubTab.share;
          _shareNotice =
              'Received ${incoming.length} shared item(s). Tap Send to transfer.';
          _shareError = null;
        });
      }
    } on MissingPluginException {
      // Ignored in tests.
    }
  }

  Future<void> _configureTransferDir() async {
    if (widget.initError != null) return;
    try {
      final dir = await _platform.invokeMethod<String>('getTempReceiveDir');
      if (dir != null && dir.isNotEmpty) {
        rust.setTransferReceiveDir(dir: dir);
      }
    } on MissingPluginException {
      // Ignored in tests.
    }
  }

  Future<void> _bootstrap() async {
    if (widget.initError != null) {
      setState(() => _loading = false);
      return;
    }
    final name = await _store.getDeviceName();
    String? blob = await _store.loadIdentityBlob();
    if (blob == null || blob.isEmpty) {
      try {
        blob = rust.generatePhoneIdentity(deviceName: name);
        await _store.saveIdentityBlob(blob);
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = 'Failed to create device identity: $e';
          _loading = false;
        });
        return;
      }
    }
    final pc = await _store.loadPairedPc();
    final cachedDecks = await _deckCache.load();
    if (!mounted) return;
    setState(() {
      _phoneName = name;
      _identityBlob = blob;
      _pairedPc = pc;
      _deckBundle = cachedDecks;
      _activeDeckId = cachedDecks?.defaultDeckId;
      if (pc != null) _manualAddrController.text = pc.lastAddr;
      _loading = false;
    });
    if (pc != null) _startMdns();
    await _drainPendingShares();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final keepAliveForPicker = _pickingFiles && _activeController == null;
    if (state == AppLifecycleState.detached ||
        (state == AppLifecycleState.paused && !keepAliveForPicker)) {
      _stopMdns();
      if (_connected) {
        _disconnect(reason: 'Disconnected when app left the screen.');
      } else {
        _releaseDeviceLocks();
      }
    } else if (state == AppLifecycleState.resumed &&
        _pairedPc != null &&
        !_connected) {
      _startMdns();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _sasTimer?.cancel();
    _stopMdns();
    if (_connected) rust.disconnectSession();
    _releaseDeviceLocks();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    _manualAddrController.dispose();
    super.dispose();
  }

  Future<void> _startMdns() async {
    try {
      await _platform.invokeMethod<void>('startMdnsDiscovery');
    } on MissingPluginException {
      // Ignored in tests.
    }
  }

  Future<void> _stopMdns() async {
    try {
      await _platform.invokeMethod<void>('stopMdnsDiscovery');
    } on MissingPluginException {
      // Ignored in tests.
    }
  }

  Future<void> _acquireDeviceLocks() async {
    try {
      await _platform.invokeMethod<void>('acquireWifiLock');
      await _platform.invokeMethod<void>('setKeepScreenOn', {'enabled': true});
    } on MissingPluginException {
      // Ignored in tests.
    }
  }

  Future<void> _releaseDeviceLocks() async {
    try {
      await _platform.invokeMethod<void>('releaseWifiLock');
      await _platform.invokeMethod<void>('setKeepScreenOn', {'enabled': false});
    } on MissingPluginException {
      // Ignored in tests.
    }
  }

  Future<void> _resetProbes() async {
    try {
      await _platform.invokeMethod<void>('resetTouchProbe');
    } on MissingPluginException {
      // Ignored in tests.
    }
    if (mounted) setState(() => _nativeProbe = const {});
  }

  Future<void> _scanQrAndPair() async {
    final raw = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const QrScannerScreen()));
    if (raw == null || raw.isEmpty) return;
    await _pairWithPayload(raw);
  }

  Future<void> _pasteAndPair() async {
    final p = _palette;
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(
          'Paste pairing text',
          style: TextStyle(color: p.textPrimary),
        ),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          style: TextStyle(color: p.textPrimary, fontFamily: p.monoFont),
          decoration: InputDecoration(
            hintText: '{"v":1,...}',
            filled: true,
            fillColor: p.well,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(p.controlRadius),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Pair'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.isEmpty) return;
    await _pairWithPayload(raw);
  }

  Future<void> _pairWithPayload(String qrJson) async {
    final blob = _identityBlob;
    if (blob == null) return;
    setState(() {
      _pairingInFlight = true;
      _sasCode = null;
      _error = null;
    });

    _sasTimer?.cancel();
    _sasTimer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final code = rust.getPairingSasCode();
      if (code != null && code != _sasCode && mounted) {
        setState(() => _sasCode = code);
      }
    });

    try {
      final pc = await rust.pairFromQr(
        identityBlob: blob,
        phoneName: _phoneName,
        qrJson: qrJson,
      );
      _sasTimer?.cancel();
      final record = PairedPcRecord(
        pcName: pc.pcName,
        pcFpHex: pc.pcFpHex,
        pcFpShort: pc.pcFpShort,
        lastAddr: pc.lastAddr,
      );
      await _store.savePairedPc(record);
      await _stopMdns();
      await _acquireDeviceLocks();
      await _resetProbes();
      await _configureTransferDir();
      _startPolling();
      if (!mounted) return;
      setState(() {
        _pairingInFlight = false;
        _sasCode = null;
        _pairedPc = record;
        _manualAddrController.text = record.lastAddr;
        _connected = true;
        _hubTab = HubTab.home;
        _activeController = ActiveController.trackpad;
      });
    } catch (e) {
      _sasTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _pairingInFlight = false;
        _sasCode = null;
        _error = e.toString();
      });
    }
  }

  Future<void> _connectPaired({ActiveController? openTarget}) async {
    final blob = _identityBlob;
    final pc = _pairedPc;
    if (blob == null || pc == null) return;

    final targetAddr =
        _showManual && _manualAddrController.text.trim().isNotEmpty
        ? _manualAddrController.text.trim()
        : (_mdnsAddr ?? pc.lastAddr);

    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await rust.connectPaired(
        identityBlob: blob,
        pcFpHex: pc.pcFpHex,
        addr: targetAddr,
      );
      final updated = PairedPcRecord(
        pcName: pc.pcName,
        pcFpHex: pc.pcFpHex,
        pcFpShort: pc.pcFpShort,
        lastAddr: targetAddr,
      );
      await _store.savePairedPc(updated);
      await _stopMdns();
      await _acquireDeviceLocks();
      await _resetProbes();
      await _configureTransferDir();
      _startPolling();
      if (!mounted) return;
      setState(() {
        _pairedPc = updated;
        _manualAddrController.text = updated.lastAddr;
        _connecting = false;
        _connected = true;
        _activeController = openTarget;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _connected = false;
        _activeController = null;
        _error = e.toString();
      });
    }
  }

  void _launchController(ActiveController target) {
    if (_connected) {
      setState(() => _activeController = target);
      return;
    }
    _connectPaired(openTarget: target);
  }

  void _exitControllerToHub() {
    if (_activeController == ActiveController.gamepad) {
      _zeroGamepad();
    } else if (_activeController == ActiveController.tablet) {
      _zeroPen();
    }
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    if (mounted) {
      setState(() => _activeController = null);
    }
  }

  void _zeroPen() {
    if (widget.initError != null) return;
    try {
      rust.sendPenStateReliable(
        seq: 0,
        flags: 0,
        x: 0,
        y: 0,
        pressure: 0,
        tiltX: 0,
        tiltY: 0,
      );
    } catch (_) {}
  }

  void _zeroGamepad() {
    if (widget.initError != null) return;
    try {
      rust.sendGamepadStateReliable(
        seq: 0,
        buttons: 0,
        leftTrigger: 0,
        rightTrigger: 0,
        leftX: 0,
        leftY: 0,
        rightX: 0,
        rightY: 0,
        flags: 0,
      );
    } catch (_) {}
  }

  Future<void> _forgetPc() async {
    _disconnect();
    await _stopMdns();
    await _store.clearPairedPc();
    if (!mounted) return;
    setState(() {
      _pairedPc = null;
      _mdnsAddr = null;
      _error = null;
    });
  }

  void _disconnect({String? reason}) {
    _pollTimer?.cancel();
    _pollTimer = null;
    _sasTimer?.cancel();
    if (widget.initError == null) rust.disconnectSession();
    _releaseDeviceLocks();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    if (!mounted) return;
    setState(() {
      _connected = false;
      _activeController = null;
      _rumbleLarge = 0;
      _rumbleSmall = 0;
      _shareSnapshot = const ShareSnapshot();
      _shareVersion = -1;
      _lastIncomingClipVer = 0;
      _committingIds.clear();
      _pairingInFlight = false;
      _sasCode = null;
      _metrics = null;
      _error = reason;
    });
    if (_pairedPc != null) _startMdns();
  }

  Future<void> _openDecks() async {
    if (mounted) {
      setState(() => _activeController = ActiveController.decks);
    }
  }

  Future<void> _openBlender() async {
    if (mounted) {
      setState(() => _activeController = ActiveController.blender);
    }
  }

  Future<void> _openTrackpad() async {
    if (mounted) {
      setState(() => _activeController = ActiveController.trackpad);
    }
  }

  void _showTabPickerSheet(TouchDeckPalette p) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(p.panelRadius),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Row(
            children: [
              _tabPickTile(
                ctx,
                p,
                Icons.home_rounded,
                'Hub',
                _exitControllerToHub,
              ),
              const SizedBox(width: 8),
              _tabPickTile(ctx, p, Icons.touch_app_outlined, 'Trackpad', () {
                _zeroGamepad();
                _openTrackpad();
              }),
              const SizedBox(width: 8),
              _tabPickTile(ctx, p, Icons.grid_view_rounded, 'Decks', () {
                _zeroGamepad();
                _openDecks();
              }),
              const SizedBox(width: 8),
              _tabPickTile(ctx, p, Icons.view_in_ar_rounded, 'Blender', () {
                _zeroGamepad();
                _openBlender();
              }),
              const SizedBox(width: 8),
              _tabPickTile(
                ctx,
                p,
                Icons.sports_esports_rounded,
                'Gamepad',
                () {},
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabPickTile(
    BuildContext ctx,
    TouchDeckPalette p,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    final active = label == 'Gamepad';
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(p.controlRadius),
        onTap: () {
          Navigator.of(ctx).pop();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: active ? p.signal : p.key,
            borderRadius: BorderRadius.circular(p.controlRadius),
            border: Border.all(color: active ? p.signal : p.borderControl),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: active ? p.onSignal : p.textPrimary),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: p.bodyFont,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: active ? p.onSignal : p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
      final snap = rust.getMetrics();
      final deckSnap = rust.getDeckSyncState();
      final blSnap = rust.getBlenderState();
      final rmSnap = rust.getGamepadRumble();
      Map<String, num> nativeStats = _nativeProbe;
      try {
        final raw = await _platform.invokeMapMethod<String, num>(
          'getTouchProbeStats',
        );
        if (raw != null) nativeStats = raw;
      } on MissingPluginException {
        // Ignored in tests.
      }
      if (!mounted) return;
      if (!snap.connected && _connected) {
        _disconnect(reason: snap.lastError ?? 'Disconnected from PC.');
        return;
      }
      final nextVer = deckSnap.version.toInt();
      PhoneDeckBundle? nextBundle = _deckBundle;
      String? nextActiveDeck = _activeDeckId;
      String? nextActiveApp = _activeApp;
      if (nextVer != _deckVersion) {
        if (deckSnap.bundleJson != null && deckSnap.bundleJson!.isNotEmpty) {
          final parsed = PhoneDeckBundle.tryParse(deckSnap.bundleJson);
          if (parsed != null) {
            nextBundle = parsed;
            _deckCache.saveRaw(deckSnap.bundleJson!);
          }
        }
        nextActiveDeck = deckSnap.activeDeckId ?? nextActiveDeck;
        nextActiveApp = deckSnap.activeApp;
      }
      final nextBlVer = blSnap.version.toInt();
      BlenderState nextBlState = _blenderState;
      if (nextBlVer != _blenderVersion && blSnap.stateJson != null) {
        nextBlState = BlenderState.tryParse(blSnap.stateJson);
      }
      final nextRmVer = rmSnap.version.toInt();
      final shareSnap = rust.getShareState();
      final nextShareVer = shareSnap.version.toInt();
      final nextClipVer = shareSnap.incomingClipboardVersion.toInt();
      ShareSnapshot nextShare = _shareSnapshot;
      if (nextShareVer != _shareVersion) {
        nextShare = ShareSnapshot.tryParse(shareSnap.snapshotJson);
      }
      setState(() {
        _metrics = snap;
        _nativeProbe = nativeStats;
        _deckVersion = nextVer;
        _deckBundle = nextBundle;
        _activeDeckId = nextActiveDeck;
        _activeApp = nextActiveApp;
        _blenderVersion = nextBlVer;
        _blenderState = nextBlState;
        if (nextRmVer != _rumbleVersion) {
          _rumbleVersion = nextRmVer;
          _rumbleLarge = rmSnap.largeMotor;
          _rumbleSmall = rmSnap.smallMotor;
        }
        _shareVersion = nextShareVer;
        _shareSnapshot = nextShare;
      });
      if (nextClipVer > _lastIncomingClipVer) {
        _lastIncomingClipVer = nextClipVer;
        final text = rust.takeIncomingClipboard();
        if (text != null && text.isNotEmpty) {
          try {
            await _platform.invokeMethod<void>('writeClipboard', {
              'text': text,
            });
            if (mounted) {
              setState(() {
                _shareNotice = 'Copied ${text.length} characters from PC.';
                _shareError = null;
              });
            }
          } catch (e) {
            if (mounted) setState(() => _shareError = '$e');
          }
        }
      }
      for (final item in nextShare.items) {
        if (item.isCompleted &&
            item.needsAndroidCommit &&
            item.savedPath != null &&
            !_committingIds.contains(item.transferId)) {
          _committingIds.add(item.transferId);
          _commitIncomingToDownloads(item);
        }
      }
    });
  }

  Future<void> _commitIncomingToDownloads(ShareItem item) async {
    try {
      final displayPath = await _platform.invokeMethod<String>(
        'commitToDownloads',
        {
          'tempPath': item.savedPath,
          'fileName': item.fileName,
          'mime': item.mime,
        },
      );
      if (displayPath != null && displayPath.isNotEmpty) {
        rust.markAndroidFileCommitted(
          transferId: item.transferId,
          displayPath: displayPath,
        );
        if (mounted) {
          setState(() {
            _shareNotice = 'Saved ${item.fileName} to $displayPath';
            _shareError = null;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _shareError = 'Could not save ${item.fileName}: $e');
      }
    } finally {
      _committingIds.remove(item.transferId);
    }
  }

  Future<void> _sendPhoneClipboard() async {
    try {
      final text = await _platform.invokeMethod<String>('readClipboard');
      if (text == null || text.isEmpty) {
        if (mounted) {
          setState(() {
            _shareError =
                'Clipboard is empty or blocked (keep Touch Deck on screen).';
            _shareNotice = null;
          });
        }
        return;
      }
      rust.sendClipboardText(text: text);
      if (mounted) {
        setState(() {
          _shareNotice = 'Sent ${text.length} characters to PC clipboard.';
          _shareError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _shareError = '$e');
    }
  }

  void _pullPcClipboard() {
    try {
      rust.requestRemoteClipboard();
      if (mounted) {
        setState(() {
          _shareNotice = 'Requesting clipboard from PC…';
          _shareError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _shareError = '$e');
    }
  }

  Future<void> _sendContentUri(String uri, String name, String mime) async {
    final opened = await _platform.invokeMapMethod<String, dynamic>(
      'openContentForSend',
      {'uri': uri},
    );
    if (opened == null) {
      throw StateError('Could not open $name.');
    }
    final mode = opened['mode']?.toString();
    final safeName = opened['name']?.toString() ?? name;
    final resolvedMime = opened['mime']?.toString() ?? mime;
    if (mode == 'fd') {
      final fd = (opened['fd'] as num).toInt();
      final size = (opened['size'] as num).toInt();
      rust.offerLocalFd(
        fd: fd,
        sizeBytes: BigInt.from(size),
        displayName: safeName,
        mime: resolvedMime,
      );
    } else {
      final tmpPath = opened['path']?.toString() ?? '';
      try {
        rust.offerLocalFile(
          path: tmpPath,
          displayName: safeName,
          mime: resolvedMime,
        );
      } catch (e) {
        await _platform.invokeMethod<void>('cleanupTempFile', {
          'path': tmpPath,
        });
        rethrow;
      }
    }
  }

  Future<void> _pickAndSendFiles() async {
    if (_pickingFiles) return;
    _pickingFiles = true;
    List<dynamic>? picked;
    try {
      picked = await _platform.invokeListMethod<dynamic>('pickFiles');
    } catch (e) {
      if (mounted) setState(() => _shareError = '$e');
      return;
    } finally {
      _pickingFiles = false;
    }
    if (picked == null || picked.isEmpty) return;

    final entries = <PendingSharedEntry>[];
    for (final raw in picked) {
      if (raw is Map<dynamic, dynamic>) {
        final uri = raw['uri']?.toString() ?? '';
        if (uri.isEmpty) continue;
        entries.add(
          PendingSharedEntry(
            isText: false,
            uri: uri,
            name: raw['name']?.toString() ?? 'file',
            sizeBytes: (raw['size'] as num?)?.toInt(),
            mime: raw['mime']?.toString() ?? 'application/octet-stream',
          ),
        );
      }
    }
    if (entries.isEmpty) return;

    // If the session dropped while browsing for a long time, keep the chosen
    // files queued instead of losing them.
    if (!_connected || !rust.getMetrics().connected) {
      if (mounted) {
        setState(() {
          _pendingShares = [..._pendingShares, ...entries];
          _shareNotice =
              'Queued ${entries.length} file(s). Reconnect on Home, then tap Send.';
          _shareError = null;
        });
      }
      return;
    }

    try {
      var sent = 0;
      for (final entry in entries) {
        await _sendContentUri(
          entry.uri!,
          entry.name ?? 'file',
          entry.mime ?? 'application/octet-stream',
        );
        sent += 1;
      }
      if (mounted && sent > 0) {
        setState(() {
          _shareNotice = 'Offered $sent file(s) to PC.';
          _shareError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _pendingShares = [..._pendingShares, ...entries];
          _shareError = '$e';
        });
      }
    }
  }

  Future<void> _sendAllPendingShares() async {
    final queue = List<PendingSharedEntry>.from(_pendingShares);
    if (queue.isEmpty) return;
    try {
      var count = 0;
      for (final entry in queue) {
        if (entry.isText && entry.text != null) {
          rust.sendClipboardText(text: entry.text!);
          count += 1;
        } else if (entry.uri != null) {
          await _sendContentUri(
            entry.uri!,
            entry.name ?? 'shared-file',
            entry.mime ?? 'application/octet-stream',
          );
          count += 1;
        }
      }
      if (mounted) {
        setState(() {
          _pendingShares = const [];
          _shareNotice = 'Sent $count shared item(s) to PC.';
          _shareError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _shareError = '$e');
    }
  }

  Future<void> _toggleOrientation(bool toLandscape) async {
    if (toLandscape) {
      // Keep landscape pinned while active so phones with system Auto-rotate OFF
      // do not snap back to portrait after rotating.
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  Widget _buildFocusController(TouchDeckPalette p, ActiveController ctl) {
    final activeScreen = KeyedSubtree(
      key: ValueKey(ctl),
      child: switch (ctl) {
        ActiveController.tablet => TabletScreen(
          pcName: _pairedPc?.pcName ?? 'PC',
          palette: p,
          settings: widget.settings,
          onSettingsChanged: widget.onSettingsChanged,
          rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
          onBackToHome: _exitControllerToHub,
          onToggleOrientation: _toggleOrientation,
          onOpenProbe: () {
            _zeroPen();
            setState(() {
              _activeController = null;
              _showPenProbe = true;
            });
          },
        ),
        ActiveController.presentation => PresentationScreen(
          pcName: _pairedPc?.pcName ?? 'PC',
          palette: p,
          rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
          haptics: widget.settings.haptics,
          onBackToHome: _exitControllerToHub,
          onToggleOrientation: _toggleOrientation,
        ),
        ActiveController.gamepad => GamepadScreen(
          pcName: _pairedPc?.pcName ?? 'PC',
          palette: p,
          rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
          haptics: widget.settings.haptics,
          rumbleLarge: _rumbleLarge,
          rumbleSmall: _rumbleSmall,
          onBackToHome: _exitControllerToHub,
          onOpenTabs: () => _showTabPickerSheet(p),
          onToggleOrientation: _toggleOrientation,
        ),
        ActiveController.blender => BlenderScreen(
          pcName: _pairedPc?.pcName ?? 'PC',
          palette: p,
          state: _blenderState,
          rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
          haptics: widget.settings.haptics,
          onBackToHome: _exitControllerToHub,
          onSwitchToTrackpad: _openTrackpad,
          onToggleOrientation: _toggleOrientation,
        ),
        ActiveController.decks => DeckScreen(
          pcName: _pairedPc?.pcName ?? 'PC',
          palette: p,
          bundle: _deckBundle,
          activeDeckId: _activeDeckId,
          activeApp: _activeApp,
          rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
          haptics: widget.settings.haptics,
          onBackToHome: _exitControllerToHub,
          onSwitchToTrackpad: _openTrackpad,
          onToggleOrientation: _toggleOrientation,
        ),
        ActiveController.trackpad => TrackpadScreen(
          pcName: _pairedPc?.pcName ?? 'PC',
          pcFpShort: _pairedPc?.pcFpShort ?? '',
          palette: p,
          settings: widget.settings,
          metrics: _metrics,
          nativeProbe: _nativeProbe,
          onSettingsChanged: widget.onSettingsChanged,
          onDisconnect: _exitControllerToHub,
          onResetProbes: _resetProbes,
          onToggleOrientation: _toggleOrientation,
          onOpenDecks: _openDecks,
        ),
      },
    );

    final reduced = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitControllerToHub();
      },
      child: AnimatedSwitcher(
        duration: reduced ? Duration.zero : TouchDeckMetrics.transitionDuration,
        switchInCurve: TouchDeckMetrics.motionCurve,
        switchOutCurve: TouchDeckMetrics.motionCurve,
        child: activeScreen,
      ),
    );
  }

  Widget _buildHubShell(TouchDeckPalette p) {
    final rttUs = _metrics?.rttMedianUs.toInt() ?? 0;
    final tabView = KeyedSubtree(
      key: ValueKey(_hubTab),
      child: switch (_hubTab) {
        HubTab.home => HubHomeTab(
          palette: p,
          settings: widget.settings,
          pairedPc: _pairedPc,
          connected: _connected,
          connecting: _connecting,
          mdnsAddr: _mdnsAddr,
          rttMedianUs: rttUs,
          blenderState: _blenderState,
          error: _error,
          initError: widget.initError,
          showManual: _showManual,
          manualAddrController: _manualAddrController,
          onScanQr: _scanQrAndPair,
          onPasteQr: _pasteAndPair,
          onConnect: () => _connectPaired(),
          onDisconnect: () => _disconnect(),
          onLaunchController: _launchController,
          onOpenDoctor: () =>
              _openConnectionDoctor(canRetry: _pairedPc != null),
          onToggleManual: () => setState(() => _showManual = !_showManual),
          onGoToTab: (t) => setState(() => _hubTab = t),
        ),
        HubTab.controllers => HubControllersTab(
          palette: p,
          connected: _connected,
          rttMedianUs: rttUs,
          paired: _pairedPc != null,
          haptics: widget.settings.haptics,
          blenderState: _blenderState,
          onLaunch: _launchController,
          onOpenPenProbe: () => setState(() => _showPenProbe = true),
          onOpenDoctor: () =>
              _openConnectionDoctor(canRetry: _pairedPc != null),
        ),
        HubTab.share => ShareScreen(
          palette: p,
          connected: _connected,
          pcName: _pairedPc?.pcName ?? 'PC',
          rttMedianUs: rttUs,
          haptics: widget.settings.haptics,
          snapshot: _shareSnapshot,
          pendingShares: _pendingShares,
          notice: _shareNotice,
          error: _shareError,
          onOpenDoctor: () =>
              _openConnectionDoctor(canRetry: _pairedPc != null),
          onSendClipboard: _sendPhoneClipboard,
          onPullClipboard: _pullPcClipboard,
          onPickFiles: _pickAndSendFiles,
          onSendPendingShares: _sendAllPendingShares,
          onClearPendingShares: () => setState(() => _pendingShares = const []),
          onRespondOffer: (id, accepted) {
            try {
              rust.respondFileOffer(transferId: id, accepted: accepted);
            } catch (e) {
              setState(() => _shareError = '$e');
            }
          },
          onCancelTransfer: (id) => rust.cancelTransfer(transferId: id),
          onToggleAutoAccept: (enabled) =>
              rust.setTransferAutoAccept(enabled: enabled),
          onGoHome: () => setState(() => _hubTab = HubTab.home),
        ),
        HubTab.settings => HubSettingsTab(
          palette: p,
          settings: widget.settings,
          pairedPc: _pairedPc,
          connected: _connected,
          rttMedianUs: rttUs,
          onSettingsChanged: widget.onSettingsChanged,
          onOpenDoctor: () =>
              _openConnectionDoctor(canRetry: _pairedPc != null),
          onForgetPc: _forgetPc,
        ),
      },
    );

    final reduced = MediaQuery.disableAnimationsOf(context);
    final switchedTab = AnimatedSwitcher(
      duration: reduced ? Duration.zero : TouchDeckMetrics.transitionDuration,
      switchInCurve: TouchDeckMetrics.motionCurve,
      switchOutCurve: TouchDeckMetrics.motionCurve,
      child: tabView,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final nav = AppShellNavBar(
          current: _hubTab,
          palette: p,
          isLandscape: isLandscape,
          connected: _connected,
          haptics: widget.settings.haptics,
          onSelect: (t) => setState(() => _hubTab = t),
        );
        if (isLandscape) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              nav,
              Expanded(child: switchedTab),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: switchedTab),
            nav,
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette;
    Widget body;
    if (_loading) {
      body = Center(child: CircularProgressIndicator(color: p.signal));
    } else if (_pairingInFlight) {
      body = _buildWaitingScreen(p);
    } else if (_showPenProbe) {
      body = PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _showPenProbe = false);
        },
        child: PenProbeScreen(
          palette: p,
          haptics: widget.settings.haptics,
          onBack: () => setState(() => _showPenProbe = false),
        ),
      );
    } else if (_connected && _activeController != null) {
      body = _buildFocusController(p, _activeController!);
    } else {
      body = _buildHubShell(p);
    }

    return Scaffold(
      backgroundColor: p.bg,
      // Avoid resizing the trackpad canvas underneath modal keyboard sheets.
      resizeToAvoidBottomInset: !(_connected && _activeController != null),
      body: SafeArea(child: body),
    );
  }

  Future<void> _openConnectionDoctor({bool canRetry = true}) async {
    final net = await fetchPhoneNetworkInfo(_platform);
    final targetAddr =
        _showManual && _manualAddrController.text.trim().isNotEmpty
        ? _manualAddrController.text.trim()
        : (_mdnsAddr ?? _pairedPc?.lastAddr);
    final report = diagnosePhoneConnection(
      net: net,
      targetAddr: targetAddr,
      foundViaMdns: _mdnsAddr != null,
      lastError: _error,
    );
    if (!mounted) return;
    await showConnectionDoctorSheet(
      context: context,
      palette: _palette,
      report: report,
      onRetry: canRetry && _pairedPc != null ? _connectPaired : null,
    );
  }

  Widget _buildWaitingScreen(TouchDeckPalette p) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 48).clamp(0.0, 4000.0),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: CircularProgressIndicator(color: p.signal)),
              const SizedBox(height: 22),
              Text(
                'Waiting for approval on PC…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: p.displayFont,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 18,
                ),
                decoration: TdDecor.well(p, radius: p.panelRadius),
                child: Text(
                  _sasCode ?? 'Checking code…',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 4,
                    fontFamily: p.monoFont,
                    color: p.signalText,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Confirm this 6-digit code matches your PC screen before clicking Allow.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 13.5,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 28),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: () => _disconnect(),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
