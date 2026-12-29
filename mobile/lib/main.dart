import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pairing_store.dart';
import 'qr_scanner_screen.dart';
import 'src/rust/api.dart' as rust;
import 'src/rust/frb_generated.dart';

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

class TouchDeckApp extends StatelessWidget {
  const TouchDeckApp({super.key, this.initError});

  final String? initError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Touch Deck',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: TouchDeckHome(initError: initError),
    );
  }
}

class TouchDeckHome extends StatefulWidget {
  const TouchDeckHome({super.key, this.initError});

  final String? initError;

  @override
  State<TouchDeckHome> createState() => _TouchDeckHomeState();
}

class _TouchDeckHomeState extends State<TouchDeckHome>
    with WidgetsBindingObserver {
  static const _platform = MethodChannel('touch_deck/platform');
  final _store = PairingStore();
  final _manualAddrController = TextEditingController();

  bool _loading = true;
  bool _pairingInFlight = false;
  bool _connecting = false;
  bool _connected = false;
  bool _showManual = false;

  String _phoneName = 'Android Phone';
  String? _identityBlob;
  PairedPcRecord? _pairedPc;
  String? _mdnsAddr;
  String? _sasCode;
  String? _error;
  double _sensitivity = 1.5;

  // Active gesture running-total state.
  int _epoch = 1;
  int _seq = 0;
  double _accumX = 0;
  double _accumY = 0;
  int _lastSentDx = 0;
  int _lastSentDy = 0;
  int? _activePointer;
  DateTime? _downTime;
  Offset? _downPos;

  // Touch-timing & batching probes.
  int? _lastFlutterMoveUs;
  final List<int> _flutterIntervalsUs = [];
  Map<String, num> _nativeProbe = const {};
  rust.MetricsSnapshot? _metrics;
  Timer? _pollTimer;
  Timer? _sasTimer;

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
    if (!mounted) return;
    setState(() {
      _phoneName = name;
      _identityBlob = blob;
      _pairedPc = pc;
      if (pc != null) {
        _manualAddrController.text = pc.lastAddr;
      }
      _loading = false;
    });
    if (pc != null) {
      _startMdns();
    }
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
    if (_connected) {
      rust.disconnectSession();
    }
    _releaseDeviceLocks();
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
    _flutterIntervalsUs.clear();
    _lastFlutterMoveUs = null;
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
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste pairing text'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: '{"v":1,...}',
            border: OutlineInputBorder(),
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

  Future<void> _connectPaired() async {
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
    if (widget.initError == null) {
      rust.disconnectSession();
    }
    _releaseDeviceLocks();
    _activePointer = null;
    if (!mounted) return;
    setState(() {
      _connected = false;
      _pairingInFlight = false;
      _sasCode = null;
      _metrics = null;
      _error = reason;
    });
    if (_pairedPc != null) {
      _startMdns();
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
      final snap = rust.getMetrics();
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
      setState(() {
        _metrics = snap;
        _nativeProbe = nativeStats;
      });
    });
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_activePointer != null) return;
    _activePointer = e.pointer;
    _downTime = DateTime.now();
    _downPos = e.position;
    _seq = 0;
    _accumX = 0;
    _accumY = 0;
    _lastSentDx = 0;
    _lastSentDy = 0;
    _lastFlutterMoveUs = e.timeStamp.inMicroseconds;
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;

    final nowUs = e.timeStamp.inMicroseconds;
    if (_lastFlutterMoveUs != null) {
      final dt = nowUs - _lastFlutterMoveUs!;
      if (dt >= 0 && dt < 250000) {
        _flutterIntervalsUs.add(dt);
        if (_flutterIntervalsUs.length > 256) {
          _flutterIntervalsUs.removeAt(0);
        }
      }
    }
    _lastFlutterMoveUs = nowUs;

    _accumX += e.delta.dx * _sensitivity;
    _accumY += e.delta.dy * _sensitivity;
    final totalDx = _accumX.round();
    final totalDy = _accumY.round();
    if (totalDx != _lastSentDx || totalDy != _lastSentDy) {
      _seq += 1;
      _lastSentDx = totalDx;
      _lastSentDy = totalDy;
      rust.sendPointerMove(
        epoch: _epoch,
        seq: _seq,
        totalDx: totalDx,
        totalDy: totalDy,
      );
    }
  }

  void _finishGesture({required bool allowTap}) {
    if (_activePointer == null) return;
    final totalDx = _accumX.round();
    final totalDy = _accumY.round();
    _seq += 1;
    rust.sendPointerEnd(
      epoch: _epoch,
      seq: _seq,
      totalDx: totalDx,
      totalDy: totalDy,
    );

    if (allowTap && _downTime != null && _downPos != null) {
      final elapsed = DateTime.now().difference(_downTime!).inMilliseconds;
      final moved = (_accumX.abs() + _accumY.abs()) / _sensitivity;
      if (elapsed < 220 && moved < 12) {
        rust.sendMouseButton(right: false, down: true);
        rust.sendMouseButton(right: false, down: false);
      }
    }

    _epoch += 1;
    _seq = 0;
    _activePointer = null;
    _lastFlutterMoveUs = null;
  }

  String _fmtMs(int us) =>
      us == 0 ? '—' : '${(us / 1000.0).toStringAsFixed(1)} ms';

  String _flutterIntervalSummary() {
    if (_flutterIntervalsUs.isEmpty) return 'Move finger on pad';
    final sorted = List<int>.from(_flutterIntervalsUs)..sort();
    final minUs = sorted.first;
    final medUs = sorted[sorted.length ~/ 2];
    final p95Us = sorted[((sorted.length - 1) * 95) ~/ 100];
    return '${_fmtMs(minUs)} / ${_fmtMs(medUs)} / ${_fmtMs(p95Us)}';
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_connected) {
      body = _buildPadScreen();
    } else if (_pairingInFlight) {
      body = _buildWaitingScreen();
    } else if (_pairedPc != null) {
      body = _buildPairedHomeScreen(_pairedPc!);
    } else {
      body = _buildUnpairedScreen();
    }
    return Scaffold(body: SafeArea(child: body));
  }

  Widget _buildErrorBanner() {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF472121),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
      ),
    );
  }

  Widget _buildUnpairedScreen() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Touch Deck',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              const Text(
                'Pair this phone with your Windows PC using a one-time QR code.',
                style: TextStyle(fontSize: 15, color: Colors.white70),
              ),
              _buildErrorBanner(),
              const SizedBox(height: 24),
              SizedBox(
                height: 54,
                child: FilledButton.icon(
                  onPressed: widget.initError != null ? null : _scanQrAndPair,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan QR Code'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: widget.initError != null ? null : _pasteAndPair,
                  child: const Text('Paste pairing text (fallback)'),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'On your PC, click "Add device" in Touch Deck to display the QR code (valid for 2 minutes, one use only).',
                style: TextStyle(fontSize: 13, color: Colors.white60),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingScreen() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 20),
            const Text(
              'Waiting for approval on your PC…',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              _sasCode ?? 'Checking code…',
              style: const TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
                fontFamily: 'monospace',
                color: Color(0xFFF4D06F),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Confirm this 6-digit code matches the PC screen, then click Allow on your PC.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.white70),
            ),
            const SizedBox(height: 24),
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
    );
  }

  Widget _buildPairedHomeScreen(PairedPcRecord pc) {
    final addrSource = _mdnsAddr != null
        ? 'Found on Wi-Fi: $_mdnsAddr'
        : 'Saved address: ${pc.lastAddr}';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Touch Deck',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF191C20),
                  border: Border.all(color: const Color(0xFF2A3037)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pc.pcName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pinned key: ${pc.pcFpShort}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      addrSource,
                      style: TextStyle(
                        fontSize: 13,
                        color: _mdnsAddr != null
                            ? const Color(0xFF6EE7B7)
                            : Colors.white60,
                      ),
                    ),
                  ],
                ),
              ),
              if (_showManual) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _manualAddrController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Manual PC Address (fallback)',
                    hintText: '192.168.29.150:47830',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              _buildErrorBanner(),
              const SizedBox(height: 20),
              SizedBox(
                height: 54,
                child: FilledButton(
                  onPressed: _connecting ? null : _connectPaired,
                  child: Text(_connecting ? 'Connecting…' : 'Connect'),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => setState(() => _showManual = !_showManual),
                child: Text(
                  _showManual
                      ? 'Use automatic discovery'
                      : 'Enter IP address manually',
                ),
              ),
              const Divider(height: 28),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: _forgetPc,
                  child: const Text('Forget PC / Pair a new device'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPadScreen() {
    final m = _metrics;
    final nativeMoves = (_nativeProbe['moveEvents'] ?? 0).toInt();
    final nativeBatched = (_nativeProbe['batchedEvents'] ?? 0).toInt();
    final nativeHist = (_nativeProbe['historicalPoints'] ?? 0).toInt();
    final nativeMin = (_nativeProbe['minIntervalMs'] ?? 0).toInt();
    final nativeAvg = (_nativeProbe['avgIntervalMs'] ?? 0).toDouble();
    final nativeMax = (_nativeProbe['maxIntervalMs'] ?? 0).toInt();

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Connected • ${_pairedPc?.pcName ?? "PC"}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6EE7B7),
                      ),
                    ),
                    Text(
                      'Pinned mTLS: ${_pairedPc?.pcFpShort ?? ""}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: () => _disconnect(),
                  child: const Text('Disconnect'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: (_) => _finishGesture(allowTap: true),
              onPointerCancel: (_) => _finishGesture(allowTap: false),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF191C20),
                  border: Border.all(color: const Color(0xFF333B44)),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'Slide finger here to move PC cursor\nTap to left-click',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: Colors.white54),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('Speed', style: TextStyle(fontSize: 13)),
              Expanded(
                child: Slider(
                  value: _sensitivity,
                  min: 0.5,
                  max: 4.0,
                  divisions: 14,
                  label: '${_sensitivity.toStringAsFixed(2)}x',
                  onChanged: (v) => setState(() => _sensitivity = v),
                ),
              ),
              SizedBox(
                height: 48,
                child: TextButton(
                  onPressed: _resetProbes,
                  child: const Text('Reset'),
                ),
              ),
              SizedBox(
                height: 48,
                child: FilledButton.tonal(
                  onPressed: () {
                    rust.sendMouseButton(right: false, down: true);
                    rust.sendMouseButton(right: false, down: false);
                  },
                  child: const Text('Click'),
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF15181C),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF262B31)),
            ),
            child: DefaultTextStyle(
              style: const TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: Colors.white,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m == null || m.pingCount == 0
                        ? 'RTT (min/med/p95/max): waiting for pings...'
                        : 'RTT: ${_fmtMs(m.rttMinUs)} / ${_fmtMs(m.rttMedianUs)} / ${_fmtMs(m.rttP95Us)} / ${_fmtMs(m.rttMaxUs)} (n=${m.pingCount})',
                  ),
                  Text(
                    m == null || !m.hasOneWay
                        ? 'Est. one-way: waiting...'
                        : 'Est. one-way: ${_fmtMs(m.oneWayEstUs)} ± ${_fmtMs(m.oneWayUncertaintyUs)} (asymmetry bound)',
                  ),
                  Text('Packets sent: ${m?.packetsSent ?? 0}'),
                  Text(
                    'Flutter touch gap (min/med/p95): ${_flutterIntervalSummary()}',
                  ),
                  Text(
                    'Android MotionEvent: moves=$nativeMoves batched=$nativeBatched hist=$nativeHist gap=$nativeMin/${nativeAvg.toStringAsFixed(1)}/${nativeMax}ms',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
