package jumpscan.app

import android.content.SharedPreferences
import android.widget.LinearLayout
import java.time.LocalDate

/** One optional intention per local day. Storage belongs to the current personal or club profile. */
internal enum class EverydayAction(val title: Int) {
    WALK(R.string.everyday_walk), STRETCH(R.string.everyday_stretch),
    MEAL(R.string.everyday_meal), REST(R.string.everyday_rest)
}

internal data class EverydayChoice(val action: EverydayAction, val done: Boolean)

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

internal fun MainActivity.everydayToday(parent: LinearLayout) {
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
    if (choice == null) {
        text(getString(R.string.everyday_prompt), 15, parent = panel)
        button(getString(R.string.everyday_choose), primary = true, parent = panel) { choose() }.tag = "everyday-choose"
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
}
