package com.azaman.app

import android.content.pm.ActivityInfo
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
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
    }
}
