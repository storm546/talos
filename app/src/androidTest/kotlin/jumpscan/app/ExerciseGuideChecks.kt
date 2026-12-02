package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import org.json.JSONObject

/** Check legacy catalogue enrichment, equipment matching and the library's real guide sheet. */
internal fun exerciseGuideChecks(test: Instrumentation) {
    val context = test.targetContext
    val known = listOf("Back squat", "Bodyweight squat", "Dumbbell bench press", "Push-up", "Pull-up").mapIndexed { i, name ->
        checkNotNull(context.offlineExerciseGuide(name, (i + 1).toLong()))
    }
    val legacy = JSONObject().put("id", 1).put("name", known.first().getString("name"))
    val enriched = context.exerciseGuideData(listOf(legacy)).single()
    check(enriched.getString("name_en") == "Back squat")
    check(enriched.getLong("id") == 1L)

    val home = setOf("dumbbell", "pullup_bar")
    val matches = known.filter { context.fitsExerciseKit(it, home) }.map { it.getString("name_en") }
    check(matches == listOf("Bodyweight squat", "Push-up", "Pull-up")) { "Home kit: $matches" }
    check(context.fitsExerciseKit(known[2], home + "bench"))
    check(!context.fitsExerciseKit(JSONObject().put("name", "Unknown"), home))
    check(context.exerciseAlternatives(known[0], known, home).single() == known[1])
    check(context.exerciseAlternatives(known[2], known, home).single() == known[3])
    check(context.offlineExerciseLibrary().size == 81)
    check(catalogueCamera(known[3])?.id == "push_up")
    check(catalogueCamera(known[0]) == null)

    val account = context.getSharedPreferences("account", 0)
    val gym = context.getSharedPreferences("exercise_equipment", 0)
    account.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "fixture")
        .putLong("user_id", 7).commit()
    gym.edit().clear().putStringSet("kit", home).commit()
    val activity = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
    var selected: JSONObject? = null
    try {
        test.runOnMainSync {
            activity.gymData = GymData(known, emptyList())
            activity.showExerciseCatalogue(add = { selected = it })
            val shown = texts(activity.page)
            check(shown.contains(activity.getString(R.string.guide_matches_kit)))
            check(shown.contains(activity.catalogueName(known[3])))
            check(shown.none { it == activity.catalogueName(known[0]) || it == activity.catalogueName(known[2]) })
            val opens = activity.page.findViewsWithTextForGuide(activity.catalogueName(known[3]))
            check(opens) { "Push-up row did not open" }
        }
        check(test.screenOf(activity, "workout_pick") == "workout_pick")
        val label = activity.getString(R.string.guide_add)
        val finishing = SystemClock.uptimeMillis() + 10_000
        var root: AccessibilityNodeInfo? = null
        var action: AccessibilityNodeInfo? = null
        while (action == null && SystemClock.uptimeMillis() < finishing) {
            root = test.uiAutomation.rootInActiveWindow
            action = root?.findAccessibilityNodeInfosByText(label)?.firstOrNull {
                it.isClickable && it.text.toString().equals(label, ignoreCase = true)
            }
            if (action == null) SystemClock.sleep(150)
        }
        check(selected == null)
        check(root?.findAccessibilityNodeInfosByText(activity.getString(R.string.guide_how))?.isNotEmpty() == true)
        check(action?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true) { "Guide Add action missing" }
        test.waitForIdleSync()
        check(selected == known[3])
    } finally {
        test.runOnMainSync { activity.finish() }
        gym.edit().clear().commit()
        account.edit().clear().commit()
    }
}

internal fun setupAndFigureChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val setup = context.getSharedPreferences("getting_started", 0)
    val today = context.getSharedPreferences("today", 0)
    account.edit().clear().putBoolean("offline_mode", true).commit()
    setup.edit().clear().commit()
    today.edit().clear().commit()
    val activity = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
    try {
        check(test.screenOf(activity, "home") == "home")
        test.runOnMainSync {
            check(texts(activity.page).contains(activity.getString(R.string.setup_skip)))
            check(activity.page.findViewsWithTextForGuide(activity.getString(R.string.setup_open)))
            check(texts(activity.page).contains(activity.getString(R.string.setup_equipment)))
            check(activity.page.findViewsWithTextForGuide(activity.getString(R.string.setup_done)))
            check(context.setupDone())
            activity.layout(activity.getString(R.string.figure_title), "figure_preview")
            val data = todayFixture().put("figure", JSONObject("""{"sets":{"chest":5},"assisting_sets":{"triceps":5}}"""))
            activity.figureCard(data, activity.page) {}
            check(activity.page.findViewsWithTextForGuide(activity.getString(R.string.figure_front)))
            check(texts(activity.page).contains(activity.getString(R.string.figure_back)))
            check(texts(activity.page).contains(activity.getString(R.string.figure_muscle_details)))
        }
    } finally {
        test.runOnMainSync { activity.finish() }
        account.edit().clear().commit()
        setup.edit().clear().commit()
        today.edit().clear().commit()
    }
}

private fun android.view.View.findViewsWithTextForGuide(title: String): Boolean {
    val matching = ArrayList<android.view.View>()
    findViewsWithText(matching, title, android.view.View.FIND_VIEWS_WITH_TEXT)
    val label = matching.filterIsInstance<android.widget.TextView>().firstOrNull { it.text.toString() == title } ?: return false
    return generateSequence(label as android.view.View) { it.parent as? android.view.View }
        .firstOrNull { it.isClickable }?.performClick() == true
}
