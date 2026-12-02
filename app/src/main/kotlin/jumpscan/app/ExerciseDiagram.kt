package jumpscan.app

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.view.View
import android.widget.LinearLayout
import org.json.JSONObject

// Original Talos diagrams. Each side pose is head, shoulder, elbow, hand, hip, knee, ankle.
private val poses = mapOf(
    "squat" to listOf(
        intArrayOf(51, 15, 50, 29, 61, 43, 74, 40, 48, 57, 48, 78, 49, 98),
        intArrayOf(62, 33, 54, 46, 67, 55, 81, 52, 33, 72, 59, 76, 49, 98)),
    "bridge" to listOf(
        intArrayOf(14, 86, 28, 90, 38, 96, 48, 97, 52, 91, 73, 72, 82, 98),
        intArrayOf(14, 86, 28, 90, 38, 96, 48, 97, 53, 70, 73, 69, 82, 98)),
    "pushup" to listOf(
        intArrayOf(23, 45, 28, 56, 27, 77, 29, 98, 56, 72, 75, 84, 89, 98),
        intArrayOf(15, 74, 24, 81, 41, 79, 29, 98, 56, 89, 75, 94, 89, 98)),
    "pullup" to listOf(
        intArrayOf(50, 41, 51, 53, 51, 33, 51, 12, 51, 76, 52, 88, 52, 98),
        intArrayOf(50, 10, 52, 23, 69, 35, 51, 12, 51, 52, 51, 73, 52, 91)),
    "curl" to listOf(
        intArrayOf(49, 17, 47, 31, 48, 50, 46, 66, 46, 58, 46, 79, 46, 98),
        intArrayOf(49, 17, 47, 31, 48, 50, 60, 33, 46, 58, 46, 79, 46, 98)),
    "plank" to listOf(
        intArrayOf(24, 55, 32, 63, 31, 97, 49, 97, 55, 75, 74, 86, 89, 98)),
    "rdl" to listOf(
        intArrayOf(49, 17, 48, 31, 51, 49, 55, 66, 46, 57, 49, 78, 46, 98),
        intArrayOf(72, 47, 63, 57, 64, 72, 62, 87, 32, 63, 48, 77, 46, 98)),
    "lunge" to listOf(
        intArrayOf(51, 15, 50, 29, 49, 44, 49, 57, 48, 56, 48, 78, 49, 98, 46, 78, 45, 98),
        intArrayOf(51, 37, 50, 51, 50, 67, 50, 79, 48, 72, 70, 74, 68, 98, 38, 96, 21, 95))
)

internal fun MainActivity.exerciseDiagram(exercise: JSONObject, panel: LinearLayout) {
    val kind = builtInGuide(exercise)?.optString("diagram").orEmpty()
    val frames = poses[kind]
    val muscles = exercise.guideStrings("muscles_primary")
    if (frames == null && muscles.isEmpty()) return
    val strip = row(panel).apply { setPadding(0, dp(8), 0, dp(4)) }
    val pictures = frames.orEmpty().ifEmpty { listOf(null) }
    pictures.forEachIndexed { index, pose ->
        val label = getString(when {
            pose == null -> R.string.guide_muscle_map
            pictures.size == 1 -> R.string.guide_hold
            index == 0 -> R.string.guide_start
            else -> R.string.guide_finish
        })
        val cell = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        strip.addView(cell, LinearLayout.LayoutParams(0, -2, 1f).apply { if (index > 0) marginStart = dp(8) })
        cell.addView(GuideFigure(this, kind, pose, muscles).apply {
            background = shape(getColor(R.color.paper), 12)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams(-1, dp(124)))
        text(label, 13, getColor(R.color.muted), cell).gravity = android.view.Gravity.CENTER
    }
}

private class GuideFigure(context: Context, private val kind: String, private val pose: IntArray?,
                          private val muscles: List<String>) : View(context) {
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND }
    private val ink = context.getColor(R.color.ink)
    private val accent = context.getColor(R.color.accent)
    private val muted = context.getColor(R.color.muted)
    private val muscleMaps by lazy {
        listOf(false, true).map { back ->
            val model = context.bodyModel("male", if (back) "back" else "front")
            model to muscles.mapNotNull { anatomicalRegion(it, back) }.toSet()
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val factor = minOf(width / 112f, height / 112f)
        canvas.save()
        canvas.translate((width - 100 * factor) / 2, (height - 110 * factor) / 2)
        canvas.scale(factor, factor)
        if (pose == null) drawMuscles(canvas) else drawPose(canvas, pose)
        canvas.restore()
    }

    private fun line(c: Canvas, x: Float, y: Float, x2: Float, y2: Float, colour: Int, width: Float = 4f) {
        pen.color = colour
        pen.strokeWidth = width
        c.drawLine(x, y, x2, y2, pen)
    }

    private fun drawPose(c: Canvas, points: IntArray) {
        fun x(i: Int) = points[2 * i].toFloat()
        fun y(i: Int) = points[2 * i + 1].toFloat()
        fun link(i: Int, j: Int, colour: Int = ink) = line(c, x(i), y(i), x(j), y(j), colour)
        line(c, 9f, 102f, 95f, 102f, muted, 1f)
        if (kind == "pullup") line(c, 23f, 12f, 76f, 12f, muted, 3f)
        if (points.size == 18) { link(4, 7, muted); link(7, 8, muted); line(c, x(8) - 5, y(8) + 3, x(8), y(8), muted) }
        val drive = if (kind in setOf("squat", "lunge", "bridge", "rdl")) accent else ink
        val upper = if (kind in setOf("pushup", "pullup", "curl")) accent else ink
        link(1, 4, if (kind == "plank") accent else drive)
        link(1, 2, upper)
        link(2, 3, upper)
        link(4, 5, drive)
        link(5, 6, drive)
        if (kind != "pullup") line(c, x(6), y(6), x(6) + 8, y(6), ink)
        pen.color = ink
        c.drawCircle(x(0), y(0), 6f, pen)
        if (kind in setOf("curl", "rdl")) line(c, x(3) - 5, y(3), x(3) + 5, y(3), accent, 5f)
    }

    private fun drawMuscles(c: Canvas) {
        muscleMaps.forEachIndexed { index, (model, highlighted) ->
            val b = model.bounds
            if (b.height() <= 0f) return@forEachIndexed
            val scale = 94f / b.height()
            val center = 26f + 48f * index
            c.save()
            c.translate(center - b.centerX() * scale, 7f - b.top * scale)
            c.scale(scale, scale)
            pen.style = Paint.Style.FILL
            pen.color = muted
            model.outline?.let { c.drawPath(it, pen) }
            for ((part, path) in model.parts) {
                pen.style = Paint.Style.FILL
                pen.color = if (part in highlighted) accent else muted
                c.drawPath(path, pen)
                pen.style = Paint.Style.STROKE
                pen.color = context.getColor(R.color.paper)
                pen.strokeWidth = .55f / scale
                c.drawPath(path, pen)
            }
            c.restore()
        }
    }
}
