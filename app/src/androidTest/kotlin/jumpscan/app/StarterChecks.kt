package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.CompoundButton
import android.widget.TextView

/** Exercise the optional starter journey offline on a fresh instrumentation installation. */
internal fun starterChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    check(account.getString("token", "").isNullOrEmpty() && !account.contains("user_id") &&
        !context.setupDone() && context.starterStore().all.isEmpty()) {
        "Starter checks need a fresh, signed-out test installation."
    }
    val originalServer = account.getString("server", null)
    val localServer = "http://127.0.0.1:9"
    val guestStore = context.starterStore()
    val syntheticStores = mutableSetOf<android.content.SharedPreferences>()
    val host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity

    fun click(tag: String) = test.runOnMainSync {
        val view = checkNotNull(host.page.findViewWithTag<View>(tag)) { "Missing $tag" }
        check(view.performClick()) { "Inactive $tag" }
    }
    fun has(tag: String, expected: Boolean = true) = test.runOnMainSync {
        check((host.page.findViewWithTag<View>(tag) != null) == expected) { "Expected $tag present=$expected" }
    }
    fun choose(tag: String, checked: Boolean) = test.runOnMainSync {
        val view = checkNotNull(host.page.findViewWithTag<CompoundButton>(tag)) { "Missing $tag" }
        if (view.isChecked != checked) view.performClick()
        check(view.isChecked == checked) { "Expected $tag checked=$checked" }
    }
    fun screen(name: String) = check(test.screenOf(host, name) == name) { "Expected screen $name" }
    fun clickLabel(root: View, stringId: Int) = test.runOnMainSync {
        val label = host.getString(stringId)
        val matches = arrayListOf<View>()
        root.findViewsWithText(matches, label, View.FIND_VIEWS_WITH_TEXT)
        val title = matches.first { it is TextView && it.text.toString() == label }
        check(generateSequence(title) { it.parent as? View }.first { it.isClickable }.performClick())
    }
    fun openProfileSetup() {
        test.runOnMainSync { host.home() }
        clickLabel(host.window.decorView, R.string.ui_profile)
        screen("profile")
        clickLabel(host.page, R.string.setup_title)
        has("starter-setup")
    }
    fun confirmErase() {
        click("starter-clear")
        val label = host.getString(R.string.starter_clear)
        val deadline = SystemClock.uptimeMillis() + 5000
        do {
            val action = test.uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
                ?.firstOrNull { it.isClickable && it.text?.toString()?.equals(label, ignoreCase = true) == true }
            if (action?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true) {
                test.waitForIdleSync()
                return
            }
            SystemClock.sleep(100)
        } while (SystemClock.uptimeMillis() < deadline)
        error("Erase confirmation was unavailable")
    }
    fun switchAccount(id: Long, server: String = localServer) {
        account.edit().putString("server", server).putString("token", "starter-check-$id").putLong("user_id", id).commit()
        syntheticStores += context.starterStore()
        test.runOnMainSync { host.home() }
    }

    try {
        screen("home")
        click("starter-open")
        choose("starter-movement-plan", true)
        click("starter-skip")
        screen("home")
        check(context.setupDone() && !context.starterProfile().enabled && !context.starterProfile().movementPlan)
        click("starter-workout-open")
        has("starter-workout-10")
        click("starter-workout-5")
        click("starter-workout-done")
        test.runOnMainSync { host.home() }
        click("starter-workout-open")
        click("starter-workout-skip")
        repeat(3) { click("starter-workout-done") }
        has("starter-workout-result")
        check(guestStore.getInt("starter_workout_last_done", 0) == 4)
        check(guestStore.getInt("starter_workout_completions", 0) == 0)

        openProfileSetup()
        choose("starter-age-minor", true)
        choose("starter-movement-plan", true)
        choose("starter-food-plan", true)
        choose("starter-enable", true)
        click("starter-save")
        screen("home")
        check(context.starterProfile().let { it.enabled && it.ageBand == "minor" && it.movementPlan && it.foodPlan })

        click("starter-workout-open")
        screen("starter_workout")
        has("starter-workout-5", false)
        click("starter-workout-skip-today")
        screen("home")
        check(guestStore.getInt("starter_workout_completions", 0) == 0)
        click("starter-workout-open")
        click("starter-workout-plan")
        click("starter-workout-done")
        has("starter-workout-result")
        check(guestStore.getInt("starter_workout_completions", 0) == 1)
        test.runOnMainSync { host.home() }
        click("starter-food-open")
        screen("starter_food")
        has("starter-food-plan")
        has("starter-food-general", false)
        has("starter-food-minor")
        clickLabel(host.page, R.string.starter_food_pick)
        screen("home")
        check(guestStore.getString("meal_chosen_day", "") == todayLocal())
        click("starter-food-open")
        clickLabel(host.page, R.string.starter_food_undo)
        screen("home")
        check(!guestStore.contains("meal_chosen_day"))

        openProfileSetup()
        choose("starter-age-adult", true)
        click("starter-skip")
        check(context.starterProfile().ageBand == "minor")
        openProfileSetup()
        choose("starter-food-plan", false)
        click("starter-save")
        click("starter-food-open")
        has("starter-food-minor")

        switchAccount(901)
        check(!context.setupDone() && !context.starterProfile().enabled)
        click("starter-open")
        choose("starter-age-older", true)
        choose("starter-enable", true)
        click("starter-save")
        switchAccount(902)
        check(!context.setupDone() && context.starterProfile().ageBand == "unspecified")
        switchAccount(901, "http://127.0.0.1:10")
        check(!context.setupDone() && !context.starterProfile().enabled)
        switchAccount(901)
        check(context.starterProfile().let { it.enabled && it.ageBand == "older" })
        account.edit().putBoolean("starter_club_minor", true).commit()
        click("starter-food-open")
        has("starter-food-minor")
        account.edit().remove("starter_club_minor").commit()
        check(context.starterProfile().ageBand == "older")
        account.edit().remove("token").remove("user_id").putString("server", originalServer).commit()
        test.runOnMainSync { host.home() }
        check(context.starterProfile().let { it.ageBand == "minor" && it.enabled && it.movementPlan && !it.foodPlan })

        openProfileSetup()
        confirmErase()
        check(guestStore.all.isEmpty() && !context.setupDone())
        switchAccount(901)
        check(context.starterProfile().let { it.enabled && it.ageBand == "older" })
    } finally {
        test.runOnMainSync { host.finish() }
        syntheticStores.forEach { it.edit().clear().commit() }
        guestStore.edit().clear().commit()
        account.edit().remove("token").remove("user_id").remove("starter_club_minor").putString("server", originalServer).commit()
    }
}
