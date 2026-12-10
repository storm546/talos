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
                                     val work: String, val before: WorkoutFeeling?, val after: WorkoutFeeling,
                                      val routine: List<Long> = emptyList(), val dismissed: Boolean = false,
                                      val lighterSource: String? = null) {
    fun toJson() = JSONObject().put("id", clientId).put("started", started).put("day", day).put("title", title)
        .put("work", work).put("before", before?.name).put("after", after.name)
        .put("routine", JSONArray(routine)).put("dismissed", dismissed).put("lighter_source", lighterSource)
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

private val workoutMemoryLock = Any()

internal fun Context.workoutReflections() = reflectionOwner()?.let { workoutReflections(it) }.orEmpty()

private fun Context.workoutReflections(owner: TodayAccount): List<WorkoutReflection> {
    val raw = reflectionPrefs().getString(owner.reflectionKey, null) ?: return emptyList()
    return runCatching { JSONArray(raw).objects() }.getOrDefault(emptyList()).mapNotNull { row ->
        runCatching {
            val after = WorkoutFeeling.read(row.getString("after"))?.takeIf { it in WorkoutFeeling.after }
                ?: return@mapNotNull null
            WorkoutReflection(row.getString("id"), row.getLong("started"), row.getString("day"),
                row.getString("title"), row.getString("work"),
                WorkoutFeeling.read(row.optString("before"))?.takeIf { it in WorkoutFeeling.before }, after,
                row.optJSONArray("routine")?.let { ids -> List(ids.length()) { ids.optLong(it, 0) } }.orEmpty(),
                row.optBoolean("dismissed"), row.opt("lighter_source") as? String)
        }.getOrNull()
    }
}

private fun Context.saveReflections(owner: TodayAccount, rows: List<WorkoutReflection>) {
    val edit = reflectionPrefs().edit()
    // Keep the 30 most recent sessions so the on-device history stays small.
    if (rows.isEmpty()) edit.remove(owner.reflectionKey).remove("choice:${owner.reflectionKey}").remove("keep:${owner.reflectionKey}")
    else edit.putString(owner.reflectionKey, JSONArray(rows.sortedByDescending { it.started }.take(30).map { it.toJson() }).toString())
    edit.apply()
}

/** Suggestions are private and off until the athlete enables them for this account. */
internal fun Context.workoutLearningEnabled(): Boolean = reflectionOwner()?.let {
    reflectionPrefs().getBoolean("learn:${it.reflectionKey}", false)
} ?: false

internal fun Context.setWorkoutLearning(owner: TodayAccount, enabled: Boolean) {
    if (owner == reflectionOwner()) reflectionPrefs().edit().putBoolean("learn:${owner.reflectionKey}", enabled).apply()
}

internal fun latestHardReflection(rows: List<WorkoutReflection>, routine: List<Long>, day: LocalDate,
                                  enabled: Boolean, adjusted: Boolean, activeDraft: Boolean): WorkoutReflection? {
    if (!enabled || adjusted || activeDraft || routine.isEmpty() || routine.any { it <= 0L }) return null
    val from = day.minusDays(28)
    return rows.asSequence().filter { row ->
        val date = runCatching { LocalDate.parse(row.day) }.getOrNull()
        row.routine == routine && date != null && date >= from && date < day
    }.maxWithOrNull(compareBy<WorkoutReflection> { it.day }.thenBy { it.started }.thenBy { it.clientId })
        ?.takeIf { it.after == WorkoutFeeling.TOO_HARD && !it.dismissed }
}

internal fun Context.workoutSuggestion(items: List<JSONObject>, day: LocalDate,
                                      adjusted: Boolean = false, activeDraft: Boolean = false): WorkoutReflection? {
    val owner = reflectionOwner() ?: return null
    if (!workoutLearningEnabled() || reflectionPrefs().getString("keep:${owner.reflectionKey}", null) == day.toString()) return null
    return latestHardReflection(workoutReflections(), items.map { it.optLong("exercise_id") }, day, true, adjusted, activeDraft)
}

internal fun Context.resolveWorkoutSuggestion(owner: TodayAccount, source: WorkoutReflection, day: LocalDate,
                                             planId: Long, mode: String?) = synchronized(workoutMemoryLock) {
    if (owner != reflectionOwner() || day != LocalDate.now() || !workoutLearningEnabled()) return@synchronized
    val rows = workoutReflections()
    if (rows.none { it.clientId == source.clientId && it.after == WorkoutFeeling.TOO_HARD }) return@synchronized
    saveReflections(owner, rows.map { if (it.clientId == source.clientId) it.copy(dismissed = true) else it })
    val prefs = reflectionPrefs().edit()
    if (mode == null) prefs.putString("keep:${owner.reflectionKey}", day.toString())
    if (mode == "lighter") prefs.putString("choice:${owner.reflectionKey}", JSONObject()
        .put("day", day.toString()).put("plan", planId).put("source", source.clientId).toString())
    prefs.apply()
}

internal fun Context.clearWorkoutChoice(owner: TodayAccount, day: LocalDate) = synchronized(workoutMemoryLock) {
    val key = "choice:${owner.reflectionKey}"
    val raw = reflectionPrefs().getString(key, null) ?: return@synchronized
    val choice = runCatching { JSONObject(raw) }.getOrNull() ?: return@synchronized
    if (choice.optString("day") != day.toString()) return@synchronized
    val source = choice.optString("source")
    val rows = workoutReflections(owner)
    if (rows.any { it.day == day.toString() && it.lighterSource == source }) {
        saveReflections(owner, rows.map {
            if (it.day == day.toString() && it.lighterSource == source) it.copy(lighterSource = null) else it
        })
    }
    reflectionPrefs().edit().remove(key).apply()
}

internal fun Context.lighterWorkoutSource(day: LocalDate, plan: Long): String? {
    val owner = reflectionOwner() ?: return null
    if (!workoutLearningEnabled()) return null
    val raw = reflectionPrefs().getString("choice:${owner.reflectionKey}", null) ?: return null
    val choice = runCatching { JSONObject(raw) }.getOrNull() ?: return null
    return (choice.opt("source") as? String)?.takeIf {
        choice.optString("day") == day.toString() && choice.optLong("plan") == plan &&
            workoutReflections().any { row -> row.clientId == it }
    }
}

internal fun WorkoutDraft.currentLighterSource(context: Context): String? {
    val plan = planId ?: return null
    val date = runCatching { LocalDate.parse(day) }.getOrNull() ?: return null
    return lighterSource?.takeIf { it == context.lighterWorkoutSource(date, plan) }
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
                    draft.day, draft.title, work, draft.beforeFeeling, feeling,
                    routine = if (workoutLearningEnabled()) draft.exercises.filter { ex -> ex.sets.any { it.done } }.map { it.id } else emptyList(),
                    lighterSource = draft.currentLighterSource(this)), feeling)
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
    if (entry.lighterSource != null) text(getString(R.string.adaptive_lighter_outcome), 14, parent = group)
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
                    synchronized(workoutMemoryLock) { saveReflections(owner, emptyList()) }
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

private fun MainActivity.updateReflection(owner: TodayAccount, entry: WorkoutReflection, choice: WorkoutFeeling?) = synchronized(workoutMemoryLock) {
    if (owner != reflectionOwner()) return@synchronized
    val rows = workoutReflections(owner)
    val existing = rows.firstOrNull { it.clientId == entry.clientId }
    val rest = rows.filterNot { it.clientId == entry.clientId }
    saveReflections(owner, if (choice == null) rest else rest + (existing ?: entry).copy(after = choice))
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
