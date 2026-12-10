package jumpscan.app

import android.app.Dialog
import android.app.Instrumentation
import android.content.Intent
import android.graphics.Bitmap
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.ScrollView
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.time.LocalDate
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/** A `week` answer shaped like the server's (SPEC 10.3), for the current ISO week. */
internal fun weekFixture(): JSONObject {
    val monday = LocalDate.parse(todayLocal()).let { it.minusDays(it.dayOfWeek.value - 1L) }
    return JSONObject("""{"week":"${isoWeek(monday)}","from":"$monday","to":"${monday.plusDays(6)}",
 "training":{"days":4,"sessions":5,"minutes":290,"load":1910,"load_previous_week":1640,"sets":38,"volume_kg":9120.5,
  "top_exercises":[{"exercise":"Back squat","sets":12,"volume_kg":4320.0},{"exercise":"Bench press","sets":10,"volume_kg":3100.0}]},
 "records":[{"measure":"jump_height","value":38.6,"unit":"cm","date":"${monday}T07:10:00+00:00","previous":{"value":36.1}}],
 "checkins":{"days":6,"wellbeing_avg":17.5},"readiness":{"good":3,"normal":2,"take_care":1,"still_learning":0},
 "nutrition":{"days_logged":5,"kcal_avg":2140.0,"protein_avg":118.0,"kcal_target":2200,"protein_target":130},
 "weight":{"start_trend":64.6,"end_trend":64.3},
 "consistency":{"checkin":{"score":0.7412,"percent":74,"done":13,"days":14},"training":{"score":0.5,"percent":50,"done":8,"days":14}},
 "text":"A steady week: four training days and six check-ins."}""")
}

private fun views(view: View): List<View> =
    listOf(view) + if (view is ViewGroup) (0 until view.childCount).flatMap { views(view.getChildAt(it)) } else emptyList()

private fun Instrumentation.signIn(server: String) {
    val login = JSONObject(api(server, "/api/auth/login", "POST", body = JSONObject().put("email", "athlete1@demo.test").put("password", "demo1234")))
    val user = login.getJSONObject("user")
    targetContext.getSharedPreferences("account", 0).edit().clear().putString("server", server).putString("token", login.getString("token"))
        .putString("name", user.getString("name")).putLong("user_id", user.getLong("id")).commit()
    targetContext.getSharedPreferences("today", 0).edit().clear().commit()
}

/** Pick a reason and a mode in the open sheet by tapping their segments. */
private fun Instrumentation.pick(dialog: Dialog, vararg labels: String) {
    for (label in labels) runOnMainSync {
        views(dialog.window!!.decorView).filterIsInstance<RadioButton>().first { it.text == label }.performClick()
    }
}

/** A tiny HTTP stand-in that records each request line and body and answers from [reply]. */
private class Recorder(private val status: (String) -> Int = { 200 }, private val reply: (String) -> String?) {
    val socket = ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))
    val requests = java.util.concurrent.CopyOnWriteArrayList<String>()
    init {
        thread(isDaemon = true) {
            while (!socket.isClosed) {
                val client = runCatching { socket.accept() }.getOrNull() ?: break
                client.use {
                    val input = it.getInputStream().bufferedReader(Charsets.UTF_8)
                    val first = input.readLine().orEmpty()
                    var length = 0
                    while (true) {
                        val line = input.readLine() ?: break
                        if (line.isEmpty()) break
                        if (line.lowercase().startsWith("content-length:")) length = line.substringAfter(':').trim().toInt()
                    }
                    val body = CharArray(length).also { buffer -> var read = 0; while (read < length) read += input.read(buffer, read, length - read) }
                    requests.add(first + " " + String(body))
                    val answer = reply(first)?.toByteArray() ?: return@use
                    it.getOutputStream().write(("HTTP/1.1 ${status(first)} Fixture\r\nContent-Type: application/json\r\nContent-Length: ${answer.size}\r\n" +
                        "Connection: close\r\n\r\n").toByteArray() + answer)
                }
            }
        }
    }
    val url get() = "http://127.0.0.1:${socket.localPort}"
}

