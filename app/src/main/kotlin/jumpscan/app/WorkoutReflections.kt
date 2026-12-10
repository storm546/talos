package jumpscan.app

import android.content.Context
import android.widget.LinearLayout
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest
import java.time.LocalDate
import java.time.OffsetDateTime

internal enum class WorkoutFeeling(val label: Int) {
    LOW_ENERGY(R.string.reflection_low_energy),
    STEADY(R.string.reflection_steady),
    ENERGIZED(R.string.reflection_energized),
    EASY(R.string.reflection_easy),
    MANAGEABLE(R.string.reflection_manageable),
    TOO_HARD(R.string.reflection_too_hard);

    companion object {
        val before = listOf(LOW_ENERGY, STEADY, ENERGIZED)
        val after = listOf(EASY, MANAGEABLE, TOO_HARD)
        fun read(value: String) = entries.firstOrNull { it.name == value }
    }
}

internal data class WorkoutReflection(val clientId: String, val started: Long, val day: String, val title: String,
                                     val work: String, val before: WorkoutFeeling?, val after: WorkoutFeeling) {
    fun toJson() = JSONObject().put("id", clientId).put("started", started).put("day", day).put("title", title)
        .put("work", work).put("before", before?.name).put("after", after.name)
}

/** Match ordered exercises and sets using the same numeric validation as the workout log. */
internal fun WorkoutDraft.reflectionWork(completedOnly: Boolean): String? {
    val blocks = JSONArray()
    for (exercise in exercises) {
        val sets = JSONArray()
        for ((index, set) in exercise.sets.withIndex()) {
            if (completedOnly && !set.done) continue
            val row = setBody(day, exercise.id, null, listOf((index + 1).toString(), set.reps, set.load, "")) ?: return null
            sets.put(JSONArray().put(index + 1).put(row.getInt("reps")).put(row.get("load_kg")))
        }
        if (sets.length() > 0) blocks.put(JSONArray().put(exercise.id).put(sets))
    }
    if (blocks.length() == 0) return null
    return MessageDigest.getInstance("SHA-256").digest(blocks.toString().encodeToByteArray())
        .joinToString("") { "%02x".format(it) }
}

private val TodayAccount.reflectionKey get() = "$id:$server"
private fun Context.reflectionPrefs() = getSharedPreferences("workout_reflections", Context.MODE_PRIVATE)
private fun Context.reflectionOwner() = todayAccount()?.takeIf { it.id > 0 }

internal fun Context.workoutReflections(): List<WorkoutReflection> {
    val owner = reflectionOwner() ?: return emptyList()
    val raw = reflectionPrefs().getString(owner.reflectionKey, null) ?: return emptyList()
    return runCatching { JSONArray(raw).objects() }.getOrDefault(emptyList()).mapNotNull { row ->
        runCatching {
            val after = WorkoutFeeling.read(row.getString("after"))?.takeIf { it in WorkoutFeeling.after }
                ?: return@mapNotNull null
            WorkoutReflection(row.getString("id"), row.getLong("started"), row.getString("day"),
                row.getString("title"), row.getString("work"),
                WorkoutFeeling.read(row.optString("before"))?.takeIf { it in WorkoutFeeling.before }, after)
        }.getOrNull()
    }
}

private fun Context.saveReflections(owner: TodayAccount, rows: List<WorkoutReflection>) {
    if (owner != reflectionOwner()) return
    val edit = reflectionPrefs().edit()
    // Keep the 30 most recent sessions so the on-device history stays small.
    if (rows.isEmpty()) edit.remove(owner.reflectionKey)
    else edit.putString(owner.reflectionKey, JSONArray(rows.sortedByDescending { it.started }.take(30).map { it.toJson() }).toString())
    edit.apply()
}

internal fun WorkoutDraft.previousReflection(rows: List<WorkoutReflection>, completedOnly: Boolean): WorkoutReflection? {
    val work = reflectionWork(completedOnly) ?: return null
    val start = OffsetDateTime.parse(startedAt).toInstant().toEpochMilli()
    return rows.filter { it.work == work && it.started < start }.maxByOrNull { it.started }
}

internal fun MainActivity.beforeWorkoutReflection(draft: WorkoutDraft, parent: LinearLayout, save: () -> Unit) {
    val owner = reflectionOwner() ?: return
    fun label() = draft.beforeFeeling?.let { getString(R.string.reflection_before_value, getString(it.label)) }
        ?: getString(R.string.reflection_before_prompt)
    button(label(), parent = parent, look = ActionTone.TEXT) {
        feelingSheet(R.string.reflection_before_prompt, WorkoutFeeling.before, draft.beforeFeeling,
            previous = draft.previousReflection(workoutReflections(), completedOnly = false)) { choice ->
            if (owner != reflectionOwner()) return@feelingSheet
            draft.beforeFeeling = choice
            save()
            parent.findViewWithTag<android.widget.Button>("workout-before-reflection")?.text = label()
        }
    }.tag = "workout-before-reflection"
}

