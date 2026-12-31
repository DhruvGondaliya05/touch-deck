package com.touchdeck.touch_deck_mobile

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import java.io.FileOutputStream
import java.net.Inet4Address
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.MotionEvent
import android.view.Surface
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.roundToInt
import java.io.File
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private val channelName = "touch_deck/platform"
    private val sensorChannelName = "touch_deck/sensors"
    private val keyAlias = "touch_deck_master_aes_key"
    private val mdnsType = "_touchdeck._udp."
    private val gcmIvBytes = 12
    private val gcmTagBits = 128
    private val pickFilesReqCode = 47832

    private var channel: MethodChannel? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private val pendingSharedItems = mutableListOf<Map<String, Any?>>()
    private var wifiLock: WifiManager.WifiLock? = null
    private var nsdManager: NsdManager? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var lastMdnsErrorCode: Int? = null

    // Tilt steering sensor (only registered while Gamepad Tilt Steering is active).
    private var sensorManager: SensorManager? = null
    private var rotationSensor: Sensor? = null
    private var sensorSink: EventChannel.EventSink? = null
    private var tiltListener: SensorEventListener? = null
    private var tiltPosture: String = "upright"
    private var lastRawTiltDeg: Double = 0.0
    private var neutralTiltDeg: Double = 0.0
    private var hasNeutralTilt: Boolean = false
    private val rotMatrix = FloatArray(9)

    // Gamepad rumble motor safety watchdog (cancels vibration if packets stop).
    private val rumbleHandler = Handler(Looper.getMainLooper())
    private val rumbleStopRunnable = Runnable { stopRumbleImmediate() }

    // Read-only MotionEvent batching probe (never logs coordinates).
    private var moveEvents: Long = 0
    private var batchedEvents: Long = 0
    private var historicalPoints: Long = 0
    private var lastMoveTimeMs: Long = -1
    private var minIntervalMs: Long = Long.MAX_VALUE
    private var maxIntervalMs: Long = 0
    private var sumIntervalMs: Long = 0
    private var intervalCount: Long = 0

    // Opt-in Milestone 12a pressure probe (zero overhead while disabled).
    private var penProbeEnabled: Boolean = false
    private var penSampleCount: Long = 0
    private var penFingerCount: Long = 0
    private var penStylusCount: Long = 0
    private var penEraserCount: Long = 0
    private var penMouseCount: Long = 0
    private var penLastTool: String = "none"
    private var penPressureMin: Double = Double.MAX_VALUE
    private var penPressureMax: Double = 0.0
    private var penPressureLast: Double = 0.0
    private val penPressureBuckets = mutableSetOf<Int>()
    private var penSizeMin: Double = Double.MAX_VALUE
    private var penSizeMax: Double = 0.0
    private var penSizeLast: Double = 0.0
    private val penSizeBuckets = mutableSetOf<Int>()
    private var penTiltMin: Double = Double.MAX_VALUE
    private var penTiltMax: Double = 0.0
    private var penHasTilt: Boolean = false
    private var penOrientationLast: Double = 0.0
    private var penLastTimeMs: Long = -1
    private var penSumIntervalMs: Long = 0
    private var penIntervalCount: Long = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nsdManager = getSystemService(Context.NSD_SERVICE) as? NsdManager
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        rotationSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
            ?: sensorManager?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, sensorChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    sensorSink = events
                    startTiltSensor()
                }

                override fun onCancel(arguments: Any?) {
                    stopTiltSensor()
                    sensorSink = null
                }
            })

        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getDeviceName" -> result.success("${Build.MANUFACTURER} ${Build.MODEL}".trim())
                "saveSecret" -> {
                    val key = call.argument<String>("key")
                    val value = call.argument<String>("value")
                    if (key.isNullOrBlank() || value == null) {
                        result.error("ARG", "Missing key or value", null)
                    } else {
                        try {
                            saveEncryptedSecret(key, value)
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("KEYSTORE", e.message, null)
                        }
                    }
                }
                "loadSecret" -> {
                    val key = call.argument<String>("key")
                    if (key.isNullOrBlank()) {
                        result.error("ARG", "Missing key", null)
                    } else {
                        try {
                            result.success(loadEncryptedSecret(key))
                        } catch (e: Exception) {
                            result.error("KEYSTORE", e.message, null)
                        }
                    }
                }
                "deleteSecret" -> {
                    val key = call.argument<String>("key")
                    if (!key.isNullOrBlank()) {
                        secretFile(key).delete()
                    }
                    result.success(null)
                }
                "savePref" -> {
                    val key = call.argument<String>("key")
                    val value = call.argument<String>("value")
                    if (key.isNullOrBlank() || value == null) {
                        result.error("ARG", "Missing key or value", null)
                    } else {
                        val prefs = getSharedPreferences("touch_deck_prefs", Context.MODE_PRIVATE)
                        prefs.edit().putString(key, value).apply()
                        result.success(null)
                    }
                }
                "loadPref" -> {
                    val key = call.argument<String>("key")
                    if (key.isNullOrBlank()) {
                        result.error("ARG", "Missing key", null)
                    } else {
                        val prefs = getSharedPreferences("touch_deck_prefs", Context.MODE_PRIVATE)
                        result.success(prefs.getString(key, null))
                    }
                }
                "startMdnsDiscovery" -> {
                    startMdns()
                    result.success(null)
                }
                "stopMdnsDiscovery" -> {
                    stopMdns()
                    result.success(null)
                }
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
                "setPenProbeEnabled" -> {
                    penProbeEnabled = call.argument<Boolean>("enabled") ?: false
                    result.success(null)
                }
                "resetPenProbe" -> {
                    resetPenProbe()
                    result.success(null)
                }
                "getPenProbeStats" -> {
                    val avgMs = if (penIntervalCount > 0) {
                        penSumIntervalMs.toDouble() / penIntervalCount.toDouble()
                    } else {
                        0.0
                    }
                    val hz = if (avgMs > 0.0) 1000.0 / avgMs else 0.0
                    result.success(
                        mapOf(
                            "sampleCount" to penSampleCount,
                            "fingerCount" to penFingerCount,
                            "stylusCount" to penStylusCount,
                            "eraserCount" to penEraserCount,
                            "mouseCount" to penMouseCount,
                            "lastTool" to penLastTool,
                            "pressureMin" to if (penPressureMin == Double.MAX_VALUE) 0.0 else penPressureMin,
                            "pressureMax" to penPressureMax,
                            "pressureLast" to penPressureLast,
                            "pressureDistinct" to penPressureBuckets.size,
                            "sizeMin" to if (penSizeMin == Double.MAX_VALUE) 0.0 else penSizeMin,
                            "sizeMax" to penSizeMax,
                            "sizeLast" to penSizeLast,
                            "sizeDistinct" to penSizeBuckets.size,
                            "hasTilt" to penHasTilt,
                            "tiltMin" to if (penTiltMin == Double.MAX_VALUE) 0.0 else penTiltMin,
                            "tiltMax" to penTiltMax,
                            "orientationLast" to penOrientationLast,
                            "avgIntervalMs" to avgMs,
                            "estimatedHz" to hz,
                        )
                    )
                }
                "hasRotationSensor" -> {
                    result.success(rotationSensor != null)
                }
                "setTiltPosture" -> {
                    val mode = call.argument<String>("posture") ?: "upright"
                    tiltPosture = if (mode == "flat") "flat" else "upright"
                    hasNeutralTilt = false
                    result.success(null)
                }
                "recenterTilt" -> {
                    neutralTiltDeg = lastRawTiltDeg
                    hasNeutralTilt = true
                    result.success(neutralTiltDeg)
                }
                "setRumble" -> {
                    val large = call.argument<Int>("large") ?: 0
                    val small = call.argument<Int>("small") ?: 0
                    val strength = call.argument<Double>("strength") ?: 1.0
                    applyRumble(large, small, strength)
                    result.success(null)
                }
                "stopRumble" -> {
                    stopRumbleImmediate()
                    result.success(null)
                }
                "getNetworkInfo" -> {
                    result.success(readNetworkInfo())
                }
                "getNetworkInfo" -> {
                    result.success(readNetworkInfo())
                }
                "readClipboard" -> {
                    try {
                        result.success(readClipboardText())
                    } catch (e: Exception) {
                        result.error("CLIP", e.message, null)
                    }
                }
                "writeClipboard" -> {
                    val text = call.argument<String>("text") ?: ""
                    try {
                        writeClipboardText(text)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("CLIP", e.message, null)
                    }
                }
                "getTempReceiveDir" -> {
                    val dir = File(cacheDir, "incoming_part")
                    if (!dir.exists()) dir.mkdirs()
                    result.success(dir.absolutePath)
                }
                "pickFiles" -> {
                    if (pendingPickResult != null) {
                        result.error("BUSY", "File picker is already open.", null)
                    } else {
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, pickFilesReqCode)
                        } catch (e: Exception) {
                            pendingPickResult = null
                            result.error("PICKER", e.message, null)
                        }
                    }
                }
                "drainPendingShares" -> {
                    val copy = ArrayList(pendingSharedItems)
                    pendingSharedItems.clear()
                    result.success(copy)
                }
                "openContentForSend" -> {
                    val uriStr = call.argument<String>("uri")
                    if (uriStr.isNullOrBlank()) {
                        result.error("ARG", "Missing URI", null)
                    } else {
                        Thread {
                            try {
                                val payload = openContentUriForSend(Uri.parse(uriStr))
                                runOnUiThread { result.success(payload) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("OPEN", e.message ?: "Failed to open file", null) }
                            }
                        }.start()
                    }
                }
                "commitToDownloads" -> {
                    val tempPath = call.argument<String>("tempPath")
                    val fileName = call.argument<String>("fileName") ?: "received-file"
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    if (tempPath.isNullOrBlank()) {
                        result.error("ARG", "Missing tempPath", null)
                    } else {
                        Thread {
                            try {
                                val displayPath = commitTempFileToDownloads(File(tempPath), fileName, mime)
                                runOnUiThread { result.success(displayPath) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("SAVE", e.message ?: "Could not save to Downloads", null) }
                            }
                        }.start()
                    }
                }
                "cleanupTempFile" -> {
                    val tempPath = call.argument<String>("path")
                    if (!tempPath.isNullOrBlank()) {
                        cleanupCacheFileSafe(File(tempPath))
                    }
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

    private fun readClipboardText(): String? {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return null
        if (!cm.hasPrimaryClip()) return null
        val clip = cm.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        return clip.getItemAt(0).coerceToText(this)?.toString()
    }

    private fun writeClipboardText(text: String) {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            ?: throw IllegalStateException("Clipboard service unavailable.")
        cm.setPrimaryClip(ClipData.newPlainText("Touch Deck", text))
    }

    private fun queryUriMeta(uri: Uri): Triple<String, Long, String> {
        var name = "shared-file"
        var size = -1L
        val mime = contentResolver.getType(uri) ?: "application/octet-stream"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val nIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sIdx = c.getColumnIndex(OpenableColumns.SIZE)
                if (nIdx >= 0 && !c.isNull(nIdx)) name = c.getString(nIdx)
                if (sIdx >= 0 && !c.isNull(sIdx)) size = c.getLong(sIdx)
            }
        }
        return Triple(name, size, mime)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        var added = false
        if (action == Intent.ACTION_SEND) {
            val streamUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (streamUri != null) {
                val (name, size, mime) = queryUriMeta(streamUri)
                pendingSharedItems.add(
                    mapOf("kind" to "uri", "uri" to streamUri.toString(), "name" to name, "size" to size, "mime" to mime)
                )
                added = true
            } else {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                if (!text.isNullOrBlank()) {
                    pendingSharedItems.add(mapOf("kind" to "text", "text" to text))
                    added = true
                }
            }
        } else if (action == Intent.ACTION_SEND_MULTIPLE) {
            val uris = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            uris?.forEach { uri ->
                val (name, size, mime) = queryUriMeta(uri)
                pendingSharedItems.add(
                    mapOf("kind" to "uri", "uri" to uri.toString(), "name" to name, "size" to size, "mime" to mime)
                )
                added = true
            }
        }
        if (added) {
            runOnUiThread {
                channel?.invokeMethod("onPendingShares", null)
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickFilesReqCode) return
        val cb = pendingPickResult ?: return
        pendingPickResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            cb.success(emptyList<Map<String, Any?>>())
            return
        }
        val items = mutableListOf<Map<String, Any?>>()
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) {
                val uri = clip.getItemAt(i).uri ?: continue
                val (name, size, mime) = queryUriMeta(uri)
                items.add(mapOf("uri" to uri.toString(), "name" to name, "size" to size, "mime" to mime))
            }
        } else {
            data.data?.let { uri ->
                val (name, size, mime) = queryUriMeta(uri)
                items.add(mapOf("uri" to uri.toString(), "name" to name, "size" to size, "mime" to mime))
            }
        }
        cb.success(items)
    }

    private fun openContentUriForSend(uri: Uri): Map<String, Any?> {
        val (name, knownSize, mime) = queryUriMeta(uri)
        // Prefer zero-copy detached FD when size is known so large videos don't double disk use.
        if (knownSize >= 0) {
            try {
                val pfd = contentResolver.openFileDescriptor(uri, "r")
                if (pfd != null) {
                    val statSize = pfd.statSize
                    if (statSize >= 0) {
                        val fd = pfd.detachFd()
                        return mapOf("mode" to "fd", "fd" to fd, "size" to statSize, "name" to name, "mime" to mime)
                    } else {
                        pfd.close()
                    }
                }
            } catch (_: Exception) {
                // Fall back to streaming into cacheDir below.
            }
        }
        val outDir = File(cacheDir, "share_out")
        if (!outDir.exists()) outDir.mkdirs()
        val safeTmp = File(outDir, "send_${System.nanoTime()}.bin")
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Cannot open selected file.")
        input.use { src ->
            FileOutputStream(safeTmp).use { dst ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = src.read(buf)
                    if (n <= 0) break
                    dst.write(buf, 0, n)
                }
            }
        }
        return mapOf("mode" to "path", "path" to safeTmp.absolutePath, "size" to safeTmp.length(), "name" to name, "mime" to mime)
    }

    private fun commitTempFileToDownloads(tempFile: File, fileName: String, mime: String): String {
        val safeRoot = cacheDir.canonicalPath
        if (!tempFile.canonicalPath.startsWith(safeRoot)) {
            throw SecurityException("Refused to move file outside app cache.")
        }
        val resolver = contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, mime.ifBlank { "application/octet-stream" })
            put(MediaStore.Downloads.IS_PENDING, 1)
            put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Touch Deck")
        }
        val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("Could not create entry in Downloads/Touch Deck.")
        try {
            resolver.openOutputStream(uri)?.use { out ->
                tempFile.inputStream().use { src ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = src.read(buf)
                        if (n <= 0) break
                        out.write(buf, 0, n)
                    }
                }
            } ?: throw IllegalStateException("Could not open Downloads output stream.")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            var finalName = fileName
            resolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst() && !c.isNull(0)) finalName = c.getString(0)
            }
            tempFile.delete()
            return "Downloads/Touch Deck/$finalName"
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    private fun cleanupCacheFileSafe(file: File) {
        try {
            if (file.canonicalPath.startsWith(cacheDir.canonicalPath)) {
                file.delete()
            }
        } catch (_: Exception) {}
    }

    private fun getOrCreateMasterKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = ks.getKey(keyAlias, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            keyAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun secretFile(key: String): File {
        val safeName = key.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        val dir = File(filesDir, "touch_deck_secrets")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, "$safeName.enc")
    }

    private fun saveEncryptedSecret(key: String, plaintext: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateMasterKey())
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plaintext.toByteArray(StandardCharsets.UTF_8))
        val packed = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, packed, 0, iv.size)
        System.arraycopy(ciphertext, 0, packed, iv.size, ciphertext.size)
        val encoded = Base64.encodeToString(packed, Base64.NO_WRAP)
        secretFile(key).writeText(encoded, StandardCharsets.UTF_8)
    }

    private fun loadEncryptedSecret(key: String): String? {
        val file = secretFile(key)
        if (!file.exists()) return null
        val packed = Base64.decode(file.readText(StandardCharsets.UTF_8), Base64.NO_WRAP)
        if (packed.size <= gcmIvBytes) return null
        val iv = packed.copyOfRange(0, gcmIvBytes)
        val ciphertext = packed.copyOfRange(gcmIvBytes, packed.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateMasterKey(), GCMParameterSpec(gcmTagBits, iv))
        return String(cipher.doFinal(ciphertext), StandardCharsets.UTF_8)
    }

    private fun startMdns() {
        stopMdns()
        val mgr = nsdManager ?: return
        val listener = object : NsdManager.DiscoveryListener {
            override fun onStartDiscoveryFailed(serviceType: String?, errorCode: Int) {
                lastMdnsErrorCode = errorCode
                discoveryListener = null
            }
            override fun onStopDiscoveryFailed(serviceType: String?, errorCode: Int) {}
            override fun onDiscoveryStarted(serviceType: String?) {
                lastMdnsErrorCode = null
            }
            override fun onDiscoveryStopped(serviceType: String?) {}
            override fun onServiceLost(serviceInfo: NsdServiceInfo?) {}
            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                if (serviceInfo.serviceType?.contains("_touchdeck") != true) return
                @Suppress("DEPRECATION")
                mgr.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(info: NsdServiceInfo?, err: Int) {}
                    override fun onServiceResolved(info: NsdServiceInfo) {
                        @Suppress("DEPRECATION")
                        val hostAddr = info.host?.hostAddress ?: return
                        val fpRaw = info.attributes["fp"]
                        val fp = fpRaw?.let { String(it, StandardCharsets.UTF_8) } ?: ""
                        runOnUiThread {
                            channel?.invokeMethod(
                                "onMdnsService",
                                mapOf(
                                    "name" to info.serviceName,
                                    "host" to hostAddr,
                                    "port" to info.port,
                                    "fp" to fp,
                                )
                            )
                        }
                    }
                })
            }
        }
        try {
            @Suppress("DEPRECATION")
            mgr.discoverServices(mdnsType, NsdManager.PROTOCOL_DNS_SD, listener)
            discoveryListener = listener
        } catch (_: Exception) {
            lastMdnsErrorCode = -1
            discoveryListener = null
        }
    }

    private fun readNetworkInfo(): Map<String, Any?> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val wifiEnabled = try {
            wifi?.isWifiEnabled ?: false
        } catch (_: Exception) {
            false
        }
        var onWifi = false
        var onCellular = false
        var ipv4: String? = null
        var prefixLen: Int? = null

        val active = cm?.activeNetwork
        if (active != null) {
            val caps = cm.getNetworkCapabilities(active)
            onWifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            onCellular = caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true
            val links = cm.getLinkProperties(active)
            val addr = links?.linkAddresses?.firstOrNull {
                it.address is Inet4Address && !it.address.isLoopbackAddress
            }
            ipv4 = addr?.address?.hostAddress
            prefixLen = addr?.prefixLength
        }
        return mapOf(
            "wifiEnabled" to wifiEnabled,
            "onWifi" to onWifi,
            "onCellular" to onCellular,
            "ipv4" to ipv4,
            "prefixLen" to prefixLen,
            "mdnsErrorCode" to lastMdnsErrorCode,
        )
    }

    private fun stopMdns() {
        val listener = discoveryListener ?: return
        discoveryListener = null
        try {
            nsdManager?.stopServiceDiscovery(listener)
        } catch (_: Exception) {}
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (penProbeEnabled) {
            recordPenProbeEvent(ev)
        }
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
            if (it.isHeld) it.release()
        }
    }

    private fun recordPenProbeSample(toolType: Int, pressure: Float, size: Float, tilt: Float, orientation: Float) {
        penSampleCount += 1
        when (toolType) {
            MotionEvent.TOOL_TYPE_STYLUS -> {
                penStylusCount += 1
                penLastTool = "stylus"
            }
            MotionEvent.TOOL_TYPE_ERASER -> {
                penEraserCount += 1
                penLastTool = "eraser"
            }
            MotionEvent.TOOL_TYPE_MOUSE -> {
                penMouseCount += 1
                penLastTool = "mouse"
            }
            else -> {
                penFingerCount += 1
                penLastTool = "finger"
            }
        }
        val p = pressure.toDouble().coerceIn(0.0, 2.0)
        val s = size.toDouble().coerceIn(0.0, 2.0)
        penPressureLast = p
        if (p < penPressureMin) penPressureMin = p
        if (p > penPressureMax) penPressureMax = p
        if (penPressureBuckets.size < 256) {
            penPressureBuckets.add((p * 100.0).roundToInt())
        }
        penSizeLast = s
        if (s < penSizeMin) penSizeMin = s
        if (s > penSizeMax) penSizeMax = s
        if (penSizeBuckets.size < 256) {
            penSizeBuckets.add((s * 100.0).roundToInt())
        }
        val t = tilt.toDouble()
        if (kotlin.math.abs(t) > 0.001) penHasTilt = true
        if (t < penTiltMin) penTiltMin = t
        if (t > penTiltMax) penTiltMax = t
        penOrientationLast = orientation.toDouble()
    }

    private fun recordPenProbeEvent(ev: MotionEvent) {
        if (ev.pointerCount <= 0) return
        val act = ev.actionMasked
        if (act != MotionEvent.ACTION_DOWN && act != MotionEvent.ACTION_MOVE && act != MotionEvent.ACTION_UP) {
            return
        }
        val tool = ev.getToolType(0)
        val tilt = ev.getAxisValue(MotionEvent.AXIS_TILT, 0)
        val orient = ev.getAxisValue(MotionEvent.AXIS_ORIENTATION, 0)
        for (h in 0 until ev.historySize) {
            recordPenProbeSample(
                tool,
                ev.getHistoricalPressure(0, h),
                ev.getHistoricalSize(0, h),
                tilt,
                orient
            )
        }
        recordPenProbeSample(tool, ev.getPressure(0), ev.getSize(0), tilt, orient)
        if (act == MotionEvent.ACTION_MOVE) {
            if (penLastTimeMs >= 0) {
                val dt = ev.eventTime - penLastTimeMs
                if (dt in 1..249) {
                    penSumIntervalMs += dt
                    penIntervalCount += 1
                }
            }
            penLastTimeMs = ev.eventTime
        } else if (act == MotionEvent.ACTION_UP) {
            penLastTimeMs = -1
        }
    }

    private fun resetPenProbe() {
        penSampleCount = 0
        penFingerCount = 0
        penStylusCount = 0
        penEraserCount = 0
        penMouseCount = 0
        penLastTool = "none"
        penPressureMin = Double.MAX_VALUE
        penPressureMax = 0.0
        penPressureLast = 0.0
        penPressureBuckets.clear()
        penSizeMin = Double.MAX_VALUE
        penSizeMax = 0.0
        penSizeLast = 0.0
        penSizeBuckets.clear()
        penTiltMin = Double.MAX_VALUE
        penTiltMax = 0.0
        penHasTilt = false
        penOrientationLast = 0.0
        penLastTimeMs = -1
        penSumIntervalMs = 0
        penIntervalCount = 0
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

    private fun currentVibrator(): Vibrator? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            vm?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }

    private fun applyRumble(large: Int, small: Int, strength: Double) {
        rumbleHandler.removeCallbacks(rumbleStopRunnable)
        val vib = currentVibrator() ?: return
        if (!vib.hasVibrator()) return
        val combined = max(large.coerceIn(0, 255), (small.coerceIn(0, 255) * 0.72).roundToInt())
        val scaled = (combined * strength.coerceIn(0.0, 1.0)).roundToInt().coerceIn(0, 255)
        if (scaled <= 4) {
            vib.cancel()
            return
        }
        val amp = if (vib.hasAmplitudeControl()) scaled else VibrationEffect.DEFAULT_AMPLITUDE
        vib.vibrate(VibrationEffect.createOneShot(180L, amp))
        // Safety cutoff so vibration stops automatically if network drops mid-rumble.
        rumbleHandler.postDelayed(rumbleStopRunnable, 350L)
    }

    private fun stopRumbleImmediate() {
        rumbleHandler.removeCallbacks(rumbleStopRunnable)
        try {
            currentVibrator()?.cancel()
        } catch (_: Exception) {}
    }

    private fun computeTiltDeg(values: FloatArray): Double {
        SensorManager.getRotationMatrixFromVector(rotMatrix, values)
        // World-Up expressed in device coordinates = 3rd row of R (R[6], R[7], R[8]).
        val gx = rotMatrix[6].toDouble()
        val gy = rotMatrix[7].toDouble()
        val gz = rotMatrix[8].toDouble()

        val displayRot = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display?.rotation ?: Surface.ROTATION_90
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay.rotation
        }

        val rad = if (tiltPosture == "flat") {
            when (displayRot) {
                Surface.ROTATION_90 -> atan2(gy, gz)
                Surface.ROTATION_270 -> atan2(-gy, gz)
                else -> atan2(-gx, gz)
            }
        } else {
            when (displayRot) {
                Surface.ROTATION_90 -> atan2(gy, gx)
                Surface.ROTATION_270 -> atan2(-gy, -gx)
                else -> atan2(-gx, gy)
            }
        }
        return Math.toDegrees(rad)
    }

    private fun wrapAngleDeg(deg: Double): Double {
        var d = deg
        while (d > 180.0) d -= 360.0
        while (d < -180.0) d += 360.0
        return d
    }

    private fun startTiltSensor() {
        stopTiltSensor()
        val mgr = sensorManager ?: return
        val sensor = rotationSensor ?: return
        hasNeutralTilt = false
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                val raw = computeTiltDeg(event.values)
                lastRawTiltDeg = raw
                if (!hasNeutralTilt) {
                    neutralTiltDeg = raw
                    hasNeutralTilt = true
                }
                val rel = wrapAngleDeg(raw - neutralTiltDeg)
                sensorSink?.success(rel)
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }
        mgr.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_GAME)
        tiltListener = listener
    }

    private fun stopTiltSensor() {
        val listener = tiltListener ?: return
        tiltListener = null
        try {
            sensorManager?.unregisterListener(listener)
        } catch (_: Exception) {}
    }

    override fun onPause() {
        stopTiltSensor()
        stopRumbleImmediate()
        // Keep the low-latency Wi-Fi lock while the system file picker is open
        // on top of Touch Deck so heartbeats stay alive during file selection.
        if (pendingPickResult == null) {
            releaseLowLatencyWifiLock()
        }
        stopMdns()
        super.onPause()
    }

    override fun onDestroy() {
        stopTiltSensor()
        stopRumbleImmediate()
        releaseLowLatencyWifiLock()
        stopMdns()
        super.onDestroy()
    }
}
