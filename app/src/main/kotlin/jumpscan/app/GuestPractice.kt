package jumpscan.app

import android.content.Context
import android.widget.LinearLayout

internal enum class GuestPractice(val minutes: Int = 0, val yoga: YogaOption? = null) {
    SHORT(minutes = 5),
    LONG(minutes = 10),
    SEATED(yoga = YogaOption.SEATED),
    QUIET(yoga = YogaOption.QUIET);

    fun label(context: Context) = if (yoga != null) context.getString(yoga.title)
        else context.getString(R.string.sw_session_name, minutes)

    fun available(context: Context) = yoga != null || context.guestCanPinWorkout()
}

private const val PINNED_PRACTICE = "pinned_practice"

internal fun Context.pinnedGuestPractice(): GuestPractice? {
    if (!getSharedPreferences("account", Context.MODE_PRIVATE).getString("token", "").isNullOrEmpty()) return null
    val pin = starterStore().getString(PINNED_PRACTICE, null)
    return GuestPractice.entries.firstOrNull { it.name == pin }
}

internal fun MainActivity.openGuestPractice(expected: GuestPractice? = pinnedGuestPractice()) {
    val practice = pinnedGuestPractice()?.takeIf { it == expected && it.available(this) } ?: return home()
    val yoga = practice.yoga
    if (yoga != null) yogaPractice(yoga) else starterWorkout(practice.minutes)
}

internal fun MainActivity.guestPracticeCard(practice: GuestPractice, parent: LinearLayout) {
    val panel = card(parent)
    val activeWorkout = if (practice.yoga == null) activeStarterWorkout() else null
    if (activeWorkout != null && activeWorkout != practice.minutes) {
        text(getString(R.string.guest_practice_next, practice.label(this)), 15, parent = panel)
    } else {
        text(getString(practice.yoga?.setup ?: R.string.guest_practice_equipment), 15, parent = panel)
    }
    val label = when {
        activeWorkout != null -> getString(R.string.guest_practice_resume, starterWorkoutLabel(activeWorkout))
        else -> getString(R.string.sw_start, practice.label(this))
    }
    button(label, primary = true, parent = panel) {
        openGuestPractice(practice)
    }.tag = "guest-practice-start"
    guestPracticeControl(practice, panel)
}

internal fun MainActivity.guestPracticeControl(current: GuestPractice?, parent: LinearLayout = page) {
    val title = getString(if (current == null) R.string.guest_practice_pin else R.string.guest_practice_change)
    button(title, parent = parent, look = ActionTone.TEXT) {
        if (token().isNotEmpty()) return@button
        bottomSheet(title) { dialog, panel ->
            text(getString(R.string.guest_practice_local), 14, parent = panel)
            fun choose(practice: GuestPractice?) {
                if (token().isEmpty()) {
                    val edit = starterStore().edit()
                    if (practice == null) edit.remove(PINNED_PRACTICE) else edit.putString(PINNED_PRACTICE, practice.name)
                    edit.apply()
                    TodayWidget.refresh(this)
                }
                dialog.dismiss()
                home()
            }
            GuestPractice.entries.filter { it.available(this) }.forEach { practice ->
                button(practice.label(this), parent = panel, look = ActionTone.TONAL) {
                    choose(practice)
                }.isSelected = practice == current
            }
            if (current != null) button(getString(R.string.guest_practice_remove), parent = panel, look = ActionTone.TEXT) {
                choose(null)
            }
        }
    }.tag = "guest-practice-settings"
}
