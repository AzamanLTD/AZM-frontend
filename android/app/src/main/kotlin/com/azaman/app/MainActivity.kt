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
                    "timeZone" -> result.success(TimeZone.getDefault().id)
                    // No screenshots while a private page is open: lib/widgets/private_screen.dart.
                    "privateScreen" -> {
                        if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        readText = ReadTextChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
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
