package jumpscan.app

internal fun MainActivity.starterFoodCard() {
    val panel = card()
    text(getString(R.string.starter_food_title), 18, parent = panel).instrumentType(display = true)
    val selected = selectedStarterConditions()
    val picked = starterStore().getString("meal_chosen_day", "") == todayLocal()
    text(getString(when {
        "eating_disorder" in selected -> R.string.cg_food_preview
        picked -> R.string.starter_food_chosen
        else -> R.string.starter_food_preview
    }), 15, parent = panel)
    button(getString(R.string.starter_food_open), parent = panel) { starterFood() }.tag = "starter-food-open"
}

internal fun MainActivity.starterFood() {
    refreshStarterClubAge()
    val profile = starterProfile()
    layout(getString(R.string.starter_food_title), "starter_food")
    val selected = selectedStarterConditions()
    val untracked = "eating_disorder" in selected
    val panel = card()
    if (untracked) {
        text(getString(R.string.cg_food_preview), 17, parent = panel).tag = "starter-food-untracked"
    } else if (profile.foodPlan) {
        text(getString(R.string.starter_food_existing), 17, parent = panel).tag = "starter-food-plan"
    } else {
        text(getString(R.string.starter_food_familiar), 17, parent = panel).tag = "starter-food-general"
    }
    if (profile.ageBand == "minor") {
        text(getString(R.string.starter_food_young), 15, parent = panel).tag = "starter-food-minor"
    }
    shoppingListButton()
    if (untracked) {
        button(getString(R.string.cg_return_today), primary = true) { home() }.tag = "starter-food-return"
        starterConditionGuidance(selected, movement = false)
        return
    }
    starterConditionGuidance(selected, movement = false)
    val store = starterStore()
    val day = todayLocal()
    val picked = store.getString("meal_chosen_day", "") == day
    if (picked) text(getString(R.string.starter_food_chosen), 16)
    button(getString(if (picked) R.string.starter_food_undo else R.string.starter_food_pick), primary = !picked) {
        if (picked) store.edit().remove("meal_chosen_day").apply()
        else store.edit().putString("meal_chosen_day", todayLocal()).apply()
        home()
    }
}
