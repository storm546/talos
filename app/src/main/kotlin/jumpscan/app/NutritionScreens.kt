package jumpscan.app

import android.annotation.SuppressLint
import android.app.DatePickerDialog
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import org.json.JSONObject
import java.io.IOException
import java.net.URLEncoder
import java.time.LocalDate
import java.time.LocalTime
import kotlin.math.abs

internal val nutrients = linkedMapOf("kcal" to R.string.nutr_energy, "protein_g" to R.string.nutr_protein,
    "carbs_g" to R.string.nutr_carbs, "fat_g" to R.string.nutr_fat, "fibre_g" to R.string.nutr_fibre)
private val meals = linkedMapOf("breakfast" to R.string.meal_breakfast, "lunch" to R.string.meal_lunch,
    "dinner" to R.string.meal_dinner, "snack" to R.string.meal_snack)

/** Only the date and account scope travel with a diary read across activity recreation. */
internal data class DiaryLocation(val day: String, val scope: String?)

private data class RecentMeal(val day: String, val meal: String, val entries: List<JSONObject>)

private const val DEFAULT_DIARY_MEAL = "breakfast"
private var scopedMealSelection: Pair<String?, String>? = null
internal var MainActivity.diaryMeal: String
    get() = scopedMealSelection?.takeIf { it.first == diaryScope() }?.second ?: DEFAULT_DIARY_MEAL
    set(meal) { scopedMealSelection = diaryScope() to meal }
/** The last food search query, kept across the search → log → back loop and cleared on the diary. */
internal var foodSearchQuery = ""
/** True while editing an existing entry, so back returns to the diary and not the search screen. */
internal var editingFoodLog = false

/** A post-reload message with an action, shown as a snackbar once the diary has rendered. */
internal class DiarySnack(val message: String, val action: String, val onAction: () -> Unit)

internal fun MainActivity.mealName(meal: String) = getString(meals.getValue(meal))
internal fun MainActivity.goalName(goal: String) = getString(when (goal) {
    "lose" -> R.string.goal_lose
    "gain" -> R.string.goal_gain
    else -> R.string.goal_maintain
})

internal fun MainActivity.kcalText(value: Double) = "${metricNumber(value, "kcal", locale)} ${getString(R.string.unit_kcal)}"
internal fun MainActivity.gramText(value: Double) = "${short(value)} ${getString(R.string.unit_grams)}"
/** One decimal, dropped when it is zero. */
internal fun MainActivity.short(value: Double) = metricNumber(value, "grams", locale).let {
    if (it.length > 2 && it[it.length - 2] in ".," && it.last() == '0') it.dropLast(2) else it
}

internal fun MainActivity.foodName(food: JSONObject): String = listOf(if (locale.language == "bg") "name_bg" else "name_en",
    "name_bg", "name_en", "name", "label").firstNotNullOfOrNull { key -> food.optString(key).takeIf { !food.isNull(key) && it.isNotBlank() } }
    ?: getString(R.string.nutr_quick)

/** Servings a food offers, its own first, always with 100 g and plain grams. */
internal fun servingsOf(food: JSONObject): List<Pair<String, Double>> {
    val listed = food.optJSONArray("servings")?.objects().orEmpty().mapNotNull { serving ->
        val grams = serving.optDouble("grams")
        val label = serving.optString("label")
        if (grams.isFinite() && grams > 0 && label.isNotBlank()) label to grams else null
    }
    return (listed + ("100 g" to 100.0) + ("g" to 1.0)).distinctBy { it.first }
}

/** Recipe portions come as a count and unit (SPEC 7.4); the label is built here in the app's language. Other labels show as typed. */
internal fun MainActivity.servingName(label: String, food: JSONObject? = null): String {
    val serving = food?.optJSONArray("servings")?.objects()?.firstOrNull { it.optString("label") == label }
    val unit = serving?.optString("unit")?.takeIf { it.isNotBlank() } ?: label.takeIf { it == "serving" || it == "recipe" } ?: return localServing(label)
    val count = serving?.optDouble("count", 1.0)?.takeIf { it.isFinite() && it > 0 } ?: 1.0
    val name = getString(if (unit == "recipe") R.string.recipe_unit_recipe else R.string.recipe_serving)
    return if (count == 1.0) name else "${short(count)} $name"
}

private val SERVING_WORDS = listOf("fl oz" to "течни унции", "oz" to "унции", "cups" to "чаши", "cup" to "чаша", "tbsp" to "с. л.",
    "tsp" to "ч. л.", "slices" to "филии", "slice" to "филия", "pieces" to "бр.", "piece" to "бр.", "large" to "голямо",
    "medium" to "средно", "small" to "малко", "lb" to "фунт", "g" to "г").map { (en, bg) -> Regex("\\b$en\\b") to bg }

/** Catalogue portions are USDA English ("1 cup (128 g)"); in Bulgarian known units are translated, otherwise "порция".
 *  Callers already show the grams, so a trailing "(128 g)" is dropped. The stored label stays as it is. */
private fun MainActivity.localServing(label: String): String {
    if (locale.language != "bg") return label
    val words = SERVING_WORDS.fold(label.replace(Regex("""\s*\([\d.,]+ g\)$"""), "")) { text, (en, bg) -> text.replace(en, bg) }
    return if (Regex("[A-Za-z]").containsMatchIn(words) || words.isBlank()) getString(R.string.recipe_serving) else words
}

/** The reference a log carries: a stored food (recipes are backed by one) or a catalogue food, stored by the server on first use. */
private fun foodReference(food: JSONObject, body: JSONObject): JSONObject = when {
    food.has("id") && !food.isNull("id") -> body.put("food_id", food.getLong("id"))
    else -> body.put("catalog_id", food.get("catalog_id"))
}

internal fun MainActivity.nutritionBack() = nutritionHome(diaryDay)

