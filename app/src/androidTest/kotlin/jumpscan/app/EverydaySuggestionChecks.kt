package jumpscan.app

import android.app.Instrumentation
import android.content.SharedPreferences
import android.graphics.Rect
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import android.widget.Spinner
import android.widget.TextView
import java.time.LocalDate

private fun checkSuggestionHistory(store: SharedPreferences, today: LocalDate) = withTestPreferences(store) {
    val walk = EverydayChoice(EverydayAction.WALK, true)
    val meal = EverydayChoice(EverydayAction.MEAL, true)
    store.setEverydayChoice(today.plusDays(2), walk)
    store.setEverydayChoice(today.minusDays(8), walk)
    store.setEverydayChoice(today.minusDays(1), walk)
    store.setEverydayChoice(today.minusDays(2), walk.copy(done = false))
    check(store.everydaySuggestion(today, null) == null)
    store.setEverydayChoice(today.minusDays(2), walk)
    check(store.everydaySuggestion(today, null) == EverydaySuggestion(walk.action, 2))
    store.setEverydayChoice(today.minusDays(3), meal)
    store.setEverydayChoice(today.minusDays(4), meal)
    check(store.everydaySuggestion(today, 5) == null)
    store.setEverydayChoice(today.minusDays(6), meal)
    check(store.everydaySuggestion(today, 3) == EverydaySuggestion(meal.action, 3))
    check(store.everydaySuggestion(today, 2) == EverydaySuggestion(EverydayAction.REST))
    store.setEverydayChoice(today, walk.copy(done = false))
    check(store.everydaySuggestion(today, 1) == null)
}

private fun checkDismissalHistory(store: SharedPreferences, today: LocalDate) = withTestPreferences(store) {
    store.edit().clear().commit()
    val walk = EverydayChoice(EverydayAction.WALK, true)
    val rest = EverydayChoice(EverydayAction.REST, true)
    val first = today.minusDays(6)
    store.setEverydayChoice(first, walk)
    store.setEverydayChoice(today.minusDays(5), walk)
    store.dismissEverydaySuggestion(first, walk.action)
    store.dismissEverydaySuggestion(first, walk.action)
    store.dismissEverydaySuggestion(first, rest.action)
    check(store.everydaySuggestion(today, 5) == EverydaySuggestion(walk.action, 2))
    store.dismissEverydaySuggestion(today.minusDays(2), walk.action)
    store.dismissEverydaySuggestion(today.minusDays(2), rest.action)
    check(store.everydaySuggestion(today, 5) == null)
    store.setEverydayChoice(first, rest)
    store.setEverydayChoice(today.minusDays(5), rest)
    check(store.everydaySuggestion(today, 5) == null)
    check(store.everydaySuggestion(today, 1) == EverydaySuggestion(rest.action))
    store.dismissEverydaySuggestion(today, rest.action)
    check(store.everydaySuggestion(today, 1) == null)
    store.undoEverydayDismissals(today)
    check(store.everydaySuggestion(today, 1) == EverydaySuggestion(rest.action))
    check(store.everydaySuggestion(today, 5) == null)
    store.setEverydayChoice(today, walk.copy(done = false))
    check(store.everydaySuggestion(today, 2) == null)
    store.setEverydayChoice(today, null)
    store.dismissEverydaySuggestion(today.plusDays(2), rest.action)
    check(store.everydaySuggestion(today, 1) == EverydaySuggestion(rest.action))
    check(store.everydaySuggestion(today.plusDays(2), 1) == EverydaySuggestion(rest.action))
    store.dismissEverydaySuggestion(today, rest.action)
    check(store.everydaySuggestion(today.plusDays(90), 1) == EverydaySuggestion(rest.action))
    check(store.everydaySuggestion(today, 1) == EverydaySuggestion(rest.action))
}

