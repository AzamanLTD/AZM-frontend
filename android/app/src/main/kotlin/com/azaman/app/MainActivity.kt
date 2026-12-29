package com.azaman.app

import android.content.pm.ActivityInfo
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

// A fragment activity, because the phone's fingerprint sheet opens over no other
// kind: with a plain FlutterActivity every request for it failed unseen.
class MainActivity : FlutterFragmentActivity() {
    private var photoStudio: PhotoStudioChannel? = null
    private var readText: ReadTextChannel? = null
    private val incoming = IncomingAlert(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        // A phone starts upright. A tablet (and an open foldable) turns freely.
        // The app keeps the rule from here: lib/services/screen_turning.dart.
        if (resources.configuration.smallestScreenWidthDp < TABLET_WIDTH_DP) {
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        photoStudio = PhotoStudioChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        // The phone's own time zone, for quiet hours: lib/services/phone_notices.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PHONE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "useNewAlertsChannel" -> result.success(incoming.useNewChannel())
                    "playIncoming" -> {
                        incoming.play()
                        result.success(null)
                    }
                    "timeZone" -> result.success(TimeZone.getDefault().id)
                    // No screenshots while a private page is open: lib/widgets/private_screen.dart.
                    "privateScreen" -> {
                        if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    // Whose finger opens the money: lib/services/finger_owner.dart.
                    "fingerMark" -> answer(result) { FingerMark.make(call.arguments as String) }
                    "fingerMarkHolds" -> answer(result) { FingerMark.holds(call.argument<String>("name")!!) }
                    "askFinger" -> try {
                        FingerMark.ask(this, call.argument<String>("name")!!, call.argument<String>("reason")!!, result)
                    } catch (e: Exception) {
                        result.error("finger_mark", e.javaClass.simpleName, null)
                    }
                    "forgetFingerMark" -> answer(result) { FingerMark.forget(call.arguments as String); null }
                    else -> result.notImplemented()
                }
            }
        readText = ReadTextChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    private fun answer(result: MethodChannel.Result, ask: () -> Any?) {
        try {
            result.success(ask())
        } catch (e: Exception) {
            result.error("finger_mark", e.javaClass.simpleName, null)
        }
    }

    override fun onPause() {
        incoming.stop()
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        incoming.stop()
        photoStudio?.dispose()
        photoStudio = null
        readText?.dispose()
        readText = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val TABLET_WIDTH_DP = 600
        const val PHONE_CHANNEL = "azaman/phone"
    }
}
