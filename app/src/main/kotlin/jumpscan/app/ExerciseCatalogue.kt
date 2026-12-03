package jumpscan.app

import android.app.Dialog
import android.text.InputFilter
import android.view.View
import android.widget.Button
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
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

private fun JSONObject.label(key: String) = if (isNull(key)) "" else optString(key)

internal fun MainActivity.catalogueName(exercise: JSONObject) =
    (if (locale.language == "en") exercise.label("name_en") else "").ifBlank { exercise.getString("name") }

internal fun MainActivity.catalogueLabel(group: String, key: String): String {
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
        styleButton(pill, false, if (pill.isSelected) ActionTone.TONAL else ActionTone.SECONDARY)
    }
    select(selection)
    pills.forEachIndexed { index, pill -> pill.setOnClickListener { select(index); pick(index) } }
    page.addView(HorizontalScrollView(this).apply {
        isHorizontalScrollBarEnabled = false
        addView(row)
    }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
}

internal fun MainActivity.showExerciseCatalogue(query: String = "", source: GymData? = null,
                                                fromTechnique: Boolean = false,
                                                add: ((JSONObject) -> Unit)? = null) {
    val gym = source ?: gymData ?: return run {
        if (add == null) return showExerciseCatalogue(query, source = GymData(offlineExerciseLibrary(), emptyList()),
            fromTechnique = fromTechnique)
        val api = featureApi()
        work(getString(R.string.feature_loading), { GymData(exerciseGuideData(api.array("/api/exercises")), api.array("/api/set-logs?limit=500")) },
            { gymData = it; showExerciseCatalogue(query, add = add) }, { workoutActive(); snack(it) })
    }
    layout(getString(if (add == null) R.string.guide_library else R.string.workout_pick),
        when { fromTechnique -> "technique_library"; add == null -> "exercise_library"; else -> "workout_pick" })
    val search = field(getString(R.string.workout_search), query).apply { filters = arrayOf(InputFilter.LengthFilter(100)) }
    var muscle = emptyList<String>()
    var kit = exerciseKit()
    val results = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    fun openGuide(exercise: JSONObject) {
        exerciseGuideSheet(exercise, gym.exercises, kit, fromWorkout = add != null, add = add)
    }
    fun list(title: Int, rows: List<JSONObject>) {
        if (rows.isEmpty()) return
        text(getString(title), 14, getColor(R.color.muted), results).setPadding(0, dp(12), 0, dp(5))
        val container = settingsGroup(results)
        rows.forEachIndexed { index, exercise ->
            if (index > 0) divider(container)
            catalogueRow(container, exercise) { openGuide(exercise) }
        }
    }
    fun update() {
        results.removeAllViews()
        val typed = search.value()
        val unfiltered = typed.isEmpty() && muscle.isEmpty()
        val recent = if (unfiltered) gym.recent().filter { fitsExerciseKit(it, kit) } else emptyList()
        val matches = gym.exercises.filter { exercise ->
            (exercise.getString("name").contains(typed, ignoreCase = true) || exercise.label("name_en").contains(typed, ignoreCase = true)) &&
                fitsExerciseKit(exercise, kit) &&
                (muscle.isEmpty() || (exercise.guideStrings("muscles_primary") + exercise.guideStrings("muscles_secondary")).any { it in muscle })
        }.sortedBy { catalogueName(it).lowercase(locale) }
        list(R.string.workout_recent, recent)
        val category = when {
            kit != null && unfiltered -> R.string.guide_matches_kit
            unfiltered -> R.string.workout_all
            else -> R.string.workout_matches
        }
        list(category, matches.filterNot { it in recent })
        if (matches.isEmpty()) {
            text(getString(if (kit == null) R.string.workout_no_match else R.string.guide_no_match), 14, parent = results)
        }
        if (gym.exercises.any { it.has("owner_id") }) button(getString(R.string.cat_new), parent = results, look = ActionTone.TONAL) {
            newCatalogueExercise { created ->
                gymData = GymData(gymData?.exercises.orEmpty() + created, gym.logs)
                showExerciseCatalogue(created.getString("name"), add = add)
                snack(getString(R.string.cat_created))
            }
        }
    }
    lateinit var equipmentButton: Button
    equipmentButton = button(getString(R.string.guide_equipment_button, kitTitle(kit))) {
        editExerciseKit { kit = it; equipmentButton.text = getString(R.string.guide_equipment_button, kitTitle(kit)); update() }
    }
    cataloguePills(listOf(getString(R.string.cat_all_muscles)) + muscleGroups.keys.map { getString(it) }, 0) { index ->
        muscle = muscleGroups.values.elementAtOrNull(index - 1).orEmpty()
        update()
    }
    page.addView(results)
    search.onChange(::update)
    update()
}

private fun MainActivity.catalogueRow(container: LinearLayout, exercise: JSONObject, open: () -> Unit) {
    val title = catalogueName(exercise)
    val primary = exercise.guideStrings("muscles_primary")
    val groups = muscleGroups.filterValues { keys -> primary.any { it in keys } }.keys
    val needed = exerciseNeeds(exercise)
    val gear = when {
        needed == null -> catalogueLabel("equipment", exercise.label("equipment"))
        needed.isEmpty() -> getString(R.string.guide_bodyweight_kit)
        else -> needed.joinToString(", ") { catalogueLabel("equipment", it) }
    }
    val subtitle = (groups.map { getString(it) } + gear).joinToString(" · ")
    settingRow("training", title, subtitle, container) { open() }
}

