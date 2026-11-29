package dev.inkora.inkora

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Shader
import android.view.View
import kotlin.math.sqrt

/** The Android paper surface and the inset rectangle used for Readium layout. */
internal data class EbookPaperFrame(
    val width: Int,
    val height: Int,
    val left: Int,
    val top: Int,
    val contentWidth: Int,
    val contentHeight: Int,
) {
    val center: Float get() = left + contentWidth / 2f

    fun capture(content: View, paper: Int, textured: Boolean): Bitmap {
        // One current sheet and two adjacent sheets retain up to 48 MiB of
        // RGBA pixels. Common phone and tablet surfaces fit at native size.
        val scale = minOf(1.0, sqrt(MAX_PIXELS / (width.toDouble() * height)))
        val bitmap = Bitmap.createBitmap(
            (width * scale).toInt().coerceAtLeast(1),
            (height * scale).toInt().coerceAtLeast(1),
            Bitmap.Config.ARGB_8888,
        )
        try {
            bitmap.eraseColor(paper)
            val canvas = Canvas(bitmap)
            canvas.scale(bitmap.width.toFloat() / width, bitmap.height.toFloat() / height)
            if (textured) EbookPaperTexture.preparedTile?.let { tile ->
                val paint = Paint(Paint.FILTER_BITMAP_FLAG)
                paint.shader = BitmapShader(tile, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
                canvas.save()
                canvas.clipOutRect(left, top, left + contentWidth, top + contentHeight)
                canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
                canvas.restore()
            }
            canvas.translate(left.toFloat(), top.toFloat())
            canvas.clipRect(0, 0, contentWidth, contentHeight)
            content.draw(canvas)
            return bitmap
        } catch (error: RuntimeException) {
            bitmap.recycle()
            throw error
        }
    }

    companion object {
        private const val MAX_PIXELS = 4_194_304

        fun of(host: View, content: View): EbookPaperFrame? {
            if (host.width <= 0 || host.height <= 0 || content.width <= 0 || content.height <= 0) return null
            return EbookPaperFrame(host.width, host.height, content.left, content.top, content.width, content.height)
        }
    }
}