internal fun MainActivity.afterWorkoutReflection(draft: WorkoutDraft, parent: LinearLayout) {
    val owner = reflectionOwner() ?: return
    val work = draft.reflectionWork(completedOnly = true) ?: return
    val previous = draft.previousReflection(workoutReflections(), completedOnly = true)
    val panel = card(parent = parent)
    section(R.string.reflection_after_prompt, panel)
    text(getString(R.string.reflection_private), 14, parent = panel)
    previous?.let { text(previousReflectionText(it), 14, parent = panel) }
    val choices = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    panel.addView(choices)
    fun draw() {
        choices.removeAllViews()
        val current = workoutReflections().firstOrNull { it.clientId == draft.clientId }
        if (current != null) {
            button(getString(R.string.reflection_after_value, getString(current.after.label)), parent = choices, look = ActionTone.TONAL) {
                feelingSheet(R.string.reflection_after_prompt, WorkoutFeeling.after, current.after) { choice ->
                    updateReflection(owner, current, choice)
                    draw()
                }
            }
            return
        }
        WorkoutFeeling.after.forEach { feeling ->
            button(getString(feeling.label), parent = choices, look = ActionTone.TONAL) {
                updateReflection(owner, WorkoutReflection(draft.clientId, OffsetDateTime.parse(draft.startedAt).toInstant().toEpochMilli(),
                    draft.day, draft.title, work, draft.beforeFeeling, feeling), feeling)
                draw()
            }.tag = "workout-feeling-${feeling.name}"
        }
    }
    draw()
}

internal fun MainActivity.weekWorkoutReflections(from: LocalDate, to: LocalDate) {
    val owner = reflectionOwner() ?: return
    val tag = "week-reflections-$from"
    card().tag = tag
    fun draw() {
        val current = page.findViewWithTag<LinearLayout>(tag) ?: return
        current.removeAllViews()
        if (owner != reflectionOwner()) return
        section(R.string.reflection_week, current)
        val rows = workoutReflections().filter { it.day in from.toString()..to.toString() }
        if (rows.isEmpty()) {
            text(getString(R.string.reflection_week_empty), 14, parent = current)
            return
        }
        workoutRatingSummary(rows)?.let { text(it, 14, parent = current) }
        text(getString(R.string.reflection_private), 14, parent = current)
        rows.forEach { entry ->
            reflectionRow(current, entry) {
                if (owner == reflectionOwner()) editReflection(owner, entry) { draw() }
            }
        }
    }
    draw()
}

private fun MainActivity.reflectionRow(panel: LinearLayout, entry: WorkoutReflection, edit: () -> Unit) {
    val group = settingsGroup(panel)
    text(entry.title, 16, parent = group)
    text(localDate(entry.day, locale), 14, parent = group)
    entry.before?.let { text(getString(R.string.reflection_before_value, getString(it.label)), 14, parent = group) }
    button(getString(R.string.reflection_after_value, getString(entry.after.label)), parent = group, look = ActionTone.TONAL) {
        edit()
    }.tag = "reflection-edit-${entry.clientId}"
}

private fun MainActivity.editReflection(owner: TodayAccount, entry: WorkoutReflection, refresh: () -> Unit) {
    feelingSheet(R.string.reflection_after_prompt, WorkoutFeeling.after, entry.after) { choice ->
        if (owner == reflectionOwner()) {
            updateReflection(owner, entry, choice)
            refresh()
        }
    }
}

internal fun MainActivity.workoutReflectionHistory(onChanged: () -> Unit = {}) {
    val owner = reflectionOwner() ?: return
    val rows = workoutReflections()
    bottomSheet(getString(R.string.reflection_history), footer = if (rows.isEmpty()) null else { dialog, actions ->
        button(getString(R.string.reflection_clear_all), parent = actions, look = ActionTone.TEXT) {
            if (owner != reflectionOwner()) {
                dialog.dismiss()
                return@button
            }
            confirmSheet(R.string.reflection_clear_all, R.string.reflection_clear_confirm) {
                dialog.dismiss()
                if (owner == reflectionOwner()) {
                    saveReflections(owner, emptyList())
                    onChanged()
                    workoutReflectionHistory(onChanged)
                }
            }
        }
    }) { dialog, panel ->
        text(getString(R.string.reflection_private), 14, parent = panel)
        if (rows.isEmpty()) text(getString(R.string.reflection_empty), parent = panel)
        rows.forEach { entry ->
            reflectionRow(panel, entry) {
                if (owner == reflectionOwner()) {
                    editReflection(owner, entry) {
                        dialog.dismiss()
                        onChanged()
                        workoutReflectionHistory(onChanged)
                    }
                } else dialog.dismiss()
            }
        }
    }
}

private fun MainActivity.updateReflection(owner: TodayAccount, entry: WorkoutReflection, choice: WorkoutFeeling?) {
    val rest = workoutReflections().filterNot { it.clientId == entry.clientId }
    saveReflections(owner, if (choice == null) rest else rest + entry.copy(after = choice))
}

private fun MainActivity.previousReflectionText(entry: WorkoutReflection) = getString(R.string.reflection_previous,
    localDate(entry.day, locale), getString(entry.after.label))

private fun MainActivity.feelingSheet(prompt: Int, choices: List<WorkoutFeeling>, selected: WorkoutFeeling?,
                                     previous: WorkoutReflection? = null, choose: (WorkoutFeeling?) -> Unit) {
    bottomSheet(getString(prompt)) { dialog, panel ->
        text(getString(R.string.reflection_private), 14, parent = panel)
        previous?.let { text(previousReflectionText(it), 14, parent = panel) }
        choices.forEach { feeling ->
            val label = getString(feeling.label)
            button(if (feeling == selected) getString(R.string.reflection_selected, label) else label,
                parent = panel, look = ActionTone.TONAL) {
                dialog.dismiss()
                choose(feeling)
            }
        }
        if (selected != null) button(getString(R.string.reflection_remove), parent = panel, look = ActionTone.TEXT) {
            dialog.dismiss()
            choose(null)
        }
    }
}