internal fun MainActivity.exerciseGuideSheet(exercise: JSONObject, candidates: List<JSONObject>, kit: Set<String>?,
                                             fromWorkout: Boolean = false, add: ((JSONObject) -> Unit)? = null) {
    val footer: ((Dialog, LinearLayout) -> Unit)? = add?.let { insert ->
        { dialog, actions ->
            button(getString(R.string.guide_add), primary = true, parent = actions) {
                dialog.dismiss()
                insert(exercise)
            }
        }
    }
    bottomSheet(catalogueName(exercise), footer = footer) { dialog, panel ->
        exerciseDiagram(exercise, panel)
        val language = if (locale.language == "en") "en" else "bg"
        val other = if (language == "en") "bg" else "en"
        // Stock exercises carry a written guide (from the server or the offline asset); custom ones show cues only.
        val written = (exercise.optJSONObject("guide") ?: builtInGuide(exercise)?.optJSONObject("guide"))
            ?.let { it.optJSONObject(language) ?: it.optJSONObject(other) }
        fun heading(label: Int) = text(getString(label), 16, getColor(R.color.ink), panel).apply {
            instrumentType(display = true)
            isAllCaps = true
            if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        }
        fun bullets(label: Int, lines: List<String>, numbered: Boolean = false) {
            if (lines.isEmpty()) return
            heading(label)
            lines.forEachIndexed { index, line -> text(if (numbered) "${index + 1}. $line" else "• $line", 15, parent = panel) }
        }
        written?.optString("setup")?.takeIf { it.isNotBlank() }?.let { heading(R.string.guide_setup); text(it, 15, parent = panel) }
        bullets(R.string.guide_how, written?.guideStrings("steps").orEmpty(), numbered = true)
        val cues = exercise.guideStrings("cues_$language").ifEmpty { exercise.guideStrings("cues_$other") }
        if (written == null && cues.isEmpty()) {
            heading(R.string.guide_how)
            text(getString(R.string.guide_no_cues), 15, parent = panel)
        }
        bullets(R.string.guide_cues, cues)
        bullets(R.string.guide_mistakes, written?.guideStrings("mistakes").orEmpty())

        val primary = exercise.guideStrings("muscles_primary").map { catalogueLabel("muscle", it) }
        if (primary.isNotEmpty()) text(getString(R.string.guide_primary, primary.joinToString(", ")), 14, parent = panel)
        val secondary = exercise.guideStrings("muscles_secondary").map { catalogueLabel("muscle", it) }
        if (secondary.isNotEmpty()) text(getString(R.string.guide_secondary, secondary.joinToString(", ")), 14, parent = panel)
        val required = exerciseNeeds(exercise)
        val equipment = when {
            required == null -> getString(R.string.cat_unspecified)
            required.isEmpty() -> getString(R.string.guide_bodyweight_kit)
            else -> required.joinToString(", ") { catalogueLabel("equipment", it) }
        }
        text(getString(R.string.guide_required, equipment), 14, parent = panel)
        if (!fitsExerciseKit(exercise, kit)) text(getString(R.string.guide_not_in_kit), 14, getColor(R.color.warning), panel)
        written?.optString("easier")?.takeIf { it.isNotBlank() }?.let { text(getString(R.string.guide_easier, it), 14, parent = panel) }
        written?.optString("harder")?.takeIf { it.isNotBlank() }?.let { text(getString(R.string.guide_harder, it), 14, parent = panel) }
        catalogueCamera(exercise)?.let { camera ->
            button(getString(R.string.guide_camera), parent = panel, look = ActionTone.TONAL) {
                dialog.dismiss()
                formExercise(camera, fromWorkout)
            }
        }

        val alternatives = exerciseAlternatives(exercise, candidates, kit)
        if (alternatives.isNotEmpty()) {
            eyebrow(getString(R.string.guide_alternatives), panel)
            val group = settingsGroup(panel)
            alternatives.forEachIndexed { index, candidate ->
                if (index > 0) divider(group)
                val gear = exerciseNeeds(candidate)?.joinToString(", ") { catalogueLabel("equipment", it) }
                settingRow("training", catalogueName(candidate),
                    gear?.ifBlank { getString(R.string.guide_bodyweight_kit) } ?: getString(R.string.cat_unspecified), group) {
                    dialog.dismiss()
                    exerciseGuideSheet(candidate, candidates, kit, fromWorkout, add)
                }
            }
        }
    }
}

private fun MainActivity.newCatalogueExercise(saved: (JSONObject) -> Unit) {
    bottomSheet(getString(R.string.cat_new)) { dialog, panel ->
        val name = field(getString(R.string.cat_name), parent = panel).apply { filters = arrayOf(InputFilter.LengthFilter(100)) }
        val muscles = muscleGroups.values.flatten()
        val labels = muscles.map { catalogueLabel("muscle", it) }
        fun muscleSelect(label: Int): MutableSet<String> {
            val selected = mutableSetOf<String>()
            val chips = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
            button(getString(label), parent = panel) {
                val checked = BooleanArray(muscles.size) { muscles[it] in selected }
                checklistSheet(label, labels, checked, android.R.string.ok) {
                    selected.clear()
                    selected.addAll(muscles.filterIndexed { index, _ -> checked[index] })
                    chips.removeAllViews()
                    selected.forEach { chip(catalogueLabel("muscle", it), chips) }
                }
            }
            panel.addView(HorizontalScrollView(this).apply { addView(chips) })
            return selected
        }
        fun choice(label: Int, group: String, choices: List<String>, initially: String): () -> String {
            var value = initially
            lateinit var control: Button
            control = button("${getString(label)} · ${catalogueLabel(group, value)}", parent = panel) {
                choiceSheet(label, choices.map { catalogueLabel(group, it) }, choices.indexOf(value)) { index ->
                    value = choices[index]
                    control.text = "${getString(label)} · ${catalogueLabel(group, value)}"
                }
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