private fun weeklyReflectionChecks(host: MainActivity) {
    val monday = LocalDate.of(2025, 12, 29)
    val account = host.getSharedPreferences("account", 0)
    val owner = checkNotNull(host.todayAccount())
    val prefs = host.getSharedPreferences("workout_reflections", 0)
    val key = "${owner.id}:${owner.server}"
    val previous = prefs.getString(key, null)
    val previousLearning = host.workoutLearningEnabled()
    val wasHidden = "week" in host.hiddenCards()
    val entries = listOf(-1L, 0L, 0L, 6L, 7L).mapIndexed { index, offset ->
        WorkoutReflection("week-$index", index.toLong(), monday.plusDays(offset).toString(), "Session $index",
            "fixture", if (index == 1) WorkoutFeeling.STEADY else null, WorkoutFeeling.EASY)
    }
    fun draw(start: LocalDate = monday) {
        host.drawWeek(weekFixture().put("from", start.toString()).put("to", start.plusDays(6).toString()))
    }
    fun card() = host.page.findViewWithTag<LinearLayout>("week-reflections-$monday")
    fun open(index: Int) = check(card().findViewWithTag<Button>("reflection-edit-week-$index").performClick())
    fun choose(label: Int) {
        val window = android.view.inspector.WindowInspector.getGlobalWindowViews().last { it !== host.window.decorView &&
            views(it).filterIsInstance<Button>().any { button -> button.text == host.getString(label) } }
        check(views(window).filterIsInstance<Button>().single { it.text == host.getString(label) }.performClick())
    }
    try {
        prefs.edit().putString(key, JSONArray(entries.map { it.toJson() }).toString()).commit()
        host.setWorkoutLearning(owner, false)
        draw()
        check(host.getString(R.string.week_workout_ratings, 3, 0, 0) !in texts(card()))
        host.setWorkoutLearning(owner, true)
        draw()
        val shown = texts(card())
        check(host.getString(R.string.week_workout_ratings, 3, 0, 0) in shown)
        check(shown.filter { it.startsWith("Session ") } == listOf("Session 1", "Session 2", "Session 3"))
        check(shown.count { it == host.getString(R.string.reflection_before_value, host.getString(R.string.reflection_steady)) } == 1)
        check(host.getString(R.string.reflection_clear_all) !in shown)
        open(1)
        draw() // Week data arrived while the edit sheet was open.
        choose(R.string.reflection_manageable)
        check(card().findViewWithTag<Button>("reflection-edit-week-1").text ==
            host.getString(R.string.reflection_after_value, host.getString(R.string.reflection_manageable)))
        check(host.getString(R.string.week_workout_ratings, 2, 1, 0) in texts(card()))
        open(2)
        choose(R.string.reflection_remove)
        check("Session 2" !in texts(card()) && "Session 1" in texts(card()))
        check(host.getString(R.string.week_workout_ratings, 1, 1, 0) in texts(card()))
        open(3)
        account.edit().putLong("user_id", owner.id + 1).commit()
        choose(R.string.reflection_remove)
        draw()
        check(host.getString(R.string.reflection_week_empty) in texts(card()))
        account.edit().putLong("user_id", owner.id).putString("server", "http://127.0.0.1:1").commit()
        draw()
        check(host.getString(R.string.reflection_week_empty) in texts(card()))
        account.edit().putString("server", owner.server).commit()
        draw()
        check("Session 3" in texts(card()))
        draw(monday.minusWeeks(2))
        check(host.getString(R.string.reflection_week_empty) in texts(host.page))

        val current = entries.first().copy(day = todayLocal(), after = WorkoutFeeling.TOO_HARD)
        prefs.edit().putString(key, JSONArray().put(current.toJson()).toString()).commit()
        val rating = host.getString(R.string.week_workout_ratings, 0, 0, 1)
        host.hideCard("week", false)
        host.home()
        check(rating in texts(host.page))
        host.hideCard("week", true)
        host.home()
        check(rating !in texts(host.page))
        check(host.page.findViewWithTag<View>("today-workout-reflections") != null)

        val day = LocalDate.parse(todayLocal())
        fun storeDates(offsets: List<Long>) {
            val rows = offsets.mapIndexed { i, offset -> current.copy(clientId = "layout-$i", day = day.plusDays(offset).toString()).toJson() }
            prefs.edit().putString(key, JSONArray(rows).toString()).commit()
        }
        fun dialogRoot() = android.view.inspector.WindowInspector.getGlobalWindowViews().last { it != host.window.decorView }
        storeDates(listOf(-7, -6, -6, 0, 1))
        host.hideCard("week", false)
        check(host.weekPinEvidence(day) == 0) // duplicate, expired and future dates add no evidence
        storeDates(listOf(-6, -1, 0))
        check(host.weekPinEvidence(day) == 3)
        host.hideCard("week", true)
        check(host.weekPinEvidence(day) == 0)
        host.hideCard("week", false)
        host.setWorkoutLearning(owner, false)
        check(host.weekPinEvidence(day) == 0)
        host.setWorkoutLearning(owner, true)
        val before = host.todayOrder()
        host.arrangeAll(owner)
        check(dialogRoot().findViewWithTag<View>("today-pin-week").performClick())
        check(host.weekPinEvidence(day) == 0)
        val page = views(host.page)
        check(page.indexOfFirst { it.tag == "card-week" } in 0 until page.indexOfFirst { it.tag == "today-primary-action" })
        host.arrangeAll(owner)
        val chooseWeek = host.getString(R.string.today_arrange, host.getString(R.string.week_title))
        check(views(dialogRoot()).first { it.contentDescription == chooseWeek }.performClick())
        check(dialogRoot().findViewWithTag<View>("today-unpin-week").performClick())
        check(host.weekPinEvidence(day) == 3 && host.todayOrder() == before)
    } finally {
        account.edit().putLong("user_id", owner.id).putString("server", owner.server).commit()
        host.hideCard("week", wasHidden)
        host.setWorkoutLearning(owner, previousLearning)
        prefs.edit().putString(key, previous).commit()
    }
}

