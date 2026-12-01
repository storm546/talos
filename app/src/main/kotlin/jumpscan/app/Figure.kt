package jumpscan.app

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject
import java.time.DayOfWeek
import java.time.format.TextStyle

// The Talos figure on Today (SPEC 10.9), set in Leonardo's circle and square (public domain): the circle carries the
// day's goals as rings, the square's base the week's training days, the square's frame today's readiness, and each
// muscle of the body fills with this week's sets. The streak sits at the talus, the ankle bone. Tap turns the body
// round. The body outlines are react-native-body-highlighter's (MIT), converted by app/tools/body_model.js.

internal val FIGURE_STYLES = listOf("vitruvian", "off")

/** Catalogue muscles to the parts of the body model. */
private val MUSCLE_PART = mapOf("chest" to "chest", "front_delts" to "deltoids", "side_delts" to "deltoids", "rear_delts" to "deltoids",
    "traps" to "trapezius", "lats" to "upper-back", "upper_back" to "upper-back", "lower_back" to "lower-back", "biceps" to "biceps",
    "triceps" to "triceps", "forearms" to "forearm", "abs" to "abs", "obliques" to "obliques", "glutes" to "gluteal",
    "abductors" to "gluteal", "quads" to "quadriceps", "hamstrings" to "hamstring", "adductors" to "adductors", "calves" to "calves",
    "neck" to "neck")
private val PLAIN_PARTS = setOf("hair", "head", "hands", "feet", "ankles", "knees")

/** Calories, protein, steps: the app's own colours for them, readable on light and dark. */
private val RING_COLOURS = listOf(R.color.accent, R.color.macro_protein, R.color.macro_fat)

internal class FigureGoal(val label: String, val fraction: Double?, val reading: String, val card: String)

private class BodyModel(val parts: List<Pair<String, Path>>, val outline: Path?, val bounds: RectF)

private fun Context.bodyModel(sex: String, side: String): BodyModel {
    val json = JSONObject(assets.open("body/$sex-$side.json").bufferedReader().use { it.readText() })
    val parts = json.getJSONArray("parts").objects().flatMap { p ->
        val slug = p.getString("slug"); val paths = p.getJSONArray("paths")
        // A path the parser cannot read is left out rather than losing Today.
        List(paths.length()) { i -> runCatching { slug to androidx.core.graphics.PathParser.createPathFromPathData(paths.getString(i)) }.getOrNull() }.filterNotNull()
    }
    val bounds = RectF().also { all -> parts.forEach { (_, path) -> RectF().also { b -> path.computeBounds(b, true); all.union(b) } } }
    return BodyModel(parts, json.optString("outline").takeIf { it.isNotEmpty() && it != "null" }
        ?.let { runCatching { androidx.core.graphics.PathParser.createPathFromPathData(it) }.getOrNull() }, bounds)
}