internal fun MainActivity.nutritionHome(day: String = diaryDay, message: String? = null, snack: DiarySnack? = null) {
    diaryDay = day
    foodSearchQuery = ""
    val api = featureApi()
    val athlete = athleteId()
    val location = DiaryLocation(day, diaryScope())
    work(getString(R.string.feature_loading), {
        val summary = api.obj("/api/athletes/$athlete/nutrition/summary?day=$day")
        val foods = mutableListOf<JSONObject>()
        do {
            val batch = api.array("/api/food-logs?from=$day&to=$day&limit=100&offset=${foods.size}")
            foods.addAll(batch)
        } while (batch.size == 100)
        val date = LocalDate.parse(day)
        val recent = runCatching {
            val logs = api.array("/api/food-logs?from=${date.minusDays(14)}&to=${date.minusDays(1)}&limit=100")
            // The final day may straddle the request limit. A repeat preview needs the whole meal.
            if (logs.size < 100) logs else logs.dropLastWhile { it.optString("day") == logs.last().optString("day") }
        }.getOrDefault(emptyList()).groupBy { it.optString("day") to it.optString("meal") }
            .mapNotNull { (slot, entries) ->
                if (slot.second in meals && slot.first < day && runCatching { LocalDate.parse(slot.first) }.isSuccess)
                    RecentMeal(slot.first, slot.second, entries.asReversed()) else null
            }
            .distinctBy { it.meal }
        Triple(summary, foods, recent)
    }, { (summary, foods, recent) -> nutritionDay(location, message, summary, foods, recent, snack) }, {
        nutritionDay(location, listOfNotNull(message, it).joinToString("\n"), null, emptyList())
    })
    page.tag = location
}

private fun MainActivity.dayStepper(day: String, picked: (String) -> Unit) {
    val date = LocalDate.parse(day)
    val onToday = date == LocalDate.parse(todayLocal())
    val line = row(top = 2, center = true)
    fun step(description: Int, days: Long) {
        val control = android.widget.ImageButton(this).apply {
            setImageDrawable(lineIcon("chevron", getColor(R.color.accent)))
            rotation = if (days < 0) 180f else 0f
            contentDescription = getString(description)
            background = android.graphics.drawable.RippleDrawable(
                ColorStateList.valueOf(getColor(R.color.hover)), null, shape(Color.WHITE, 20)
            )
            setOnClickListener { picked(date.plusDays(days).toString()) }
        }
        line.addView(control, LinearLayout.LayoutParams(dp(48), dp(48)))
    }
    step(R.string.nutr_previous_day, -1)
    // The date is a quiet tappable line (DESIGN.md), not a big button; today is named for the day we are on.
    text(if (onToday) getString(R.string.ui_today) else localDate(day, locale), 15, getColor(R.color.ink), line).apply {
        gravity = Gravity.CENTER
        instrumentType(numeric = true)
        minimumHeight = dp(48)
        layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
        isClickable = true; isFocusable = true
        setOnClickListener {
            DatePickerDialog(this@dayStepper, { _, year, month, dayOfMonth -> picked(LocalDate.of(year, month + 1, dayOfMonth).toString()) },
                date.year, date.monthValue - 1, date.dayOfMonth).show()
        }
    }
    step(R.string.nutr_next_day, 1)
    // One tap back to today when browsing another day.
    if (!onToday) button(getString(R.string.nutr_back_today), look = ActionTone.TEXT) {
        picked(todayLocal())
    }.apply { gravity = Gravity.CENTER; textSize = 13f; setPadding(0, 0, 0, 0) }
}

internal fun MainActivity.iconButton(icon: String, description: String, parent: LinearLayout, action: () -> Unit) = ImageView(this).apply {
    setImageDrawable(lineIcon(icon, green))
    scaleType = ImageView.ScaleType.CENTER
    contentDescription = description
    isClickable = true; isFocusable = true
    background = android.graphics.drawable.RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), null, shape(Color.WHITE, 20))
    setOnClickListener { action() }
    parent.addView(this, LinearLayout.LayoutParams(dp(44), dp(44)).apply { marginStart = dp(4) })
}

private fun MainActivity.nutritionDay(location: DiaryLocation, message: String?, summary: JSONObject?, foods: List<JSONObject>,
                                      recent: List<RecentMeal> = emptyList(), snack: DiarySnack? = null) {
    if (page.tag != location) return
    if (location.scope != diaryScope()) { openTool("nutrition"); return }
    val day = location.day
    layout(getString(R.string.nutrition_title), "nutrition")
    page.tag = location
    if (message != null) notice(message, caution = summary == null)
    dayStepper(day) { nutritionHome(it) }
    val defaultMeal = if (day == todayLocal()) suggestedMeal(LocalTime.now().hour) else DEFAULT_DIARY_MEAL
    // Keep the action below the scrolling diary and above the existing tabs.
    val shell = page.parent.parent as LinearLayout
    val footer = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(18), 0, dp(18), dp(6))
    }
    shell.addView(footer, 1, LinearLayout.LayoutParams(-1, -2))
    button(getString(R.string.nutr_log_food), primary = true, parent = footer) {
        diaryMeal = if (day == todayLocal()) suggestedMeal(LocalTime.now().hour) else DEFAULT_DIARY_MEAL
        foods(day)
    }.tag = "diary-log-food"

    val emptyMeals = recent.filter { meal -> foods.none { it.optString("meal") == meal.meal } }
    val shortcut = emptyMeals.firstOrNull { it.meal == defaultMeal } ?: emptyMeals.firstOrNull()
    if (shortcut != null) repeatMealButton(location, shortcut, page, primaryShortcut = true)
    summary?.let {
        diarySummary(it) { nutritionDay(location, message, summary, foods, recent) }
    }
    shoppingListButton(day)
    if (hasStarterGuidance(movement = false)) button(getString(R.string.cg_my_guidance), look = ActionTone.TONAL) { starterFood() }
    section(R.string.meal_timeline).setPadding(0, dp(22), 0, dp(8))
    val byMeal = summary?.optJSONObject("by_meal_kcal") ?: JSONObject()
    meals.entries.forEachIndexed { index, (meal, label) ->
        val entry = timelineEntry(index, index == meals.size - 1)
        val head = row(entry, center = true)
        text(getString(label), 17, getColor(R.color.ink), head).apply { setPadding(0, 0, 0, 0); layoutParams = LinearLayout.LayoutParams(0, -2, 1f) }
        text(if (byMeal.has(meal)) kcalText(byMeal.optDouble(meal)) else "—", 14, parent = head).apply {
            setPadding(0, 0, 0, 0); instrumentType(numeric = true); layoutParams = LinearLayout.LayoutParams(-2, -2)
        }
        iconButton("plus", getString(R.string.nutr_add_to, getString(label)), head) { diaryMeal = meal; foods(day) }
        val items = foods.filter { it.optString("meal") == meal }
        for (log in items) logRow(day, log, entry)
        recent.firstOrNull { it.meal == meal && it != shortcut }?.let { repeatMealButton(location, it, entry) }
    }
    if (foods.isNotEmpty()) text(getString(R.string.nutr_swipe_hint), 12).gravity = Gravity.CENTER
    button(getString(R.string.nutr_copy_day), look = ActionTone.TEXT) {
        val from = LocalDate.parse(day).minusDays(1).toString()
        bottomSheet(getString(R.string.nutr_copy_day), footer = { dialog, actions ->
            button(getString(R.string.nutr_copy_confirm), primary = true, parent = actions) {
                dialog.dismiss()
                if (page.tag == location && diaryScope() == location.scope) copyLogs(day, null, from)
            }
        }) { _, panel ->
            text(getString(R.string.nutr_copy_day_confirm, localDate(from, locale), localDate(day, locale)), 15, parent = panel)
        }
    }
    if (summary != null) {
        text(getString(R.string.nutr_complete_note), 14).setPadding(0, dp(14), 0, 0)
        button(getString(R.string.nutr_mark_complete)) {
            saveFeature(FeatureWrite.COMPLETE, JSONObject(), day) { _, result -> nutritionHome(day, result) }
        }
    } else button(getString(R.string.nutr_summary)) { nutritionHome(day) }
    askButton(getString(R.string.ask_food_draft, localDate(day, locale)))
    toolList(R.string.section_food_more, Tools.food)
    pendingControls()
    if (snack != null) snack(snack.message, snack.action, snack.onAction)
}

