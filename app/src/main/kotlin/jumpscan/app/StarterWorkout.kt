package jumpscan.app

import android.content.SharedPreferences
import android.os.SystemClock
import android.widget.Chronometer
import android.widget.LinearLayout

private const val ACTIVE = "starter_workout_active"
private const val STEP = "starter_workout_step"
private const val DONE = "starter_workout_done"
private const val STARTED = "starter_workout_started"
private const val LAST = "starter_workout_last"
private const val LAST_DONE = "starter_workout_last_done"
private const val COMPLETIONS = "starter_workout_completions"
private const val PERSONAL_PLAN = -1

private data class Movement(val name: Int, val instruction: Int, val easier: Int)

private val warmUp = Movement(R.string.sw_march, R.string.sw_march_how, R.string.sw_march_easy)
private val strength = listOf(
    Movement(R.string.sw_chair, R.string.sw_chair_how, R.string.sw_chair_easy),
    Movement(R.string.sw_wall, R.string.sw_wall_how, R.string.sw_wall_easy),
    Movement(R.string.sw_heels, R.string.sw_heels_how, R.string.sw_heels_easy)
)
private val coolDown = Movement(R.string.sw_ease, R.string.sw_ease_how, R.string.sw_ease_easy)
private val shortSession = listOf(warmUp) + strength + coolDown
private val longSession = listOf(warmUp) + strength + strength + coolDown

private fun stepCount(session: Int) = when (session) {
    5 -> shortSession.size
    10 -> longSession.size
    PERSONAL_PLAN -> 1
    else -> 0
}

internal fun MainActivity.starterWorkoutLabel(session: Int) = if (session == PERSONAL_PLAN) getString(R.string.sw_plan)
    else getString(R.string.sw_session_name, session)

private fun starterWorkoutOptions(profile: StarterProfile, selected: Set<String>) = when {
    "eating_disorder" in selected -> emptyList()
    profile.movementPlan -> listOf(PERSONAL_PLAN)
    selected.offersPersonalMovement() -> listOf(5, 10, PERSONAL_PLAN)
    else -> listOf(5, 10)
}

private fun SharedPreferences.activeSession(options: List<Int>): Int? {
    val active = getInt(ACTIVE, 0)
    return active.takeIf { it in options && getInt(STEP, 0) in 0 until stepCount(it) }
}

internal fun android.content.Context.guestCanPinWorkout() =
    getSharedPreferences("account", android.content.Context.MODE_PRIVATE).getString("token", "").isNullOrEmpty() &&
        5 in starterWorkoutOptions(starterProfile(), selectedStarterConditions())

internal fun MainActivity.activeStarterWorkout() =
    starterStore().activeSession(starterWorkoutOptions(starterProfile(), selectedStarterConditions()))

private fun SharedPreferences.startSession(option: Int) {
    edit().putInt(ACTIVE, option).putInt(STEP, 0).putInt(DONE, 0).putLong(STARTED, System.currentTimeMillis()).apply()
}

internal fun MainActivity.starterWorkoutCard(parent: LinearLayout) {
    val ownPlan = starterProfile().movementPlan
    val selected = selectedStarterConditions()
    val untracked = "eating_disorder" in selected
    val canResume = activeStarterWorkout() != null
    val panel = card(parent)
    section(if (untracked) R.string.cg_movement_title else if (ownPlan) R.string.sw_plan else R.string.sw_title, panel)
    text(getString(when {
        untracked -> R.string.cg_movement_preview
        canResume -> R.string.sw_resume_note
        ownPlan -> R.string.sw_plan_intro
        else -> R.string.sw_card_intro
    }), 15, parent = panel)
    button(getString(if (canResume) R.string.sw_resume else R.string.sw_open), primary = canResume, parent = panel,
        look = if (canResume) ActionTone.PRIMARY else ActionTone.TONAL) {
        starterWorkout()
    }.tag = "starter-workout-open"
}

