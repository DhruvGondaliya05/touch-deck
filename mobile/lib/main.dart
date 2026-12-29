import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
      home: ExperimentPage(initError: initError),
    );
  }
}

class ExperimentPage extends StatefulWidget {
  const ExperimentPage({super.key, this.initError});

  final String? initError;

  @override
  State<ExperimentPage> createState() => _ExperimentPageState();
}

class _ExperimentPageState extends State<ExperimentPage>
    with WidgetsBindingObserver {
  static const _platform = MethodChannel('touch_deck/platform');

  final _addrController = TextEditingController(text: '192.168.29.150:');
  final _codeController = TextEditingController();

  bool _connecting = false;
  bool _connected = false;
  String _fpPrefix = '';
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

  // Flutter PointerMove inter-arrival timing probe (microseconds).
  int? _lastFlutterMoveUs;
  final List<int> _flutterIntervalsUs = [];

  // Native MotionEvent batching stats polled from MainActivity.kt.
  Map<String, num> _nativeProbe = const {};
  rust.MetricsSnapshot? _metrics;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _error = widget.initError;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_connected) {
        _disconnect(reason: 'Disconnected when app left the screen.');
      } else {
        _releaseDeviceLocks();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    if (_connected) {
      rust.disconnectExperiment();
    }
    _releaseDeviceLocks();
    _addrController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _acquireDeviceLocks() async {
    try {
      await _platform.invokeMethod<void>('acquireWifiLock');
      await _platform.invokeMethod<void>('setKeepScreenOn', {'enabled': true});
    } on MissingPluginException {
      // Ignored in desktop widget tests.
    }
  }

  Future<void> _releaseDeviceLocks() async {
    try {
      await _platform.invokeMethod<void>('releaseWifiLock');
      await _platform.invokeMethod<void>('setKeepScreenOn', {'enabled': false});
    } on MissingPluginException {
      // Ignored in desktop widget tests.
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
    if (mounted) {
      setState(() => _nativeProbe = const {});
    }
  }

  Future<void> _connect() async {
    if (widget.initError != null) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final info = await rust.connectExperiment(
        addr: _addrController.text.trim(),
        secretCode: _codeController.text.trim(),
      );
      await _acquireDeviceLocks();
      await _resetProbes();
      _startPolling();
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _connected = true;
        _fpPrefix = info.fpPrefix;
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

  void _disconnect({String? reason}) {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (widget.initError == null) {
      rust.disconnectExperiment();
    }
    _releaseDeviceLocks();
    _activePointer = null;
    if (!mounted) return;
    setState(() {
      _connected = false;
      _metrics = null;
      _fpPrefix = '';
      _error = reason;
    });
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
    return Scaffold(
      body: SafeArea(
        child: _connected ? _buildPadScreen() : _buildConnectScreen(),
      ),
    );
  }

  Widget _buildConnectScreen() {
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
                'Milestone 1 — Latency experiment',
                style: TextStyle(fontSize: 15, color: Colors.white70),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _addrController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'PC Address (from PC window)',
                  hintText: '192.168.29.150:54321',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _codeController,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Secret code (8 characters)',
                  hintText: 'ABCD-2345',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF472121),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFCA5A5)),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _connecting ? null : _connect,
                  child: Text(_connecting ? 'Connecting…' : 'Connect'),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Start the experiment on your Windows PC first and connect both devices to the same 5 GHz Wi-Fi.',
                style: TextStyle(fontSize: 13, color: Colors.white60),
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
                    const Text(
                      'Connected',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6EE7B7),
                      ),
                    ),
                    Text(
                      'Verify matches PC: $_fpPrefix',
                      style: const TextStyle(
                        fontSize: 13,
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
                  child: const Text('Reset probe'),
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
