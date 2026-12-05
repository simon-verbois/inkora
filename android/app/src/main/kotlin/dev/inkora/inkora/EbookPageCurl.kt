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
import android.graphics.PointF
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.os.Build
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.view.animation.PathInterpolator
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
        val grab: PointF?,
        val paper: Int,
        val twoColumns: Boolean,
        val preview: () -> Bitmap?,
        val prewarmed: () -> Bitmap?,
        val navigate: ((() -> Unit)?) -> Unit,
        val frame: EbookPaperFrame,
        val textured: Boolean,
    ) {
        val width get() = frame.width
        val height get() = frame.height
        val spine = if (twoColumns) frame.center else if (side > 0) 0f else width.toFloat()
        val length = if (side > 0) width - spine else spine
        // Compress the fold's travel when the opposite viewport edge is closer.
        val dragTravel = grab?.let {
            val available = if (side > 0) it.x else width - it.x
            available.coerceIn(length / 2, 2 * length)
        } ?: 2 * length
        var paperVisible = false
        var progress = 0f
        var pullY = 0f
        var releaseVelocity: Float? = null
        var verticalVelocity = 0f
        var released: Boolean? = null
        var captureFailed = false
        var shader: BitmapShader? = null
        var bitmap: Bitmap? = null
        var neighbor: Bitmap? = null
        var neighborShader: BitmapShader? = null

        fun grabWeight(): Float {
            val start = (progress / .055f).coerceIn(0f, 1f)
            return start * start
        }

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
    private val paperColors = IntArray(positions.size / 2)
    private val target = RectF()
    private val flatFront = Path()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val overlay = object : Drawable() {
        override fun draw(canvas: Canvas) {
            val active = turn ?: return
            val bitmap = active.bitmap ?: return
            val neighbor = active.neighbor ?: return
            if (active.progress <= 0f) return
            renderedFrames++
            val width = active.width.toFloat()
            val height = active.height.toFloat()
            val progress = active.progress
            val spine = active.spine
            val length = active.length
            paint.shader = null
            paint.color = Color.WHITE
            if (progress >= 1f) {
                spreadSection(canvas, neighbor, 0f, width, width, height)
                return
            }
            val turningStart = if (active.twoColumns && active.side > 0) spine else 0f
            val turningEnd = if (active.twoColumns && active.side < 0) spine else width
            spreadSection(canvas, neighbor, turningStart, turningEnd, width, height)
            if (active.released == null) underlayFrames++
            var grab = (active.grab?.y ?: height).coerceIn(0f, height)
            if (grab < height * .14f) grab = 0f
            if (grab > height * .86f) grab = height
            val pull = if (active.grab == null) {
                -height * .15f * sin(PI * progress)
            } else {
                active.pullY
            }
            val fold = EbookPageFold(length, height, grab, progress, pull)
            if (active.released == null && kotlin.math.abs(fold.normal.y) > .04f) diagonalFrames++
            // The stationary column still comes from the live WebView.
            shadow(canvas, fold, active, 0f, width)
            val flat = fold.band(Float.NEGATIVE_INFINITY, 0f)
            if (flat.size >= 3) {
                flatFront.rewind()
                flatFront.moveTo(spine + active.side * flat[0].x, flat[0].y)
                for (i in 1 until flat.size) {
                    flatFront.lineTo(spine + active.side * flat[i].x, flat[i].y)
                }
                flatFront.close()
                canvas.save()
                canvas.clipPath(flatFront)
                spreadSection(canvas, bitmap, turningStart, turningEnd, width, height)
                canvas.restore()
            }
            face(canvas, active, fold, bitmap, spine, back = false)
            face(canvas, active, fold, bitmap, spine, back = true)
        }

        override fun setAlpha(alpha: Int) = Unit
        override fun setColorFilter(colorFilter: ColorFilter?) = Unit
        @Deprecated("Drawable opacity is no longer used")
        override fun getOpacity() = PixelFormat.TRANSLUCENT
    }

    private fun spreadSection(canvas: Canvas, bitmap: Bitmap, start: Float, end: Float, width: Float, height: Float) {
        canvas.save()
        canvas.clipRect(start, 0f, end, height)
        target.set(0f, 0f, width, height)
        canvas.drawBitmap(bitmap, null, target, paint)
        canvas.restore()
    }

    private fun shadow(
        canvas: Canvas,
        fold: EbookPageFold,
        active: Turn,
        left: Float,
        right: Float,
    ) {
        val feather = fold.radius * 1.25f
        if (feather < .5f) return
        // Project the tangent of the fold onto the exposed paper.
        val tangent = fold.perspective(fold.axis + fold.normal * (PI * fold.radius / 2))
        val start = tangent - fold.normal * (feather * .22f)
        val end = tangent + fold.normal * feather
        val alpha = .23f * 255 * fold.lift
        paint.shader = LinearGradient(
            active.spine + active.side * start.x, start.y,
            active.spine + active.side * end.x, end.y,
            intArrayOf(Color.TRANSPARENT, alpha.roundToInt() shl 24, (alpha * .32f).roundToInt() shl 24, Color.TRANSPARENT),
            SHADOW_STOPS, Shader.TileMode.CLAMP,
        )
        canvas.drawRect(left, 0f, right, active.height.toFloat(), paint)
        paint.shader = null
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
            val sample = if (actualVerso) {
                spine - active.side * point.x * ((active.width - active.length) / active.length)
            } else {
                spine + active.side * point.x
            }
            positions[count * 2] = spine + active.side * projected.x
            positions[count * 2 + 1] = projected.y
            texels[count * 2] = sample * print.width / active.width
            texels[count * 2 + 1] = point.y * print.height / active.height
            val shadow = fold.lift * sin(fold.angle(point))
            val shade = 1 - .17f * shadow
            paperColors[count] = if (showsThrough) {
                Color.argb(
                    218,
                    (Color.red(active.paper) * shade).roundToInt(),
                    (Color.green(active.paper) * shade).roundToInt(),
                    (Color.blue(active.paper) * shade).roundToInt(),
                )
            } else {
                (shadow * (if (back) 82 else 58)).roundToInt() shl 24
            }
            count++
        }
        if (count == 0) return
        if (actualVerso && active.released == null) versoFrames++
        paint.shader = if (actualVerso) active.neighborShader else active.shader
        paint.color = Color.WHITE
        canvas.drawVertices(
            Canvas.VertexMode.TRIANGLES, count * 2, positions, 0,
            texels, 0, null, 0, null, 0, 0, paint,
        )
        paint.shader = null
        canvas.drawVertices(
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
    var ignoredCenterDrags = 0
    var lastDragReleaseProgress = 0f
        private set
    var lastDragVerticalTangent = 0f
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
        grab: PointF?,
        paper: Int,
        textured: Boolean,
        preview: () -> Bitmap?,
        prewarmed: () -> Bitmap?,
        navigate: ((() -> Unit)?) -> Unit,
    ): Boolean {
        if (!supported || turn != null || !view.isShown || !view.isAttachedToWindow ||
            view.width <= 0 || view.height <= 0) return false

        val frame = frame() ?: return false
        val active = Turn(side, grab, paper, columns > 1, preview, prewarmed, navigate, frame, textured)
        turn = active
        // A sheet captured while idle avoids drawing the page at turn start.
        val ready = prewarmed()
        if (ready != null) {
            install(active, ready)
        } else {
            // Flutter can composite the platform view into a separate texture.
            // Draw just the publication to avoid capturing the surrounding window.
            view.postOnAnimation { capture(active) }
        }
        keepAlive()
        return true
    }

    private fun install(active: Turn, bitmap: Bitmap) {
        active.bitmap = bitmap
        active.shader = BitmapShader(bitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        active.resolveNeighbor()
        overlay.setBounds(0, 0, active.width, active.height)
        host.overlay.add(overlay)
        captures++
        updatePaperVisibility(active)
        overlay.invalidateSelf()
        active.released?.let { animate(active, it) }
    }

    private fun capture(active: Turn) {
        if (turn !== active) return
        if (active.frame != frame()) {
            fallback(active)
            return
        }
        try {
            val bitmap = active.prewarmed() ?: active.frame.capture(view, active.paper, active.textured)
            install(active, bitmap)
        } catch (_: RuntimeException) {
            active.captureFailed = true
            if (active.released != null) fallback(active)
        }
    }

    private fun updatePaperVisibility(active: Turn) {
        if (active.paperVisible || active.progress <= 0f ||
            active.bitmap == null || active.neighbor == null) return
        active.paperVisible = true
        onPaperVisible(true)
    }

    fun move(dx: Float, dy: Float) {
        val active = turn ?: return
        if (active.released != null) return
        active.progress = (-active.side * dx / active.dragTravel).coerceIn(0f, .98f)
        active.pullY = dy * active.grabWeight()
        updatePaperVisibility(active)
        overlay.invalidateSelf()
        keepAlive()
    }

    fun releaseDrag(dx: Float, dy: Float, velocityX: Float, velocityY: Float) {
        val active = turn ?: return
        move(dx, dy)
        lastDragReleaseProgress = active.progress
        lastDragVerticalTangent = 0f
        val velocity = -active.side * velocityX / active.dragTravel
        active.releaseVelocity = velocity
        active.verticalVelocity = velocityY
        // Match the raster reader's short, bounded coast in either direction.
        val projected = -active.side * dx / active.dragTravel + (velocity * .16f).coerceIn(-.34f, .34f)
        release(projected >= COMMIT_PROGRESS)
    }

    fun release(commit: Boolean) {
        val active = turn ?: return
        if (active.released != null) return
        active.released = commit
        view.removeCallbacks(expire)
        when {
            active.resolveNeighbor() == null || active.captureFailed -> fallback(active)
            active.bitmap != null -> animate(active, commit)
        }
    }

    private fun fallback(active: Turn) {
        if (turn !== active) return
        cancel()
        if (active.released == true) active.navigate(null)
    }

    private fun animate(active: Turn, commit: Boolean) {
        animator = ValueAnimator.ofFloat(active.progress, if (commit) 1f else 0f).apply {
            var settleMillis = if (commit) 320 - 160 * active.progress else 165f
            val velocity = active.releaseVelocity
            interpolator = if (velocity == null) {
                DecelerateInterpolator(1.5f)
            } else {
                val speed = maxOf(0f, if (commit) velocity else -velocity)
                val remaining = if (commit) 1 - active.progress else active.progress
                if (speed > 0f) {
                    settleMillis = minOf(settleMillis, maxOf(100f, 2000 * remaining / speed))
                }
                val slope = (speed * settleMillis / (1000 * maxOf(.001f, remaining))).coerceIn(0f, 3f)
                PathInterpolator(1f / 3, slope / 3, 2f / 3, 1f)
            }
            duration = settleMillis.roundToInt().toLong()
            val weight = active.grabWeight()
            val releasePull = active.pullY
            // As in the raster reader, the tangent contributes at most 4/27
            // of this value and motion comes to rest at the landing.
            val limit = active.height * .54f
            val tangent = (active.verticalVelocity * duration / 1000f).coerceIn(-limit, limit) * weight
            if (active.grab != null) lastDragVerticalTangent = tangent / active.height
            addUpdateListener {
                active.progress = it.animatedValue as Float
                if (active.grab != null) {
                    val t = (it.currentPlayTime.toFloat() / duration).coerceIn(0f, 1f)
                    val left = 1 - t
                    active.pullY = left * left * (releasePull * (1 + 2 * t) + tangent * t)
                }
                updatePaperVisibility(active)
                overlay.invalidateSelf()
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    if (turn !== active) return
                    if (commit) {
                        active.navigate {
                            host.postOnAnimation {
                                if (turn === active) this@EbookPageCurl.cancel()
                            }
                        }
                    } else {
                        this@EbookPageCurl.cancel()
                    }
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
        private const val COMMIT_PROGRESS = .60f
        private const val MAX_VERTICES = 13 * 12
        private val SHADOW_STOPS = floatArrayOf(0f, .23f, .60f, 1f)
        private const val PI = 3.1415927f
    }
}
