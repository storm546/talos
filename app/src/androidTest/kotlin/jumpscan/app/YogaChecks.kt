package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.graphics.Bitmap
import android.os.SystemClock
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import java.io.File

internal fun yogaChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val setup = context.getSharedPreferences("setup", 0)
    val guest = context.getSharedPreferences("starter-guest", 0)
    withTestPreferences(account, setup, guest) {
        account.edit().clear().commit()
        setup.edit().clear().commit()
        guest.edit().clear().commit()
        var host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        fun action(tag: String) = checkNotNull(host.page.findViewWithTag<View>(tag)) { "Missing Yoga action $tag" }
        fun recreate() {
            val monitor = test.addMonitor(MainActivity::class.java.name, null, false)
            try {
                test.runOnMainSync { host.recreate() }
                val next = test.waitForMonitorWithTimeout(monitor, 6000) as? MainActivity
                check(next != null && next !== host) { "Yoga activity did not recreate" }
                host = next
            } finally { test.removeMonitor(monitor) }
        }
        fun selectPin(label: String) {
            test.runOnMainSync { check(action("guest-practice-settings").performClick()) }
            val end = SystemClock.uptimeMillis() + 5000
            do {
                val choice = test.uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
                    ?.firstOrNull { it.isClickable && it.text?.toString()?.equals(label, ignoreCase = true) == true }
                if (choice?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true) {
                    test.waitForIdleSync()
                    return
                }
                SystemClock.sleep(80)
            } while (SystemClock.uptimeMillis() < end)
            error("Missing guest practice choice: $label")
        }
        try {
            test.runOnMainSync {
                host.guestTraining()
                check(action("guest-tool-yoga").performClick())
            }
            for (option in listOf(YogaOption.SEATED, YogaOption.STANDING, YogaOption.QUIET)) {
                val steps = yogaSteps(option, host.yogaSettings(), host.selectedStarterConditions())
                check(steps.size >= 3) { "Yoga ${option.tag} is too short" }
                test.runOnMainSync {
                    val start = action(option.tag) as Button
                    check(start.minHeight >= host.dp(48))
                    check(start.performClick())
                    check((action("yoga-pause") as Button).text == host.getString(R.string.yoga_start)) { "Yoga must wait for Start" }
                    check(action("yoga-next").performClick())
                }
                recreate()
                test.runOnMainSync {
                    check(host.getString(steps[1].pose.how) in texts(host.page)) { "Wrong Yoga step for ${option.tag}" }
                    check(action("yoga-previous").performClick())
                    check(host.getString(steps[0].pose.how) in texts(host.page))
                    repeat(steps.size) { check(action("yoga-next").performClick()) }
                    check(action("yoga-return").performClick())
                }
            }
            test.runOnMainSync {
                check(action("yoga-chair-only").performClick())
                val chair = yogaSteps(YogaOption.MORNING, host.yogaSettings(), emptySet())
                check(host.yogaSettings().chairOnly && chair.none { it.pose.floor || it.pose.prop == YogaProp.SUPPORT }) {
                    "Chair-only Morning still needs the floor"
                }
                check(yogaSteps(YogaOption.BACK, YogaSettings(false, YogaPace.USUAL, false, false), setOf("pregnancy"))
                    .none { it.pose.onBack || it.pose.onFront }) { "Pregnancy keeps lying poses" }
                check(action("yoga-chair-only").performClick())
                check(!host.yogaSettings().chairOnly)
            }
            test.runOnMainSync {
                check(action("yoga-quiet").performClick())
                check(action("yoga-next").performClick())
                check(action("yoga-end").performClick())
            }
            recreate()
            test.runOnMainSync { check(action("yoga-quiet").isShown) }
            test.waitForIdleSync()
            val bitmap = checkNotNull(test.uiAutomation.takeScreenshot())
            File(context.filesDir, "today-plan-yoga.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()

            test.runOnMainSync { host.home() }
            val short = host.getString(R.string.sw_session_name, 5)
            val long = host.getString(R.string.sw_session_name, 10)
            selectPin(short)
            test.runOnMainSync {
                check(guest.all.size == 1) { "Pinning a practice must not require setup answers" }
                val start = action("guest-practice-start") as Button
                check(start.minHeight >= host.dp(48) && start.text.toString() == host.getString(R.string.sw_start, short))
                check(host.page.findViewWithTag<View>("starter-workout-open") == null)
                check(start.performClick())
                check(host.getString(R.string.sw_step, 1, 5) in texts(host.page))
                check(action("starter-workout-done").performClick())
                host.home()
            }
            selectPin(long)
            test.runOnMainSync {
                val resume = action("guest-practice-start") as Button
                check(resume.text.toString() == host.getString(R.string.guest_practice_resume, short))
                check(resume.performClick())
                check(host.getString(R.string.sw_step, 2, 5) in texts(host.page))
                check(action("starter-workout-end").performClick())
                host.home()
                check(action("guest-practice-start").performClick())
                check(host.getString(R.string.sw_step, 1, 8) in texts(host.page))
                check(action("starter-workout-end").performClick())
                host.home()
            }
            selectPin(host.getString(R.string.yoga_seated))
            test.runOnMainSync {
                check(host.page.findViewWithTag<View>("today-yoga") == null)
                check(action("guest-practice-start").performClick())
                check(host.getString(R.string.yoga_p_seated_mountain_how) in texts(host.page))
                host.home()
            }
            selectPin(host.getString(R.string.yoga_quiet))
            recreate()
            test.runOnMainSync {
            val widget = TodayWidget.views(host).apply(host, android.widget.FrameLayout(host))
            check(widget.findViewById<android.widget.TextView>(R.id.widget_readiness).text == host.getString(R.string.yoga_quiet))
            check(widget.findViewById<Button>(R.id.widget_check_in).visibility == View.VISIBLE)
            test.callActivityOnNewIntent(host, Intent().putExtra("open", "guest_practice"))
                check(host.getString(R.string.yoga_quiet_settle) in texts(host.page))
                account.edit().putString("server", "http://127.0.0.1:9").putLong("user_id", 407L)
                    .putString("token", "guest-pin-isolation").commit()
                host.home()
                check(host.pinnedGuestPractice() == null)
                check(host.page.findViewWithTag<View>("guest-practice-start") == null)
                check(host.page.findViewWithTag<View>("guest-practice-settings") == null)
            val signedInWidget = TodayWidget.views(host).apply(host, android.widget.FrameLayout(host))
            check(signedInWidget.findViewById<android.widget.TextView>(R.id.widget_readiness).text != host.getString(R.string.yoga_quiet))
                account.edit().clear().commit()
                host.home()
                check((action("guest-practice-start") as Button).text.toString() ==
                    host.getString(R.string.sw_start, host.getString(R.string.yoga_quiet)))
            }
            selectPin(host.getString(R.string.guest_practice_remove))
            test.runOnMainSync {
                check(host.pinnedGuestPractice() == null)
                check(host.page.findViewWithTag<View>("guest-practice-start") == null)
                check(action("starter-workout-open").isShown)
            }
        } finally {
            test.runOnMainSync { host.finish() }
        }
    }
}