/** Week screen, the adjustment flow, the share-in intent and the card renderer without the real server (SPEC 10.3). */
internal fun weekChecks(test: Instrumentation, capture: Boolean = false) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val adjusted = todayFixture().put("adjustment", JSONObject().put("reason", "tired").put("mode", "rest"))
        .put("plan", JSONObject().put("items", org.json.JSONArray()).put("more", 0).put("logged", false).put("adjusted", "rest"))
        .put("week", JSONObject().put("week", isoWeek(LocalDate.parse(todayLocal()))).put("consistency", weekFixture().getJSONObject("consistency")))
    adjusted.getJSONObject("training").put("logged_load", JSONObject.NULL)
    val day = LocalDate.now()
    val weekday = day.dayOfWeek.value - 1
    val items = (0 until 24).map { index ->
        JSONObject().put("weekday", weekday).put("exercise_id", 42 + index)
            .put("exercise", if (index == 0) "Back squat" else "Fixture exercise $index").put("sets", 3)
            .put("reps", 5).put("reps_max", 5).put("load_kg", if (index == 1) JSONObject.NULL else 62.5)
    }
    val plan = JSONObject().put("id", 1).put("title", "Fixture plan").put("starts_on", weekStart(day).toString()).put("weeks", 1)
        .put("items", JSONArray(items))
    val lighter = JSONObject(adjusted.toString()).put("adjustment", JSONObject().put("reason", "tired").put("mode", "lighter"))
        .put("plan", JSONObject().put("items", org.json.JSONArray().put(JSONObject().put("plan_id", 1).put("exercise", "Back squat")
            .put("sets", 2).put("reps", 5).put("reps_max", 5).put("load_kg", 57.5))).put("more", 23).put("logged", false))
    val lighterItems = items.map {
        JSONObject(it.toString()).put("sets", 2).apply { if (!isNull("load_kg")) put("load_kg", 57.5) }
    }
    val priorSets = JSONArray((42..43).map { exercise ->
        JSONObject().put("id", exercise).put("day", day.minusDays(1).toString()).put("exercise_id", exercise)
            .put("set_no", 1).put("reps", 5).put("load_kg", 55.0).put("workout_id", JSONObject.NULL)
    })
    val logged = JSONArray().put(JSONObject().put("id", 100).put("day", day.toString()).put("exercise_id", 42)
        .put("set_no", 1).put("reps", 5).put("load_kg", 57.5).put("plan_id", 1))
    val todayReply = java.util.concurrent.atomic.AtomicReference(adjusted)
    val planStatus = AtomicInteger(200)
    val planOffline = AtomicBoolean(false)
    val endpoint = "GET /api/me/day-plan?day=$day&include_recent=true "
    val historicalMonday = weekStart(day).minusWeeks(2)
    val historicalWeek = weekFixture().put("from", historicalMonday.toString()).put("to", historicalMonday.plusDays(6).toString())
    val weekStatus = AtomicInteger(200)
    val server = Recorder(status = { line -> when {
        line.startsWith(endpoint) -> planStatus.get()
        line.startsWith("GET /api/me/week?") -> weekStatus.get()
        else -> 200
    } }) { line -> when {
        line.startsWith("GET /api/me/week?") && "week=${isoWeek(historicalMonday)} " in line -> historicalWeek.toString()
        line.startsWith(endpoint) -> {
            if (planOffline.get()) null
            else {
                val mode = todayReply.get().getJSONObject("adjustment").getString("mode")
                val plans = if (mode == "rest") JSONArray() else JSONArray().put(
                    JSONObject().put("id", 1).put("title", "Fixture plan").put("notes", "").put("items", JSONArray(lighterItems)))
                JSONObject().put("day", day.toString()).put("mode", mode).put("plans", plans).put("recent_sets", priorSets).toString()
            }
        }
        line.startsWith("GET /api/me/today") -> todayReply.get().toString()
        line.startsWith("GET /api/plans ") -> JSONArray().put(plan).toString()
        line.startsWith("GET /api/set-logs?from=") -> if (todayReply.get() === lighter) logged.toString() else "[]"
        line.startsWith("GET /api/set-logs?to=") -> priorSets.toString()
        line.startsWith("GET /api/checkins?") -> """[{"day":"$day","bedtime":"23:10","wake_time":"07:05"}]"""
        listOf("GET /api/exercises ", "GET /api/set-logs?", "GET /api/workout-templates ").any(line::startsWith) -> "[]"
        else -> "{}"
    } }
    account.edit().clear().putString("server", server.url).putString("token", "fixture").putString("name", "Ana Test").putLong("user_id", 7).commit()
    context.getSharedPreferences("today", 0).edit().clear().commit()
    context.getSharedPreferences("day_plan", 0).edit().clear().commit()
    context.saveToday(todayFixture())
    var host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
    fun snapshot(name: String) {
        if (!capture) return
        test.waitForIdleSync()
        val bitmap = checkNotNull(test.uiAutomation.takeScreenshot())
        File(context.filesDir, "today-plan-$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
    }
    try {
        check(test.screenOf(host, "home") == "home")
        if (android.os.Build.VERSION.SDK_INT >= 29) test.runOnMainSync { weeklyReflectionChecks(host) }
        // Week screen from a fixture: consistency with its plain count, the summary and the bounded navigation.
        test.runOnMainSync { host.drawWeek(weekFixture()) }
        check(test.screenOf(host, "week") == "week")
        var shown = emptyList<String>()
        test.runOnMainSync { shown = texts(host.page) }
        for (expected in listOf("74 %", host.getString(R.string.week_of_days, 13, 14), "A steady week: four training days and six check-ins.",
                host.getString(R.string.records_height), "Back squat", host.getString(R.string.week_weight_change, host.short(64.6), host.short(64.3))))
            check(shown.any { expected in it }) { "week: missing $expected in $shown" }
        test.runOnMainSync {
            check(!host.page.findViewWithTag<Button>("week-next").isEnabled) { "next week must be off on the current week" }
            check(host.page.findViewWithTag<Button>("week-prev").isEnabled)
        }
        // Not feeling 100%: the sheet needs a reason and a mode, then PUTs them for today and Today redraws.
        test.runOnMainSync { host.home() }
        check(test.screenOf(host, "home") == "home")
        var dialog: Dialog? = null
        test.runOnMainSync { dialog = host.adjustmentSheet(null) }
        fun save() = views(dialog!!.window!!.decorView).first { it.tag == "adjustment-save" } as Button
        test.runOnMainSync { check(!save().isEnabled) { "save must wait for a reason and a mode" } }
        test.pick(dialog!!, host.getString(R.string.adj_tired), host.getString(R.string.adj_rest))
        val sent = server.requests.size
        test.runOnMainSync { check(save().isEnabled); save().performClick() }
        val end = SystemClock.uptimeMillis() + 10000
        while (server.requests.drop(sent).none { it.startsWith("GET /api/me/today") } && SystemClock.uptimeMillis() < end) SystemClock.sleep(100)
        val put = server.requests.firstOrNull { it.startsWith("PUT ") }
        check(put != null && put.startsWith("PUT /api/me/days/${todayLocal()}/adjustment ") &&
            JSONObject(put.substringAfter("HTTP/1.1 ")).let { it.getString("reason") == "tired" && it.getString("mode") == "rest" }) { "requests: ${server.requests}" }
        val flag = host.getString(R.string.adj_flag, host.getString(R.string.adj_tired).lowercase(host.locale), host.getString(R.string.adj_rest).lowercase(host.locale))
        val shownEnd = SystemClock.uptimeMillis() + 10000
        do { test.runOnMainSync { shown = texts(host.page) }; if (shown.contains(flag)) break; SystemClock.sleep(150) } while (SystemClock.uptimeMillis() < shownEnd)
        check(flag in shown && host.getString(R.string.adj_rest_day) in shown) { "adjusted Today: $shown" }
        // The consistency tile (SPEC 10.9): the number and "/ 14 days".
        test.runOnMainSync { shown = host.page.findViewWithTag<android.view.View>("card-week")?.let { texts(it) }.orEmpty() }
        check("13" in shown && shown.any { it.startsWith("/ 14") }) { "week tile: $shown" }
        fun primary() = host.page.findViewWithTag<Button>("today-primary-action")
        test.runOnMainSync {
            check(checkNotNull(host.page.findViewWithTag<Button>("today-log-rest")).performClick())
            val fields = views(host.page).filterIsInstance<android.widget.EditText>()
            check(fields.takeLast(2).map { it.text.toString() } == listOf("0", "0"))
            host.home()
        }
        test.runOnMainSync { check(primary().text == host.getString(R.string.today_view_rest)); primary().performClick() }
        check(test.screenOf(host, "training") == "training")
        test.runOnMainSync {
            check(host.getString(R.string.adj_rest_day) in texts(host.page))
            check("Back squat" !in texts(host.page))
            host.workoutStart()
        }
        check(test.screenOf(host, "gym") == "gym")
        test.runOnMainSync {
            check(host.getString(R.string.adj_rest_day) in texts(host.page))
            check(texts(host.page).none { "Fixture plan" in it })
            todayReply.set(lighter)
            host.home()
        }
        val planEnd = SystemClock.uptimeMillis() + 10000
        var lighterReady = false
        do {
            test.runOnMainSync { lighterReady = primary().text == host.getString(R.string.today_choose_plan) }
            if (!lighterReady) SystemClock.sleep(100)
        } while (!lighterReady && SystemClock.uptimeMillis() < planEnd)
        check(lighterReady)
        snapshot("today")
        val owner = checkNotNull(host.todayAccount())
        val fetchLimit = SystemClock.uptimeMillis() + 10000
        while (context.cachedDayPlan(DayPlanRequest(owner, day))?.mode != "lighter" && SystemClock.uptimeMillis() < fetchLimit) {
            SystemClock.sleep(70)
        }
        check(context.cachedDayPlan(DayPlanRequest(owner, day))?.mode == "lighter") { "Today did not prefetch the effective plan" }
        val freshStart = server.requests.size
        test.runOnMainSync { primary().performClick() }
        check(test.screenOf(host, "workout") == "workout")
        val startReads = server.requests.drop(freshStart).filter { row ->
            listOf(endpoint, "GET /api/me/today", "GET /api/plans ", "GET /api/set-logs?", "GET /api/exercises ",
                "GET /api/workout-templates ").any(row::startsWith)
        }
        check(startReads.size == 1 && startReads.single().startsWith(endpoint)) { "Today start calls: $startReads" }
        test.runOnMainSync {
            val draft = checkNotNull(WorkoutDraft.load(host))
            check(draft.planId == 1L)
            check(draft.exercises.size == 24)
            check(draft.exercises.first().sets.map { it.load } == listOf("57.5", "57.5"))
            check(draft.exercises.first().sets.first().previous == "55 × 5")
            check(draft.exercises[1].sets.all { it.load.isEmpty() })
            draft.exercises.first().sets.first().done = true
            WorkoutDraft.save(host, draft)
            host.workoutStart(startTodayPlan = true)
            check(WorkoutDraft.load(host)?.clientId == draft.clientId)
            check(WorkoutDraft.load(host)?.exercises?.first()?.sets?.first()?.done == true)
            WorkoutDraft.clear(host)
            host.trainingHome()
        }
        check(test.screenOf(host, "training") == "training")
        test.runOnMainSync {
            check(host.getString(R.string.adj_lighter) in texts(host.page))
            check("Fixture exercise 23" in texts(host.page))
            check("1 / 2" in texts(host.page))
        }
        planOffline.set(true)
        test.runOnMainSync { host.workoutStart(startTodayPlan = true) }
        check(test.screenOf(host, "workout") == "workout")
        test.runOnMainSync {
            check(WorkoutDraft.load(host)?.exercises?.size == 24)
            check(host.getString(R.string.day_plan_saved) in texts(host.window.decorView))
            WorkoutDraft.clear(host)
        }
        check(context.cachedDayPlan(DayPlanRequest(owner, day.minusDays(1))) == null)
        account.edit().putLong("user_id", owner.id + 1).commit()
        check(context.cachedDayPlan(DayPlanRequest(checkNotNull(context.todayAccount()), day)) == null)
        account.edit().putLong("user_id", owner.id).putString("server", "http://127.0.0.1:9").commit()
        check(context.cachedDayPlan(DayPlanRequest(checkNotNull(context.todayAccount()), day)) == null)
        account.edit().putString("server", owner.server).commit()
        planOffline.set(false)
        planStatus.set(500)
        val refusedAt = server.requests.size
        val refused = runCatching { context.loadDayPlan(DayPlanRequest(owner, day), host.todayLanguage()) }.exceptionOrNull()
        check(refused is ApiError && refused.status == 500)
        check(server.requests.drop(refusedAt).none { it.startsWith("GET /api/plans ") })
        for (status in listOf(404, 405)) {
            planStatus.set(status)
            val legacyAt = server.requests.size
            val legacy = context.loadDayPlan(DayPlanRequest(owner, day), host.todayLanguage())
            check(!legacy.saved && legacy.mode == "lighter" && legacy.plans.single().getJSONArray("items").length() == 24)
            check(legacy.plans.single().getJSONArray("items").getJSONObject(0).getDouble("load_kg") == 57.5)
            check(server.requests.drop(legacyAt).any { it.startsWith("GET /api/plans ") })
        }
        planStatus.set(200)
        val invalidated = DayPlanRequest(owner, day)
        context.invalidateAdjustedDayPlan(owner, day)
        check(!invalidated.current(context))
        context.loadDayPlan(invalidated, host.todayLanguage())
        check(context.cachedDayPlan(DayPlanRequest(owner, day)) == null)
        context.loadDayPlan(DayPlanRequest(owner, day), host.todayLanguage())
        context.invalidateErasedToday(owner.server, owner.id)
        check(context.cachedDayPlan(DayPlanRequest(owner, day)) == null)
        test.runOnMainSync {
            host.home()
            host.sleepDetail()
        }
        check(test.screenOf(host, "sleep") == "sleep")
        val sleepEnd = SystemClock.uptimeMillis() + 10000
        val duration = host.getString(R.string.sleep_duration, 7, 55)
        do {
            test.runOnMainSync { shown = texts(host.page) }
            if (duration !in shown) SystemClock.sleep(100)
        } while (duration !in shown && SystemClock.uptimeMillis() < sleepEnd)
        check(duration in shown && host.getString(R.string.sleep_missing) in shown) { "sleep detail: $shown" }
        snapshot("sleep")
        val reflections = context.getSharedPreferences("workout_reflections", 0)
        val reflectionKey = "${owner.id}:${owner.server}"
        val previous = reflections.getString(reflectionKey, null)
        val reflection = WorkoutReflection("restore-week", 1L, historicalMonday.toString(), "Historical workout",
            "fixture", null, WorkoutFeeling.EASY)
        fun recreateWeek() {
            val monitor = test.addMonitor(MainActivity::class.java.name, null, false)
            try {
                test.runOnMainSync { host.recreate() }
                val next = test.waitForMonitorWithTimeout(monitor, 6000) as? MainActivity
                check(next != null && next !== host) { "Week activity did not recreate" }
                host = next
            } finally { test.removeMonitor(monitor) }
        }
        try {
            reflections.edit().putString(reflectionKey, JSONArray().put(reflection.toJson()).toString()).commit()
            weekStatus.set(503)
            test.runOnMainSync { host.weekScreen(historicalMonday) }
            val retryDeadline = SystemClock.uptimeMillis() + 6000
            var retried = false
            do {
                test.runOnMainSync {
                    host.page.findViewWithTag<Button>("week-retry")?.let { retry ->
                        check("Historical workout" in texts(host.page))
                        weekStatus.set(200)
                        retried = retry.performClick()
                    }
                }
                if (!retried) SystemClock.sleep(50)
            } while (!retried && SystemClock.uptimeMillis() < retryDeadline)
            check(retried) { "Week load error did not offer retry" }
            val recoveredDeadline = SystemClock.uptimeMillis() + 6000
            do {
                test.runOnMainSync { shown = texts(host.page) }
                if (historicalWeek.getString("text") in shown) break
                SystemClock.sleep(50)
            } while (SystemClock.uptimeMillis() < recoveredDeadline)
            check(historicalWeek.getString("text") in shown && "Historical workout" in shown)
            val requestStart = server.requests.size
            recreateWeek()
            check(test.screenOf(host, "week") == "week")
            val deadline = SystemClock.uptimeMillis() + 6000
            do {
                test.runOnMainSync { shown = texts(host.page) }
                if ("A steady week: four training days and six check-ins." in shown) break
                SystemClock.sleep(50)
            } while (SystemClock.uptimeMillis() < deadline)
            check("Historical workout" in shown && "A steady week: four training days and six check-ins." in shown)
            check(server.requests.drop(requestStart).any { it.startsWith("GET /api/me/week?") && "week=${isoWeek(historicalMonday)} " in it })
            account.edit().putLong("user_id", owner.id + 1).commit()
            recreateWeek()
            check(test.screenOf(host, "home") == "home")
            account.edit().putLong("user_id", owner.id).commit()
            test.runOnMainSync { host.drawWeek(historicalWeek) }
            account.edit().putString("server", "http://localhost:${server.socket.localPort}").commit()
            recreateWeek()
            check(test.screenOf(host, "home") == "home")
        } finally {
            account.edit().putLong("user_id", owner.id).putString("server", owner.server).commit()
            reflections.edit().putString(reflectionKey, previous).commit()
        }
        // Share into the assistant: the text becomes a draft and nothing is sent.
        val before = server.requests.size
        test.runOnMainSync {
            host.startActivity(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "  Колко протеин има в 200 г кисело мляко?  ")
                .setClass(context, MainActivity::class.java))
        }
        check(test.screenOf(host, "assistant") == "assistant")
        test.runOnMainSync {
            val draft = views(host.page).filterIsInstance<EditText>().single()
            check(draft.text.toString() == "Колко протеин има в 200 г кисело мляко?") { "draft: ${draft.text}" }
            check(host.assistantChat.turns.isEmpty())
        }
        SystemClock.sleep(500)
        val assistantRequests = server.requests.drop(before).filter { it.substringBefore(" HTTP/").contains("/api/assistant") }
        check(assistantRequests.all { it.startsWith("GET /api/assistant/usage HTTP/") && it.substringAfter("HTTP/1.1 ").isBlank() }) {
            "Unexpected assistant request before Send: $assistantRequests"
        }
        // The share card renderer: full size, graphite ground, the flight arc in the signal colour for a jump.
        val signal = context.getColor(R.color.signal)
        fun near(a: Int, b: Int) = listOf(16, 8, 0).all { kotlin.math.abs((a shr it and 255) - (b shr it and 255)) < 24 }
        val jump = RecordCard.render(context, RecordShare("Jump height", "38.6 cm", "36.1 cm", "23/11/2026", 38.6))
        check(jump.width == RecordCard.WIDTH && jump.height == RecordCard.HEIGHT)
        check(near(jump.getPixel(5, 5), context.getColor(R.color.hero_top))) { "ground" }
        val lit = (0 until jump.height step 4).count { y -> near(jump.getPixel(jump.width / 2, y), signal) }
        check(lit > 0) { "no flight arc at the centre line" }
        val lift = RecordCard.render(context, RecordShare("Back squat", "120 kg × 3", null, "23/11/2026", null))
        check((0 until lift.height step 4).count { y -> near(lift.getPixel(lift.width / 2, y), signal) } == 0) { "arc drawn for a lift" }
        jump.recycle(); lift.recycle()

    } finally {
        test.runOnMainSync { WorkoutDraft.clear(host); host.finish() }
        server.socket.close()
        account.edit().clear().commit()
        context.getSharedPreferences("today", 0).edit().clear().commit()
        context.getSharedPreferences("day_plan", 0).edit().clear().commit()
    }
}

