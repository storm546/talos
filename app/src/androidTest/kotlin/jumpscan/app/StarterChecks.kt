package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.CompoundButton
import android.widget.TextView
import org.json.JSONObject

/** Exercise the optional starter journey offline on a fresh instrumentation installation. */
internal fun starterChecks(test: Instrumentation, matcherFixture: String? = null) {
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
    fun confirmAction(stringId: Int) {
        val label = host.getString(stringId)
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
        error("Confirmation unavailable: $label")
    }
    val fixtureUser = matcherFixture?.let { server ->
        require(java.net.URI(server).host == "127.0.0.1") { "Use a loopback test fixture with a synthetic model." }
        JSONObject(api(server, "/api/auth/login", "POST", body = JSONObject()
            .put("email", "athlete1@demo.test").put("password", "demo1234")))
    }
    fun switchAccount(id: Long, server: String = localServer) {
        val fixture = fixtureUser?.takeIf { id == 901L && server == localServer }
        account.edit().putString("server", if (fixture != null) matcherFixture else server)
            .putString("token", fixture?.getString("token") ?: "starter-check-$id")
            .putLong("user_id", fixture?.getJSONObject("user")?.getLong("id") ?: id).commit()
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
        click("starter-condition-open")
        has("starter-condition-note", false)
        has("starter-condition-match", false)
        choose("starter-condition-topic-food_allergy", true)
        val newTopics = setOf("hypertension", "chronic_kidney_disease", "asthma", "lactose_intolerance")
        for (topic in newTopics) choose("starter-condition-topic-$topic", true)
        test.runOnMainSync {
            val filter = checkNotNull(host.page.findViewWithTag<android.widget.EditText>("starter-condition-filter"))
            val asthma = checkNotNull(host.page.findViewWithTag<CompoundButton>("starter-condition-topic-asthma"))
            val kidney = checkNotNull(host.page.findViewWithTag<CompoundButton>("starter-condition-topic-chronic_kidney_disease"))
            filter.setText(asthma.text.toString().uppercase(host.resources.configuration.locales[0]))
            check(asthma.isShown && !kidney.isShown)
            filter.setText("zzzzzz")
            check(host.page.findViewWithTag<View>("starter-condition-no-results").isShown && !asthma.isShown)
            check(host.page.findViewWithTag<View>("starter-condition-filter-clear").performClick())
            check(filter.text.isEmpty())
            check(kidney.isShown && kidney.isChecked && asthma.isChecked)
        }
        choose("starter-movement-plan", true)
        choose("starter-food-plan", true)
        choose("starter-enable", true)
        click("starter-save")
        screen("home")
        check(!guestStore.contains("condition_note"))
        check(guestStore.getStringSet("condition_topics", null) == newTopics + "food_allergy")
        check(context.starterProfile().let { it.enabled && it.ageBand == "minor" && it.movementPlan && it.foodPlan })

        click("starter-workout-open")
        screen("starter_workout")
        has("starter-workout-5", false)
        has("starter-condition-movement-asthma")
        has("starter-condition-movement-lactose_intolerance", false)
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
        has("starter-condition-food-food_allergy")
        for (id in newTopics - "asthma") has("starter-condition-food-$id")
        has("starter-condition-food-asthma", false)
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
        click("starter-condition-open")
        test.runOnMainSync {
            val note = checkNotNull(host.page.findViewWithTag<android.widget.EditText>("starter-condition-note"))
            note.setText("I have celiac disease.")
        }
        if (matcherFixture != null) {
            click("starter-condition-match")
            confirmAction(R.string.condition_send)
            val deadline = SystemClock.uptimeMillis() + 15_000
            var suggestion: CompoundButton? = null
            while (suggestion == null && SystemClock.uptimeMillis() < deadline) {
                test.runOnMainSync { suggestion = host.page.findViewWithTag("starter-condition-suggestion-celiac") }
                if (suggestion == null) SystemClock.sleep(100)
            }
            checkNotNull(suggestion) { "No celiac guide suggested by fixture" }
            test.runOnMainSync {
                check(!suggestion!!.isChecked)
                check(!host.page.findViewWithTag<CompoundButton>("starter-condition-topic-celiac").isChecked)
            }
            choose("starter-condition-suggestion-celiac", true)
            click("starter-condition-apply")
            check(!context.starterStore().contains("condition_note"))
            check(!context.starterStore().contains("condition_topics"))
        } else {
            choose("starter-condition-topic-celiac", true)
        }
        choose("starter-enable", true)
        click("starter-save")
        check(context.starterStore().getString("condition_note", "") == "I have celiac disease.")
        check(context.starterStore().getStringSet("condition_topics", null) == setOf("celiac"))
        switchAccount(902)
        check(!context.starterStore().contains("condition_note"))
        check(!context.setupDone() && context.starterProfile().ageBand == "unspecified")
        switchAccount(901, "http://127.0.0.1:10")
        check(!context.setupDone() && !context.starterProfile().enabled)
        switchAccount(901)
        check(context.starterProfile().let { it.enabled && it.ageBand == "older" })
        account.edit().putBoolean("starter_club_minor", true).commit()
        click("starter-food-open")
        has("starter-food-minor")
        has("starter-condition-food-celiac")
        account.edit().remove("starter_club_minor").commit()
        check(context.starterProfile().ageBand == "older")
        openProfileSetup()
        click("starter-condition-open")
        choose("starter-condition-topic-eating_disorder", true)
        click("starter-save")
        clickLabel(host.window.decorView, R.string.tab_training)
        screen("starter_workout")
        has("starter-condition-movement-eating_disorder")
        has("starter-workout-5", false)
        has("starter-workout-plan", false)
        test.runOnMainSync { host.home() }
        clickLabel(host.window.decorView, R.string.tab_food)
        screen("starter_food")
        has("starter-food-untracked")
        has("starter-condition-food-eating_disorder")
        has("starter-condition-food-celiac")
        click("starter-food-return")
        openProfileSetup()
        click("starter-condition-open")
        click("starter-condition-clear")
        click("starter-save")
        check(context.starterStore().getString("condition_note", "").isNullOrEmpty())
        check(context.selectedStarterConditions().isEmpty())
        account.edit().remove("token").remove("user_id").putString("server", originalServer).commit()
        test.runOnMainSync { host.home() }
        check(context.starterProfile().let { it.ageBand == "minor" && it.enabled && it.movementPlan && !it.foodPlan })

        openProfileSetup()
        click("starter-clear")
        confirmAction(R.string.starter_clear)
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
