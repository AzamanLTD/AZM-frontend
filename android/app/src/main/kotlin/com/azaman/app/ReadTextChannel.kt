package com.azaman.app

import android.content.Context
import android.net.Uri
import android.os.Handler
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Reads the words in a picture with ML Kit text recognition. The picture never
 * leaves the phone. The model is delivered by Google Play services.
 *
 * What went wrong is told as a code only: a message could hold words from the
 * picture.
 *
 *   status  -> { available: Boolean, ready: Boolean }
 *   prepare -> { ready: Boolean }   asks Play services to fetch the model
 *   read    { path: String }
 *           -> [ { text, left, top, height } ]   places as shares of the size
 */
class ReadTextChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, NAME)
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(context.mainLooper)
    private var recognizer: TextRecognizer? = null

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        recognizer?.close()
        recognizer = null
        worker.shutdown()
    }

    private fun client(): TextRecognizer =
        recognizer ?: TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            .also { recognizer = it }

    private fun hasPlayServices(): Boolean =
        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) ==
            ConnectionResult.SUCCESS

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "status" -> status(result)
                "prepare" -> prepare(result)
                "read" -> read(call.argument<String>("path"), result)
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error(FAILED, null, null)
        }
    }

    private fun status(result: MethodChannel.Result) {
        if (!hasPlayServices()) {
            result.success(mapOf("available" to false, "ready" to false))
            return
        }
        ModuleInstall.getClient(context)
            .areModulesAvailable(client())
            .addOnSuccessListener {
                result.success(mapOf("available" to true, "ready" to it.areModulesAvailable()))
            }
            .addOnFailureListener {
                result.success(mapOf("available" to true, "ready" to false))
            }
    }

    private fun prepare(result: MethodChannel.Result) {
        if (!hasPlayServices()) {
            result.error(UNAVAILABLE, null, null)
            return
        }
        ModuleInstall.getClient(context)
            .installModules(ModuleInstallRequest.newBuilder().addApi(client()).build())
            .addOnSuccessListener {
                result.success(mapOf("ready" to it.areModulesAlreadyInstalled()))
            }
            .addOnFailureListener { result.error(FAILED, null, null) }
    }

    private fun read(path: String?, result: MethodChannel.Result) {
        if (path == null || !hasPlayServices()) {
            result.error(UNAVAILABLE, null, null)
            return
        }
        val recognizer = client()
        // Opening and turning the picture is slow, so it stays off the main thread.
        worker.execute {
            try {
                val image = InputImage.fromFilePath(context, Uri.fromFile(File(path)))
                recognizer.process(image)
                    .addOnSuccessListener { result.success(lines(it, image)) }
                    .addOnFailureListener { result.error(FAILED, null, null) }
            } catch (e: Exception) {
                main.post { result.error(FAILED, null, null) }
            }
        }
    }

    private fun lines(text: Text, image: InputImage): List<Map<String, Any>> {
        // Places are reported for the picture the right way up.
        val onItsSide = image.rotationDegrees % 180 != 0
        val width = (if (onItsSide) image.height else image.width).coerceAtLeast(1).toDouble()
        val height = (if (onItsSide) image.width else image.height).coerceAtLeast(1).toDouble()
        return text.textBlocks.flatMap { it.lines }.map { line ->
            val box = line.boundingBox
            mapOf(
                "text" to line.text,
                "left" to (box?.left ?: 0) / width,
                "top" to (box?.top ?: 0) / height,
                "height" to (box?.height() ?: 0) / height,
            )
        }
    }

    companion object {
        const val NAME = "azaman/read_text"
        private const val FAILED = "read_text_failed"
        private const val UNAVAILABLE = "read_text_unavailable"
    }
}
