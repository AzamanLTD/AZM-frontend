package com.azaman.app

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Read only when the person starts a support email. No exit record leaves Android. */
internal object PreviousAppExit {
    fun read(context: Context, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            result.success(null)
            return
        }
        val main = Handler(Looper.getMainLooper())
        thread(name = "support-exit", isDaemon = true) {
            val category = try {
                latest(context)
            } catch (_: RuntimeException) {
                null
            }
            main.post { result.success(category) }
        }
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun latest(context: Context): String? {
        val manager = context.getSystemService(ActivityManager::class.java) ?: return null
        val now = System.currentTimeMillis()
        val started = now - (SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime())
        // Android orders newest first. Never search past an unknown main exit
        // for an older, more dramatic explanation.
        val exit = manager.getHistoricalProcessExitReasons(context.packageName, 0, 8)
            .firstOrNull {
                it.processName == context.applicationInfo.processName &&
                    it.realUid == Process.myUid()
            } ?: return null
        if (exit.timestamp >= started || exit.timestamp < now - 86_400_000L) return null
        return when (exit.reason) {
            ApplicationExitInfo.REASON_LOW_MEMORY -> "memory"
            ApplicationExitInfo.REASON_ANR -> "unresponsive"
            ApplicationExitInfo.REASON_CRASH -> "crash"
            ApplicationExitInfo.REASON_CRASH_NATIVE -> "native_crash"
            ApplicationExitInfo.REASON_USER_REQUESTED -> "user_requested"
            ApplicationExitInfo.REASON_EXIT_SELF -> "self"
            ApplicationExitInfo.REASON_SIGNALED -> "signal"
            else -> null
        }
    }
}