/** Week screens against a seeded server, saved as files/week-<language>-<name>.png. */
internal class WeekStudio(private val test: Instrumentation, private val server: String) {
    fun screens() {
        val context = test.targetContext
        test.signIn(server)
        val token = context.getSharedPreferences("account", 0).getString("token", "")!!
        runCatching { api(server, "/api/me/days/${todayLocal()}/adjustment", "DELETE", token) }
        val host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val language = host.resources.configuration.locales[0].language
        fun save(name: String, bitmap: Bitmap) =
            File(context.filesDir, "week-$language-$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        fun shot(name: String, screen: String) {
            check(test.screenOf(host, screen) == screen) { "$name: expected $screen" }
            SystemClock.sleep(900)
            test.requireAppWindow(name)
            val bitmap = checkNotNull(test.uiAutomation.takeScreenshot())
            save(name, bitmap); bitmap.recycle()
        }
        fun scrollTo(tag: String) = test.runOnMainSync {
            val card = host.page.findViewWithTag<View>(tag) ?: return@runOnMainSync
            var top = 0; var view: View = card
            while (view !== host.page) { top += view.top; view = view.parent as View }
            (host.page.parent as ScrollView).scrollTo(0, top - host.dp(12))
        }
        try {
            val end = SystemClock.uptimeMillis() + 20000
            while (context.cachedToday() == null && SystemClock.uptimeMillis() < end) SystemClock.sleep(200)
            check(context.cachedToday()?.first?.optJSONObject("week") != null) { "today has no week from $server" }
            scrollTo("card-plan"); shot("today-week", "home")
            var dialog: Dialog? = null
            test.runOnMainSync { dialog = host.adjustmentSheet(null) }
            test.pick(dialog!!, host.getString(R.string.adj_tired), host.getString(R.string.adj_lighter))
            shot("adjustment-sheet", "home")
            test.runOnMainSync { (views(dialog!!.window!!.decorView).first { it.tag == "adjustment-save" } as Button).performClick() }
            val saved = SystemClock.uptimeMillis() + 20000
            while (context.cachedToday()?.first?.optJSONObject("adjustment") == null && SystemClock.uptimeMillis() < saved) SystemClock.sleep(200)
            check(context.cachedToday()?.first?.optJSONObject("adjustment") != null) { "adjustment did not reach $server" }
            SystemClock.sleep(600)
            test.runOnMainSync { (host.page.parent as ScrollView).scrollTo(0, 0) }
            shot("today-adjusted", "home")
            scrollTo("card-plan"); shot("today-adjusted-plan", "home")
            test.runOnMainSync { host.weekScreen() }
            shot("week", "week")
            test.runOnMainSync { (host.page.parent as ScrollView).fullScroll(View.FOCUS_DOWN) }
            shot("week-end", "week")
            val records = JSONObject(api(server, "/api/athletes/${context.getSharedPreferences("account", 0).getLong("user_id", 0)}/records", token = token))
                .getJSONArray("records").objects()
            val record = records.firstOrNull { it.getString("measure") == "jump_height" } ?: records.first()
            var card: Bitmap? = null
            test.runOnMainSync { card = RecordCard.render(host, host.recordShare(record)) }
            save("share-card", card!!); card!!.recycle()
        } finally {
            runCatching { api(server, "/api/me/days/${todayLocal()}/adjustment", "DELETE", token) }
            test.runOnMainSync { host.finish() }
        }
    }
}