internal class VitruvianFigure(context: Context, private val female: Boolean, private val goals: List<FigureGoal>,
                               private val days: List<Boolean>, private val sets: Map<String, Int>, private val readiness: String,
                               private val readinessWord: String, private val streak: String, private val dayNames: List<String>) : View(context) {
    var side = "front"
        set(value) { field = value; model = context.bodyModel(if (female) "female" else "male", value); invalidate() }
    private var model = context.bodyModel(if (female) "female" else "male", side)
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeJoin = Paint.Join.ROUND; strokeCap = Paint.Cap.ROUND }
    private val ink = context.getColor(R.color.ink)
    private val faint = context.getColor(R.color.line)
    private val accent = context.getColor(R.color.accent)
    private val track = context.getColor(R.color.hover)
    private var time = 1f
    init { importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO }
    override fun onAttachedToWindow() { super.onAttachedToWindow(); time = 0f; sweepIn { time = it } }
    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val w = MeasureSpec.getSize(widthSpec); setMeasuredDimension(w, w)
    }

    private fun stroke(colour: Int, width: Float) { pen.style = Paint.Style.STROKE; pen.color = colour; pen.strokeWidth = width }
    private fun label(canvas: Canvas, text: String, x: Float, y: Float, size: Float, colour: Int, align: Paint.Align = Paint.Align.CENTER) {
        pen.style = Paint.Style.FILL; pen.color = colour; pen.textSize = size; pen.textAlign = align; pen.letterSpacing = .08f
        pen.typeface = resources.getFont(R.font.firasans_xcond_bold)
        canvas.drawText(text, x, y, pen)
    }
    private fun mix(a: Int, b: Int, t: Float) = Color.rgb((Color.red(a) + (Color.red(b) - Color.red(a)) * t).toInt(),
        (Color.green(a) + (Color.green(b) - Color.green(a)) * t).toInt(), (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * t).toInt())

    override fun onDraw(canvas: Canvas) {
        // A 400 × 400 box with a margin for the caption above and the week below.
        val s = width / 424f
        canvas.save(); canvas.scale(s, s); canvas.translate(12f, 24f)
        val cx = 200f; val cy = 172f
        val ready = when (readiness) { "good" -> accent; "take_care" -> Color.rgb(0xE8, 0x74, 0x2C); "normal" -> context.getColor(R.color.muted); else -> faint }
        // A faint square with the readiness colour on its corners only, so it does not fight the rings.
        stroke(faint, 1f); canvas.drawRect(60f, 60f, 340f, 340f, pen)
        stroke(ready, 3f); pen.strokeCap = Paint.Cap.SQUARE
        for ((x, y) in listOf(60f to 60f, 340f to 60f, 60f to 340f, 340f to 340f)) {
            val dx = if (x < cx) 22f else -22f; val dy = if (y < cy) 22f else -22f
            canvas.drawLine(x, y, x + dx, y, pen); canvas.drawLine(x, y, x, y + dy, pen)
        }
        pen.strokeCap = Paint.Cap.ROUND
        label(canvas, readinessWord.uppercase(), 56f, 54f, 10f, ready, Paint.Align.RIGHT)
        days.forEachIndexed { i, on ->
            val x0 = 60f + i * 40
            stroke(if (on) accent else faint, if (on) 4f else 1.5f); pen.strokeCap = Paint.Cap.BUTT
            canvas.drawLine(x0 + 4, 352f, x0 + 4 + 32 * (if (on) time else 1f), 352f, pen); pen.strokeCap = Paint.Cap.ROUND
            label(canvas, dayNames[i], x0 + 20, 368f, 10f, if (on) ink else faint)
        }
        stroke(faint, .8f)
        for (t in 0 until 360 step 6) {
            val a = Math.toRadians(t.toDouble()); val r0 = if (t % 30 == 0) 174f else 176f
            canvas.drawLine(cx + r0 * Math.sin(a).toFloat(), cy - r0 * Math.cos(a).toFloat(), cx + 179 * Math.sin(a).toFloat(), cy - 179 * Math.cos(a).toFloat(), pen)
        }
        // One colour per goal ring, each on a faint track of its own colour; the caption words carry the same colours.
        goals.take(3).forEachIndexed { i, g ->
            val r = 170f - i * 8
            stroke(RING_COLOURS[i].let { context.getColor(it) }, 4f); pen.alpha = 40; canvas.drawCircle(cx, cy, r, pen); pen.alpha = 255
            val f = (g.fraction ?: 0.0).coerceIn(0.0, 1.0)
            if (f > 0) canvas.drawArc(RectF(cx - r, cy - r, cx + r, cy + r), -90f, (359.9 * f * time).toFloat(), false, pen)
        }
        pen.style = Paint.Style.FILL; pen.textSize = 10f; pen.letterSpacing = .12f; pen.textAlign = Paint.Align.LEFT
        pen.typeface = resources.getFont(R.font.firasans_xcond_bold)
        val words = goals.take(3).map { g -> g.label.uppercase() + " " + (g.fraction?.let { "${Math.round(it * 100)}%" } ?: "—") }
        val gap = pen.measureText("   ·   ")
        val top = Path().apply { addArc(RectF(cx - 184, cy - 184, cx + 184, cy + 184), -160f, 140f) }
        var x = (184 * Math.toRadians(140.0).toFloat() - words.sumOf { pen.measureText(it).toDouble() }.toFloat() - gap * (words.size - 1)) / 2
        words.forEachIndexed { i, w ->
            if (i > 0) { pen.color = faint; canvas.drawTextOnPath("   ·   ", top, x, 0f, pen); x += gap }
            pen.color = context.getColor(RING_COLOURS[i]); canvas.drawTextOnPath(w, top, x, 0f, pen); x += pen.measureText(w)
        }
        // The body, fitted to the square's height, as in Leonardo's drawing.
        val b = model.bounds
        val k = 278f / b.height()
        canvas.save(); canvas.translate(cx - b.centerX() * k, 340f - b.bottom * k); canvas.scale(k, k)
        val line = 1.1f / k
        model.outline?.let { pen.style = Paint.Style.FILL; pen.color = track; canvas.drawPath(it, pen); stroke(faint, line); canvas.drawPath(it, pen) }
        var talus: RectF? = null
        for ((slug, path) in model.parts) {
            val n = sets[slug] ?: 0
            val level = when { n == 0 -> 0f; n < 6 -> .5f; n < 12 -> .8f; else -> 1f } * time
            pen.style = Paint.Style.FILL
            pen.color = if (slug in PLAIN_PARTS) mix(track, faint, .35f) else mix(track, accent, level)
            canvas.drawPath(path, pen)
            stroke(if (level > .9f) mix(accent, ink, .3f) else faint, line); canvas.drawPath(path, pen)
            if (slug == "ankles") RectF().also { r -> path.computeBounds(r, true); if (talus == null || r.centerX() > talus!!.centerX()) talus = r }
        }
        canvas.restore()
        // The streak at the talus.
        talus?.let { r ->
            val x = cx + (r.centerX() - b.centerX()) * k; val y = 340f - (b.bottom - r.centerY()) * k
            stroke(ink, .8f); canvas.drawLine(x + 3, y - 3, x + 26, y - 30, pen)
            pen.style = Paint.Style.FILL; pen.color = accent; canvas.drawCircle(x, y, 2.6f, pen)
            label(canvas, "TALUS · $streak", x + 28, y - 32, 11f, ink, Paint.Align.LEFT)
        }
        label(canvas, if (side == "front") "↻" else "↺", 334f, 334f, 14f, faint, Paint.Align.RIGHT)
        canvas.restore()
    }
}

