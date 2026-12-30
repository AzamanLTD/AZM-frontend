package com.azaman.app

import android.app.Activity
import android.app.NotificationManager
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
        chooseChannel()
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

    private fun chooseChannel(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = activity.getSystemService(NotificationManager::class.java) ?: return false
        if (manager.getNotificationChannel(CURRENT) != null) return true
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

    private companion object {
        const val LEGACY = "azaman_alerts"
        const val CURRENT = "azaman_alerts_v2"
    }
}
