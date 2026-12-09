package jumpscan.app

import android.content.Context
import android.animation.ValueAnimator
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Region
import android.view.MotionEvent
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import jumpscan.core.MuscleLoad
import org.json.JSONObject
import java.time.DayOfWeek
import java.time.format.TextStyle

// Talos's front and back outlines are adapted from react-native-body-highlighter (MIT).
internal val FIGURE_STYLES = listOf("vitruvian", "off")

private val muscleParts = mapOf("chest" to "chest", "front_delts" to "deltoids", "side_delts" to "deltoids",
    "rear_delts" to "deltoids", "traps" to "trapezius", "lats" to "upper-back", "upper_back" to "upper-back",
    "lower_back" to "lower-back", "biceps" to "biceps", "triceps" to "triceps", "forearms" to "forearm",
    "abs" to "abs", "obliques" to "obliques", "glutes" to "gluteal", "abductors" to "gluteal",
    "quads" to "quadriceps", "hamstrings" to "hamstring", "adductors" to "adductors", "calves" to "calves",
    "neck" to "neck")

private data class MuscleSets(val direct: Int, val assisting: Int) {
    val exposure: Double get() = MuscleLoad.sets(direct, assisting)
    val level: Int get() = MuscleLoad.level(exposure)
}

internal fun anatomicalRegion(muscle: String, back: Boolean): String? =
    if ((back && muscle == "front_delts") || (!back && muscle == "rear_delts")) null else muscleParts[muscle]

/** The highest level among the catalogue muscles drawn as one region. */
private fun Map<String, MuscleSets>.byRegion(back: Boolean): Map<String, Int> =
    entries.mapNotNull { (muscle, sets) -> anatomicalRegion(muscle, back)?.let { it to sets.level } }
        .groupBy({ it.first }, { it.second }).mapValues { (_, values) -> values.max() }

private fun mix(a: Int, b: Int, t: Float) = Color.rgb((Color.red(a) + (Color.red(b) - Color.red(a)) * t).toInt(),
    (Color.green(a) + (Color.green(b) - Color.green(a)) * t).toInt(), (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * t).toInt())

/** The safety-yellow ramp from the empty body colour to full signal, one step per MuscleLoad level. */
private val RAMP = floatArrayOf(0f, .3f, .55f, .8f, 1f)
private fun Context.loadColour(level: Int) = mix(getColor(R.color.hover), getColor(R.color.signal), RAMP[level.coerceIn(0, 4)])
private val LEVEL_WORDS = listOf(R.string.figure_level_none, R.string.figure_level_little, R.string.figure_level_working,
    R.string.figure_level_well, R.string.figure_level_lot)

/** The levels last drawn per side and region, so a new Today only animates the muscles whose level changed. */
private val shownLevels = mutableMapOf<String, Int>()
private var shownLevelsOwner: Pair<String, Long>? = null

/** Calories, protein, steps: the app's own colours for them, readable on light and dark. */
private val RING_COLOURS = listOf(R.color.accent, R.color.macro_protein, R.color.macro_fat)

internal class FigureGoal(val label: String, val fraction: Double?, val reading: String, val card: String)

internal class BodyModel(val parts: List<Pair<String, Path>>, val outline: Path?, val bounds: RectF)

private val bodyModels = mutableMapOf<Pair<String, String>, BodyModel>()

internal fun Context.bodyModel(sex: String, side: String): BodyModel = bodyModels.getOrPut(sex to side) {
    val json = JSONObject(assets.open("body/$sex-$side.json").bufferedReader().use { it.readText() })
    val parts = json.getJSONArray("parts").objects().flatMap { p ->
        val slug = p.getString("slug"); val paths = p.getJSONArray("paths")
        // A path the parser cannot read is left out rather than losing Today.
        List(paths.length()) { i -> runCatching { slug to androidx.core.graphics.PathParser.createPathFromPathData(paths.getString(i)) }.getOrNull() }.filterNotNull()
    }
    val bounds = RectF().also { all -> parts.forEach { (_, path) -> RectF().also { b -> path.computeBounds(b, true); all.union(b) } } }
    BodyModel(parts, json.optString("outline").takeIf { it.isNotEmpty() && it != "null" }
        ?.let { runCatching { androidx.core.graphics.PathParser.createPathFromPathData(it) }.getOrNull() }, bounds)
}