internal fun checkEverydaySuggestions(test: Instrumentation, host: MainActivity) {
    val guest = host.starterStore()
    val today = LocalDate.now()
    checkSuggestionHistory(guest, today)
    checkDismissalHistory(guest, today)
    fun touch(tag: String) {
        test.waitForIdleSync()
        val rect = Rect()
        test.runOnMainSync {
            val target = host.page.findViewWithTag<View>(tag)
            target.requestRectangleOnScreen(Rect(0, 0, target.width, target.height), true)
            check(target.getGlobalVisibleRect(rect)) { "$tag must be visible to touch" }
        }
        val down = SystemClock.uptimeMillis()
        for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
            val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, rect.exactCenterX(), rect.exactCenterY(), 0)
            event.source = InputDevice.SOURCE_TOUCHSCREEN
            try { test.sendPointerSync(event) } finally { event.recycle() }
        }
        test.waitForIdleSync()
    }
    fun offer(expectedTitle: Int?) = test.runOnMainSync {
        val button = host.page.findViewWithTag<TextView>("everyday-suggestion")
        val matches = if (expectedTitle == null) !button.isShown else button.isShown && button.text == host.getString(expectedTitle)
        check(matches) { "Unexpected suggestion: ${button.text}, visible=${button.isShown}" }
    }
    fun sectionIndex(tag: String): Int {
        val view = checkNotNull(host.page.findViewWithTag<View>(tag))
        val section = generateSequence(view) { it.parent as? View }.first { it.parent === host.page }
        return host.page.indexOfChild(section)
    }
    check(sectionIndex("starter-workout-open") < sectionIndex("wellbeing-card"))
    offer(null)
    test.runOnMainSync {
        for (tag in listOf("wellbeing-day", "wellbeing-recent", "wellbeing-today", "wellbeing-summary", "wellbeing-pattern")) {
            check(!host.page.findViewWithTag<View>(tag).isShown) { "$tag should be hidden before the first check-in" }
        }
    }
    touch("wellbeing-edit")
    touch("wellbeing-energy-1")
    touch("wellbeing-save")
    offer(R.string.everyday_rest)
    check(guest.everydayChoice(today) == null)
    touch("wellbeing-energy-4")
    touch("wellbeing-save")
    offer(null)
    touch("wellbeing-energy-2")
    touch("wellbeing-save")
    offer(R.string.everyday_rest)
    val accounts = host.getSharedPreferences("account", 0)
    test.runOnMainSync {
        val staleDismiss = host.page.findViewWithTag<View>("everyday-dismiss")
        withTestPreferences(accounts) {
            accounts.edit().clear().putLong("user_id", 710L).putString("server", "http://127.0.0.1:9")
                .putString("token", "everyday-test").commit()
            val other = host.starterStore()
            check(other !== guest)
            withTestPreferences(other) {
                other.edit().clear().commit()
                staleDismiss.performClick()
                check(guest.everydaySuggestion(today, 2) == EverydaySuggestion(EverydayAction.REST))
                check(other.everydaySuggestion(today, 2) == EverydaySuggestion(EverydayAction.REST))
                other.dismissEverydaySuggestion(today, EverydayAction.REST)
                check(guest.everydaySuggestion(today, 2) == EverydaySuggestion(EverydayAction.REST))
            }
        }
        guest.setEverydayChoice(today.minusDays(2), EverydayChoice(EverydayAction.WALK, true))
        guest.setEverydayChoice(today.minusDays(1), EverydayChoice(EverydayAction.WALK, true))
    }
    touch("everyday-dismiss")
    offer(null)
    check(guest.everydayChoice(today) == null)
    touch("wellbeing-energy-4")
    touch("wellbeing-save")
    offer(R.string.everyday_walk)
    test.runOnMainSync { host.home() }
    offer(R.string.everyday_walk)
    touch("everyday-dismiss")
    offer(null)
    test.runOnMainSync { host.home() }
    touch("everyday-undo-dismissals")
    offer(R.string.everyday_walk)
    test.runOnMainSync {
        guest.setEverydayChoice(today.minusDays(1), null)
        guest.setEverydayChoice(today.minusDays(2), null)
    }
    touch("wellbeing-edit")
    touch("wellbeing-energy-2")
    touch("wellbeing-save")
    offer(R.string.everyday_rest)
    touch("everyday-suggestions-pause")
    test.runOnMainSync { host.home() }
    offer(null)
    touch("everyday-suggestions-pause")
    offer(R.string.everyday_rest)
    test.runOnMainSync {
        val todayText = host.page.findViewWithTag<TextView>("wellbeing-today")
        check(todayText.text == host.getString(R.string.wb_today_energy, 2))
        check(host.page.findViewWithTag<View>("wellbeing-summary").isShown)
        check(!host.page.findViewWithTag<View>("wellbeing-pattern").isShown)
    }
    touch("wellbeing-recent")
    val picker = host.page.findViewWithTag<Spinner>("wellbeing-day")
    check(picker.selectedItemPosition == 1)
    touch("wellbeing-energy-5")
    touch("wellbeing-save")
    check(picker.selectedItemPosition == 1)
    offer(R.string.everyday_rest)
    test.runOnMainSync { picker.setSelection(0) }
    touch("wellbeing-remove")
    offer(null)
    touch("wellbeing-energy-1")
    touch("wellbeing-save")
    touch("everyday-suggestion")
    check(guest.everydayChoice(today) == EverydayChoice(EverydayAction.REST, false))
    check(sectionIndex("wellbeing-card") < sectionIndex("starter-food-open"))
    check(sectionIndex("starter-food-open") < sectionIndex("starter-workout-open"))
    touch("wellbeing-edit")
    touch("wellbeing-energy-4")
    touch("wellbeing-save")
    check(guest.everydayChoice(today) == EverydayChoice(EverydayAction.REST, false))
    test.runOnMainSync {
        guest.setEverydayChoice(today, EverydayChoice(EverydayAction.MEAL, false))
        host.home()
        check(sectionIndex("starter-food-open") < sectionIndex("wellbeing-card"))
        guest.setEverydayChoice(today, null)
        host.home()
        check(sectionIndex("starter-workout-open") < sectionIndex("starter-food-open"))
    }
}