private fun Context.nutritionSettings() = getSharedPreferences("nutrition", Context.MODE_PRIVATE)
private val TodayAccount.hideTargetsKey get() = "hide_targets:${bodyScope()}"
private fun TodayAccount.hourMealKey(hour: Int) = "hour_meal:${bodyScope()}:$hour"

private fun Context.hourMealDefault(hour: Int, owner: TodayAccount? = todayAccount()): String? {
    val account = owner?.takeIf { it.id > 0 } ?: return null
    return nutritionSettings().getString(account.hourMealKey(hour), null)?.takeIf { it in meals }
}

internal fun Context.suggestedMeal(hour: Int): String = hourMealDefault(hour) ?: when (hour) {
    in 5..10 -> "breakfast"
    in 11..14 -> "lunch"
    in 17..21 -> "dinner"
    else -> "snack"
}

internal fun Context.setHourMealDefault(hour: Int, meal: String?, owner: TodayAccount) {
    if (owner.id <= 0 || owner != todayAccount() || hour !in 0..23 || (meal != null && meal !in meals)) return
    nutritionSettings().edit().apply {
        if (meal == null) remove(owner.hourMealKey(hour)) else putString(owner.hourMealKey(hour), meal)
    }.apply()
}

internal fun Context.nutritionTargetsHidden(): Boolean {
    val owner = todayAccount()?.takeIf { it.id > 0 } ?: return false
    return nutritionSettings().getBoolean(owner.hideTargetsKey, false)
}

internal fun Context.setNutritionTargetsHidden(hidden: Boolean, owner: TodayAccount? = todayAccount()): Boolean {
    if (owner == null || owner.id <= 0 || owner != todayAccount()) return false
    nutritionSettings().edit().putBoolean(owner.hideTargetsKey, hidden).apply()
    TodayWidget.refresh(this)
    return true
}

private fun MainActivity.diarySummary(summary: JSONObject, redraw: () -> Unit) {
    val totals = summary.optJSONObject("totals") ?: return
    val macros = listOf("protein_g" to R.string.macro_protein, "carbs_g" to R.string.macro_carbs, "fat_g" to R.string.macro_fat)
    val target = summary.optJSONObject("target")
    val owner = todayAccount()?.takeIf { it.id > 0 }
    val hidden = nutritionTargetsHidden()
    fun amount(key: String, format: (Double) -> String): String {
        val value = format(totals.optDouble(key, 0.0))
        val aim = target?.optDouble(key)?.takeIf { !hidden && it > 0 } ?: return value
        return getString(R.string.food_ring_of, value, format(aim))
    }
    val panel = card()
    text(amount("kcal", this::kcalText), 22, getColor(R.color.ink), panel).apply {
        instrumentType(numeric = true)
        tag = "diary-energy"
    }
    for ((key, label) in macros) {
        val value = amount(key, this::gramText)
        if (resources.configuration.fontScale > 1.3f) text(getString(R.string.nutr_macro_value, getString(label), value), 15, parent = panel)
        else valueRow(getString(label), value, panel)
    }
    val hasTarget = target != null && (listOf("kcal") + macros.map { it.first }).any { target.optDouble(it) > 0 }
    if (owner != null && (hidden || hasTarget))
        button(getString(if (hidden) R.string.nutr_show_targets else R.string.nutr_hide_targets), parent = panel, look = ActionTone.TEXT) {
            if (setNutritionTargetsHidden(!hidden, owner)) redraw()
        }.tag = "diary-toggle-targets"
}