internal fun MainActivity.starterWorkout(pinnedMinutes: Int? = null) {
    refreshStarterClubAge()
    val store = starterStore()
    val profile = starterProfile()
    val ownPlan = profile.movementPlan
    val selected = selectedStarterConditions()
    val untracked = "eating_disorder" in selected
    val active = store.getInt(ACTIVE, 0)
    val index = store.getInt(STEP, 0)
    val total = stepCount(active)
    val options = starterWorkoutOptions(profile, selected)
    val activeSession = store.activeSession(options)
    if (activeSession == null) {
        if (active != 0) {
            val edit = store.edit().remove(ACTIVE).remove(STEP).remove(DONE).remove(STARTED)
            if (index in 1 until total) edit.putInt(LAST, active).putInt(LAST_DONE, store.getInt(DONE, 0).coerceIn(0, index))
            edit.apply()
        }
        if (token().isEmpty() && pinnedMinutes != null && pinnedMinutes in options) {
            store.startSession(pinnedMinutes)
            return starterWorkout()
        }
    }
    layout(getString(if (untracked) R.string.cg_movement_title else if (ownPlan) R.string.sw_plan else R.string.sw_title), "starter_workout")
    if (activeSession == null) {
        if (untracked) {
            text(getString(R.string.cg_movement_preview))
            button(getString(R.string.cg_return_today), primary = true) { home() }.tag = "starter-workout-rest"
            starterConditionGuidance(selected, movement = true)
            guestTechniqueLink()
            return
        }
        val last = store.getInt(LAST, 0)
        if (stepCount(last) > 0) {
            val result = card().apply { tag = "starter-workout-result" }
            section(R.string.sw_last, result)
            text(getString(R.string.sw_result, starterWorkoutLabel(last), store.getInt(LAST_DONE, 0), stepCount(last)), 16, parent = result)
        }
        val completed = store.getInt(COMPLETIONS, 0)
        if (completed > 0) text(getString(R.string.sw_completed_count, completed), 14)
        text(getString(if (ownPlan) R.string.sw_plan_intro else R.string.sw_intro))
        if (!ownPlan) when (profile.ageBand) {
            "minor" -> text(getString(R.string.sw_young), 15)
            "older" -> text(getString(R.string.sw_older), 15)
        }
        if (token().isEmpty()) text(getString(R.string.sw_guest), 14)
        starterConditionGuidance(selected, movement = true)
        options.forEachIndexed { order, option ->
            val label = getString(if (option == last) R.string.sw_repeat else R.string.sw_start, starterWorkoutLabel(option))
            button(label, primary = order == 0) {
                store.startSession(option)
                starterWorkout()
            }.tag = if (option == PERSONAL_PLAN) "starter-workout-plan" else "starter-workout-$option"
        }
        if (ownPlan) button(getString(R.string.sw_skip_today), look = ActionTone.TEXT) {
            home()
        }.tag = "starter-workout-skip-today"
        button(getString(R.string.sw_adjust), look = ActionTone.TEXT) {
            gettingStarted()
        }
        guestTechniqueLink()
        return
    }

    val done = store.getInt(DONE, 0).coerceIn(0, index)
    val panel = card()
    val personalSession = active == PERSONAL_PLAN
    if (personalSession) {
        text(getString(R.string.sw_plan_how), parent = panel)
        text(getString(R.string.sw_elapsed), 14, parent = panel)
        val elapsed = (System.currentTimeMillis() - store.getLong(STARTED, System.currentTimeMillis())).coerceAtLeast(0)
        panel.addView(Chronometer(this).apply {
            base = SystemClock.elapsedRealtime() - elapsed
            textSize = 26f
            setTextColor(getColor(R.color.ink))
            start()
        })
    } else {
        val movement = (if (active == 5) shortSession else longSession)[index]
        text(getString(R.string.sw_step, index + 1, total), 14, parent = panel)
        section(movement.name, panel)
        text(getString(movement.instruction, if (active == 5) 1 else 2), parent = panel)
        text(getString(R.string.sw_easier, getString(movement.easier)), 15, parent = panel)
    }

    fun advance(markDone: Boolean, finish: Boolean = false) {
        if (store.getInt(ACTIVE, 0) != active || store.getInt(STEP, 0) != index) return
        val count = done + if (markDone) 1 else 0
        val edit = store.edit()
        if (finish || index + 1 == total) {
            edit.putInt(LAST, active).putInt(LAST_DONE, count)
                .remove(ACTIVE).remove(STEP).remove(DONE).remove(STARTED)
            if (count == total) edit.putInt(COMPLETIONS, store.getInt(COMPLETIONS, 0) + 1)
        } else {
            edit.putInt(STEP, index + 1).putInt(DONE, count)
        }
        edit.apply()
        starterWorkout()
    }
    button(getString(when {
        personalSession -> R.string.sw_plan_done
        index + 1 == total -> R.string.sw_done_finish
        else -> R.string.sw_done_next
    }), primary = true) { advance(true) }.tag = "starter-workout-done"
    if (!personalSession) button(getString(R.string.sw_skip)) { advance(false) }.tag = "starter-workout-skip"
    if (personalSession || index + 1 < total) {
        button(getString(if (personalSession) R.string.sw_plan_end else R.string.sw_end), look = ActionTone.TEXT) {
            advance(false, finish = true)
        }.tag = "starter-workout-end"
    }
    guestTechniqueLink()
}