private class VitruvianFigure(context: Context, female: Boolean, private val days: List<Boolean>, private val muscles: Map<String, MuscleSets>,
                               initialSide: String, private val readiness: String,
                               private val readinessWord: String, private val streak: String?, private val dayNames: List<String>,
                               private val showTraining: Boolean) : View(context) {
    private val sex = if (female) "female" else "male"
    private val front by lazy { context.bodyModel(sex, "front") }
    private val back by lazy { context.bodyModel(sex, "back") }
    var side = initialSide
        private set
    private var sets = muscles.byRegion(side == "back")
    private var from = emptyMap<String, Int>()
    fun turn() {
        side = if (side == "front") "back" else "front"
        sets = muscles.byRegion(side == "back")
        reveal()
    }
    /** Called with the region slug when a muscle is tapped; anywhere else turns the figure. */
    var onMuscle: ((String) -> Unit)? = null
    private val toModel = Matrix()
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeJoin = Paint.Join.ROUND; strokeCap = Paint.Cap.ROUND }
    private val ink = context.getColor(R.color.ink)
    private val muted = context.getColor(R.color.muted)
    private val faint = context.getColor(R.color.line)
    private val accent = context.getColor(R.color.accent)
    private val track = context.getColor(R.color.hover)
    private val ramp = List(5) { context.loadColour(it) }
    private var time = 1f
    private var animation: ValueAnimator? = null
    /** Motion only when the data changed: the fill moves from the levels last shown to the new ones. */
    private fun reveal() {
        animation?.cancel()
        if (!showTraining) { invalidate(); return }
        val key = "$side:"
        from = (model().parts.map { it.first }.toSet()).associateWith { shownLevels[key + it] ?: 0 }
        val changed = from.any { (slug, level) -> level != (sets[slug] ?: 0) }
        sets.forEach { (slug, level) -> shownLevels[key + slug] = level }
        from.keys.forEach { if (it !in sets) shownLevels[key + it] = 0 }
        time = if (changed) 0f else 1f
        if (changed) animation = sweepIn { time = it }
        invalidate()
    }
    private fun model() = if (side == "back") back else front

    override fun onAttachedToWindow() { super.onAttachedToWindow(); reveal() }
    override fun onDetachedFromWindow() { animation?.cancel(); super.onDetachedFromWindow() }
    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val w = MeasureSpec.getSize(widthSpec); setMeasuredDimension(w, w)
    }

    private fun stroke(colour: Int, width: Float) { pen.style = Paint.Style.STROKE; pen.color = colour; pen.strokeWidth = width }
    private fun label(canvas: Canvas, text: String, x: Float, y: Float, size: Float, colour: Int, align: Paint.Align = Paint.Align.CENTER) {
        pen.style = Paint.Style.FILL; pen.color = colour; pen.textSize = size; pen.textAlign = align; pen.letterSpacing = .08f
        pen.typeface = resources.getFont(R.font.firasans_xcond_bold)
        canvas.drawText(text, x, y, pen)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.action == MotionEvent.ACTION_DOWN) return true
        if (event.action != MotionEvent.ACTION_UP) return super.onTouchEvent(event)
        val point = floatArrayOf(event.x, event.y).also { toModel.mapPoints(it) }
        val hit = model().parts.lastOrNull { (slug, path) ->
            slug in muscleParts.values && RectF().also { path.computeBounds(it, true) }.contains(point[0], point[1]) &&
                Region().apply { setPath(path, Region(-2000, -2000, 4000, 4000)) }.contains(point[0].toInt(), point[1].toInt())
        }?.first
        val handler = onMuscle
        if (hit != null && handler != null) handler(hit) else performClick()
        return true
    }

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
        if (readinessWord.isNotEmpty())
            label(canvas, readinessWord.uppercase(), 60f, 48f, 11f, if (ready == faint) muted else ready, Paint.Align.LEFT)
        days.forEachIndexed { i, on ->
            val x0 = 60f + i * 40
            stroke(if (on) accent else faint, if (on) 4f else 1.5f); pen.strokeCap = Paint.Cap.BUTT
            canvas.drawLine(x0 + 4, 352f, x0 + 4 + 32 * (if (on) time else 1f), 352f, pen); pen.strokeCap = Paint.Cap.ROUND
            label(canvas, dayNames[i], x0 + 20, 368f, 10f, if (on) ink else muted)
        }
        stroke(faint, .8f)
        for (t in 0 until 360 step 6) {
            val a = Math.toRadians(t.toDouble()); val r0 = if (t % 30 == 0) 174f else 176f
            canvas.drawLine(cx + r0 * Math.sin(a).toFloat(), cy - r0 * Math.cos(a).toFloat(), cx + 179 * Math.sin(a).toFloat(), cy - 179 * Math.cos(a).toFloat(), pen)
        }
        stroke(faint, 1f)
        canvas.drawCircle(cx, cy, 170f, pen)
        canvas.drawLine(cx - 166f, cy, cx + 166f, cy, pen)
        canvas.drawLine(cx, 6f, cx, 338f, pen)
        val model = model()
        val b = model.bounds
        if (b.height() <= 0f) {
            canvas.restore()
            return
        }
        // Leonardo's canon: the height equals the square's side (280), the feet stand on its base and the groin
        // falls at its centre; the navel then sits near the circle's centre.
        val k = 280f / b.height()
        canvas.save(); canvas.translate(cx - b.centerX() * k, 340f - b.bottom * k); canvas.scale(k, k)
        Matrix().apply { setScale(k, k); postTranslate(cx - b.centerX() * k + 12f, 340f - b.bottom * k + 24f); postScale(s, s) }.invert(toModel)
        val line = 1.15f / k
        model.outline?.let { pen.style = Paint.Style.FILL; pen.color = track; canvas.drawPath(it, pen); stroke(faint, line); canvas.drawPath(it, pen) }
        var talus: RectF? = null
        for ((slug, path) in model.parts) {
            val target = sets[slug] ?: 0
            val progress = (time * 1.3f - (slug.hashCode().ushr(1) % 25) / 100f).coerceIn(0f, 1f)
            val start = from[slug] ?: 0
            pen.style = Paint.Style.FILL
            pen.color = mix(ramp[start], ramp[target], progress)
            canvas.drawPath(path, pen)
            stroke(mix(mix(faint, ink, .24f), accent, RAMP[target] * progress * .7f), line)
            canvas.drawPath(path, pen)
            if (streak != null && slug == "ankles")
                RectF().also { r -> path.computeBounds(r, true); if (talus == null || r.centerX() > talus!!.centerX()) talus = r }
        }
        canvas.restore()
        // The streak at the talus.
        talus?.let { r ->
            val x = cx + (r.centerX() - b.centerX()) * k; val y = 340f - (b.bottom - r.centerY()) * k
            stroke(ink, .8f); canvas.drawLine(x + 3, y - 3, x + 26, y - 30, pen)
            pen.style = Paint.Style.FILL; pen.color = accent; canvas.drawCircle(x, y, 2.6f, pen)
            label(canvas, "TALUS · $streak", x + 28, y - 32, 11f, ink, Paint.Align.LEFT)
        }
        canvas.restore()
    }
}