private fun MainActivity.repeatMealButton(location: DiaryLocation, source: RecentMeal, parent: LinearLayout,
                                          primaryShortcut: Boolean = false) {
    val label = getString(R.string.nutr_repeat_meal, mealName(source.meal).lowercase(locale))
    button(label, parent = parent, look = if (primaryShortcut) ActionTone.TONAL else ActionTone.TEXT) {
        bottomSheet(label, footer = { dialog, actions ->
            button(getString(R.string.nutr_copy_confirm), primary = true, parent = actions) {
                dialog.dismiss()
                if (page.tag == location && diaryScope() == location.scope) copyLogs(location.day, source.meal, source.day)
            }
        }) { _, panel ->
            text(getString(R.string.nutr_repeat_dates, localDate(source.day, locale), localDate(location.day, locale)), 15, parent = panel)
            for (entry in source.entries) {
                val detail = if (entry.isNull("grams")) kcalText(entry.optDouble("kcal", 0.0)) else servingText(entry)
                text("${foodName(entry)} · $detail", 15, parent = panel)
            }
        }
    }.tag = if (primaryShortcut) "diary-repeat-recent" else "diary-repeat-${source.meal}"
}

private fun MainActivity.servingText(log: JSONObject): String {
    if (log.isNull("grams") || !log.has("grams")) return getString(R.string.nutr_quick)
    val grams = gramText(log.getDouble("grams"))
    val label = log.optString("serving_label").takeIf { !log.isNull("serving_label") && it.isNotBlank() && it != "100 g" && it != "g" }
    val quantity = log.optDouble("quantity")
    return if (label != null && quantity.isFinite()) "${short(quantity)} × ${servingName(label)} · $grams" else grams
}

private fun MainActivity.logRow(day: String, log: JSONObject, parent: LinearLayout) {
    val line = row(parent, center = true).apply {
        setPadding(0, dp(8), 0, dp(8))
        minimumHeight = dp(52)
        isClickable = true; isFocusable = true
        background = android.graphics.drawable.RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), null, shape(Color.WHITE, 8))
    }
    val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    line.addView(column, LinearLayout.LayoutParams(0, -2, 1f))
    text(foodName(log), 15, getColor(R.color.ink), column).setPadding(0, 0, 0, 0)
    text(servingText(log), 13, parent = column).setPadding(0, dp(2), 0, 0)
    text(number(log, "kcal"), 15, getColor(R.color.ink), line).apply {
        setPadding(0, 0, 0, 0); instrumentType(numeric = true); layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginStart = dp(8) }
    }
    line.contentDescription = "${foodName(log)}, ${servingText(log)}, ${kcalText(log.optDouble("kcal", 0.0))}"
    line.setOnClickListener { editLog(day, log) }
    swipeAway(line) { deleteLog(day, log) }
}

/** Drag a row sideways past a third of its width to remove it; a short drag springs back. */
@SuppressLint("ClickableViewAccessibility")
private fun MainActivity.swipeAway(view: View, removed: () -> Unit) {
    val slop = ViewConfiguration.get(this).scaledTouchSlop
    var start = 0f
    var dragging = false
    view.setOnTouchListener { row, event ->
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> { start = event.rawX; dragging = false; false }
            MotionEvent.ACTION_MOVE -> {
                val dx = event.rawX - start
                if (!dragging && abs(dx) > slop) {
                    dragging = true
                    row.parent.requestDisallowInterceptTouchEvent(true)
                    row.isPressed = false
                }
                if (dragging) { row.translationX = dx; row.alpha = 1f - minOf(.7f, abs(dx) / row.width) }
                dragging
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (!dragging) false else {
                    if (event.actionMasked == MotionEvent.ACTION_UP && abs(row.translationX) > row.width / 3f) {
                        row.animate().translationX(if (row.translationX > 0) row.width.toFloat() else -row.width.toFloat())
                            .alpha(0f).setDuration(160).withEndAction(removed).start()
                    } else row.animate().translationX(0f).alpha(1f).setDuration(200).setInterpolator(settle).start()
                    dragging = false
                    true
                }
            }
            else -> false
        }
    }
}

private fun MainActivity.deleteLog(day: String, log: JSONObject) {
    val api = featureApi()
    val restore = restoreLog(day, log)
    work(getString(R.string.feature_saving), { api.send("DELETE", "/api/food-logs/${log.getLong("id")}") },
        { nutritionHome(day, snack = DiarySnack(getString(R.string.nutr_deleted), getString(R.string.nutr_undo)) {
            saveFeature(FeatureWrite.FOOD, restore) { _, result -> nutritionHome(day, result) }
        }) }, { nutritionHome(day, it) })
}

/** The values a removed entry needs to be put back: its food, or its quick-add label and macros. */
private fun MainActivity.restoreLog(day: String, log: JSONObject): JSONObject {
    val body = JSONObject().put("day", day).put("meal", log.optString("meal", diaryMeal))
    if (!log.isNull("food_id")) {
        body.put("food_id", log.getLong("food_id")).put("grams", log.optDouble("grams", 100.0))
        log.optString("serving_label").takeIf { !log.isNull("serving_label") && it.isNotBlank() && it != "100 g" && it != "g" }?.let {
            body.put("serving_label", it).put("quantity", log.optDouble("quantity", 1.0))
        }
    } else {
        body.put("label", log.optString("label", getString(R.string.nutr_quick)))
        for (key in listOf("kcal", "protein_g", "carbs_g", "fat_g"))
            if (log.has(key) && !log.isNull(key)) body.put(key, log.optDouble(key, 0.0))
    }
    return body
}

private fun MainActivity.copyLogs(day: String, meal: String?, fromDay: String) {
    val body = JSONObject().put("from_day", fromDay).put("to_day", day)
    if (meal != null) body.put("from_meal", meal).put("to_meal", meal)
    saveFeature(FeatureWrite.COPY, body) { _, result -> nutritionHome(day, result) }
}

private fun MainActivity.editLog(day: String, log: JSONObject) {
    if (log.isNull("grams") || !log.has("grams")) return quickAdd(day, log)
    // The log carries the food's macros for its grams; derive per-100 g values for the picker.
    val grams = log.getDouble("grams")
    val food = JSONObject(log.toString())
    for (key in nutrients.keys) if (log.has(key) && !log.isNull(key)) food.put(key, log.getDouble(key) * 100 / grams)
    if (!food.has("servings") && log.has("serving_label") && !log.isNull("serving_label") && log.optDouble("quantity") > 0) {
        food.put("servings", org.json.JSONArray().put(JSONObject().put("label", log.getString("serving_label"))
            .put("grams", grams / log.getDouble("quantity"))))
    }
    foodLog(day, food, log)
}

