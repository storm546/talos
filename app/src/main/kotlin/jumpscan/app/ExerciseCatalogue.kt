package jumpscan.app

import android.app.AlertDialog
import android.app.Dialog
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.RippleDrawable
import android.text.InputFilter
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.HorizontalScrollView
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ScrollView
import org.json.JSONArray
import org.json.JSONObject

private val muscleGroups = linkedMapOf(
    R.string.cat_chest to listOf("chest"),
    R.string.cat_back to listOf("lats", "upper_back", "traps", "lower_back", "neck"),
    R.string.cat_shoulders to listOf("front_delts", "side_delts", "rear_delts"),
    R.string.cat_arms to listOf("biceps", "triceps", "forearms"),
    R.string.cat_core to listOf("abs", "obliques"),
    R.string.cat_glutes to listOf("glutes"),
    R.string.cat_legs to listOf("quads", "hamstrings", "adductors", "abductors"),
    R.string.cat_calves to listOf("calves"),
)
private val equipmentKeys = listOf("cable", "barbell", "dumbbell", "kettlebell", "machine", "smith", "bodyweight",
    "pullup_bar", "bench", "band", "trap_bar", "ez_bar", "cardio_machine", "other")
private val measureKeys = listOf("weight_reps", "bodyweight_reps", "weighted_bodyweight", "assisted_bodyweight",
    "duration", "distance_duration")

private fun JSONObject.strings(key: String) = optJSONArray(key)?.let { values ->
    List(values.length()) { values.getString(it) }
}.orEmpty()

private fun JSONObject.label(key: String) = if (isNull(key)) "" else optString(key)

internal fun MainActivity.catalogueName(exercise: JSONObject) =
    (if (locale.language == "en") exercise.label("name_en") else "").ifBlank { exercise.getString("name") }

private fun MainActivity.catalogueLabel(group: String, key: String): String {
    val resource = resources.getIdentifier("cat_${group}_$key", "string", packageName)
    return if (resource != 0) getString(resource) else getString(R.string.cat_unspecified)
}

