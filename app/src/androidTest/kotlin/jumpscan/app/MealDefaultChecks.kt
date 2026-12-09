package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter

internal fun mealDefaultChecks(test: Instrumentation) {
    val context = test.targetContext
    val accounts = context.getSharedPreferences("account", 0)
    val settings = context.getSharedPreferences("nutrition", 0)
    withTestPreferences(accounts, settings) {
        accounts.edit().clear().commit()
        settings.edit().clear().commit()
        check(context.suggestedMeal(22) == "snack")
        accounts.edit().putString("server", "https://first.example").putString("token", "fixture")
            .putLong("user_id", 7).commit()
        val owner = checkNotNull(context.todayAccount())
        context.setHourMealDefault(22, "dinner", owner)
        check(context.suggestedMeal(22) == "dinner")
        check(context.suggestedMeal(23) == "snack" && context.suggestedMeal(0) == "snack")

        accounts.edit().putLong("user_id", 8).commit()
        context.setHourMealDefault(22, "breakfast", owner)
        check(context.suggestedMeal(22) == "snack")
        accounts.edit().putLong("user_id", 7).putString("server", "https://second.example").commit()
        check(context.suggestedMeal(22) == "snack")
        accounts.edit().putString("server", owner.server).putString("token", "refreshed-fixture").commit()
        check(context.suggestedMeal(22) == "dinner")
        context.setHourMealDefault(22, null, checkNotNull(context.todayAccount()))
        check(context.suggestedMeal(22) == "snack")

        val host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        try {
            val day = todayLocal()
            val hour = LocalTime.now().hour
            val meal = if (context.suggestedMeal(hour) == "dinner") "snack" else "dinner"
            val clock = DateTimeFormatter.ofPattern(
                if (android.text.format.DateFormat.is24HourFormat(host)) "HH:mm" else "h a", host.locale
            ).format(LocalTime.of(hour, 0))
            val apply = host.getString(R.string.nutr_set_hour_default, host.mealName(meal), clock)
            val clear = host.getString(R.string.nutr_clear_hour_default, host.mealName(meal), clock)

            fun openChooser(date: String) = test.runOnMainSync {
                host.diaryMeal = meal
                host.foods(date, rows = emptyList())
                check(host.page.findViewWithTag<Button>("food-search-meal").performClick())
            }
            fun activate(action: String) {
                repeat(40) {
                    val node = test.uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(action)
                        ?.firstOrNull { it.isVisibleToUser && it.text?.toString()?.equals(action, ignoreCase = true) == true }
                    if (node != null && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return
                    SystemClock.sleep(100)
                }
                error("Meal action unavailable: $action")
            }

            openChooser(day)
            activate(apply)
            test.waitForIdleSync()
            check(context.suggestedMeal(hour) == meal)
            openChooser(day)
            activate(clear)
            test.waitForIdleSync()
            check(context.suggestedMeal(hour) != meal)
            openChooser(LocalDate.parse(day).minusDays(1).toString())
            check(test.uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(apply).orEmpty().isEmpty())
            check(test.uiAutomation.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK))
            accounts.edit().putLong("user_id", 8).commit()
            test.runOnMainSync { check(host.diaryMeal == "breakfast") }
        } finally {
            test.runOnMainSync { host.finish() }
        }
    }
}
