package jumpscan.app

import android.content.res.ColorStateList
import android.view.View
import android.widget.CheckBox
import android.widget.CompoundButton
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup

internal fun MainActivity.setupCard(parent: LinearLayout) {
    val panel = card(parent)
    text(getString(R.string.setup_title), 17, parent = panel).instrumentType(display = true)
    val actions = row(panel, center = true)
    button(getString(R.string.setup_open), parent = actions, look = ActionTone.TONAL) { gettingStarted() }.apply {
        tag = "starter-open"
        layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    }
    button(getString(R.string.setup_skip), parent = actions, look = ActionTone.TEXT) { skipStarter() }.apply {
        tag = "starter-skip"
        layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginStart = dp(8) }
    }
}

private fun MainActivity.skipStarter() {
    starterStore().edit().putBoolean("done", true).apply()
    home()
}

internal fun MainActivity.styleStarterChoice(control: CompoundButton, label: Int, testTag: String) {
    control.tag = testTag
    control.text = getString(label)
    control.instrumentType()
    control.textSize = 16f
    control.setTextColor(getColor(R.color.ink))
    control.buttonTintList = ColorStateList.valueOf(getColor(R.color.accent))
    control.minHeight = dp(48)
    control.setPaddingRelative(dp(8), dp(4), dp(8), dp(4))
}

internal fun MainActivity.gettingStarted() = starterSetup(null)

private fun MainActivity.starterSetup(draft: StarterProfile?, conditions: StarterConditionDraft? = null) {
    layout(getString(R.string.setup_title), "setup")
    page.tag = "starter-setup"
    val store = starterStore()
    val hasProfile = store.contains("enabled")
    text(getString(starterScopeNotice()), 15).tag = "starter-scope"
    refreshStarterClubAge()
    button(getString(if (hasProfile) R.string.cancel else R.string.setup_skip), look = ActionTone.TEXT) {
        if (hasProfile) profile() else skipStarter()
    }.tag = "starter-skip"

    section(R.string.starter_age_question)
    val ages = listOf("unspecified" to R.string.starter_age_unspecified, "minor" to R.string.starter_age_minor,
        "adult" to R.string.starter_age_adult, "older" to R.string.starter_age_older)
    val selectedAge = draft?.ageBand ?: store.getString("age", "unspecified")
    val group = RadioGroup(this)
    page.addView(group)
    val ageChoices = ages.map { (age, label) ->
        val control = RadioButton(this).apply { id = View.generateViewId() }
        styleStarterChoice(control, label, "starter-age-$age")
        group.addView(control)
        control.isChecked = age == selectedAge
        age to control
    }

    section(R.string.starter_adapt_question)
    text(getString(R.string.starter_adapt_hint), 14)
    fun check(label: Int, testTag: String, checked: Boolean): CheckBox = CheckBox(this).also {
        styleStarterChoice(it, label, testTag)
        it.isChecked = checked
        page.addView(it, LinearLayout.LayoutParams(-1, -2))
    }
    val movement = check(R.string.starter_movement_label, "starter-movement-plan",
        draft?.movementPlan ?: store.getBoolean("movement_plan", false))
    text(getString(R.string.starter_movement_hint), 14)
    val food = check(R.string.starter_food_label, "starter-food-plan",
        draft?.foodPlan ?: store.getBoolean("food_plan", false))
    text(getString(R.string.starter_food_hint), 14)
    val conditionAnswers = starterConditionInput(store, conditions, group, ageChoices.first { it.first == "minor" }.second)
    section(R.string.starter_today_question)
    val enabled = check(R.string.starter_simple_today, "starter-enable", draft?.enabled ?: store.getBoolean("enabled", true))
    fun answers() = StarterProfile(movement.isChecked, food.isChecked,
        ageChoices.firstOrNull { it.second.isChecked }?.first ?: "unspecified", enabled.isChecked)
    button(getString(R.string.starter_save), primary = true) {
        if (starterStore() !== store) return@button home()
        val selected = answers()
        val health = conditionAnswers()
        store.edit().putString("age", selected.ageBand)
            .putBoolean("movement_plan", selected.movementPlan).putBoolean("food_plan", selected.foodPlan)
            .putString("condition_note", health.note?.takeIf { it.isNotEmpty() })
            .putStringSet("condition_topics", health.topics)
            .putBoolean("enabled", selected.enabled).putBoolean("done", true).apply()
        home()
    }.tag = "starter-save"

    section(R.string.starter_other_setup)
    val options = settingsGroup()
    fun returnFromTools(): () -> Unit {
        val selected = answers()
        val health = conditionAnswers()
        return { if (starterStore() === store) starterSetup(selected, health) else gettingStarted() }
    }
    settingRow("training", getString(R.string.setup_equipment), getString(R.string.ob_why_equipment), options) {
        val back = returnFromTools()
        editExerciseKit { back() }
    }
    divider(options)
    settingRow("form", getString(R.string.setup_camera), getString(R.string.ob_why_camera), options) {
        val back = returnFromTools()
        filmingGuide(back, back)
    }
    divider(options)
    settingRow("checkin", getString(R.string.setup_health), getString(R.string.ob_why_health), options) {
        connectHealth(returnFromTools())
    }
    if (store.all.isNotEmpty() || setupDone()) {
        button(getString(R.string.starter_clear), look = ActionTone.TEXT) {
            confirmSheet(R.string.starter_clear, R.string.starter_clear_confirm) {
                if (starterStore() === store) clearStarterData()
                profile()
            }
        }.tag = "starter-clear"
    }
}