/** The meal as one scrolling row of pills (DESIGN.md): one line instead of a 2×2 block of buttons. */
internal fun MainActivity.mealGrid(selected: String, picked: (String) -> Unit) {
    val scroll = android.widget.HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false; isHorizontalFadingEdgeEnabled = true; setFadingEdgeLength(dp(40)) }
    page.addView(scroll, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(10) })
    val line = LinearLayout(this)
    scroll.addView(line)
    val choices = mutableListOf<RadioButton>()
    meals.entries.forEachIndexed { index, (key, label) ->
        choices += RadioButton(this).apply {
            id = View.generateViewId()
            text = getString(label)
            textSize = 14f
            segment()
            maxLines = 1
            minHeight = dp(44)
            setPadding(dp(16), 0, dp(16), 0)
            background = android.graphics.drawable.StateListDrawable().apply {
                addState(intArrayOf(android.R.attr.state_checked), shape(getColor(R.color.accent), 22))
                addState(intArrayOf(), shape(getColor(R.color.hover), 22))
            }
            isChecked = key == selected
            contentDescription = getString(R.string.nutr_meal) + ": " + getString(label)
            setOnClickListener { choices.forEach { it.isChecked = it === this }; picked(key) }
            line.addView(this, LinearLayout.LayoutParams(-2, dp(44)).apply { if (index > 0) marginStart = dp(8) })
        }
    }
}

internal fun MainActivity.foods(day: String = diaryDay, query: String? = null, rows: List<JSONObject>? = null,
    offset: Int = 0, message: String? = null) {
    diaryDay = day
    if (rows == null) return searchFoods(day, query ?: foodSearchQuery, 0)
    layout(getString(R.string.nutr_log_food), "food_search")
    featureError(message)
    lateinit var search: EditText
    button("${mealName(diaryMeal)} · ${localDate(day, locale)}", look = ActionTone.TEXT) {
        val screenPage = page
        val account = todayAccount()
        val owner = account?.takeIf { it.id > 0 && day == todayLocal() }
        val hour = LocalTime.now().hour
        val selection = diaryMeal
        fun current() = page === screenPage && todayAccount() == account
        bottomSheet(getString(R.string.nutr_meal), footer = if (owner == null) null else { dialog, actions ->
            val saved = hourMealDefault(hour, owner)
            val clock = java.time.format.DateTimeFormatter.ofPattern(
                if (android.text.format.DateFormat.is24HourFormat(this)) "HH:mm" else "h a", locale
            ).format(LocalTime.of(hour, 0))
            if (saved != selection) {
                button(getString(R.string.nutr_set_hour_default, mealName(selection), clock), parent = actions) {
                    dialog.dismiss()
                    if (current()) setHourMealDefault(hour, selection, owner)
                }.tag = "food-search-meal-set-default"
            }
            if (saved != null) {
                button(getString(R.string.nutr_clear_hour_default, mealName(saved), clock), parent = actions, look = ActionTone.TEXT) {
                    dialog.dismiss()
                    if (current()) setHourMealDefault(hour, null, owner)
                }.tag = "food-search-meal-clear-default"
            }
        }) { dialog, panel ->
            meals.keys.forEachIndexed { index, key ->
                if (index > 0) divider(panel, inset = false)
                settingRow(if (key == selection) "check" else "index", mealName(key), null, panel) {
                    dialog.dismiss()
                    if (current()) {
                        diaryMeal = key
                        searchFoods(day, search.value(), 0)
                    }
                }.isSelected = key == selection
            }
        }
    }.tag = "food-search-meal"
    search = field(getString(R.string.nutr_search_label), query.orEmpty()).apply {
        filters = arrayOf(InputFilter.LengthFilter(100))
        imeOptions = EditorInfo.IME_ACTION_SEARCH
        hint = getString(R.string.nutr_search_hint)
        setOnEditorActionListener { _, action, _ -> (action == EditorInfo.IME_ACTION_SEARCH).also { if (it) searchFoods(day, value(), 0) } }
    }
    button(getString(R.string.nutr_search), primary = true) { searchFoods(day, search.value(), 0) }
    toolRow(UiTile(R.string.scan_short, "scan") { scanBarcode() }, UiTile(R.string.food_photo_short, "camera") { foodPhoto(day) })
    section(if (query.isNullOrBlank()) R.string.nutr_recent else R.string.nutr_results).setPadding(0, dp(20), 0, dp(4))
    if (rows.isEmpty()) text(getString(if (query.isNullOrBlank()) R.string.nutr_no_recent else R.string.nutr_no_foods), 14)
    for (food in rows) foodRow(food) { foodLog(day, food) }
    if (offset > 0) button(getString(R.string.feature_previous)) { searchFoods(day, query.orEmpty(), offset - 20) }
    if (rows.size == 20 && !query.isNullOrBlank()) button(getString(R.string.feature_more)) { searchFoods(day, query, offset + 20) }
    toolRow(UiTile(R.string.nutr_quick_add, "plus") { quickAdd(day) }, UiTile(R.string.recipes_title, "recipe") { recipes(day) },
        UiTile(R.string.ai_entry_short, "assistant") { aiEntry(day) }, UiTile(R.string.cook_short, "food") { startCook(day) })
    button(getString(R.string.food_create), look = ActionTone.TEXT) { foodForm(day) }
}

private fun MainActivity.searchFoods(day: String, query: String, offset: Int) {
    foodSearchQuery = query
    val api = featureApi()
    val meal = diaryMeal
    work(getString(R.string.nutr_searching), {
        // Recipes are foods too, so one search covers recent, own, club, catalogue foods and recipes.
        if (query.isBlank()) runCatching { api.array("/api/foods/recent?meal=$meal") }.getOrDefault(emptyList())
        else api.searchDiaryFoods(query, offset)
    }, { found -> foods(day, query, found, offset) }, { foods(day, query, emptyList(), message = it) })
}

