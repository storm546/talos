package jumpscan.app

import android.content.SharedPreferences
import android.view.View
import android.widget.LinearLayout
import android.widget.ScrollView
import java.time.LocalDate

/** One optional intention per local day. Storage belongs to the current personal or club profile. */
internal enum class EverydayAction(val title: Int) {
    WALK(R.string.everyday_walk), STRETCH(R.string.everyday_stretch),
    MEAL(R.string.everyday_meal), REST(R.string.everyday_rest)
}

internal data class EverydayChoice(val action: EverydayAction, val done: Boolean)
internal data class EverydaySuggestion(val action: EverydayAction, val completedDays: Int = 0)

internal fun SharedPreferences.everydaySuggestion(day: LocalDate, energy: Int?): EverydaySuggestion? {
    if (getBoolean("pause_everyday_suggestions", false) || everydayChoice(day) != null) return null
    if (energy == 1 || energy == 2) return EverydaySuggestion(EverydayAction.REST)
    val counts = (1L..6L).mapNotNull { everydayChoice(day.minusDays(it))?.takeIf { choice -> choice.done }?.action }
        .groupingBy { it }.eachCount()
    val highest = counts.values.maxOrNull() ?: return null
    val winner = counts.entries.singleOrNull { it.value == highest && highest >= 2 } ?: return null
    return EverydaySuggestion(winner.key, highest)
}

internal fun SharedPreferences.everydayChoice(day: LocalDate): EverydayChoice? {
    val value = getString("everyday.$day", null) ?: return null
    val action = EverydayAction.entries.firstOrNull { it.name == value.substringBefore(':') } ?: return null
    return EverydayChoice(action, value.endsWith(":done"))
}

internal fun SharedPreferences.setEverydayChoice(day: LocalDate, choice: EverydayChoice?) {
    edit().apply {
        if (choice == null) remove("everyday.$day")
        else putString("everyday.$day", choice.action.name + if (choice.done) ":done" else "")
        val cutoff = day.minusDays(6).toString()
        all.keys.filter { it.startsWith("everyday.") && it.removePrefix("everyday.") < cutoff }.forEach { remove(it) }
    }.apply()
}

internal fun MainActivity.everydayToday(parent: LinearLayout): ((Int?) -> Unit)? {
    val store = starterStore()
    val day = LocalDate.now()
    val choice = store.everydayChoice(day)
    val panel = card(parent)
    fun save(next: EverydayChoice?) {
        if (starterStore() === store && LocalDate.now() == day) store.setEverydayChoice(day, next)
        home()
    }
    fun choose() {
        bottomSheet(getString(R.string.everyday_choose)) { dialog, sheet ->
            EverydayAction.entries.forEach { action ->
                button(getString(action.title), parent = sheet) {
                    dialog.dismiss()
                    save(if (choice?.action == action) choice else EverydayChoice(action, false))
                }.tag = "everyday-action-${action.name.lowercase()}"
            }
            if (choice != null) button(getString(R.string.everyday_clear), parent = sheet, look = ActionTone.TEXT) {
                dialog.dismiss()
                save(null)
            }
        }
    }
    text(getString(R.string.everyday_for_today), 18, parent = panel).instrumentType(display = true)
    var onEnergyChanged: ((Int?) -> Unit)? = null
    if (choice == null) {
        var energy = wellbeingDays(day)[day]?.energy
        var suggestion: EverydaySuggestion? = null
        val prompt = text("", 15, parent = panel).apply { tag = "everyday-prompt" }
        val accept = button("", parent = panel, look = ActionTone.TONAL) {
            if (store.everydayChoice(day) == null) suggestion?.let { save(EverydayChoice(it.action, false)) }
        }.apply { tag = "everyday-suggestion" }
        button(getString(R.string.everyday_choose), primary = true, parent = panel) { choose() }.tag = "everyday-choose"
        val pause = button("", parent = panel, look = ActionTone.TEXT) {
            if (starterStore() === store && LocalDate.now() == day) {
                store.edit().putBoolean("pause_everyday_suggestions", !store.getBoolean("pause_everyday_suggestions", false)).apply()
                onEnergyChanged?.invoke(energy)
            }
        }.apply { tag = "everyday-suggestions-pause" }
        onEnergyChanged = { rating ->
            energy = rating
            suggestion = store.everydaySuggestion(day, rating)
            val offer = suggestion
            prompt.text = when {
                offer == null -> getString(R.string.everyday_prompt)
                offer.completedDays == 0 -> getString(R.string.everyday_energy_reason, rating)
                else -> getString(R.string.everyday_repeat_reason, offer.completedDays)
            }
            if (offer != null) accept.text = getString(offer.action.title)
            accept.visibility = if (offer == null) View.GONE else View.VISIBLE
            val paused = store.getBoolean("pause_everyday_suggestions", false)
            pause.text = getString(if (paused) R.string.everyday_resume else R.string.everyday_pause)
            pause.visibility = if (paused || offer != null) View.VISIBLE else View.GONE
        }
        onEnergyChanged(energy)
        // Keep a check-in below this card in place when its suggestion appears or disappears.
        val scroll = parent.parent as? ScrollView
        panel.addOnLayoutChangeListener { _, _, _, _, bottom, _, _, _, oldBottom ->
            if (scroll != null && oldBottom > 0 && scroll.scrollY >= oldBottom && bottom != oldBottom) {
                scroll.scrollBy(0, bottom - oldBottom)
            }
        }
    } else {
        text(getString(choice.action.title), 17, parent = panel).tag = "everyday-selected"
        if (!choice.done) {
            when (choice.action) {
                EverydayAction.WALK -> button(getString(R.string.everyday_open_walk), parent = panel) { openTool("cardio") }
                EverydayAction.STRETCH -> button(getString(R.string.everyday_open_stretch), parent = panel) { yogaHome() }
                EverydayAction.MEAL -> button(getString(R.string.everyday_open_meal), parent = panel) { starterFood() }
                EverydayAction.REST -> Unit
            }
        }
        if (choice.done) text(getString(R.string.everyday_done), 14, parent = panel)
        button(getString(if (choice.done) R.string.everyday_undo else R.string.everyday_mark),
            primary = !choice.done, parent = panel) { save(choice.copy(done = !choice.done)) }.tag = "everyday-toggle"
        button(getString(R.string.everyday_change), parent = panel, look = ActionTone.TEXT) { choose() }.tag = "everyday-choose"
    }
    val count = (0L..6L).count { store.everydayChoice(day.minusDays(it))?.done == true }
    if (count > 0) text(getString(R.string.everyday_week, count), 14, parent = panel).tag = "everyday-week"
    return onEnergyChanged
}