private fun Context.figurePrefs() = getSharedPreferences("today", Context.MODE_PRIVATE)
internal fun Context.figureStyle() = figurePrefs().getString("figure", "vitruvian").takeIf { it in FIGURE_STYLES } ?: "vitruvian"

/** The figure card; with the style "off" Today keeps the three plain rings instead (dayRings). */
internal fun MainActivity.figureCard(data: JSONObject?, parent: LinearLayout, visible: Set<String> = TODAY_CARDS.toSet(),
                                     open: (String) -> Unit) {
    val owner = todayAccount()?.let { it.server to it.id }
    if (owner != shownLevelsOwner || "training" !in visible) shownLevels.clear()
    shownLevelsOwner = owner
    val panel = card(parent).apply { tag = "card-figure" }
    figureHead(panel)
    val sex = figurePrefs().getString("figure_sex", "auto")
    val female = if (sex == "auto") "body" in visible && data?.optJSONObject("figure")?.optString("sex") == "female"
        else sex == "female"

    val food = data?.optJSONObject("nutrition").takeIf { "nutrition" in visible }
    val showTargets = !nutritionTargetsHidden()
    val eaten = food?.optJSONObject("eaten")
    val target = food?.optJSONObject("target").takeIf { showTargets }
    fun goal(key: String, label: Int, unit: String): FigureGoal {
        val v = eaten?.optDouble(key)?.takeIf(Double::isFinite) ?: 0.0; val t = target?.optDouble(key)?.takeIf { it > 0 }
        return FigureGoal(getString(label), t?.let { v / it },
            metricNumber(v, "kcal", locale) + (t?.let { "/" + metricNumber(it, "kcal", locale) } ?: "") + " $unit", "nutrition")
    }
    val stepGoal = 10_000L
    val steps = healthSteps.takeIf { "steps" in visible }
    val showWeek = "week" in visible
    val streak = data?.optJSONObject("week")?.optJSONObject("consistency")?.optJSONObject("streak").takeIf { showWeek }
    val weeks = streak?.optInt("weeks") ?: 0
    val goals = listOf(goal("kcal", R.string.figure_kcal, getString(R.string.unit_kcal)), goal("protein_g", R.string.figure_protein, "g"),
        FigureGoal(getString(R.string.today_steps), steps?.let { it.toDouble() / stepGoal },
            steps?.let { String.format(locale, "%,d/%,d", it, stepGoal) } ?: "—", "steps"),
        FigureGoal(getString(R.string.figure_streak), null, resources.getQuantityString(R.plurals.workout_streak_weeks, weeks, weeks), "week"))
    val days = if (showWeek) streak?.optJSONArray("days")?.let { a -> List(a.length()) { a.optBoolean(it) } }
        ?.takeIf { it.size == 7 } ?: List(7) { false } else emptyList()
    val showTraining = "training" in visible
    val figureData = data?.optJSONObject("figure").takeIf { showTraining }
    val direct = figureData?.optJSONObject("sets")
    val assisting = figureData?.optJSONObject("assisting_sets")
    val muscles = muscleParts.keys.mapNotNull { key ->
        val sets = MuscleSets(direct?.optInt(key) ?: 0, assisting?.optInt(key) ?: 0)
        if (sets.exposure > 0) key to sets else null
    }.toMap()
    val showReadiness = listOf("readiness", "sleep", "checkin").all { it in visible }
    val readiness = data?.optJSONObject("readiness")?.optString("status").takeIf { showReadiness }.orEmpty()
    val dayNames = DayOfWeek.entries.map { it.getDisplayName(TextStyle.NARROW_STANDALONE, locale).uppercase(locale) }

    val figure = VitruvianFigure(this, female, days, muscles, figurePrefs().getString("figure_side", "front") ?: "front",
        readiness, if (showReadiness) readinessLabel(readiness.ifEmpty { "no_data" }) else "",
        if (showWeek) getString(R.string.figure_streak_short, weeks) else null, dayNames, showTraining)
    panel.addView(figure, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(4) })
    fun sideLabel() = getString(if (figure.side == "front") R.string.figure_front else R.string.figure_back)
    fun turn() {
        figure.turn()
        figurePrefs().edit().putString("figure_side", figure.side).apply()
    }
    val rotate = button(sideLabel(), parent = panel, look = ActionTone.TEXT) {}.apply {
        setOnClickListener {
            turn()
            text = sideLabel()
        }
    }
    figure.setOnClickListener { rotate.performClick() }
    val leaders = muscles.entries.sortedByDescending { it.value.exposure }
    val trainedBy = figureData?.optJSONObject("exercises")
    fun setsWord(sets: Double) = if (sets % 1.0 == 0.0) sets.toInt().toString() else String.format(locale, "%.1f", sets)
    fun levelLine(key: String) = (muscles[key] ?: MuscleSets(0, 0)).let {
        getString(R.string.figure_muscle_sets, getString(LEVEL_WORDS[it.level]), setsWord(it.exposure)) }
    fun muscleSheet(title: String, keys: List<String>) = bottomSheet(title) { _, sheet ->
        keys.forEachIndexed { index, key ->
            if (index > 0) divider(sheet, inset = false)
            text(catalogueLabel("muscle", key), 17, getColor(R.color.ink), sheet).apply {
                instrumentType(display = true)
                setPadding(0, dp(10), 0, 0)
            }
            text(levelLine(key), 14, parent = sheet).setPadding(0, dp(2), 0, 0)
            muscles[key]?.let { text(getString(R.string.figure_muscle_counts, it.direct, it.assisting), 13, parent = sheet) }
            val names = trainedBy?.optJSONArray(key)?.objects()?.map { e ->
                e.optString("name_en").takeIf { locale.language == "en" && it.isNotEmpty() && it != "null" } ?: e.optString("name") }.orEmpty()
            text(if (names.isEmpty()) getString(R.string.figure_no_sets) else getString(R.string.figure_trained_by, names.joinToString(", ")),
                13, parent = sheet).setPadding(0, dp(2), 0, dp(10))
        }
    }
    if (figureData != null) figure.onMuscle = { region ->
        val back = figure.side == "back"
        val keys = muscleParts.keys.filter { anatomicalRegion(it, back) == region }.sortedByDescending { muscles[it]?.exposure ?: 0.0 }
        if (keys.isNotEmpty()) muscleSheet(keys.joinToString(" · ") { catalogueLabel("muscle", it) }, keys)
    }
    figure.contentDescription = if (!showTraining) getString(R.string.figure_title)
        else if (leaders.isEmpty()) getString(R.string.figure_no_sets)
        else getString(R.string.figure_said, leaders.joinToString("; ") { "${catalogueLabel("muscle", it.key)}: ${levelLine(it.key)}" })

    // The legend for the ramp, in the same colours as the figure.
    if (showTraining) {
        val legend = LinearLayout(this)
        panel.addView(legend, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(4) })
        LEVEL_WORDS.forEachIndexed { level, word ->
            legend.addView(LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                addView(View(context).apply { setBackgroundColor(loadColour(level)) }, LinearLayout.LayoutParams(-1, dp(8)))
                addView(TextView(context).apply { text = getString(word); textSize = 11f; maxLines = 2; setTextColor(getColor(R.color.muted)) })
            }, LinearLayout.LayoutParams(0, -2, 1f).apply { if (level > 0) marginStart = dp(4) })
        }
        legend.contentDescription = getString(R.string.figure_legend, LEVEL_WORDS.joinToString(", ") { getString(it) })
        legend.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
    }

    // The readings under the figure; each opens its card.
    val line = LinearLayout(this)
    goals.forEachIndexed { index, g ->
        if (g.card !in visible) return@forEachIndexed
        val cell = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(dp(8), dp(6), dp(8), dp(8)); minimumHeight = dp(52)
            background = ironStates(getColor(R.color.surface), radius = 4)
            isClickable = true; isFocusable = true; contentDescription = "${g.label}: ${g.reading}"
            RING_COLOURS.getOrNull(index)?.takeIf { g.card != "nutrition" || showTargets }?.let { color ->
                val progress = android.widget.ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal).apply {
                    max = 100
                    this.progress = ((g.fraction ?: 0.0).coerceIn(0.0, 1.0) * max).toInt()
                    progressTintList = android.content.res.ColorStateList.valueOf(getColor(color))
                    progressBackgroundTintList = android.content.res.ColorStateList.valueOf(getColor(R.color.line))
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                }
                addView(progress, LinearLayout.LayoutParams(-1, dp(4)).apply { bottomMargin = dp(5) })
            }
            addView(TextView(context).apply { text = g.label; textSize = 12f; isAllCaps = true; maxLines = 1; instrumentType(display = true); setTextColor(getColor(R.color.muted)) })
            addView(TextView(context).apply { text = g.reading; textSize = 12f; maxLines = 2; typeface = resources.getFont(R.font.jetbrainsmono_bold); setTextColor(getColor(R.color.ink)) })
            pressFeedback()
            setOnClickListener { open(g.card) }
        }
        line.addView(cell, LinearLayout.LayoutParams(0, -2, 1f).apply { if (line.childCount > 0) marginStart = dp(6) })
    }
    if (line.childCount > 0) panel.addView(line, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
    if (!showTraining) return
    val summary = when {
        figureData == null -> R.string.figure_no_data
        leaders.isEmpty() -> R.string.figure_no_sets
        else -> null
    }
    if (summary != null) text(getString(summary), 13, parent = panel)
    else button(getString(R.string.figure_muscle_details), parent = panel, look = ActionTone.TEXT) {
        muscleSheet(getString(R.string.figure_muscle_details), leaders.map { it.key })
    }
    text(getString(R.string.figure_note) + " " + getString(R.string.figure_tap), 12, parent = panel).setPadding(0, dp(8), 0, 0)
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