internal fun FeatureApi.searchDiaryFoods(query: String, offset: Int = 0): List<JSONObject> {
    val encoded = URLEncoder.encode(query, "UTF-8").replace("+", "%20")
    return array("/api/foods?q=$encoded&limit=20&offset=$offset")
}

internal fun MainActivity.sourceLabel(food: JSONObject): String = getString(when {
    food.optString("source") == "recipe" -> R.string.source_recipe
    !food.has("id") || food.isNull("id") -> R.string.source_catalogue
    !food.isNull("owner_id") && food.optLong("owner_id") == athleteId() -> R.string.source_mine
    !food.isNull("club_id") && food.has("club_id") -> R.string.source_club
    else -> R.string.source_catalogue
})

internal fun MainActivity.foodRow(food: JSONObject, parent: LinearLayout = page, open: () -> Unit) {
    val source = sourceLabel(food)
    val line = row(parent, center = true).apply {
        setPadding(0, dp(10), 0, dp(10))
        minimumHeight = dp(48)
        isClickable = true; isFocusable = true
        background = android.graphics.drawable.RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), null, shape(Color.WHITE, 8))
        setOnClickListener { open() }
    }
    val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    line.addView(column, LinearLayout.LayoutParams(0, -2, 1f))
    text(foodName(food), 16, getColor(R.color.ink), column).setPadding(0, 0, 0, 0)
    val brand = food.optString("brand").takeIf { !food.isNull("brand") && it.isNotBlank() }
    text(listOfNotNull(brand, getString(R.string.per_100, kcalText(food.optDouble("kcal", 0.0)))).joinToString(" · "), 13, parent = column)
        .setPadding(0, dp(2), 0, 0)
    statusChip(source, R.color.hover, R.color.accent, line)
    line.contentDescription = "${foodName(food)}, $source"
    divider(parent, inset = false)
}

/** The food backing a recipe, logged per serving or in grams. */
internal fun recipeAsFood(recipe: JSONObject): JSONObject {
    val food = JSONObject(recipe.optJSONObject("per_100g")?.toString() ?: "{}").put("id", recipe.getLong("food_id"))
        .put("name", recipe.optString("name")).put("source", "recipe")
    val serving = recipe.optDouble("serving_grams")
    if (serving > 0) food.put("servings", org.json.JSONArray().put(JSONObject().put("label", "serving").put("count", 1)
        .put("unit", "serving").put("grams", serving)))
    return food
}

/** Serving picker: a serving, a quantity and a meal, with the macros previewed live. Editing a log uses the same screen. */
internal fun MainActivity.foodLog(day: String, food: JSONObject, log: JSONObject? = null, message: String? = null) {
    editingFoodLog = log != null
    layout(foodName(food), "food_log", headline = false)
    featureError(message)
    text(foodName(food), 26, getColor(R.color.ink)).instrumentType(display = true)
    val brand = food.optString("brand").takeIf { !food.isNull("brand") && it.isNotBlank() }
    // Named outside sources (for example the open product database, whose licence asks for attribution) are shown; internal codes are not.
    val source = food.optString("source").takeIf { !food.isNull("source") && ' ' in it }
    text(listOfNotNull(brand, source, getString(R.string.per_100, kcalText(food.optDouble("kcal", 0.0)))).joinToString(" · "), 13)
    val servings = servingsOf(food)
    // An edit starts from the logged serving (plain grams when it had none); a new log from the last one used.
    val startLabel = (if (log != null) log.optString("serving_label").takeIf { !log.isNull("serving_label") } ?: "g"
        else food.optString("last_serving_label").takeIf { !food.isNull("last_serving_label") })?.takeIf { label -> servings.any { it.first == label } }
    var serving = servings.firstOrNull { it.first == startLabel } ?: servings.firstOrNull { it.first != "100 g" && it.first != "g" } ?: servings.first()
    var meal = log?.optString("meal")?.takeIf { it in meals } ?: diaryMeal
    val readout = row(top = 10, center = true)
    val energy = text("", 44, getColor(R.color.ink), readout).apply { instrumentType(numeric = true); layoutParams = LinearLayout.LayoutParams(-2, -2) }
    text(getString(R.string.unit_kcal), 16, parent = readout).apply { layoutParams = LinearLayout.LayoutParams(0, -2, 1f); setPadding(dp(6), dp(14), 0, 0) }
    val split = text("", 14)
    text(getString(R.string.serving_title), 14).setPadding(0, dp(12), 0, dp(4))
    val group = RadioGroup(this).apply { orientation = RadioGroup.VERTICAL }
    page.addView(group)
    val quantityLine = row(top = 10, center = true)
    val quantity = EditText(this)
    fun grams() = (decimal(quantity.value()) ?: 0.0) * serving.second
    fun refresh() {
        val grams = grams()
        energy.text = metricNumber(food.optDouble("kcal", 0.0) * grams / 100, "kcal", locale)
        split.text = listOf("protein_g" to R.string.macro_p, "carbs_g" to R.string.macro_c, "fat_g" to R.string.macro_f).joinToString("   ") { (key, label) ->
            "${getString(label)} ${gramText(food.optDouble(key, 0.0) * grams / 100)}"
        } + "   ·   " + gramText(grams)
    }
    servings.forEach { option ->
        group.addView(RadioButton(this).apply {
            id = View.generateViewId()
            text = when (option.first) { "g" -> getString(R.string.serving_grams); "100 g" -> gramText(100.0); else -> "${servingName(option.first, food)} · ${gramText(option.second)}" }
            textSize = 14f
            segment()
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(6), dp(16), dp(6))
            setOnClickListener {
                val grams = grams()
                val previous = serving
                serving = option
                if (option.first == "g") quantity.setText(short(grams).replace(',', '.'))
                else if (previous.first == "g") quantity.setText("1")
                refresh()
            }
        }, RadioGroup.LayoutParams(-1, -2).apply { topMargin = dp(4) })
    }
    group.check(group.getChildAt(servings.indexOf(serving)).id)
    text(getString(R.string.serving_quantity), 14, parent = quantityLine).layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    fun nudge(by: Double) {
        val step = if (serving.first == "g") by * 10 else by * .5
        quantity.setText(short(((decimal(quantity.value()) ?: 0.0) + step).coerceAtLeast(0.0)).replace(',', '.'))
    }
    button("−", parent = quantityLine) { nudge(-1.0) }.apply {
        textSize = 22f; contentDescription = getString(R.string.serving_less); layoutParams = LinearLayout.LayoutParams(dp(52), -2) }
    quantity.apply {
        val previous = if (serving.first == "g") (log ?: food).optDouble(if (log != null) "grams" else "last_grams")
            else (log ?: food).optDouble(if (log != null) "quantity" else "last_quantity").takeIf { startLabel != null }
        setText(previous?.takeIf { it.isFinite() && it > 0 }?.let { short(it).replace(',', '.') } ?: if (serving.first == "g") "100" else "1")
        inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL
        keyListener = android.text.method.DigitsKeyListener.getInstance("0123456789.,")
        gravity = Gravity.CENTER
        textSize = 20f
        instrumentType(numeric = true)
        setTextColor(getColor(R.color.ink))
        contentDescription = getString(R.string.serving_quantity)
        backgroundTintList = null
        background = shape(getColor(R.color.surface), 13, getColor(R.color.line))
        addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
            override fun afterTextChanged(s: Editable?) = refresh()
        })
        quantityLine.addView(this, LinearLayout.LayoutParams(dp(92), dp(48)).apply { marginStart = dp(6); marginEnd = dp(6) })
    }
    button("+", parent = quantityLine) { nudge(1.0) }.apply {
        textSize = 22f; contentDescription = getString(R.string.serving_more); layoutParams = LinearLayout.LayoutParams(dp(52), -2) }
    refresh()
    mealGrid(meal) { meal = it }
    button(getString(R.string.nutr_food_save), primary = true) {
        val grams = grams()
        if (grams <= 0 || grams > 5000) { quantity.error = getString(R.string.nutr_invalid_grams); return@button }
        // Plain grams carry no serving; a named serving lets the server keep label and quantity with the grams.
        val values = JSONObject().put("meal", meal).put("grams", grams)
        if (serving.first != "g") values.put("serving_label", serving.first).put("quantity", decimal(quantity.value()))
        if (log != null) {
            val api = featureApi()
            work(getString(R.string.feature_saving), { api.send("PATCH", "/api/food-logs/${log.getLong("id")}", values) },
                { nutritionHome(day, getString(R.string.feature_saved)) }, { foodLog(day, food, log, it) })
        } else saveFeature(FeatureWrite.FOOD, foodReference(food, values.put("day", day))) { status, result ->
            diaryMeal = meal
            if (status in listOf(R.string.feature_saved, R.string.saved_pending)) nutritionHome(day, result)
            else foodLog(day, food, null, result)
        }
    }
    if (log != null) button(getString(R.string.nutr_delete_entry)) { deleteLog(day, log) }.setTextColor(getColor(R.color.error))
    // Own foods, and club foods this athlete scanned or created (the server refuses once another athlete logged one).
    if (log == null && food.has("id") && !food.isNull("id") && food.optString("source") != "recipe" &&
        (food.optLong("owner_id") == athleteId() || food.optLong("created_by") == athleteId()))
        button(getString(R.string.food_edit), look = ActionTone.TEXT) { foodForm(day, food = food) }
}

