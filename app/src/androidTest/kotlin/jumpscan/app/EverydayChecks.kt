package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView

/** Guest tab navigation and shopping persistence, followed by timer accounting checks. */
internal fun everydayChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    require(account.getString("token", "").isNullOrEmpty() && !TimerState.running)
    val guest = context.starterStore()
    withTestPreferences(guest, account) {
        guest.edit().clear().commit()
        val host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        fun tap(tag: String) = test.runOnMainSync {
            val view = checkNotNull(host.page.findViewWithTag<View>(tag)) { "Missing $tag" }
            check(view.isShown && view.isEnabled && view.isClickable) { "Could not tap $tag" }
            view.performClick()
        }
        fun tab(label: Int) = test.runOnMainSync {
            val text = host.getString(label)
            val hits = ArrayList<View>()
            host.window.decorView.findViewsWithText(hits, text, View.FIND_VIEWS_WITH_TEXT)
            val title = hits.filterIsInstance<TextView>().last { it.text.toString() == text }
            check(generateSequence<View>(title) { it.parent as? View }.first { it.isClickable }.performClick())
        }
        fun add(name: String) = test.runOnMainSync {
            host.page.findViewWithTag<EditText>("starter-shopping-input").setText(name)
            host.page.findViewWithTag<View>("starter-shopping-add").performClick()
        }
        fun boxes(): List<CheckBox> {
            val list = host.page.findViewWithTag<LinearLayout>("starter-shopping-list")
            return (0 until list.childCount).mapNotNull { list.getChildAt(it) as? CheckBox }
        }
        fun screen(name: String) = check(test.screenOf(host, name) == name) { "Expected $name" }
        try {
            screen("home")
            checkEverydaySuggestions(test, host)
            tap("everyday-choose")
            val deadline = SystemClock.uptimeMillis() + 5000
            var picked = false
            while (!picked && SystemClock.uptimeMillis() < deadline) {
                val match = test.uiAutomation.rootInActiveWindow
                    ?.findAccessibilityNodeInfosByText(host.getString(R.string.everyday_walk))
                    ?.firstOrNull { it.isClickable }
                picked = match?.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK) == true
                if (!picked) SystemClock.sleep(80)
            }
            check(picked) { "Could not choose a walk on a fresh personal home" }
            test.waitForIdleSync()
            tap("everyday-toggle")
            val today = java.time.LocalDate.now()
            check(guest.everydayChoice(today) == EverydayChoice(EverydayAction.WALK, true))
            test.runOnMainSync { host.home() }
            check(host.page.findViewWithTag<TextView>("everyday-week").text == host.getString(R.string.everyday_week, 1))
            tap("everyday-toggle")
            check(guest.everydayChoice(today) == EverydayChoice(EverydayAction.WALK, false))
            guest.setEverydayChoice(today.minusDays(7), EverydayChoice(EverydayAction.REST, true))
            guest.setEverydayChoice(today, null)
            check(guest.everydayChoice(today.minusDays(7)) == null)
            test.waitForIdleSync()
            tap("wellbeing-edit")
            tap("wellbeing-energy-4")
            test.runOnMainSync {
                check(host.page.findViewWithTag<android.widget.RadioButton>("wellbeing-energy-4").isChecked) {
                    "Choosing energy 4 should select its radio button"
                }
            }
            tap("wellbeing-save")
            check(context.wellbeingDays()[today]?.energy == 4) {
                "Saving energy should persist the chosen rating, got ${context.wellbeingDays()[today]}"
            }
            test.runOnMainSync { host.home() }
            tap("wellbeing-edit")
            val energy = host.page.findViewWithTag<android.widget.RadioButton>("wellbeing-energy-4")
            check(energy.isChecked) { "Guest energy rating should survive reopening Today" }
            tab(R.string.tab_food)
            screen("nutrition")
            tap("starter-shopping-open")
            screen("starter_shopping")
            test.runOnMainSync { host.onBackPressed() }
            screen("nutrition")
            tap("starter-food-open")
            tap("starter-shopping-open")
            screen("starter_shopping")
            add(" Rice ")
            add("rice")
            add("Apples")
            test.runOnMainSync {
                check(boxes().map { it.text.toString() }.toSet() == setOf("Rice", "Apples"))
                boxes().first { it.text == "Rice" }.performClick()
                host.onBackPressed()
            }
            screen("starter_food")
            tap("starter-shopping-open")
            test.runOnMainSync { check(boxes().single { it.isChecked }.text == "Rice") }
            tap("starter-shopping-remove-checked")
            test.runOnMainSync {
                check(boxes().single().text == "Apples")
                account.edit().putString("token", "everyday-fixture").putString("server", "http://127.0.0.1:9")
                    .putLong("user_id", 127L).commit()
                host.starterShopping()
                check(boxes().isEmpty())
                account.edit().remove("token").remove("user_id").commit()
                host.starterShopping()
                check(boxes().single().text == "Apples")
                host.home()
            }
            tab(R.string.tab_training)
            screen("gym")
            tap("guest-technique")
            screen("form")
            test.runOnMainSync { host.onBackPressed() }
            screen("gym")
            test.runOnMainSync {
                guest.edit().putBoolean("enabled", true).putStringSet("condition_topics", setOf("joint_pain")).commit()
                host.home()
            }
            tab(R.string.tab_training)
            screen("starter_workout")
            tap("guest-technique")
            screen("form")
            test.runOnMainSync { host.openTool("rom"); host.onBackPressed() }
            screen("form")
            test.runOnMainSync { host.onBackPressed() }
            screen("starter_workout")
            test.runOnMainSync {
                guest.edit().remove("enabled").remove("condition_topics").commit()
                host.guestTraining()
            }
            tap("guest-tool-timer")
            screen("interval_timer")
            test.runOnMainSync { host.onBackPressed() }
            screen("gym")
            tap("guest-training-sign-in")
            screen("login")
            test.runOnMainSync { host.home(); host.openTool("recipes") }
            screen("login")

            fun waitTimer(label: String, condition: () -> Boolean) {
                val deadline = SystemClock.uptimeMillis() + 5000
                while (SystemClock.uptimeMillis() < deadline) {
                    var ok = false
                    test.runOnMainSync { ok = condition() }
                    if (ok) return
                    SystemClock.sleep(50)
                }
                error(label)
            }
            test.runOnMainSync {
                host.startTimer("interval", listOf("Work", "Rest", "Work"), listOf("", "", ""),
                    intArrayOf(60, 60, 60), booleanArrayOf(true, false, true))
            }
            waitTimer("Timer did not start") { TimerState.running }
            test.runOnMainSync { host.timerCommand(TimerService.SKIP) }
            waitTimer("Skip did not advance") { TimerState.index == 1 }
            test.runOnMainSync { host.timerCommand(TimerService.PAUSE) }
            waitTimer("Timer did not pause") { TimerState.paused }
            test.runOnMainSync { host.timerCommand(TimerService.STOP) }
            waitTimer("Timer did not stop") { !TimerState.running }
            test.runOnMainSync {
                check(TimerState.completedWorkRounds == 0)
                check(clock(999, roundUp = false) == "0:00" && clock(999) == "0:01")
                TimerState.apply {
                    seconds = intArrayOf(5, 2, 3, 2)
                    work = booleanArrayOf(false, true, false, true)
                    index = 0; phaseEnd = 6000L; paused = false; running = true
                    advancePhases(8000)
                    check(index == 2 && completedWorkRounds == 1)
                    advancePhases(8500, skip = true)
                    check(index == 3 && phaseEnd == 10500L)
                    advancePhases(9000, skip = true)
                    check(index == 4 && completedWorkRounds == 1)
                    index = 0; phaseEnd = 6000L; completedWorkRounds = 0
                    advancePhases(20000)
                    check(index == 4 && phaseEnd == 13000L && completedWorkRounds == 2)
                    running = false
                }
            }
        } finally {
            test.runOnMainSync {
                if (TimerState.running) host.timerCommand(TimerService.STOP)
                host.finish()
            }
        }
    }
}
