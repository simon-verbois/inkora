package dev.inkora.inkora

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.os.Build
import android.view.View
import android.view.animation.DecelerateInterpolator
import kotlin.math.roundToInt
import kotlin.math.sin

/** A transient fold over the whole paper surface, including the Readium margins. */
internal class EbookPageCurl(
    private val view: View,
    val host: View,
    private val onPaperVisible: (Boolean) -> Unit,
) {
    private class Turn(
        val side: Int,
        val grabY: Float?,
        val paper: Int,
        val twoColumns: Boolean,
        val preview: () -> Bitmap?,
        val navigate: (Boolean) -> Unit,
        val frame: EbookPaperFrame,
        val textured: Boolean,
    ) {
        val width get() = frame.width
        val height get() = frame.height
        val spine = if (twoColumns) frame.center else if (side > 0) 0f else width.toFloat()
        val length = if (side > 0) width - spine else spine
        var paperVisible = false
        var progress = 0f
        var dragY = 0f
        var releaseProgress = 0f
        var released: Boolean? = null
        var committed = false
        var captureFailed = false
        var shader: BitmapShader? = null
        var bitmap: Bitmap? = null
        var neighbor: Bitmap? = null
        var neighborShader: BitmapShader? = null

        fun resolveNeighbor(): Bitmap? {
            if (neighbor == null) {
                neighbor = preview()
                neighborShader = neighbor?.let { BitmapShader(it, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP) }
            }
            return neighbor
        }
    }

    private var turn: Turn? = null
    private var animator: ValueAnimator? = null
    private val expire = Runnable { cancel() }
    private val layout = View.OnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
        val active = turn
        if (active != null && active.frame != frame()) cancel()
    }
    private val positions = FloatArray(MAX_VERTICES * 2)
    private val texels = FloatArray(positions.size)
    private val colors = IntArray(positions.size / 2)
    private val paperColors = IntArray(colors.size)
    private val path = Path()
    private val source = Rect()
    private val target = RectF()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val overlay = object : Drawable() {
        override fun draw(canvas: Canvas) {
            val active = turn ?: return
            val bitmap = active.bitmap ?: return
            val neighbor = active.neighbor
            // Without actual content to uncover, keep the live page in place.
            if (!active.committed && neighbor == null) return
            renderedFrames++
            val width = active.width.toFloat()
            val height = active.height.toFloat()
            val progress = active.progress
            val spine = active.spine
            val length = active.length
            paint.shader = null
            paint.color = active.paper
            val turningStart = if (active.side > 0) spine else 0f
            val turningEnd = if (active.side > 0) width else spine
            if (neighbor != null) {
                val start = if (active.twoColumns) turningStart else 0f
                val end = if (active.twoColumns) turningEnd else width
                spreadSection(canvas, neighbor, start, end, width, height)
                if (progress > 0 && active.released == null) underlayFrames++
            }
            if (active.twoColumns) {
                val stationaryStart = if (active.side > 0) 0f else spine
                val stationaryEnd = if (active.side > 0) spine else width
                spreadSection(canvas, if (active.committed && progress >= .86f) neighbor ?: bitmap else bitmap,
                    stationaryStart, stationaryEnd, width, height)
            }
            var grab = (active.grabY ?: height).coerceIn(0f, height)
            if (grab < height * .14f) grab = 0f
            if (grab > height * .86f) grab = height
            val follow = when (active.released) {
                true -> (1 - progress) / maxOf(.001f, 1 - active.releaseProgress)
                false -> progress / maxOf(.001f, active.releaseProgress)
                null -> 1f
            }
            val pull = if (active.grabY == null) {
                -height * .15f * sin(PI * progress)
            } else {
                active.dragY * follow.coerceIn(0f, 1f) * (progress / .055f).coerceIn(0f, 1f)
            }
            val fold = EbookPageFold(length, height, grab, progress, pull)
            if (active.released == null && kotlin.math.abs(fold.normal.y) > .04f) diagonalFrames++
            shadow(canvas, fold, spine, active.side, fold.radius, fold.radius + length * .12f * fold.lift)
            face(canvas, active, fold, bitmap, spine, back = false)
            castShadow(canvas, active, fold)
            face(canvas, active, fold, bitmap, spine, back = true)
        }

        override fun setAlpha(alpha: Int) = Unit
        override fun setColorFilter(colorFilter: ColorFilter?) = Unit
        @Deprecated("Drawable opacity is no longer used")
        override fun getOpacity() = PixelFormat.TRANSLUCENT
    }

    private fun spreadSection(canvas: Canvas, bitmap: Bitmap, start: Float, end: Float, width: Float, height: Float) {
        source.set(
            (start * bitmap.width / width).roundToInt(), 0,
            (end * bitmap.width / width).roundToInt(), bitmap.height,
        )
        target.set(start, 0f, end, height)
        canvas.drawBitmap(bitmap, source, target, paint)
    }

    private fun shadow(
        canvas: Canvas,
        fold: EbookPageFold,
        spine: Float,
        side: Int,
        start: Float,
        end: Float,
    ) {
        if (end - start < .5f) return
        val points = fold.band(start, end)
        if (points.size < 3) return
        path.rewind()
        path.moveTo(spine + side * points[0].x, points[0].y)
        for (index in 1 until points.size) {
            path.lineTo(spine + side * points[index].x, points[index].y)
        }
        path.close()
        val dark = fold.axis + fold.normal * start
        val light = fold.axis + fold.normal * end
        val alpha = 84 * fold.lift
        paint.color = Color.WHITE
        paint.shader = LinearGradient(
            spine + side * dark.x, dark.y, spine + side * light.x, light.y,
            intArrayOf(alpha.roundToInt() shl 24, (alpha * .36f).roundToInt() shl 24, Color.TRANSPARENT),
            SHADOW_STOPS, Shader.TileMode.CLAMP,
        )
        canvas.drawPath(path, paint)
        paint.shader = null
    }

    private fun castShadow(canvas: Canvas, active: Turn, fold: EbookPageFold) {
        val feather = fold.radius * .7f
        if (feather < 1f) return
        val flap = fold.band(PI * fold.radius / 2, Float.POSITIVE_INFINITY)
        if (flap.size < 3) return
        val outline = ArrayList<EbookPageFold.Point>(flap.size * 4)
        for (index in flap.indices) {
            val start = flap[index]
            val end = flap[(index + 1) % flap.size]
            for (step in 0..3) {
                val point = start + (end - start) * (step * .25f)
                val projected = fold.perspective(point)
                val depth = fold.depth(point)
                outline.add(EbookPageFold.Point(
                    active.spine + active.side * (projected.x + .46f * depth),
                    projected.y + .28f * depth,
                ))
            }
        }
        path.rewind()
        path.moveTo(outline[0].x, outline[0].y)
        var signedArea = 0f
        for (index in outline.indices) {
            val point = outline[index]
            val next = outline[(index + 1) % outline.size]
            path.lineTo(next.x, next.y)
            signedArea += point.x * next.y - next.x * point.y
        }
        path.close()
        val direction = if (signedArea > 0) 1f else -1f
        val umbra = ((fold.lift * 52).roundToInt() shl 24)
        paint.color = umbra
        canvas.drawPath(path, paint)

        // A transparent outer ring gives a continuous penumbra on the GPU.
        fun outward(edge: EbookPageFold.Point) =
            EbookPageFold.Point(edge.y, -edge.x) * (direction / maxOf(.001f, edge.length()))
        val outer = outline.mapIndexed { i, point ->
            val before = point - outline[(i + outline.lastIndex) % outline.size]
            val after = outline[(i + 1) % outline.size] - point
            val normal = outward(before) + outward(after)
            point + normal * (feather / maxOf(1f, normal.length()))
        }
        var count = 0
        fun vertex(point: EbookPageFold.Point, color: Int) {
            positions[count * 2] = point.x
            positions[count * 2 + 1] = point.y
            colors[count++] = color
        }
        for (i in outline.indices) {
            val next = (i + 1) % outline.size
            vertex(outline[i], umbra)
            vertex(outer[i], 0)
            vertex(outline[next], umbra)
            vertex(outline[next], umbra)
            vertex(outer[i], 0)
            vertex(outer[next], 0)
        }
        paint.color = Color.WHITE
        canvas.drawVertices(
            Canvas.VertexMode.TRIANGLES, count * 2, positions, 0,
            null, 0, colors, 0, null, 0, 0, paint,
        )
    }

    private fun face(
        canvas: Canvas,
        active: Turn,
        fold: EbookPageFold,
        bitmap: Bitmap,
        spine: Float,
        back: Boolean,
    ) {
        val actualVerso = back && active.twoColumns && active.neighborShader != null
        val print = if (actualVerso) active.neighbor!! else bitmap
        val showsThrough = back && !actualVerso
        var count = 0
        fold.triangles(back) { point ->
            val projected = fold.perspective(point)
            positions[count * 2] = spine + active.side * projected.x
            positions[count * 2 + 1] = projected.y
            val sample = if (actualVerso) {
                spine - active.side * point.x * ((active.width - active.length) / active.length)
            } else {
                spine + active.side * point.x
            }
            texels[count * 2] = sample * print.width / active.width
            texels[count * 2 + 1] = point.y * print.height / active.height
            val shade = 1 - .28f * sin(fold.angle(point))
            val grey = (255 * shade).roundToInt()
            colors[count] = Color.rgb(grey, grey, grey)
            if (showsThrough) {
                paperColors[count] = Color.argb(
                    218,
                    (Color.red(active.paper) * shade).roundToInt(),
                    (Color.green(active.paper) * shade).roundToInt(),
                    (Color.blue(active.paper) * shade).roundToInt(),
                )
            }
            count++
        }
        if (count == 0) return
        if (actualVerso && active.released == null) versoFrames++
        paint.shader = if (actualVerso) active.neighborShader else active.shader
        paint.color = Color.WHITE
        canvas.drawVertices(
            Canvas.VertexMode.TRIANGLES, count * 2, positions, 0,
            texels, 0, colors, 0, null, 0, 0, paint,
        )
        paint.shader = null
        if (showsThrough) canvas.drawVertices(
            Canvas.VertexMode.TRIANGLES, count * 2, positions, 0,
            null, 0, paperColors, 0, null, 0, 0, paint,
        )
    }

    var underlayFrames = 0
        private set
    var versoFrames = 0
        private set
    var diagonalFrames = 0
        private set
    var captures = 0
        private set
    var renderedFrames = 0
        private set
    var columns = 1
    val busy: Boolean get() = turn != null
    val dragging: Boolean get() = turn?.let { it.released == null } == true

    init {
        view.addOnLayoutChangeListener(layout)
        host.addOnLayoutChangeListener(layout)
    }

    fun frame(): EbookPaperFrame? = EbookPaperFrame.of(host, view)

    fun start(
        side: Int,
        grabY: Float?,
        paper: Int,
        textured: Boolean,
        preview: () -> Bitmap?,
        navigate: (Boolean) -> Unit,
    ): Boolean {
        if (!supported || turn != null || !view.isShown || !view.isAttachedToWindow ||
            view.width <= 0 || view.height <= 0) return false

        val frame = frame() ?: return false
        val active = Turn(side, grabY, paper, columns > 1, preview, navigate, frame, textured)
        turn = active
        // Flutter can composite the platform view into a separate texture.
        // Draw just the publication to avoid capturing the surrounding window.
        view.postOnAnimation { capture(active) }
        keepAlive()
        return true
    }

    private fun capture(active: Turn) {
        if (turn !== active) return
        if (active.frame != frame()) {
            fallback(active)
            return
        }
        try {
            val bitmap = active.frame.capture(view, active.paper, active.textured, MAX_PIXELS)
            active.bitmap = bitmap
            active.shader = BitmapShader(bitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            active.resolveNeighbor()
            overlay.setBounds(0, 0, active.width, active.height)
            host.overlay.add(overlay)
            captures++
            updatePaperVisibility(active)
            overlay.invalidateSelf()
            active.released?.let { animate(active, it) }
        } catch (_: RuntimeException) {
            active.captureFailed = true
            if (active.released != null) fallback(active)
        }
    }

    private fun updatePaperVisibility(active: Turn) {
        if (active.paperVisible || active.bitmap == null ||
            (active.neighbor == null && !active.committed)) return
        active.paperVisible = true
        onPaperVisible(true)
    }

    fun move(dx: Float, dy: Float) {
        val active = turn ?: return
        if (active.released != null) return
        active.dragY = dy
        active.progress = (-active.side * dx / (2 * active.length)).coerceIn(0f, .98f)
        overlay.invalidateSelf()
        keepAlive()
    }

    fun releaseDrag(dx: Float, dy: Float, threshold: Float) {
        val active = turn ?: return
        move(dx, dy)
        release(-active.side * dx >= threshold)
    }

    fun release(commit: Boolean) {
        val active = turn ?: return
        if (active.released != null) return
        if (active.grabY != null && active.resolveNeighbor() == null) {
            active.released = commit
            fallback(active)
            return
        }
        active.releaseProgress = active.progress
        active.released = commit
        view.removeCallbacks(expire)
        when {
            active.bitmap != null -> animate(active, commit)
            active.captureFailed -> fallback(active)
        }
    }

    private fun fallback(active: Turn) {
        cancel()
        if (active.released == true) active.navigate(true)
    }

    private fun animate(active: Turn, commit: Boolean) {
        active.resolveNeighbor()
        active.committed = commit
        updatePaperVisibility(active)
        if (commit) active.navigate(false)
        animator = ValueAnimator.ofFloat(active.progress, if (commit) 1f else 0f).apply {
            duration = if (commit) (320 - 160 * active.progress).toLong() else 165
            interpolator = DecelerateInterpolator(1.5f)
            addUpdateListener {
                active.progress = it.animatedValue as Float
                overlay.invalidateSelf()
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    if (turn === active) this@EbookPageCurl.cancel()
                }
            })
            start()
        }
    }

    fun previewReady() {
        val active = turn ?: return
        if (active.resolveNeighbor() != null) {
            updatePaperVisibility(active)
            overlay.invalidateSelf()
        }
    }

    private fun keepAlive() {
        view.removeCallbacks(expire)
        view.postDelayed(expire, 1800)
    }

    fun cancel() {
        val active = turn
        turn = null
        view.removeCallbacks(expire)
        val animation = animator
        animator = null
        animation?.cancel()
        host.overlay.remove(overlay)
        if (active?.paperVisible == true) onPaperVisible(false)
        // Hardware rendering may still reference the last display list.
        // Release our reference and let Android retire the uploaded bitmap.
        active?.shader = null
        active?.bitmap = null
    }

    fun close() {
        view.removeOnLayoutChangeListener(layout)
        host.removeOnLayoutChangeListener(layout)
        host.setOnTouchListener(null)
        cancel()
    }

    companion object {
        val supported: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        private const val MAX_PIXELS = 1_048_576
        private const val MAX_VERTICES = 13 * 12
        private val SHADOW_STOPS = floatArrayOf(0f, .5f, 1f)
        private const val PI = 3.1415927f
    }
}