private fun MainActivity.cataloguePills(labels: List<String>, selection: Int, pick: (Int) -> Unit) {
    val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
    val pills = labels.map { title ->
        Button(this).apply {
            text = title
            setPadding(dp(13), 0, dp(13), 0)
            minimumWidth = 0
            row.addView(this, LinearLayout.LayoutParams(-2, dp(48)).apply { marginEnd = dp(6) })
        }
    }
    fun select(index: Int) = pills.forEachIndexed { position, pill ->
        pill.isSelected = position == index
        styleButton(pill, false, if (pill.isSelected) ActionTone.PRIMARY else ActionTone.SECONDARY)
    }
    select(selection)
    pills.forEachIndexed { index, pill -> pill.setOnClickListener { select(index); pick(index) } }
    page.addView(HorizontalScrollView(this).apply {
        isHorizontalScrollBarEnabled = false
        addView(row)
    }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
}

internal fun MainActivity.showExerciseCatalogue(query: String, add: (JSONObject) -> Unit) {
    val gym = gymData ?: return run {
        val api = featureApi()
        work(getString(R.string.feature_loading), { GymData(api.array("/api/exercises"), api.array("/api/set-logs?limit=500")) },
            { gymData = it; showExerciseCatalogue(query, add) }, { workoutActive(); snack(it) })
    }
    layout(getString(R.string.workout_pick), "workout_pick")
    val search = field(getString(R.string.workout_search), query).apply { filters = arrayOf(InputFilter.LengthFilter(100)) }
    var muscle = emptyList<String>()
    var equipment: String? = null
    val results = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    fun list(title: Int, rows: List<JSONObject>) {
        if (rows.isEmpty()) return
        text(getString(title), 14, getColor(R.color.muted), results).setPadding(0, dp(12), 0, dp(5))
        val container = settingsGroup(results)
        rows.forEachIndexed { index, exercise ->
            if (index > 0) divider(container)
            catalogueRow(container, exercise, add)
        }
    }
    fun update() {
        results.removeAllViews()
        val typed = search.value()
        val unfiltered = typed.isEmpty() && muscle.isEmpty() && equipment == null
        val recent = if (unfiltered) gym.recent() else emptyList()
        val matches = gym.exercises.filter { exercise ->
            (exercise.getString("name").contains(typed, ignoreCase = true) || exercise.label("name_en").contains(typed, ignoreCase = true)) &&
                (equipment == null || exercise.label("equipment") == equipment) &&
                (muscle.isEmpty() || (exercise.strings("muscles_primary") + exercise.strings("muscles_secondary")).any { it in muscle })
        }.sortedBy { catalogueName(it).lowercase(locale) }
        list(R.string.workout_recent, recent)
        list(if (unfiltered) R.string.workout_all else R.string.workout_matches, matches.filterNot { it in recent })
        if (matches.isEmpty()) text(getString(R.string.workout_no_match), 14, parent = results)
        button(getString(R.string.cat_new), parent = results, look = ActionTone.TONAL) {
            newCatalogueExercise { created ->
                gymData = GymData(gymData?.exercises.orEmpty() + created, gym.logs)
                showExerciseCatalogue(created.getString("name"), add)
                snack(getString(R.string.cat_created))
            }
        }
    }
    cataloguePills(listOf(getString(R.string.cat_all_muscles)) + muscleGroups.keys.map { getString(it) }, 0) { index ->
        muscle = muscleGroups.values.elementAtOrNull(index - 1).orEmpty()
        update()
    }
    cataloguePills(listOf(getString(R.string.cat_all_equipment)) + equipmentKeys.map { catalogueLabel("equipment", it) }, 0) { index ->
        equipment = equipmentKeys.getOrNull(index - 1)
        update()
    }
    page.addView(results)
    search.onChange(::update)
    update()
}

private fun MainActivity.catalogueRow(container: LinearLayout, exercise: JSONObject, add: (JSONObject) -> Unit) {
    val title = catalogueName(exercise)
    val primary = exercise.strings("muscles_primary")
    val groups = muscleGroups.filterValues { keys -> primary.any { it in keys } }.keys
    val subtitle = (groups.map { getString(it) } + catalogueLabel("equipment", exercise.label("equipment"))).joinToString(" · ")
    val row = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
    val label = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        minimumHeight = dp(62)
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(14), dp(6), 0, dp(6))
        isFocusable = true
        foreground = RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), null, shape(Color.WHITE, 0))
        setOnClickListener { add(exercise) }
    }
    text(title, 15, parent = label).setPadding(0, 0, 0, 0)
    text(subtitle, 13, getColor(R.color.muted), label).apply {
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        setPadding(0, dp(2), 0, 0)
    }
    row.addView(label, LinearLayout.LayoutParams(0, -2, 1f))
    row.addView(ImageButton(this).apply {
        contentDescription = getString(R.string.cat_info, title)
        setImageDrawable(lineIcon("info", getColor(R.color.accent)))
        background = RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), null, shape(Color.WHITE, 24))
        setOnClickListener { catalogueCard(exercise) { add(exercise) } }
    }, LinearLayout.LayoutParams(dp(48), dp(48)))
    container.addView(row)
}

private fun MainActivity.catalogueSheet(title: String, fill: (Dialog, LinearLayout) -> Unit) {
    val dialog = Dialog(this)
    val panel = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(22), dp(16), dp(22), dp(24))
        background = raisedSurface()
    }
    text(title, 20, parent = panel).instrumentType(display = true)
    fill(dialog, panel)
    dialog.setContentView(ScrollView(this).apply { addView(panel) })
    dialog.window?.apply {
        setGravity(Gravity.BOTTOM)
        setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        setLayout(-1, -2)
    }
    dialog.show()
}

