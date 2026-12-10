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

internal fun checkEverydaySuggestions(test: Instrumentation, host: MainActivity) {
    val guest = host.starterStore()
    val today = LocalDate.now()
    checkSuggestionHistory(guest, today)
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