/** Macros without a food, for a meal eaten out or a packet without a barcode. */
private fun MainActivity.quickAdd(day: String, log: JSONObject? = null, message: String? = null) {
    layout(getString(R.string.nutr_quick_add), "quick_add")
    featureError(message)
    text(getString(R.string.nutr_quick_note), 14)
    val label = field(getString(R.string.nutr_quick_label), log?.optString("label").orEmpty()).apply { filters = arrayOf(InputFilter.LengthFilter(100)) }
    fun initial(key: String) = log?.takeIf { it.has(key) && !it.isNull(key) }?.let { number(it, key) }.orEmpty()
    val kcal = decimalField(R.string.nutr_energy, initial("kcal"))
    val macros = fieldRow(listOf(R.string.macro_protein_short, R.string.macro_carbs_short, R.string.macro_fat_short),
        listOf(initial("protein_g"), initial("carbs_g"), initial("fat_g")))
    var meal = log?.optString("meal")?.takeIf { it in meals } ?: diaryMeal
    mealGrid(meal) { meal = it }
    button(getString(R.string.nutr_food_save), primary = true) {
        val energy = decimal(kcal.value())
        val grams = macros.map { if (it.value().isBlank()) 0.0 else decimal(it.value()) }
        if (energy == null || energy <= 0 || energy > 10000) { kcal.error = getString(R.string.nutr_invalid_kcal); return@button }
        grams.forEachIndexed { index, value -> if (value == null || value < 0 || value > 1000) { macros[index].error = getString(R.string.nutr_invalid_macro); return@button } }
        val body = JSONObject().put("meal", meal).put("label", label.value().ifBlank { getString(R.string.nutr_quick) }).put("kcal", energy)
            .put("protein_g", grams[0]).put("carbs_g", grams[1]).put("fat_g", grams[2])
        if (log != null) {
            val api = featureApi()
            work(getString(R.string.feature_saving), { api.send("PATCH", "/api/food-logs/${log.getLong("id")}", body) },
                { nutritionHome(day, getString(R.string.feature_saved)) }, { quickAdd(day, log, it) })
        } else saveFeature(FeatureWrite.FOOD, body.put("day", day)) { status, result ->
            if (status in listOf(R.string.feature_saved, R.string.saved_pending)) nutritionHome(day, result) else quickAdd(day, null, result)
        }
    }
    if (log != null) button(getString(R.string.nutr_delete_entry)) { deleteLog(day, log) }.setTextColor(getColor(R.color.error))
}

/** Equal columns of decimal fields on one line. */
internal fun MainActivity.fieldRow(labels: List<Int>, values: List<String>): List<EditText> {
    val line = row()
    return labels.mapIndexed { index, label ->
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        line.addView(column, LinearLayout.LayoutParams(0, -2, 1f).apply { if (index > 0) marginStart = dp(10) })
        decimalField(label, values[index], column)
    }
}

