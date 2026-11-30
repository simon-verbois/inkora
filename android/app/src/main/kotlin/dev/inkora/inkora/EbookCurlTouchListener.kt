package dev.inkora.inkora

import android.graphics.PointF
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import kotlin.math.abs

/**
 * Edge drag recognizer for the page curl. Attached to the paper margin host
 * ([marginContent] set) or to a page WebView, where text selection and taps
 * keep priority until a horizontal drag is recognized.
 */
internal class EbookCurlTouchListener(
    private val surface: View,
    private val curl: EbookPageCurl,
    private val marginContent: View?,
    private val canCurl: () -> Boolean,
    private val selectingText: () -> Boolean,
    private val beginDrag: (grab: PointF, dx: Float, dy: Float) -> Boolean,
) : View.OnTouchListener {
    private val configuration = ViewConfiguration.get(surface.context)
    private val slop = configuration.scaledTouchSlop
    private val maxVelocity = configuration.scaledMaximumFlingVelocity.toFloat()
    private val inMargin = marginContent != null
    private val surfaceLocation = IntArray(2)
    private val paperLocation = IntArray(2)
    private var start: PointF? = null
    private var grab: PointF? = null
    private var ownsDrag = false
    private var folding = false
    private var moved = false
    private var velocity: VelocityTracker? = null
    private var lastMoveTime = 0L
    private fun clearTouch() {
        start = null
        velocity?.recycle()
        velocity = null
    }

    override fun onTouch(view: View, event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            clearTouch()
            grab = null
            ownsDrag = false
            folding = false
            moved = false
            if (!canCurl() || (!inMargin && selectingText())) return false
            if (marginContent != null && event.x >= marginContent.left && event.x < marginContent.right &&
                event.y >= marginContent.top && event.y < marginContent.bottom) return false

            surface.getLocationInWindow(surfaceLocation)
            curl.host.getLocationInWindow(paperLocation)
            grab = PointF(
                event.x + surfaceLocation[0] - paperLocation[0],
                event.y + surfaceLocation[1] - paperLocation[1],
            )
            start = PointF(event.x, event.y)
            velocity = VelocityTracker.obtain().apply { addMovement(event) }
            lastMoveTime = event.eventTime
            if (!inMargin) surface.parent?.requestDisallowInterceptTouchEvent(true)
            return inMargin
        }
        val origin = start ?: return ownsDrag
        val paperGrab = grab ?: return ownsDrag
        val dx = event.x - origin.x
        val dy = event.y - origin.y
        when (event.actionMasked) {
            MotionEvent.ACTION_MOVE -> {
                velocity?.addMovement(event)
                lastMoveTime = event.eventTime
                if (ownsDrag) {
                    if (folding) curl.move(dx, dy)
                } else if (!inMargin && (selectingText() || !moved &&
                    event.eventTime - event.downTime >= ViewConfiguration.getLongPressTimeout())) {
                    clearTouch()
                } else if (abs(dx) > slop && abs(dx) > abs(dy) && canCurl()) {
                    ownsDrag = true
                    if (!inMargin) {
                        // End WebView's tap/selection stream before its
                        // native paginator sees the horizontal movement.
                        val cancel = MotionEvent.obtain(event)
                        cancel.action = MotionEvent.ACTION_CANCEL
                        surface.onTouchEvent(cancel)
                        cancel.recycle()
                    }
                    folding = beginDrag(paperGrab, dx, dy)
                } else if (abs(dx) > slop || abs(dy) > slop) {
                    moved = true
                }
            }
            MotionEvent.ACTION_UP -> {
                if (folding && curl.dragging) {
                    // A finger held still before release has no momentum.
                    val releaseTracker = if (event.eventTime - lastMoveTime <= 40L) {
                        velocity?.apply {
                            addMovement(event)
                            computeCurrentVelocity(1000, maxVelocity)
                        }
                    } else {
                        null
                    }
                    curl.releaseDrag(dx, dy, releaseTracker?.xVelocity ?: 0f, releaseTracker?.yVelocity ?: 0f)
                }
                clearTouch()
            }
            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> {
                if (folding && curl.dragging) curl.cancel()
                clearTouch()
            }
        }
        return ownsDrag || inMargin
    }
}