private fun Context.figurePrefs() = getSharedPreferences("today", Context.MODE_PRIVATE)
internal fun Context.figureStyle() = figurePrefs().getString("figure", "vitruvian").takeIf { it in FIGURE_STYLES } ?: "vitruvian"

/** The figure card; with the style "off" Today keeps the three plain rings instead (dayRings). */
internal fun MainActivity.figureCard(data: JSONObject?, parent: LinearLayout, open: (String) -> Unit) {
    val panel = card(parent).apply { tag = "card-figure" }
    figureHead(panel)
    val sex = figurePrefs().getString("figure_sex", "auto")
    val female = if (sex == "auto") data?.optJSONObject("figure")?.optString("sex") == "female" else sex == "female"

    val food = data?.optJSONObject("nutrition")
    val eaten = food?.optJSONObject("eaten"); val target = food?.optJSONObject("target")
    fun goal(key: String, label: Int, unit: String): FigureGoal {
        val v = eaten?.optDouble(key) ?: 0.0; val t = target?.optDouble(key)?.takeIf { it > 0 }
        return FigureGoal(getString(label), t?.let { v / it },
            metricNumber(v, "kcal", locale) + (t?.let { "/" + metricNumber(it, "kcal", locale) } ?: "") + " $unit", "nutrition")
    }
    val stepGoal = 10_000L
    val steps = healthSteps
    val streak = data?.optJSONObject("week")?.optJSONObject("consistency")?.optJSONObject("streak")
    val weeks = streak?.optInt("weeks") ?: 0
    val goals = listOf(goal("kcal", R.string.figure_kcal, getString(R.string.unit_kcal)), goal("protein_g", R.string.figure_protein, "g"),
        FigureGoal(getString(R.string.today_steps), steps?.let { it.toDouble() / stepGoal },
            steps?.let { String.format(locale, "%,d/%,d", it, stepGoal) } ?: "—", "steps"),
        FigureGoal(getString(R.string.figure_streak), null, resources.getQuantityString(R.plurals.workout_streak_weeks, weeks, weeks), "week"))
    val days = streak?.optJSONArray("days")?.let { a -> List(a.length()) { a.optBoolean(it) } }?.takeIf { it.size == 7 } ?: List(7) { false }
    val setsJson = data?.optJSONObject("figure")?.optJSONObject("sets")
    val partSets = MUSCLE_PART.entries.groupBy({ it.value }, { setsJson?.optInt(it.key) ?: 0 }).mapValues { it.value.sum() }
        .let { it + ("tibialis" to (it["calves"] ?: 0)) }
    val readiness = data?.optJSONObject("readiness")?.optString("status").orEmpty()
    val dayNames = DayOfWeek.entries.map { it.getDisplayName(TextStyle.NARROW_STANDALONE, locale).uppercase(locale) }

    val figure = VitruvianFigure(this, female, goals, days, partSets, readiness, readinessLabel(readiness.ifEmpty { "no_data" }),
        getString(R.string.figure_streak_short, weeks), dayNames)
    panel.addView(figure, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(4) })
    figure.contentDescription = goals.joinToString(". ") { "${it.label}: ${it.reading}" } + ". " +
        readinessLabel(readiness.ifEmpty { "no_data" }) + ". " +
        getString(R.string.figure_muscles_said, setsJson?.let { j -> j.keys().asSequence().joinToString { "$it ${j.optInt(it)}" } }.orEmpty())
    figure.isClickable = true
    figure.setOnClickListener {
        figure.animate().scaleX(0f).setDuration(120).withEndAction {
            figure.side = if (figure.side == "front") "back" else "front"
            figure.animate().scaleX(1f).setDuration(120).start()
        }.start()
        figure.performHapticFeedback(android.view.HapticFeedbackConstants.CLOCK_TICK)
    }

    // The readings under the figure; each opens its card.
    val line = LinearLayout(this)
    panel.addView(line, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
    goals.forEachIndexed { index, g ->
        val cell = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(dp(8), dp(6), dp(8), dp(8)); minimumHeight = dp(52)
            background = ironStates(getColor(R.color.surface), radius = 4)
            isClickable = true; isFocusable = true; contentDescription = "${g.label}: ${g.reading}"
            RING_COLOURS.getOrNull(index)?.let { addView(View(context).apply { background = shape(getColor(it), 2) }, LinearLayout.LayoutParams(dp(18), dp(4)).apply { bottomMargin = dp(4) }) }
            addView(TextView(context).apply { text = g.label; textSize = 12f; isAllCaps = true; maxLines = 1; instrumentType(display = true); setTextColor(getColor(R.color.muted)) })
            addView(TextView(context).apply { text = g.reading; textSize = 12f; maxLines = 2; typeface = resources.getFont(R.font.jetbrainsmono_bold); setTextColor(getColor(R.color.ink)) })
            pressFeedback()
            setOnClickListener { open(g.card) }
        }
        line.addView(cell, LinearLayout.LayoutParams(0, -2, 1f).apply { if (line.childCount > 0) marginStart = dp(6) })
    }
    text(getString(R.string.figure_note), 12, parent = panel).setPadding(0, dp(8), 0, 0)
}

