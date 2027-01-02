package com.azaman.app

import android.content.Context
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

/** Edits only picker copies in the private cache. The original stays intact. */
@androidx.annotation.OptIn(UnstableApi::class)
class ChatClipChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "azaman/chat_clip")
    private var export: Transformer? = null
    private var output: File? = null

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method != "edit") {
                reply.notImplemented()
                return@setMethodCallHandler
            }
            if (export != null) {
                reply.error("busy", "Already editing a clip", null)
                return@setMethodCallHandler
            }
            try {
                val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                val cache = context.cacheDir.canonicalFile
                require(file.path.startsWith(cache.path + File.separator) && file.isFile)
                val start = requireNotNull(call.argument<Number>("start")).toLong()
                val end = requireNotNull(call.argument<Number>("end")).toLong()
                require(start >= 0 && start < end && end <= 120000L)
                val media = MediaItem.Builder().setUri(Uri.fromFile(file))
                    .setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(start).setEndPositionMs(end).build()).build()
                val item = EditedMediaItem.Builder(media)
                    .setRemoveAudio(call.argument<Boolean>("mute") == true).build()
                val target = File(cache, "clip-" + UUID.randomUUID() + ".mp4")
                output = target
                val listener = object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, result: ExportResult) {
                        if (output != target) return
                        if (target.length() !in 1L..52428800L) {
                            fail(reply)
                            return
                        }
                        output = null
                        export = null
                        reply.success(target.path)
                    }

                    override fun onError(composition: Composition, result: ExportResult, exception: ExportException) {
                        if (output == target) fail(reply)
                    }
                }
                export = Transformer.Builder(context).addListener(listener).build()
                export?.start(item, target.path)
            } catch (_: Exception) {
                fail(reply)
            }
        }
    }

    private fun fail(reply: MethodChannel.Result) {
        output?.delete()
        output = null
        export = null
        reply.error("edit_failed", "Could not export this clip", null)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        export?.cancel()
        export = null
        output?.delete()
        output = null
    }
}