private fun MainActivity.catalogueCard(exercise: JSONObject, add: () -> Unit) {
    catalogueSheet(catalogueName(exercise)) { dialog, panel ->
        fun fact(label: Int, value: String) {
            text(getString(label), 13, getColor(R.color.muted), panel)
            text(value.ifBlank { getString(R.string.cat_unspecified) }, 15, parent = panel)
        }
        for ((key, label) in listOf("muscles_primary" to R.string.cat_primary, "muscles_secondary" to R.string.cat_secondary)) {
            fact(label, exercise.strings(key).joinToString(", ") { catalogueLabel("muscle", it) })
        }
        fact(R.string.cat_equipment, catalogueLabel("equipment", exercise.label("equipment")))
        fact(R.string.cat_measure, catalogueLabel("measure", exercise.label("measure")))
        val language = if (locale.language == "en") "en" else "bg"
        val cues = exercise.strings("cues_$language").ifEmpty { exercise.strings(if (language == "en") "cues_bg" else "cues_en") }
        if (cues.isNotEmpty()) {
            text(getString(R.string.cat_cues), 13, getColor(R.color.muted), panel)
            cues.forEach { text("• $it", 15, parent = panel) }
        }
        button(getString(R.string.cat_add), primary = true, parent = panel) { dialog.dismiss(); add() }
    }
}

private fun MainActivity.newCatalogueExercise(saved: (JSONObject) -> Unit) {
    catalogueSheet(getString(R.string.cat_new)) { dialog, panel ->
        val name = field(getString(R.string.cat_name), parent = panel).apply { filters = arrayOf(InputFilter.LengthFilter(100)) }
        val muscles = muscleGroups.values.flatten()
        val labels = muscles.map { catalogueLabel("muscle", it) }
        fun muscleSelect(label: Int): MutableSet<String> {
            val selected = mutableSetOf<String>()
            val chips = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
            button(getString(label), parent = panel) {
                val checked = BooleanArray(muscles.size) { muscles[it] in selected }
                AlertDialog.Builder(this).setTitle(label)
                    .setMultiChoiceItems(labels.toTypedArray(), checked) { _, index, value -> checked[index] = value }
                    .setPositiveButton(android.R.string.ok) { _, _ ->
                        selected.clear()
                        selected.addAll(muscles.filterIndexed { index, _ -> checked[index] })
                        chips.removeAllViews()
                        selected.forEach { chip(catalogueLabel("muscle", it), chips) }
                    }.setNegativeButton(android.R.string.cancel, null).show()
            }
            panel.addView(HorizontalScrollView(this).apply { addView(chips) })
            return selected
        }
        fun choice(label: Int, group: String, choices: List<String>, initially: String): () -> String {
            var value = initially
            lateinit var control: Button
            control = button("${getString(label)} · ${catalogueLabel(group, value)}", parent = panel) {
                AlertDialog.Builder(this).setTitle(label)
                    .setSingleChoiceItems(choices.map { catalogueLabel(group, it) }.toTypedArray(), choices.indexOf(value)) { menu, index ->
                        value = choices[index]
                        control.text = "${getString(label)} · ${catalogueLabel(group, value)}"
                        menu.dismiss()
                    }.setNegativeButton(android.R.string.cancel, null).show()
            }
            return { value }
        }
        val primary = muscleSelect(R.string.cat_primary)
        val secondary = muscleSelect(R.string.cat_secondary)
        val equipment = choice(R.string.cat_equipment, "equipment", listOf("") + equipmentKeys, "")
        val measure = choice(R.string.cat_measure, "measure", measureKeys, "weight_reps")
        val error = text("", 14, getColor(R.color.error), panel).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        fun showError(message: String) { error.text = message; error.visibility = View.VISIBLE }
        lateinit var save: Button
        save = button(getString(R.string.cat_save), primary = true, parent = panel) {
            val title = name.value()
            if (title.isBlank()) return@button showError(getString(R.string.cat_required_name))
            val mode = measure()
            val kind = when (mode) { "duration" -> "mobility"; "distance_duration" -> "conditioning"; else -> "strength" }
            val body = JSONObject().put("name", title).put("kind", kind).put("measure", mode)
                .put("lower_body", primary.any { it in listOf("glutes", "quads", "hamstrings", "adductors", "abductors", "calves") })
                .put("equipment", equipment().ifEmpty { null }).put("muscles_primary", JSONArray(primary.toList()))
                .put("muscles_secondary", JSONArray(secondary.toList()))
            save.isEnabled = false
            val api = featureApi()
            workInline({
                try { api.post("/api/exercises", body) }
                catch (error: ApiError) { if (error.status == 409) throw AppError(R.string.cat_duplicate) else throw error }
            }, { created -> dialog.dismiss(); saved(created) }, { message -> save.isEnabled = true; showError(message) })
        }
    }
}
