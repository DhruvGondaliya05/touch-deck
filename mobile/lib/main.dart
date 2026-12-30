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
import 'src/rust/api.dart' as rust;
import 'src/rust/frb_generated.dart';
import 'ui/blender_screen.dart';
import 'ui/brand_mark.dart';
import 'ui/controller_nav.dart';
import 'ui/deck_screen.dart';
import 'ui/gamepad_screen.dart';
import 'ui/sheets.dart';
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
  bool _showDecks = false;
  bool _showBlender = false;
  bool _showGamepad = false;
  bool _showManual = false;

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
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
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
      _startPolling();
      if (!mounted) return;
      setState(() {
        _pairingInFlight = false;
        _sasCode = null;
        _pairedPc = record;
        _manualAddrController.text = record.lastAddr;
        _connected = true;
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

  Future<void> _connectPaired({
    bool openDecks = false,
    bool openBlender = false,
    bool openGamepad = false,
  }) async {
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
      _startPolling();
      if (!mounted) return;
      setState(() {
        _pairedPc = updated;
        _manualAddrController.text = updated.lastAddr;
        _connecting = false;
        _connected = true;
        _showDecks = openDecks;
        _showBlender = openBlender;
        _showGamepad = openGamepad;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _connected = false;
        _error = e.toString();
      });
    }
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
      _showDecks = false;
      _showBlender = false;
      _showGamepad = false;
      _rumbleLarge = 0;
      _rumbleSmall = 0;
      _pairingInFlight = false;
      _sasCode = null;
      _metrics = null;
      _error = reason;
    });
    if (_pairedPc != null) _startMdns();
  }

  Future<void> _openDecks() async {
    if (mounted) {
      setState(() {
        _showDecks = true;
        _showBlender = false;
        _showGamepad = false;
      });
    }
  }

  Future<void> _openBlender() async {
    if (mounted) {
      setState(() {
        _showDecks = false;
        _showBlender = true;
        _showGamepad = false;
      });
    }
  }

  Future<void> _openGamepad() async {
    if (mounted) {
      setState(() {
        _showDecks = false;
        _showBlender = false;
        _showGamepad = true;
      });
    }
  }

  Future<void> _openTrackpad() async {
    if (mounted) {
      setState(() {
        _showDecks = false;
        _showBlender = false;
        _showGamepad = false;
      });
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
                Icons.touch_app_outlined,
                'Trackpad',
                _openTrackpad,
              ),
              const SizedBox(width: 8),
              _tabPickTile(
                ctx,
                p,
                Icons.grid_view_rounded,
                'Decks',
                _openDecks,
              ),
              const SizedBox(width: 8),
              _tabPickTile(
                ctx,
                p,
                Icons.view_in_ar_rounded,
                'Blender',
                _openBlender,
              ),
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
      });
    });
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

  void _openSettings() {
    showSettingsSheet(
      context: context,
      initial: widget.settings,
      onChanged: widget.onSettingsChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette;
    Widget body;
    if (_loading) {
      body = Center(child: CircularProgressIndicator(color: p.signal));
    } else if (_connected) {
      final currentTab = _showGamepad
          ? ControllerTab.gamepad
          : (_showBlender
                ? ControllerTab.blender
                : (_showDecks ? ControllerTab.decks : ControllerTab.trackpad));

      final Widget activeScreen = KeyedSubtree(
        key: ValueKey(currentTab),
        child: _showGamepad
            ? GamepadScreen(
                pcName: _pairedPc?.pcName ?? 'PC',
                palette: p,
                rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
                haptics: widget.settings.haptics,
                rumbleLarge: _rumbleLarge,
                rumbleSmall: _rumbleSmall,
                onBackToHome: () => _disconnect(),
                onOpenTabs: () => _showTabPickerSheet(p),
                onToggleOrientation: _toggleOrientation,
              )
            : (_showBlender
                  ? BlenderScreen(
                      pcName: _pairedPc?.pcName ?? 'PC',
                      palette: p,
                      state: _blenderState,
                      rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
                      haptics: widget.settings.haptics,
                      onBackToHome: () => _disconnect(),
                      onSwitchToTrackpad: _openTrackpad,
                      onToggleOrientation: _toggleOrientation,
                    )
                  : (_showDecks
                        ? DeckScreen(
                            pcName: _pairedPc?.pcName ?? 'PC',
                            palette: p,
                            bundle: _deckBundle,
                            activeDeckId: _activeDeckId,
                            activeApp: _activeApp,
                            rttMedianUs: _metrics?.rttMedianUs.toInt() ?? 0,
                            haptics: widget.settings.haptics,
                            onBackToHome: () => _disconnect(),
                            onSwitchToTrackpad: _openTrackpad,
                            onToggleOrientation: _toggleOrientation,
                          )
                        : TrackpadScreen(
                            pcName: _pairedPc?.pcName ?? 'PC',
                            pcFpShort: _pairedPc?.pcFpShort ?? '',
                            palette: p,
                            settings: widget.settings,
                            metrics: _metrics,
                            nativeProbe: _nativeProbe,
                            onSettingsChanged: widget.onSettingsChanged,
                            onDisconnect: () => _disconnect(),
                            onResetProbes: _resetProbes,
                            onToggleOrientation: _toggleOrientation,
                          ))),
      );

      final reduced = MediaQuery.disableAnimationsOf(context);
      final switchedScreen = AnimatedSwitcher(
        duration: reduced ? Duration.zero : TouchDeckMetrics.transitionDuration,
        switchInCurve: TouchDeckMetrics.motionCurve,
        switchOutCurve: TouchDeckMetrics.motionCurve,
        child: activeScreen,
      );

      body = LayoutBuilder(
        builder: (context, constraints) {
          final isLandscape = constraints.maxWidth > constraints.maxHeight;
          // Owner approved full-width Gamepad in Landscape with compact "Tabs" pill.
          if (_showGamepad && isLandscape) {
            return switchedScreen;
          }
          final nav = ControllerNavBar(
            current: currentTab,
            palette: p,
            isLandscape: isLandscape,
            blenderConnected: _blenderState.connected,
            haptics: widget.settings.haptics,
            onSelect: (tab) {
              // Immediately zero gamepad if leaving Gamepad during crossfade.
              if (_showGamepad && tab != ControllerTab.gamepad) {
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
              }
              if (tab == ControllerTab.trackpad) _openTrackpad();
              if (tab == ControllerTab.decks) _openDecks();
              if (tab == ControllerTab.blender) _openBlender();
              if (tab == ControllerTab.gamepad) _openGamepad();
            },
          );
          if (isLandscape) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                nav,
                Expanded(child: switchedScreen),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: switchedScreen),
              nav,
            ],
          );
        },
      );
    } else if (_pairingInFlight) {
      body = _buildWaitingScreen(p);
    } else if (_pairedPc != null) {
      body = _buildPairedHomeScreen(p, _pairedPc!);
    } else {
      body = _buildUnpairedScreen(p);
    }

    return Scaffold(
      backgroundColor: p.bg,
      // Avoid resizing the trackpad canvas underneath modal keyboard sheets.
      resizeToAvoidBottomInset: !_connected,
      body: SafeArea(child: body),
    );
  }

  Widget _buildTopBar(TouchDeckPalette p) {
    return Row(
      children: [
        TouchDeckBrandMark(palette: p, size: 20),
        const SizedBox(width: 9),
        Text(
          'Touch Deck',
          style: TextStyle(
            fontFamily: p.displayFont,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const Spacer(),
        TdKeyCap(
          palette: p,
          radius: 999,
          haptics: widget.settings.haptics,
          onTap: _openSettings,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: p.signal,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'Themes',
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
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

  Widget _buildErrorBanner(TouchDeckPalette p) {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.well,
          borderRadius: BorderRadius.circular(p.controlRadius),
          border: Border.all(color: p.danger),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _error!,
              style: TextStyle(color: p.danger, fontFamily: p.bodyFont),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: const Size(48, 36),
                ),
                onPressed: () =>
                    _openConnectionDoctor(canRetry: _pairedPc != null),
                icon: Icon(
                  Icons.troubleshoot_rounded,
                  size: 17,
                  color: p.signalText,
                ),
                label: Text(
                  'Run Connection Doctor',
                  style: TextStyle(
                    color: p.signalText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnpairedScreen(TouchDeckPalette p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Pair your PC',
              style: TextStyle(
                fontFamily: p.displayFont,
                fontSize: isLandscape ? 26 : 30,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'On your Windows PC, open Touch Deck and click “Show pairing QR code”. Each code expires in 2 minutes and works once.',
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 14.5,
                color: p.textSecondary,
                height: 1.45,
              ),
            ),
            _buildErrorBanner(p),
          ],
        );
        final actions = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TdSignalButton(
              palette: p,
              label: 'Scan QR Code',
              icon: Icons.qr_code_scanner_rounded,
              height: 54,
              onPressed: widget.initError != null ? null : _scanQrAndPair,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: OutlinedButton(
                onPressed: widget.initError != null ? null : _pasteAndPair,
                child: const Text('Paste pairing text (fallback)'),
              ),
            ),
          ],
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 40).clamp(0.0, 4000.0),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopBar(p),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: isLandscape
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(flex: 6, child: heading),
                            const SizedBox(width: 24),
                            Expanded(flex: 5, child: actions),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            heading,
                            const SizedBox(height: 24),
                            actions,
                          ],
                        ),
                ),
                const SizedBox.shrink(),
              ],
            ),
          ),
        );
      },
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

  Widget _buildPairedHomeScreen(TouchDeckPalette p, PairedPcRecord pc) {
    final foundViaMdns = _mdnsAddr != null;
    final addrLine = foundViaMdns
        ? 'Found on Wi-Fi · $_mdnsAddr'
        : 'Saved address · ${pc.lastAddr}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final pcCard = Container(
          padding: const EdgeInsets.all(20),
          decoration: TdDecor.surfaceCard(p, radius: p.panelRadius),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pc.pcName,
                          style: TextStyle(
                            fontFamily: p.displayFont,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            color: p.textPrimary,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: foundViaMdns ? p.ok : p.textSecondary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                addrLine,
                                maxLines: 2,
                                style: TextStyle(
                                  fontFamily: p.bodyFont,
                                  fontSize: 12.5,
                                  color: foundViaMdns ? p.ok : p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        foundViaMdns ? 'Ready' : 'Saved',
                        style: TextStyle(
                          fontFamily: p.monoFont,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: foundViaMdns ? p.ok : p.textSecondary,
                        ),
                      ),
                      Text(
                        pc.pcFpShort,
                        style: TextStyle(
                          fontFamily: p.monoFont,
                          fontSize: 11,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TdLinkRail(
                palette: p,
                label: foundViaMdns ? 'Local Wi-Fi' : 'Last IP',
                connected: foundViaMdns,
              ),
              if (_showManual) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _manualAddrController,
                  keyboardType: TextInputType.url,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontFamily: p.monoFont,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Manual PC Address',
                    hintText: '192.168.29.150:47830',
                    filled: true,
                    fillColor: p.well,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(p.controlRadius),
                    ),
                  ),
                ),
              ],
              _buildErrorBanner(p),
              const SizedBox(height: 18),
              TdSignalButton(
                palette: p,
                label: _connecting ? 'Connecting…' : 'Connect to ${pc.pcName}',
                loading: _connecting,
                height: 52,
                onPressed: _connecting ? null : _connectPaired,
              ),
            ],
          ),
        );

        final secondary = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _ModeRow(
              icon: Icons.touch_app_outlined,
              title: 'Trackpad & Keyboard',
              subtitle: 'Move, scroll, pinch, Unicode typing & media',
              palette: p,
              onTap: _connecting ? null : _connectPaired,
            ),
            const SizedBox(height: 10),
            _ModeRow(
              icon: Icons.grid_view_rounded,
              title: 'Custom Decks',
              subtitle:
                  'Portrait or landscape buttons, dials, sliders & auto-switch',
              palette: p,
              onTap: _connecting ? null : () => _connectPaired(openDecks: true),
            ),
            const SizedBox(height: 10),
            _ModeRow(
              icon: Icons.view_in_ar_rounded,
              title: 'Blender 5.2 Control',
              subtitle: _blenderState.connected
                  ? 'Connected · ${_blenderState.mode} · Live 3D API'
                  : 'Direct viewport orbit, sculpt dials, transforms & undo',
              palette: p,
              onTap: _connecting
                  ? null
                  : () => _connectPaired(openBlender: true),
            ),
            const SizedBox(height: 10),
            _ModeRow(
              icon: Icons.sports_esports_rounded,
              title: 'Gamepad & Tilt Steering',
              subtitle: 'Xbox 360 layout, rumble & tilt sensor',
              palette: p,
              onTap: _connecting
                  ? null
                  : () => _connectPaired(openGamepad: true),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: TdDecor.well(p, radius: p.panelRadius),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: p.warn,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Firewall tip for Public Wi-Fi',
                        style: TextStyle(
                          fontFamily: p.bodyFont,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.warn,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Windows blocks local connections on “Public” networks by default. Allow Touch Deck UDP port 47830 on your home Wi-Fi if connecting times out.',
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 12.5,
                      color: p.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => _openConnectionDoctor(canRetry: true),
              child: Text(
                'Run Connection Doctor',
                style: TextStyle(color: p.signalText),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _showManual = !_showManual),
              child: Text(
                _showManual
                    ? 'Use automatic discovery'
                    : 'Enter IP address manually',
                style: TextStyle(color: p.signalText),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 48,
              child: OutlinedButton(
                onPressed: _forgetPc,
                child: const Text('Pair a different PC with QR'),
              ),
            ),
          ],
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTopBar(p),
              const SizedBox(height: 16),
              if (isLandscape)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: pcCard),
                    const SizedBox(width: 16),
                    Expanded(child: secondary),
                  ],
                )
              else ...[
                pcCard,
                const SizedBox(height: 14),
                secondary,
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ModeRow extends StatelessWidget {
  const _ModeRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.palette,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final TouchDeckPalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return TdKeyCap(
      palette: palette,
      radius: palette.controlRadius,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: TdDecor.well(
              palette,
              circle: palette.buttonRadius > 50,
              radius: palette.controlRadius,
            ),
            child: Icon(icon, size: 20, color: palette.signalText),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: palette.bodyFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: palette.bodyFont,
                    fontSize: 12.5,
                    color: palette.textSecondary,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: palette.textSecondary,
            size: 20,
          ),
        ],
      ),
    );
  }
}
