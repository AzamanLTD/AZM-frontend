package com.azaman.app

import android.app.Activity
import android.app.Notification
import android.content.Intent
import android.content.pm.PackageManager
import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.provider.Settings

/** One short foreground cue. Never create a channel to get around a user mute. */
internal class IncomingAlert(private val activity: Activity) {
    private var player: MediaPlayer? = null

    fun useNewChannel(): Boolean = try {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            false
        } else {
            // Permissions can change after Application.onCreate. Prefer the
            // stable resource name over an APK-specific numeric resource ID.
            prepareBackgroundChannel(activity)
            val manager = activity.getSystemService(NotificationManager::class.java)
            manager != null && (manager.getNotificationChannel(CURRENT) != null || mayCreate(manager))
        }
    } catch (_: Exception) {
        false
    }

    // Only requested by the settings preview. Report the notification stream
    // used by sent cues without changing volume or any interruption policy.
    fun sentSoundHint(): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        return try {
            val audio = activity.getSystemService(AudioManager::class.java) ?: return null
            val manager = activity.getSystemService(NotificationManager::class.java)
            when {
                audio.ringerMode == AudioManager.RINGER_MODE_SILENT -> "silent"
                audio.ringerMode == AudioManager.RINGER_MODE_VIBRATE -> "vibrate"
                audio.getStreamVolume(AudioManager.STREAM_NOTIFICATION) == 0 ||
                    audio.isStreamMute(AudioManager.STREAM_NOTIFICATION) -> "muted"
                manager != null && manager.currentInterruptionFilter in setOf(
                    NotificationManager.INTERRUPTION_FILTER_NONE,
                    NotificationManager.INTERRUPTION_FILTER_ALARMS,
                    NotificationManager.INTERRUPTION_FILTER_PRIORITY
                ) -> "interruptions"
                else -> null
            }
        } catch (_: RuntimeException) {
            null
        }
    }

    // Inspect the channel Firebase will actually use, including the original
    // fallback on upgrades. A sample through a media player cannot test this.
    fun backgroundHint(): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        return try {
            val manager = activity.getSystemService(NotificationManager::class.java) ?: return null
            if (!manager.areNotificationsEnabled()) return "disabled"
            val channel = manager.getNotificationChannel(CURRENT)
                ?: manager.getNotificationChannel(LEGACY) ?: return "missing"
            if (channel.importance == NotificationManager.IMPORTANCE_NONE) return "blocked"
            if (channel.importance < NotificationManager.IMPORTANCE_DEFAULT) return "quiet"
            val sound = channel.sound ?: return "quiet"
            sentSoundHint()?.let { return it }
            if (sound.scheme == "android.resource" && sound.authority == activity.packageName) {
                // Android channels survive upgrades. Older versions may hold a
                // numeric resource ID that pointed to another APK's raw table.
                val name = sound.lastPathSegment ?: return "unreadable"
                if (name != "azaman_incoming" && name.toIntOrNull() != R.raw.azaman_incoming) {
                    return "unreadable"
                }
                "incoming"
            } else {
                "chosen"
            }
        } catch (_: RuntimeException) {
            null
        }
    }

    fun openAlertSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            val manager = activity.getSystemService(NotificationManager::class.java) ?: return false
            val channel = manager.getNotificationChannel(CURRENT)
                ?: manager.getNotificationChannel(LEGACY)
            val intent = if (channel == null || !manager.areNotificationsEnabled()) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            } else {
                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, channel.id)
            }
            activity.startActivity(intent.putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    fun testAlert(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
        ) return false
        return try {
            val manager = activity.getSystemService(NotificationManager::class.java) ?: return false
            if (!manager.areNotificationsEnabled()) return false
            val channel = manager.getNotificationChannel(CURRENT)
                ?: manager.getNotificationChannel(LEGACY) ?: return false
            if (channel.importance == NotificationManager.IMPORTANCE_NONE) return false
            val notice = Notification.Builder(activity, channel.id)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle("Azaman sound check")
                .setContentText("This uses your phone’s notification settings.")
                .setTimeoutAfter(8000L)
                .setAutoCancel(true)
                .build()
            manager.notify("azaman.sound.check", 1, notice)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun allowedSound(): Uri? {
        if (!activity.hasWindowFocus() || activity.isFinishing || activity.isDestroyed) return null
        val manager = activity.getSystemService(NotificationManager::class.java) ?: return null
        val audio = activity.getSystemService(AudioManager::class.java) ?: return null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N || !manager.areNotificationsEnabled()) return null
        if (manager.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL ||
            audio.ringerMode != AudioManager.RINGER_MODE_NORMAL ||
            audio.getStreamVolume(AudioManager.STREAM_NOTIFICATION) == 0 ||
            audio.mode != AudioManager.MODE_NORMAL
        ) return null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return Uri.parse("android.resource://${activity.packageName}/${R.raw.azaman_incoming}")
        }
        val channel = manager.getNotificationChannel(CURRENT)
            ?: manager.getNotificationChannel(LEGACY) ?: return null
        if (channel.importance < NotificationManager.IMPORTANCE_DEFAULT) return null
        return channel.sound
    }

    fun play() {
        if (player != null) return
        try {
            val sound = allowedSound() ?: return
            val next = MediaPlayer()
            player = next
            next.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            next.setOnCompletionListener { if (it === player) stop() }
            next.setOnErrorListener { failed, _, _ ->
                if (failed === player) stop()
                true
            }
            next.setOnPreparedListener { ready ->
                if (ready === player) {
                    try {
                        if (allowedSound() == sound) ready.start() else stop()
                    } catch (_: Exception) {
                        stop()
                    }
                }
            }
            next.setDataSource(activity, sound)
            next.prepareAsync()
        } catch (_: Exception) {
            // A missing sound, policy or permission never falls back to media.
            stop()
        }
    }

    fun stop() {
        player?.release()
        player = null
    }

    companion object {
        // FCM can start the process without creating MainActivity. Prepare
        // the same channel as Flutter before Firebase displays its alert.
        // Never replace a channel or reset the phone owner's preferences.
        fun prepareBackgroundChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            try {
                val manager = context.getSystemService(NotificationManager::class.java) ?: return
                if (manager.getNotificationChannel(CURRENT) != null) return
                if (!mayCreate(manager)) return
                val channel = NotificationChannel(
                    CURRENT, "Azaman notifications", NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Messages, orders and payments"
                    enableVibration(true)
                    setSound(
                        Uri.parse("android.resource://${context.packageName}/raw/azaman_incoming"),
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                }
                manager.createNotificationChannel(channel)
            } catch (_: RuntimeException) {
                // The regular Flutter startup will retry when the app opens.
            }
        }

        private fun mayCreate(manager: NotificationManager): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            val old = manager.getNotificationChannel(LEGACY) ?: return true
            // Earlier Android releases cannot distinguish choosing the default
            // ringtone from never having customized this channel. Leave it alone.
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
            return manager.areNotificationsEnabled() &&
                !old.hasUserSetImportance() && !old.hasUserSetSound() &&
                old.importance == NotificationManager.IMPORTANCE_HIGH &&
                old.sound == Settings.System.DEFAULT_NOTIFICATION_URI &&
                old.shouldVibrate() && old.vibrationPattern == null &&
                !old.shouldShowLights() && old.canShowBadge() && !old.canBypassDnd()
        }

        private const val LEGACY = "azaman_alerts"
        private const val CURRENT = "azaman_alerts_v2"
    }
}
