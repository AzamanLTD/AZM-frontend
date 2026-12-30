package com.azaman.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/** Fixed output allocation, regardless of the PDF's declared page dimensions. */
internal object ChatPdfPreview {
    private const val WIDTH = 126
    private const val HEIGHT = 162
    private val busy = AtomicBoolean(false)
    private val sessionName = Regex("azaman-documents-[a-zA-Z0-9_-]{1,64}")
    private val folderName = Regex("file-[a-zA-Z0-9_-]{1,64}")

    fun draw(context: Context, arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val session = args?.get("session") as? String
        val folder = args?.get("folder") as? String
        val length = args?.get("length") as? Int
        if (session == null || !sessionName.matches(session) ||
            folder == null || !folderName.matches(folder) ||
            length == null || length !in 8..1048576 || !busy.compareAndSet(false, true)) {
            result.success(null)
            return
        }
        thread(name = "chat-pdf-preview", isDaemon = true) {
            val pixels = try {
                val file = File(File(File(context.cacheDir.canonicalFile, session), folder), "document.pdf")
                if (file.canonicalFile == file && file.isFile && file.length() == length.toLong()) {
                    render(file, length)
                } else null
            } catch (_: Exception) {
                null
            } catch (_: OutOfMemoryError) {
                null
            } finally {
                busy.set(false)
            }
            result.success(pixels)
        }
    }

    private fun render(file: File, length: Int): ByteArray? {
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            if (fd.statSize != length.toLong()) return null
            PdfRenderer(fd).use { renderer ->
                if (renderer.pageCount !in 1..256) return null
                renderer.openPage(0).use { page ->
                    if (page.width !in 1..4096 || page.height !in 1..4096) return null
                    val content = RectF(0f, 0f, page.width.toFloat(), page.height.toFloat())
                    val target = RectF(0f, 0f, WIDTH.toFloat(), HEIGHT.toFloat())
                    val transform = Matrix()
                    if (!transform.setRectToRect(content, target, Matrix.ScaleToFit.CENTER)) return null
                    val bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
                    try {
                        bitmap.eraseColor(Color.WHITE)
                        page.render(bitmap, null, transform, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val rgb = IntArray(WIDTH * HEIGHT)
                        bitmap.getPixels(rgb, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
                        val rgba = ByteArray(rgb.size * 4)
                        for (i in rgb.indices) {
                            rgba[i * 4] = Color.red(rgb[i]).toByte()
                            rgba[i * 4 + 1] = Color.green(rgb[i]).toByte()
                            rgba[i * 4 + 2] = Color.blue(rgb[i]).toByte()
                            rgba[i * 4 + 3] = 0xff.toByte()
                        }
                        return rgba
                    } finally {
                        bitmap.recycle()
                    }
                }
            }
        }
    }
}
