package com.azaman.app

import android.Manifest.permission
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** One foreground scan. No pairing, device identifiers, storage or background service. */
internal class PresenceBleChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val ask: (Array<String>) -> Unit
) {
    private val channel = MethodChannel(messenger, "azaman/presence")
    private val main = Handler(Looper.getMainLooper())
    private var foreground = false
    private var waiting = false
    private var reply: MethodChannel.Result? = null
    private var window = 0L
    private var scanner: BluetoothLeScanner? = null
    private var callback: ScanCallback? = null
    private val samples = mutableListOf<Map<String, Any>>()
    private val timeout = Runnable {
        finish(when {
            callback == null -> "denied"
            !canScanNow() -> "interrupted"
            missing().isNotEmpty() -> "denied"
            else -> "complete"
        })
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "scan" -> {
                    val duration = call.argument<Int>("windowMs") ?: 0
                    if (!canScanNow() || reply != null || waiting || duration !in 1..10000) {
                        result.success(mapOf("status" to "unavailable"))
                    } else {
                        reply = result
                        window = duration.toLong()
                        prepare(call.argument<Boolean>("mayAsk") == true)
                    }
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun granted(name: String) =
        ContextCompat.checkSelfPermission(activity, name) == PackageManager.PERMISSION_GRANTED

    private fun canScanNow() = foreground && !activity.isFinishing && !activity.isDestroyed

    // The beacon identifies a venue, so neverForLocation does not apply.
    private fun missing(): Array<String> {
        val needed = mutableListOf<String>()
        if (!granted(permission.ACCESS_FINE_LOCATION)) {
            needed.add(permission.ACCESS_COARSE_LOCATION)
            needed.add(permission.ACCESS_FINE_LOCATION)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !granted(permission.BLUETOOTH_SCAN)) {
            needed.add(permission.BLUETOOTH_SCAN)
        }
        return needed.toTypedArray()
    }

    private fun prepare(mayAsk: Boolean) {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)) {
            return finish("unsupported")
        }
        val needed = missing()
        if (needed.isEmpty()) return start()
        if (!mayAsk) return finish("denied")
        waiting = true
        main.postDelayed(timeout, 60000)
        try {
            ask(needed)
        } catch (_: RuntimeException) {
            waiting = false
            finish("denied")
        }
    }

    fun onPermissions(grants: Map<String, Boolean>) {
        if (!waiting) return
        waiting = false
        if (reply == null) return
        // An interrupted system dialog can return an empty result. It says
        // nothing about whether the user has permanently denied permission.
        if (grants.isEmpty()) return finish("interrupted")
        val denied = missing().filterNot(::granted)
        if (denied.isNotEmpty()) {
            val blocked = denied.any {
                grants[it] == false && !activity.shouldShowRequestPermissionRationale(it)
            }
            return finish(if (blocked) "blocked" else "denied")
        }
        // The system permission dialog may return before onResume.
        if (foreground) prepare(false)
    }

    fun resume() {
        foreground = true
        if (reply != null && callback == null && !waiting) prepare(false)
    }

    fun pause() {
        foreground = false
        if (callback != null) stop()
    }

    fun stop() = finish("interrupted")

    fun dispose() {
        stop()
        channel.setMethodCallHandler(null)
    }

    @SuppressLint("MissingPermission") // Checked in prepare; revocation is also caught.
    private fun start() {
        if (!canScanNow()) return finish("interrupted")
        main.removeCallbacks(timeout)
        try {
            val adapter = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)
                ?.adapter ?: return finish("unsupported")
            val radio = adapter.bluetoothLeScanner ?: return finish("off")
            val since = SystemClock.elapsedRealtimeNanos()
            val listener = object : ScanCallback() {
                override fun onScanResult(callbackType: Int, result: ScanResult) {
                    if (callback === this && foreground && result.timestampNanos >= since) capture(result)
                }
                override fun onBatchScanResults(results: MutableList<ScanResult>) {
                    for (result in results) onScanResult(ScanSettings.CALLBACK_TYPE_ALL_MATCHES, result)
                }
                override fun onScanFailed(errorCode: Int) {
                    if (callback === this) finish("failed")
                }
            }
            val filters = listOf(
                ScanFilter.Builder().setManufacturerData(APPLE, byteArrayOf(2, 21)).build(),
                ScanFilter.Builder().setServiceData(EDDYSTONE, byteArrayOf(0)).build()
            )
            val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
            callback = listener
            scanner = radio
            main.postDelayed(timeout, window)
            radio.startScan(filters, settings, listener)
        } catch (_: SecurityException) {
            finish("denied")
        } catch (_: RuntimeException) {
            finish("failed")
        }
    }

    private fun capture(result: ScanResult) {
        if (samples.size >= 512) return
        val record = result.scanRecord ?: return
        val apple = record.getManufacturerSpecificData(APPLE)
        val uid = record.getServiceData(EDDYSTONE)
        val bytes = when {
            apple != null && apple.size == 23 && apple[0].toInt() == 2 && apple[1].toInt() == 21 -> apple
            uid != null && (uid.size == 18 || uid.size == 20) && uid[0].toInt() == 0 -> uid
            else -> return
        }
        val age = (SystemClock.elapsedRealtimeNanos() - result.timestampNanos) / 1000000L
        if (age !in 0L..window) return
        samples.add(mapOf(
            "frame" to bytes, "rssi" to result.rssi,
            "at" to System.currentTimeMillis() - age
        ))
    }

    @SuppressLint("MissingPermission")
    private fun finish(status: String) {
        val result = reply ?: return
        reply = null
        waiting = false
        main.removeCallbacks(timeout)
        val listener = callback
        callback = null
        var outcome = status
        try {
            if (listener != null) scanner?.stopScan(listener)
        } catch (_: SecurityException) {
            if (status == "complete") outcome = "denied"
        } catch (_: RuntimeException) {
            // Bluetooth or permission may already be gone. Late callbacks are ignored.
            if (status == "complete") outcome = "failed"
        }
        scanner = null
        val frames = if (outcome == "complete") samples.toList() else emptyList()
        samples.clear()
        result.success(mapOf("status" to outcome, "samples" to frames))
    }

    private companion object {
        const val APPLE = 0x004c
        val EDDYSTONE: ParcelUuid = ParcelUuid.fromString("0000feaa-0000-1000-8000-00805f9b34fb")
    }
}
