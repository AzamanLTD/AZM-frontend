package com.azaman.app

import android.content.Context
import android.graphics.Bitmap
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenter
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * Product Photo Studio: the on-device cut-out.
 *
 * Finds the product in a photo with ML Kit Subject Segmentation and answers
 * with a mask. The photo never leaves the phone. The model is delivered by
 * Google Play services (it adds almost nothing to the app's size); a phone
 * without Play services, or one that has not fetched the model yet, says so
 * and the studio falls back to its own plain-background cut-out and the brush.
 *
 * The Dart side sends pixels it has already decoded (and turned the right way
 * up), not a file, so the mask always lines up with what staff see.
 *
 *   status   -> { playServices: Boolean, ready: Boolean }
 *   prepare  -> { ready: Boolean }   asks Play services to fetch the model
 *   segment  { rgba: ByteArray, width: Int, height: Int }
 *            -> { alpha: ByteArray, width: Int, height: Int }
 */
class PhotoStudioChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, NAME)
    private val worker = Executors.newSingleThreadExecutor()
    private var segmenter: SubjectSegmenter? = null

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        segmenter?.close()
        segmenter = null
        worker.shutdown()
    }

    private fun client(): SubjectSegmenter =
        segmenter ?: SubjectSegmentation.getClient(
            SubjectSegmenterOptions.Builder().enableForegroundConfidenceMask().build(),
        ).also { segmenter = it }

    private fun hasPlayServices(): Boolean =
        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) ==
            ConnectionResult.SUCCESS

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "status" -> status(result)
                "prepare" -> prepare(result)
                "segment" -> segment(call, result)
                else -> result.notImplemented()
            }
        } catch (e: Throwable) {
            result.error("photo_studio_failed", e.message, null)
        }
    }

    private fun status(result: MethodChannel.Result) {
        if (!hasPlayServices()) {
            result.success(mapOf("playServices" to false, "ready" to false))
            return
        }
        ModuleInstall.getClient(context)
            .areModulesAvailable(client())
            .addOnSuccessListener {
                result.success(mapOf("playServices" to true, "ready" to it.areModulesAvailable()))
            }
            .addOnFailureListener {
                result.success(mapOf("playServices" to true, "ready" to false))
            }
    }

    private fun prepare(result: MethodChannel.Result) {
        if (!hasPlayServices()) {
            result.success(mapOf("ready" to false))
            return
        }
        val request = ModuleInstallRequest.newBuilder().addApi(client()).build()
        ModuleInstall.getClient(context)
            .installModules(request)
            .addOnSuccessListener {
                result.success(mapOf("ready" to it.areModulesAlreadyInstalled()))
            }
            .addOnFailureListener { e ->
                result.error("photo_studio_model_unavailable", e.message, null)
            }
    }

    private fun segment(call: MethodCall, result: MethodChannel.Result) {
        val rgba = call.argument<ByteArray>("rgba")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        if (rgba == null || width <= 0 || height <= 0 || rgba.size != width * height * 4) {
            result.error("photo_studio_bad_photo", "The photo could not be read.", null)
            return
        }
        if (!hasPlayServices()) {
            result.error("photo_studio_no_play_services", "Google Play services is not available.", null)
            return
        }
        // An ARGB_8888 bitmap keeps its bytes as R, G, B, A, which is what Dart sent.
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))

        client().process(InputImage.fromBitmap(bitmap, 0))
            .addOnSuccessListener(worker) { answer ->
                try {
                    val confidence = answer.foregroundConfidenceMask
                    if (confidence == null) {
                        post { result.error("photo_studio_no_mask", "No product was found.", null) }
                        return@addOnSuccessListener
                    }
                    confidence.rewind()
                    val count = minOf(confidence.remaining(), width * height)
                    val alpha = ByteArray(width * height)
                    for (i in 0 until count) {
                        val v = (confidence.get() * 255f + 0.5f).toInt()
                        alpha[i] = (if (v < 0) 0 else if (v > 255) 255 else v).toByte()
                    }
                    post {
                        result.success(mapOf("alpha" to alpha, "width" to width, "height" to height))
                    }
                } catch (e: Throwable) {
                    post { result.error("photo_studio_failed", e.message, null) }
                } finally {
                    bitmap.recycle()
                }
            }
            .addOnFailureListener { e ->
                bitmap.recycle()
                result.error("photo_studio_segment_failed", e.message, null)
            }
    }

    private fun post(block: () -> Unit) {
        android.os.Handler(context.mainLooper).post(block)
    }

    companion object {
        const val NAME = "azaman/photo_studio"
    }
}