/** "Your day" with the Style menu; the plain rings get it too, so the figure can always be turned back on. */
internal fun MainActivity.figureHead(parent: LinearLayout) {
    val head = row(parent, center = true)
    text(getString(R.string.figure_title), 17, parent = head).apply { instrumentType(display = true); isAllCaps = true }
        .layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    button(getString(R.string.figure_change), parent = head, look = ActionTone.TEXT) {}
        .also { b -> b.setOnClickListener { figureMenu(b) }; b.layoutParams = LinearLayout.LayoutParams(-2, -2) }
}

private fun MainActivity.figureMenu(anchor: View) {
    android.widget.PopupMenu(this, anchor).apply {
        listOf("vitruvian" to R.string.figure_style_vitruvian, "off" to R.string.figure_style_off).forEachIndexed { i, (key, label) ->
            menu.add(0, i, i, label).apply { isCheckable = true; isChecked = key == figureStyle() }
                .setOnMenuItemClickListener { figurePrefs().edit().putString("figure", key).apply(); home(); true }
        }
        listOf("auto" to R.string.figure_sex_auto, "male" to R.string.figure_sex_man, "female" to R.string.figure_sex_woman).forEachIndexed { i, (key, label) ->
            menu.add(1, 10 + i, 10 + i, label).apply { isCheckable = true; isChecked = key == figurePrefs().getString("figure_sex", "auto") }
                .setOnMenuItemClickListener { figurePrefs().edit().putString("figure_sex", key).apply(); home(); true }
        }
    }.show()
}
