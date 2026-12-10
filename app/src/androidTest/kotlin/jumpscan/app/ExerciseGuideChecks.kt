package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.SystemClock
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import android.widget.CheckBox
import android.widget.ScrollView
import org.json.JSONObject

/** Check legacy catalogue enrichment, equipment matching and the library's real guide sheet. */
internal fun exerciseGuideChecks(test: Instrumentation, capture: Boolean = false) {
    if (!capture) gymPhotoReviewCheck(test)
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
    check(context.offlineExerciseLibrary().all { exercise ->
        listOf("bg", "en").all { exercise.optJSONObject("guide")?.optJSONObject(it)?.optJSONArray("steps")?.length() in 3..5 }
    }) { "Every built-in exercise needs a guide in both languages" }
    check(catalogueCamera(known[3])?.id == "push_up")
    check(catalogueCamera(known[0])?.id == "squat")
    check(catalogueCamera(checkNotNull(context.offlineExerciseGuide("Stationary bike", 6))) == null)

    val account = context.getSharedPreferences("account", 0)
    val gym = context.getSharedPreferences("exercise_equipment", 0)
    withTestPreferences(account, gym) {
        account.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "fixture")
            .putLong("user_id", 7).commit()
        gym.edit().clear().commit()
        check(context.saveExerciseKit(context.equipmentOwner(), home))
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
            if (capture) test.captureDialog("exercise-guide")
            check(action?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true) { "Guide Add action missing" }
            test.waitForIdleSync()
            check(selected == known[3])
        } finally {
            test.runOnMainSync { activity.finish() }
        }
    }
}

internal fun checklistDialogCheck(test: Instrumentation) {
    val context = test.targetContext
    val activity = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
    try {
        val title = activity.getString(R.string.guide_custom_kit)
        val labels = context.offlineExerciseLibrary().flatMap { it.guideStrings("required") }.distinct().sorted()
            .map { activity.catalogueLabel("equipment", it) }
        val checked = BooleanArray(labels.size)
        var saved = false
        lateinit var dialog: android.app.Dialog
        test.runOnMainSync {
            dialog = activity.checklistSheet(R.string.guide_custom_kit, labels, checked, R.string.guide_save_kit) { saved = true }
        }
        test.waitForIdleSync()
        val decor = checkNotNull(dialog.window).decorView
        fun matches(value: String) = ArrayList<View>().also { decor.findViewsWithText(it, value, View.FIND_VIEWS_WITH_TEXT) }
        test.runOnMainSync {
            val first = matches(labels.first()).filterIsInstance<CheckBox>().first()
            first.performClick()
            check(first.isChecked && checked[0])
            val scroll = generateSequence(first.parent) { it.parent }.filterIsInstance<ScrollView>().first()
            check(scroll.canScrollVertically(1))
            val save = matches(activity.getString(R.string.guide_save_kit)).filterIsInstance<Button>().single()
            val before = Rect()
            check(save.getGlobalVisibleRect(before))
            scroll.scrollTo(0, scroll.getChildAt(0).height)
            check(!scroll.canScrollVertically(1))
            val after = Rect()
            check(save.getGlobalVisibleRect(after) && before == after)
            check(matches(title).any { it.getGlobalVisibleRect(Rect()) })
            scroll.scrollTo(0, 0)
        }
        test.captureDialog("equipment-checklist")
        test.runOnMainSync {
            check(matches(activity.getString(R.string.guide_save_kit)).filterIsInstance<Button>().single().performClick())
            check(saved && !dialog.isShowing)
        }
    } finally {
        test.runOnMainSync { activity.finish() }
    }
}

private fun Instrumentation.captureDialog(name: String) {
    waitForIdleSync()
    requireAppWindow(name)
    SystemClock.sleep(350)
    val preview = checkNotNull(uiAutomation.takeScreenshot())
    targetContext.filesDir.resolve("dialog-$name.png").outputStream().use { preview.compress(Bitmap.CompressFormat.PNG, 100, it) }
    preview.recycle()
}

internal fun setupAndFigureChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val setup = context.getSharedPreferences("getting_started", 0)
    val today = context.getSharedPreferences("today", 0)
    withTestPreferences(account) {
        account.edit().clear().commit()
        val starter = context.starterStore()
        withTestPreferences(starter, setup, today) {
            starter.edit().clear().commit()
            setup.edit().putBoolean("done", true).commit()
            check(context.setupDone() && !context.starterProfile().enabled)
            setup.edit().remove("done").commit()
            today.edit().putString("figure_side", "front").commit()
            val activity = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
            try {
                check(test.screenOf(activity, "home") == "home")
                test.runOnMainSync {
                    check(texts(activity.page).contains(activity.getString(R.string.setup_skip)))
                    check(activity.page.findViewWithTag<View>("starter-open")?.performClick() == true)
                    check(texts(activity.page).contains(activity.getString(R.string.setup_equipment)))
                    check(activity.page.findViewWithTag<View>("starter-save")?.performClick() == true)
                    check(context.setupDone() && context.starterProfile().enabled)
                    check(!setup.getBoolean("done", false))
                    activity.layout(activity.getString(R.string.figure_title), "figure_preview")
                    val data = todayFixture().put("figure", JSONObject("""{"sets":{"chest":5},"assisting_sets":{"triceps":5}}"""))
                    activity.figureCard(data, activity.page) {}
                    check(activity.page.findViewsWithTextForGuide(activity.getString(R.string.figure_front)))
                    check(texts(activity.page).contains(activity.getString(R.string.figure_back)))
                    check(texts(activity.page).contains(activity.getString(R.string.figure_muscle_details)))
                    // The legend names every level and the figure says which muscles were trained.
                    check(texts(activity.page).contains(activity.getString(R.string.figure_level_lot)))
                    val said = ArrayList<android.view.View>()
                    activity.page.findViewsWithText(said, activity.catalogueLabel("muscle", "chest"), android.view.View.FIND_VIEWS_WITH_CONTENT_DESCRIPTION)
                    check(said.any { it.contentDescription.toString().contains(activity.getString(R.string.figure_level_working)) })
                }
            } finally {
                test.runOnMainSync { activity.finish() }
            }
        }
    }
}

/** Restore fixture preferences even when activity launch or an assertion fails. */
internal fun withTestPreferences(vararg stores: SharedPreferences, action: () -> Unit) {
    val snapshots = stores.map { it to it.all }
    try {
        action()
    } finally {
        for ((store, values) in snapshots.asReversed()) {
            val editor = store.edit().clear()
            for ((key, value) in values) {
                when (value) {
                    is String -> editor.putString(key, value)
                    is Boolean -> editor.putBoolean(key, value)
                    is Long -> editor.putLong(key, value)
                    is Int -> editor.putInt(key, value)
                    is Float -> editor.putFloat(key, value)
                    is Set<*> -> editor.putStringSet(key, value.map { it as String }.toSet())
                }
            }
            check(editor.commit()) { "Could not restore test preferences" }
        }
    }
}

private fun android.view.View.findViewsWithTextForGuide(title: String): Boolean {
    val matching = ArrayList<android.view.View>()
    findViewsWithText(matching, title, android.view.View.FIND_VIEWS_WITH_TEXT)
    val label = matching.filterIsInstance<android.widget.TextView>().firstOrNull { it.text.toString() == title } ?: return false
    return generateSequence(label as android.view.View) { it.parent as? android.view.View }
        .firstOrNull { it.isClickable }?.performClick() == true
}