/** Create a club or personal food, or correct one (for example after a scan). Values are per 100 g. */
internal fun MainActivity.foodForm(day: String = diaryDay, barcode: String = "", food: JSONObject? = null, message: String? = null,
    caution: Boolean = false) {
    layout(getString(if (food == null) R.string.food_create else R.string.food_edit), "food_form")
    if (message != null) notice(message, caution)
    fun initial(key: String) = food?.takeIf { it.has(key) && !it.isNull(key) }?.optString(key).orEmpty()
    val nameBg = field(getString(R.string.food_name_bg), initial("name_bg")).apply { filters = arrayOf(InputFilter.LengthFilter(100)) }
    val nameEn = field(getString(R.string.food_name_en), initial("name_en")).apply { filters = arrayOf(InputFilter.LengthFilter(200)) }
    val brand = field(getString(R.string.food_brand), initial("brand")).apply { filters = arrayOf(InputFilter.LengthFilter(100)) }
    val code = field(getString(R.string.food_barcode), initial("barcode").ifBlank { barcode }, InputType.TYPE_CLASS_NUMBER)
        .apply { filters = arrayOf(InputFilter.LengthFilter(14)) }
    section(R.string.food_per_100).setPadding(0, dp(18), 0, 0)
    fun value(key: String) = food?.takeIf { it.has(key) && !it.isNull(key) }?.let { number(it, key) }.orEmpty()
    val kcal = decimalField(R.string.nutr_energy, value("kcal"))
    val macros = fieldRow(listOf(R.string.macro_protein_short, R.string.macro_carbs_short, R.string.macro_fat_short),
        listOf(value("protein_g"), value("carbs_g"), value("fat_g")))
    val fibre = decimalField(R.string.nutr_fibre, value("fibre_g"))
    val first = food?.optJSONArray("servings")?.objects()?.firstOrNull { it.optString("label") != "100 g" }
    val serving = field(getString(R.string.food_serving_label), first?.optString("label").orEmpty()).apply { filters = arrayOf(InputFilter.LengthFilter(60)) }
    val servingGrams = decimalField(R.string.food_serving_grams, first?.let { number(it, "grams") }.orEmpty())
    button(getString(R.string.food_save), primary = true) {
        val numbers = (listOf(kcal) + macros + fibre).map { if (it === fibre && it.value().isBlank()) 0.0 else decimal(it.value()) }
        val limits = listOf(1000.0, 100.0, 100.0, 100.0, 100.0)
        val fields = listOf(kcal) + macros + fibre
        if (nameBg.value().isBlank()) { nameBg.error = getString(R.string.food_name_needed); return@button }
        if (code.value().isNotEmpty() && !validBarcode(code.value())) { code.error = getString(R.string.scan_invalid); return@button }
        numbers.forEachIndexed { index, number ->
            if (number == null || number < 0 || number > limits[index]) { fields[index].error = getString(R.string.food_invalid_value); return@button }
        }
        val portion = decimal(servingGrams.value())
        if (serving.value().isNotBlank() && (portion == null || portion <= 0 || portion > 5000)) { servingGrams.error = getString(R.string.nutr_invalid_grams); return@button }
        val body = JSONObject().put("name_bg", nameBg.value()).put("name_en", nameEn.value()).put("brand", brand.value())
            .put("barcode", code.value().ifEmpty { JSONObject.NULL })
        listOf("kcal", "protein_g", "carbs_g", "fat_g", "fibre_g").forEachIndexed { index, key -> body.put(key, numbers[index]) }
        val portions = org.json.JSONArray().put(JSONObject().put("label", "100 g").put("grams", 100))
        if (serving.value().isNotBlank()) portions.put(JSONObject().put("label", serving.value()).put("grams", portion))
        body.put("servings", portions)
        val api = featureApi()
        work(getString(R.string.feature_saving), {
            if (food == null) api.post("/api/foods", body) else JSONObject(api.send("PATCH", "/api/foods/${food.getLong("id")}", body))
        }, { saved -> foodLog(day, saved) }, { foodForm(day, code.value(), food, it, caution = true) })
    }
    button(getString(R.string.nutr_quick_add)) { quickAdd(day) }
}

internal fun MainActivity.scanBarcode() = launchVideo(Intent(this, BarcodeActivity::class.java), 40)

internal fun MainActivity.barcodeResult(resultCode: Int, code: String?) {
    when {
        resultCode == android.app.Activity.RESULT_OK && code != null && validBarcode(code) -> lookupBarcode(code)
        resultCode == android.app.Activity.RESULT_FIRST_USER -> barcodeManual()
    }
}

private fun MainActivity.lookupBarcode(code: String) {
    val api = featureApi()
    work(getString(R.string.scan_looking_up), {
        try { api.obj("/api/foods/barcode/$code") to 200 }
        catch (e: ApiError) { if (e.status == 404 || e.status == 503) null to e.status else throw e }
        catch (e: IOException) { if (e is AppError) throw e else null to 503 }
    }, { (food, status) ->
        when {
            food != null -> foodLog(diaryDay, food)
            status == 404 -> foodForm(diaryDay, code, message = getString(R.string.scan_not_found, code))
            else -> barcodeManual(code, getString(R.string.scan_offline))
        }
    }, { barcodeManual(code, it) })
}

private fun MainActivity.barcodeManual(code: String = "", message: String? = null) {
    layout(getString(R.string.scan_manual), "barcode_manual")
    if (message != null) notice(message, caution = true)
    val digits = field(getString(R.string.food_barcode), code, InputType.TYPE_CLASS_NUMBER).apply { filters = arrayOf(InputFilter.LengthFilter(14)) }
    button(getString(R.string.scan_lookup), primary = true) {
        if (validBarcode(digits.value())) lookupBarcode(digits.value()) else digits.error = getString(R.string.scan_invalid)
    }
    button(getString(R.string.scan_again)) { scanBarcode() }
    button(getString(R.string.food_create)) { foodForm(diaryDay, digits.value()) }
    button(getString(R.string.nutr_quick_add)) { quickAdd(diaryDay) }
}
