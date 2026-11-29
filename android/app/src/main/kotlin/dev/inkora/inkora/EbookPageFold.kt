package dev.inkora.inkora

import kotlin.math.PI
import kotlin.math.hypot
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin

/** Geometry in sheet coordinates, with x = 0 at the binding. */
internal class EbookPageFold(
    private val width: Float,
    private val height: Float,
    grabY: Float,
    progress: Float,
    dragY: Float,
) {
    data class Point(val x: Float, val y: Float) {
        operator fun plus(other: Point) = Point(x + other.x, y + other.y)
        operator fun minus(other: Point) = Point(x - other.x, y - other.y)
        operator fun times(scale: Float) = Point(x * scale, y * scale)
        fun length(): Float = hypot(x, y)
    }

    val lift = sin(PI.toFloat() * progress)
    val normal: Point
    val axis: Point
    val radius: Float
    private val anchor: Point
    private val focalLength = maxOf(width, height) * 1.3f

    init {
        val grab = Point(width, grabY)
        var corner = Point(width * (1 - 2 * progress), grabY + dragY)
        // The edge is tethered to the two fixed ends of the binding.
        val hinges = listOf(Point(0f, 0f), Point(0f, height))
        repeat(3) {
            for (hinge in hinges) {
                val reach = (grab - hinge).length()
                val offset = corner - hinge
                val length = offset.length()
                if (length > reach) corner = hinge + offset * (reach / length)
            }
        }
        val pull = grab - corner
        val distance = pull.length()
        normal = if (distance > .001f) pull * (1 / distance) else Point(1f, 0f)
        val midpoint = (grab + corner) * .5f
        val hingeClearance = normal.x * midpoint.x +
            minOf(normal.y * midpoint.y, normal.y * (midpoint.y - height))
        radius = minOf(
            hingeClearance * 2 / PI.toFloat(),
            minOf(width * .1f, distance * .18f) * (1 - progress.pow(4)),
        ).coerceAtLeast(.001f)
        axis = midpoint - normal * (PI.toFloat() * radius / 2)
        anchor = project(grab)
    }

    private fun distance(point: Point): Float {
        val offset = point - axis
        return normal.x * offset.x + normal.y * offset.y
    }

    fun angle(point: Point): Float = (distance(point) / radius).coerceIn(0f, PI.toFloat())

    fun project(point: Point): Point {
        val d = distance(point)
        if (d <= 0) return point
        val rollEnd = PI.toFloat() * radius
        val displacement = if (d < rollEnd) radius * sin(d / radius) - d else rollEnd - 2 * d
        return point + normal * displacement
    }

    fun depth(point: Point): Float = radius * (1 - cos(angle(point)))

    fun perspective(point: Point): Point {
        val projected = project(point)
        val depth = depth(point)
        if (depth == 0f) return projected
        // Keep the silhouette on the shared edge between the two faces.
        val tangent = Point(-normal.y, normal.x)
        val offset = projected - anchor
        val along = offset.x * tangent.x + offset.y * tangent.y
        return projected + tangent * (along * depth / (focalLength - depth))
    }

    fun band(start: Float, end: Float): List<Point> = clip(
        clip(
            listOf(Point(0f, 0f), Point(width, 0f), Point(width, height), Point(0f, height)),
            start,
            keepAbove = true,
        ),
        end,
        keepAbove = false,
    )

    private fun clip(points: List<Point>, edge: Float, keepAbove: Boolean): List<Point> {
        if (!edge.isFinite() || points.isEmpty()) return points
        val result = ArrayList<Point>(6)
        var previous = points.last()
        var previousDistance = distance(previous) - edge
        for (point in points) {
            val currentDistance = distance(point) - edge
            val inside = if (keepAbove) currentDistance >= 0 else currentDistance <= 0
            val previousInside = if (keepAbove) previousDistance >= 0 else previousDistance <= 0
            if (inside != previousInside) {
                result.add(previous + (point - previous) * (previousDistance / (previousDistance - currentDistance)))
            }
            if (inside) result.add(point)
            previous = point
            previousDistance = currentDistance
        }
        return result
    }

    inline fun triangles(back: Boolean, vertex: (Point) -> Unit) {
        val strips = 12
        val step = PI.toFloat() * radius / (2 * strips)
        val first = if (back) strips else 1
        val last = if (back) 2 * strips else strips
        for (i in first..last) {
            val start = (if (back) i else i - 1) * step
            val end = if (back && i == last) Float.POSITIVE_INFINITY else (if (back) i + 1 else i) * step
            val polygon = band(start, end)
            for (index in 1 until polygon.lastIndex) {
                vertex(polygon[0])
                vertex(polygon[index])
                vertex(polygon[index + 1])
            }
        }
    }
}
