package com.azaman.app

import android.app.NotificationManager
import android.content.pm.ActivityInfo
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.TimeZone
import kotlin.concurrent.thread

// A fragment activity, because the phone's fingerprint sheet opens over no other
// kind: with a plain FlutterActivity every request for it failed unseen.
class MainActivity : FlutterFragmentActivity() {
    private var clipEditor: ChatClipChannel? = null
    private var photoStudio: PhotoStudioChannel? = null
    private var readText: ReadTextChannel? = null
    private val incoming = IncomingAlert(this)
    private var presence: PresenceBleChannel? = null
    private val presencePermissions = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { grants -> presence?.onPermissions(grants) }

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
        presence = PresenceBleChannel(this, flutterEngine.dartExecutor.binaryMessenger) {
            presencePermissions.launch(it)
        }
        clipEditor = ChatClipChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        photoStudio = PhotoStudioChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        // The phone's own time zone, for quiet hours: lib/services/phone_notices.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PHONE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "previousExitCategory" -> PreviousAppExit.read(applicationContext, result)
                    "chatPdfPreview" -> ChatPdfPreview.draw(applicationContext, call.arguments, result)
                    "chatHistoryDirectory" -> chatHistoryDirectory(result)
                    "backgroundAlertHint" -> result.success(incoming.backgroundHint())
                    "testBackgroundAlert" -> result.success(incoming.testAlert())
                    "openAlertSettings" -> result.success(incoming.openAlertSettings())
                    "sentSoundHint" -> result.success(incoming.sentSoundHint())
                    "useNewAlertsChannel" -> result.success(incoming.useNewChannel())
                    "clearDeliveredChatAlerts" -> {
                        try {
                            clearDeliveredChats(call.arguments)
                            result.success(null)
                        } catch (_: RuntimeException) {
                            result.error("notification_tray", "Cannot check delivered alerts.", null)
                        }
                    }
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

    // Keep the database and any SQLite journals together on this device.
    // A missing or redirected folder must never fall back to ordinary storage.
    private fun chatHistoryDirectory(result: MethodChannel.Result) {
        val app = applicationContext
        thread(name = "chat-history-directory", isDaemon = true) {
            val path = try {
                val root = app.noBackupFilesDir.canonicalFile
                val folder = File(root, "chat_history")
                if ((folder.mkdir() || folder.isDirectory) && folder.canonicalFile == folder) {
                    folder.absolutePath
                } else null
            } catch (_: Exception) {
                null
            }
            runOnUiThread {
                if (path == null) {
                    result.error("CHAT_LOCKED", "Chat storage unavailable.", null)
                } else {
                    result.success(path)
                }
            }
        }
    }

    private fun clearDeliveredChats(arguments: Any?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val rows = arguments as? List<*> ?: return
        val tags = rows.mapNotNull { (it as? Map<*, *>)?.get("tag") as? String }
            .filter { CHAT_TAG.matches(it) }.toSet()
        if (tags.isEmpty()) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        // FCM assigns the numeric id. Only dismiss the exact (tag, id) pair
        // found on this app's own tray. A new message has a different tag.
        for (entry in manager.activeNotifications) {
            val tag = entry.tag ?: continue
            if (tag in tags) manager.cancel(tag, entry.id)
        }
    }

    private fun answer(result: MethodChannel.Result, ask: () -> Any?) {
        try {
            result.success(ask())
        } catch (e: Exception) {
            result.error("finger_mark", e.javaClass.simpleName, null)
        }
    }

    override fun onResume() {
        super.onResume()
        presence?.resume()
    }

    override fun onPause() {
        presence?.pause()
        incoming.stop()
        super.onPause()
    }

    override fun onStop() {
        presence?.stop()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        incoming.stop()
        presence?.dispose()
        presence = null
        clipEditor?.dispose()
        clipEditor = null
        photoStudio?.dispose()
        photoStudio = null
        readText?.dispose()
        readText = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val TABLET_WIDTH_DP = 600
        const val PHONE_CHANNEL = "azaman/phone"
        val CHAT_TAG = Regex("azm-chat-v1-[a-f0-9]{64}")
    }
}
