package com.touchdeck.touch_deck_mobile

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import android.view.MotionEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "touch_deck/platform"
    private var wifiLock: WifiManager.WifiLock? = null

    // Read-only MotionEvent batching probe (measures whether Android delivers
    // historical batched touch points while moving a finger).
    private var moveEvents: Long = 0
    private var batchedEvents: Long = 0
    private var historicalPoints: Long = 0
    private var lastMoveTimeMs: Long = -1
    private var minIntervalMs: Long = Long.MAX_VALUE
    private var maxIntervalMs: Long = 0
    private var sumIntervalMs: Long = 0
    private var intervalCount: Long = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquireWifiLock" -> {
                        acquireLowLatencyWifiLock()
                        result.success(null)
                    }
                    "releaseWifiLock" -> {
                        releaseLowLatencyWifiLock()
                        result.success(null)
                    }
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(null)
                    }
                    "resetTouchProbe" -> {
                        resetTouchProbe()
                        result.success(null)
                    }
                    "getTouchProbeStats" -> {
                        val avgMs = if (intervalCount > 0) {
                            sumIntervalMs.toDouble() / intervalCount.toDouble()
                        } else {
                            0.0
                        }
                        result.success(
                            mapOf(
                                "moveEvents" to moveEvents,
                                "batchedEvents" to batchedEvents,
                                "historicalPoints" to historicalPoints,
                                "minIntervalMs" to if (minIntervalMs == Long.MAX_VALUE) 0L else minIntervalMs,
                                "avgIntervalMs" to avgMs,
                                "maxIntervalMs" to maxIntervalMs,
                            )
                        )
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        when (ev.actionMasked) {
            MotionEvent.ACTION_DOWN -> lastMoveTimeMs = ev.eventTime
            MotionEvent.ACTION_MOVE -> {
                moveEvents += 1
                val hist = ev.historySize
                if (hist > 0) {
                    batchedEvents += 1
                    historicalPoints += hist.toLong()
                }
                if (lastMoveTimeMs >= 0) {
                    val dt = ev.eventTime - lastMoveTimeMs
                    if (dt >= 0 && dt < 250) {
                        if (dt < minIntervalMs) minIntervalMs = dt
                        if (dt > maxIntervalMs) maxIntervalMs = dt
                        sumIntervalMs += dt
                        intervalCount += 1
                    }
                }
                lastMoveTimeMs = ev.eventTime
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> lastMoveTimeMs = -1
        }
        return super.dispatchTouchEvent(ev)
    }

    private fun acquireLowLatencyWifiLock() {
        if (wifiLock?.isHeld == true) return
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        } else {
            @Suppress("DEPRECATION")
            WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
        val lock = wifi.createWifiLock(mode, "TouchDeck:LowLatency")
        lock.setReferenceCounted(false)
        lock.acquire()
        wifiLock = lock
    }

    private fun releaseLowLatencyWifiLock() {
        wifiLock?.let {
            if (it.isHeld) {
                it.release()
            }
        }
    }

    private fun resetTouchProbe() {
        moveEvents = 0
        batchedEvents = 0
        historicalPoints = 0
        lastMoveTimeMs = -1
        minIntervalMs = Long.MAX_VALUE
        maxIntervalMs = 0
        sumIntervalMs = 0
        intervalCount = 0
    }

    override fun onPause() {
        releaseLowLatencyWifiLock()
        super.onPause()
    }

    override fun onDestroy() {
        releaseLowLatencyWifiLock()
        super.onDestroy()
    }
}
