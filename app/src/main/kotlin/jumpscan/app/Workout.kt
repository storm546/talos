package jumpscan.app

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.provider.Settings
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.accessibility.AccessibilityEvent
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.time.Duration
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.util.UUID

/** One set row of a running workout; values stay as typed until the set is ticked done. */
internal class LiftSet(var load: String = "", var reps: String = "", var rpe: String = "", var done: Boolean = false,
                       val previous: String? = null, val clientId: String = UUID.randomUUID().toString())

internal class LiftExercise(val id: Long, val name: String, var rest: Int, var superset: Int?, val best: Double?,
                            val sets: MutableList<LiftSet>)

/** A workout in progress (SPEC 9). Kept on the phone until Finish, then sent as one workout and its sets. */
internal class WorkoutDraft(val clientId: String, val startedAt: String, val day: String, var title: String,
                            val templateId: Long?, val planId: Long?, var notes: String, val exercises: MutableList<LiftExercise>,
                            var beforeFeeling: WorkoutFeeling? = null, val lighterSource: String? = null) {
    fun toJson(): JSONObject = JSONObject().put("client_id", clientId).put("started_at", startedAt).put("day", day)
        .put("title", title).put("template_id", templateId ?: JSONObject.NULL).put("plan_id", planId ?: JSONObject.NULL)
        .put("notes", notes).put("lighter_source", lighterSource).put("before_feeling", beforeFeeling?.name).put("exercises", JSONArray(exercises.map { ex ->
            JSONObject().put("id", ex.id).put("name", ex.name).put("rest", ex.rest).put("superset", ex.superset ?: JSONObject.NULL)
                .put("best", ex.best ?: JSONObject.NULL).put("sets", JSONArray(ex.sets.map { s ->
                    JSONObject().put("load", s.load).put("reps", s.reps).put("rpe", s.rpe).put("done", s.done)
                        .put("previous", s.previous ?: JSONObject.NULL).put("client_id", s.clientId)
                }))
        }))

    /** Superset partners follow one another; the rest timer starts after the last of them. */
    fun restsAfter(index: Int): Boolean {
        val group = exercises[index].superset ?: return true
        return exercises.getOrNull(index + 1)?.superset != group
    }

    fun restsAfter(index: Int, setIndex: Int): Boolean {
        val group = exercises[index].superset ?: return true
        val start = (0 until index).lastOrNull { exercises[it].superset != group }?.plus(1) ?: 0
        val end = (index..exercises.lastIndex).first { restsAfter(it) }
        return (start..end).all { exercises[it].sets.getOrNull(setIndex)?.done != false }
    }

    companion object {
        private fun JSONObject.long(key: String) = if (isNull(key)) null else getLong(key)
        fun fromJson(o: JSONObject) = WorkoutDraft(o.getString("client_id"), o.getString("started_at"), o.getString("day"),
            o.getString("title"), o.long("template_id"), o.long("plan_id"), o.getString("notes"),
            o.getJSONArray("exercises").objects().map { ex ->
                LiftExercise(ex.getLong("id"), ex.getString("name"), ex.getInt("rest"),
                    if (ex.isNull("superset")) null else ex.getInt("superset"), if (ex.isNull("best")) null else ex.getDouble("best"),
                    ex.getJSONArray("sets").objects().map { s ->
                        LiftSet(s.getString("load"), s.getString("reps"), s.getString("rpe"), s.getBoolean("done"),
                            if (s.isNull("previous")) null else s.getString("previous"),
                            s.optString("client_id").ifEmpty { UUID.randomUUID().toString() })
                    }.toMutableList())
            }.toMutableList(), WorkoutFeeling.read(o.optString("before_feeling"))?.takeIf { it in WorkoutFeeling.before },
                o.opt("lighter_source") as? String)

        private fun store(activity: MainActivity) = activity.getSharedPreferences("workout", Context.MODE_PRIVATE)
        private fun key(activity: MainActivity) = "draft:${activity.athleteId()}:${activity.base()}"
        fun bindLegacy(activity: MainActivity) {
            val prefs = store(activity)
            val legacy = prefs.getString("draft", null) ?: return
            val destination = if (activity.athleteId() == 0L) "draft:unassigned" else key(activity)
            val edit = prefs.edit().remove("draft")
            if (!prefs.contains(destination)) edit.putString(destination, legacy)
            edit.apply()
        }
        fun load(activity: MainActivity) = store(activity).getString(key(activity), null)
            ?.let { runCatching { fromJson(JSONObject(it)) }.getOrNull() }
        fun save(activity: MainActivity, draft: WorkoutDraft) = store(activity).edit()
            .putString(key(activity), draft.toJson().toString()).apply()
        fun clear(activity: MainActivity) = store(activity).edit().remove(key(activity)).apply()
    }
}

/** The club's exercises and the athlete's recent sets, for the picker and pre-filled rows. */
internal class GymData(val exercises: List<JSONObject>, val logs: List<JSONObject>) {
    fun lastSession(id: Long): List<JSONObject> {
        val rows = logs.filter { it.getLong("exercise_id") == id }
        val latest = rows.maxWithOrNull(compareBy<JSONObject> { it.getString("day") }.thenBy { it.optLong("id") })
            ?: return emptyList()
        val day = latest.getString("day")
        val workout = latest.optLong("workout_id")
        return rows.filter { it.getString("day") == day && it.optLong("workout_id") == workout }
            .sortedBy { it.getInt("set_no") }
    }
    fun best(id: Long) = logs.filter { it.getLong("exercise_id") == id && !it.isNull("load_kg") }.maxOfOrNull { it.getDouble("load_kg") }
    fun recent() = logs.sortedByDescending { it.getString("day") }.map { it.getLong("exercise_id") }.distinct()
        .mapNotNull { id -> exercises.firstOrNull { it.getLong("id") == id } }.take(6)
}

private var restExercise: Long? = null

private fun plain(value: Double) = if (value % 1.0 == 0.0) value.toLong().toString() else value.toString()

private fun TodayAccount.workoutRestKey(id: Long) = "rest:${bodyScope()}:$id"

internal fun Context.workoutRestSeconds(id: Long, kind: String?, prescription: JSONObject? = null): Int {
    val prescribed = prescription?.optInt("rest_s", -1)
    if (prescribed != null && prescribed in 0..900) return prescribed
    val prefs = getSharedPreferences("workout", Context.MODE_PRIVATE)
    val fallback = when (kind) { "strength" -> 120; "plyometric" -> 90; "mobility" -> 45; else -> 60 }
    val legacy = prefs.getInt("rest_$id", fallback).coerceIn(0, 900)
    val owner = todayAccount()?.takeIf { it.id > 0 } ?: return legacy
    return prefs.getInt(owner.workoutRestKey(id), legacy).coerceIn(0, 900)
}

/** A new exercise block, pre-filled from a template or plan item, else from the athlete's last session. */
private fun MainActivity.newExercise(id: Long, fallbackName: String, item: JSONObject? = null,
                                    usePreviousLoad: Boolean = true, gym: GymData? = gymData): LiftExercise {
    val info = gym?.exercises?.firstOrNull { it.getLong("id") == id } ?: offlineExerciseGuide(fallbackName, id)
    val last = gym?.lastSession(id).orEmpty()
    val count = (item?.optInt("sets", 0)?.takeIf { it > 0 } ?: last.size.takeIf { it > 0 } ?: 3).coerceAtMost(50)
    val sets = MutableList(count) { i ->
        val before = last.getOrNull(i) ?: last.lastOrNull()
        val previous = last.getOrNull(i)?.let { if (it.isNull("load_kg")) "× ${it.getInt("reps")}" else "${plain(it.getDouble("load_kg"))} × ${it.getInt("reps")}" }
        val load = item?.takeIf { !it.isNull("load_kg") && it.has("load_kg") }?.getDouble("load_kg")
            ?: before?.takeIf { usePreviousLoad && !it.isNull("load_kg") }?.getDouble("load_kg")
        LiftSet(load?.let(::plain).orEmpty(), (item?.optInt("reps", 0)?.takeIf { it > 0 } ?: before?.getInt("reps"))?.toString().orEmpty(),
            previous = previous)
    }
    val rest = workoutRestSeconds(id, info?.optString("kind"), item)
    val superset = item?.takeIf { it.has("superset") && !it.isNull("superset") }?.getInt("superset")
    return LiftExercise(id, info?.let { catalogueName(it) } ?: fallbackName, rest, superset, gym?.best(id), sets)
}

internal fun MainActivity.workoutStart(startTodayPlan: Boolean = false) {
    val draft = WorkoutDraft.load(this)
    if (draft != null && draft.day != todayLocal()) return resumeWorkout(draft)
    if (draft != null) return workoutActive()
    workoutHome(startTodayPlan)
}

/** The training home with today's plan and templates; the back arrow leaves a running workout to here, keeping the draft. */
internal fun MainActivity.workoutHome(startTodayPlan: Boolean = false) {
    val today = LocalDate.now()
    val owner = todayAccount() ?: return workoutChoices(emptyList(), today)
    val request = DayPlanRequest(owner, today)
    val api = featureApi()
    val language = todayLanguage()
    if (startTodayPlan) {
        return work(getString(R.string.feature_loading), { loadDayPlan(request, language) }, { plan ->
            if (request.current(this)) workoutChoices(emptyList(), today, plan, request, startTodayPlan = true)
            else workoutHome(startTodayPlan = true)
        }, { workoutChoices(emptyList(), today, message = it) })
    }
    work(getString(R.string.feature_loading), {
        val plan = optionalPlanRead { loadDayPlan(request, language) }
        if (plan?.saved == true) return@work Triple(plan, emptyList<JSONObject>(), null)
        val templates = optionalPlanRead { api.array("/api/workout-templates") }.orEmpty()
        val gym = optionalPlanRead {
            GymData(exerciseGuideData(api.array("/api/exercises")), api.array("/api/set-logs?limit=500"))
        }
        Triple(plan, templates, gym)
    }, { (plan, templates, gym) ->
        if (gym != null) gymData = gym
        val current = plan?.takeIf { request.current(this) }
        workoutChoices(templates, today, current, request,
            message = if (current == null) getString(R.string.day_plan_unavailable) else null)
    }, { workoutChoices(emptyList(), today, message = it) })
}

/** A draft left over from an earlier day: ask to finish it or start new instead of silently taking over. */
private fun MainActivity.resumeWorkout(draft: WorkoutDraft) {
    layout(getString(R.string.workout_unfinished_title), "gym")
    text(getString(R.string.workout_unfinished, localDate(draft.day, locale), draft.title), 16)
    button(getString(R.string.workout_resume), primary = true) { workoutActive() }
    button(getString(R.string.workout_start_new), look = ActionTone.TONAL) {
        WorkoutDraft.clear(this)
        timerCommand(TimerService.STOP)
        workoutStart()
    }
}

private fun MainActivity.workoutChoices(templates: List<JSONObject>, today: LocalDate, plan: DayPlan? = null,
                                        request: DayPlanRequest? = null, message: String? = null, startTodayPlan: Boolean = false) {
    val todayPlans = plan?.plans.orEmpty()
    val mode = plan?.mode
    val draft = WorkoutDraft.load(this)
    fun suggestion(selected: JSONObject): WorkoutReflection? {
        if (plan == null || plan.saved || request?.current(this) != true) return null
        return workoutSuggestion(selected.getJSONArray("items").objects(), today, adjusted = mode != null, activeDraft = draft != null)
    }
    fun startPlan(selected: JSONObject, items: List<JSONObject>) {
        if (request?.current(this) != true) return workoutHome(startTodayPlan = true)
        val recent = GymData(gymData?.exercises.orEmpty(), plan?.recentSets.orEmpty())
        beginWorkout(selected.getString("title"), null, selected.getLong("id"), items,
            usePreviousLoad = mode != "lighter", gym = recent,
            lighterSource = if (mode == "lighter") lighterWorkoutSource(today, selected.getLong("id")) else null)
        if (plan?.saved == true) snack(getString(R.string.day_plan_saved))
    }
    if (startTodayPlan && todayPlans.size == 1 && suggestion(todayPlans.single()) == null) {
        val selected = todayPlans.single()
        return startPlan(selected, selected.getJSONArray("items").objects())
    }
    layout(getString(R.string.tab_training), "gym")
    if (message != null) notice(message, caution = true)
    if (plan?.saved == true) notice(getString(R.string.day_plan_saved))
    if (draft != null) button(getString(R.string.workout_resume), primary = true) { workoutStart() }
    if (mode == "rest") notice(getString(R.string.adj_rest_day))
    if (mode == "lighter" && todayPlans.isNotEmpty()) notice(getString(R.string.adj_lighter))
    for (selected in todayPlans) {
        val items = selected.getJSONArray("items").objects()
        suggestion(selected)?.let { source ->
            val owner = requireNotNull(request).owner
            fun current() = request.current(this) && WorkoutDraft.load(this) == null &&
                workoutSuggestion(items, today)?.clientId == source.clientId
            val panel = card()
            text(getString(R.string.adaptive_offer, selected.getString("title"), localDate(source.day, locale)), 16, parent = panel)
            button(getString(R.string.adaptive_review_lighter), parent = panel, look = ActionTone.TONAL) {
                if (current()) adjustmentSheet(null, initialMode = "lighter") { choice ->
                    resolveWorkoutSuggestion(owner, source, today, selected.getLong("id"), choice)
                    workoutHome()
                } else workoutHome()
            }.tag = "adaptive-lighter"
            button(getString(R.string.adaptive_keep), parent = panel, look = ActionTone.TEXT) {
                if (current()) resolveWorkoutSuggestion(owner, source, today, selected.getLong("id"), null)
                workoutHome()
            }.tag = "adaptive-keep"
        }
        startCard(getString(R.string.workout_today_plan, selected.getString("title")), items) {
            startPlan(selected, items)
        }
    }
    if (hasStarterGuidance(movement = true)) button(getString(R.string.cg_my_guidance), look = ActionTone.TONAL) { starterWorkout() }
    val showEmptyPrimary = draft == null && todayPlans.isEmpty() && mode != "rest" && templates.isEmpty()
    button(getString(R.string.workout_empty), primary = showEmptyPrimary, look = if (showEmptyPrimary) null else ActionTone.TONAL) {
        beginWorkout(getString(R.string.workout_default_title), null, null, emptyList())
    }
    if (templates.isNotEmpty()) {
        eyebrow(getString(R.string.workout_templates))
        for (template in templates) {
            val items = template.getJSONArray("items").objects()
            startCard(template.getString("title"), items) { beginWorkout(template.getString("title"), template.getLong("id"), null, items) }
        }
    }
    todayAccount()?.takeIf { it.id > 0 }?.let { owner ->
        val enabled = workoutLearningEnabled()
        val panel = card()
        text(getString(R.string.adaptive_learning_explainer), 14, parent = panel)
        button(getString(if (enabled) R.string.adaptive_pause else R.string.adaptive_enable), parent = panel, look = ActionTone.TEXT) {
            if (owner == todayAccount()) {
                setWorkoutLearning(owner, !enabled)
                workoutHome()
            }
        }.tag = "adaptive-learning"
    }
    workoutStreak(today)
    val more = settingsGroup()
    settingRow("training", getString(R.string.guide_equipment_title), kitTitle(exerciseKit()), more) {
        editExerciseKit { workoutHome() }
    }
    divider(more)
    settingRow("training", getString(R.string.guide_library), kitTitle(exerciseKit()), more) { showExerciseCatalogue() }
    divider(more)
    settingRow("index", getString(R.string.programs_title), getString(R.string.programs_note), more) { programs() }
    askButton(getString(R.string.ask_training_draft))
    toolList(R.string.section_training_more, Tools.training)
    toolList(R.string.section_training_tools, Tools.trainingTools)
}

private fun MainActivity.workoutStreak(today: LocalDate) {
    // The gym streak from the last Today answer, so the week's count sits on the tab where training starts.
    cachedToday()?.first?.optJSONObject("week")?.optJSONObject("consistency")?.optJSONObject("streak")?.let { streak ->
        val panel = card()
        val line = row(panel, center = true)
        line.addView(StreakRing(this, streak.getInt("weeks"), streak.getInt("done"), streak.getInt("target")),
            LinearLayout.LayoutParams(dp(76), dp(76)).apply { marginEnd = dp(16) })
        val words = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        line.addView(words, LinearLayout.LayoutParams(0, -2, 1f))
        text(resources.getQuantityString(R.plurals.workout_streak_weeks, streak.getInt("weeks"), streak.getInt("weeks")), 20,
            getColor(R.color.ink), words).setPadding(0, 0, 0, 0)
        text(weeklyTraining(streak), 13, parent = words).setPadding(0, dp(2), 0, 0)
        streak.optJSONArray("days")?.takeIf { it.length() == 7 }?.let { days ->
            panel.addView(WeekStrip(this, (0 until 7).map { days.getBoolean(it) }, today.dayOfWeek.value - 1),
                LinearLayout.LayoutParams(-1, dp(64)).apply { topMargin = dp(10) })
        }
    }
}

/** A routine card: title and the exercises it holds, a round glowing Start button; the whole card starts it too. */
private fun MainActivity.startCard(title: String, items: List<JSONObject>, start: () -> Unit) {
    val panel = card().apply { isClickable = true; isFocusable = true; setOnClickListener { start() }; pressFeedback()
        foreground = android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(getColor(R.color.accent_pressed)), null,
            shape(getColor(R.color.ink), 16)) }
    val line = row(panel, center = true)
    val words = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    line.addView(words, LinearLayout.LayoutParams(0, -2, 1f))
    text(title, 18, getColor(R.color.ink), words).apply { instrumentType(display = true); setPadding(0, 0, 0, dp(2)) }
    text(resources.getQuantityString(R.plurals.workout_exercises, items.size, items.size), 12, getColor(R.color.accent), words).setPadding(0, 0, 0, dp(4))
    text(items.joinToString(" · ") { it.optString("exercise") }, 13, parent = words)
        .apply { maxLines = 2; ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(0, 0, 0, 0) }
    line.addView(PlayButton(this, getString(R.string.workout_start) + ": " + title, start),
        LinearLayout.LayoutParams(dp(76), dp(76)).apply { marginStart = dp(4) })
    panel.contentDescription = title
}

private fun MainActivity.beginWorkout(title: String, templateId: Long?, planId: Long?, items: List<JSONObject>,
                                      usePreviousLoad: Boolean = true, gym: GymData? = gymData, lighterSource: String? = null) {
    // Never silently overwrite a draft the athlete may have left mid-set, e.g. after backing out to this screen.
    WorkoutDraft.load(this)?.let { return resumeWorkout(it) }
    val draft = WorkoutDraft(UUID.randomUUID().toString(), OffsetDateTime.now(ZoneOffset.UTC).withNano(0).toString(), todayLocal(),
        title, templateId, planId, "", items.map {
            newExercise(it.getLong("exercise_id"), it.optString("exercise"), it, usePreviousLoad, gym)
        }.toMutableList(), lighterSource = lighterSource)
    WorkoutDraft.save(this, draft)
    workoutActive()
}

private fun MainActivity.smallInput(value: String, hint: String, decimal: Boolean, parent: LinearLayout, changed: (String) -> Unit) =
    EditText(this).apply {
        setSingleLine(true) // before inputType: setSingleLine rewrites the input type
        setText(value); this.hint = hint; contentDescription = hint
        inputType = if (decimal) InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL else InputType.TYPE_CLASS_NUMBER
        if (decimal) keyListener = android.text.method.DigitsKeyListener.getInstance("0123456789.,")
        gravity = Gravity.CENTER; textSize = 16f; instrumentType(numeric = true)
        setTextColor(getColor(R.color.ink)); setHintTextColor(getColor(R.color.line))
        setPadding(dp(4), dp(8), dp(4), dp(8)); minHeight = dp(44)
        backgroundTintList = null
        background = shape(getColor(R.color.surface), 10, getColor(R.color.line))
        onChange { changed(value()) }
        parent.addView(this, LinearLayout.LayoutParams(0, -2, 1f).apply { marginStart = dp(6) })
    }

private fun MainActivity.headerCell(value: String, weight: Float, parent: LinearLayout, start: Int = 6) =
    text(value.uppercase(locale), 11, getColor(R.color.muted), parent).apply {
        gravity = Gravity.CENTER; letterSpacing = .08f; maxLines = 1
        layoutParams = LinearLayout.LayoutParams(0, -2, weight).apply { marginStart = dp(start) }
    }

/** The running workout: clock, exercise blocks with set rows, add exercise, notes and Finish. */
internal fun MainActivity.workoutActive(scrollTo: Int = 0, reviewSetId: String? = null) {
    val draft = WorkoutDraft.load(this) ?: return workoutStart()
    val owner = todayAccount()?.takeIf { it.id > 0 }
    fun save() = WorkoutDraft.save(this, draft)
    layout(draft.title, "workout", headline = false)
    val compact = resources.configuration.screenWidthDp < 400 || resources.configuration.fontScale > 1.3f
    // Supersets run across the members of each round before moving to the next round.
    val sequence = buildList {
        var first = 0
        while (first < draft.exercises.size) {
            val last = (first..draft.exercises.lastIndex).first { draft.restsAfter(it) }
            val group = first..last
            for (setIndex in 0 until group.maxOf { draft.exercises[it].sets.size })
                for (index in group) if (setIndex < draft.exercises[index].sets.size) add(index to setIndex)
            first = last + 1
        }
    }
    val rowActions = mutableMapOf<Pair<Int, Int>, (Boolean) -> Boolean>()
    val validateLogged = mutableListOf<() -> Boolean>()
    val library = gymData?.exercises.orEmpty()
    val guides = draft.exercises.map { ex -> library.firstOrNull { it.optLong("id") == ex.id } ?: offlineExerciseGuide(ex.name, ex.id) }
    fun setAt(spot: Pair<Int, Int>) = draft.exercises[spot.first].sets[spot.second]
    val head = card(hero = true)
    val line = row(head, center = true).apply { if (compact) orientation = LinearLayout.VERTICAL }
    text(draft.title, 18, getColor(R.color.on_hero), line).apply {
        instrumentType(display = true); layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
        if (compact) layoutParams = LinearLayout.LayoutParams(-1, -2)
    }
    val clockView = TextView(this).apply {
        textSize = 24f; instrumentType(numeric = true); setTextColor(getColor(R.color.signal))
        line.addView(this, LinearLayout.LayoutParams(-2, -2))
    }
    val status = text("", 13, getColor(R.color.on_hero), head)
    val nextTitle = text("", 18, getColor(R.color.on_hero), head).apply {
        tag = "workout-next-set"
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
    }
    val nextDetails = text("", 14, getColor(R.color.on_hero), head).apply { tag = "workout-next-target" }
    val nextPrevious = text("", 13, getColor(R.color.on_hero), head).apply { tag = "workout-next-previous" }
    var next: Pair<Int, Int>? = null
    var lastQuickTap = -700L
    val logNext = button(getString(R.string.workout_log_next), primary = true, parent = head) {
        val now = SystemClock.uptimeMillis()
        if (now - lastQuickTap >= 700 && next?.let { rowActions[it]?.invoke(false) } == true) lastQuickTap = now
    }.apply { tag = "workout-log-next"; minHeight = dp(48) }
    val countWithCamera = button(getString(R.string.workout_camera_count), parent = head, look = ActionTone.TEXT) {
        val spot = next ?: return@button
        val scope = diaryScope()?.takeIf { athleteId() > 0 } ?: return@button
        val camera = guides[spot.first]?.let(::catalogueCamera)?.takeIf { it.offersWorkoutCount() } ?: return@button
        val set = setAt(spot)
        val target = WorkoutFormTarget(scope, draft.clientId, draft.exercises[spot.first].id, set.clientId, set.reps, camera.id)
        save()
        formExercise(camera, fromWorkout = true, target = target)
    }.apply { tag = "workout-camera-count"; minHeight = dp(48) }
    val finish = button(getString(R.string.workout_finish), parent = head, look = ActionTone.SECONDARY) {
        if (validateLogged.all { it() }) finishWorkout(draft)
    }.apply { tag = "workout-finish"; minHeight = dp(48) }
    val started = OffsetDateTime.parse(draft.startedAt)
    fun updateClock() {
        val value = clock(Duration.between(started, OffsetDateTime.now()).toMillis().coerceAtLeast(0))
        if (clockView.text.toString() != value) clockView.text = value
    }
    fun updateNext() {
        val done = sequence.count { setAt(it).done }
        status.text = getString(R.string.workout_set_progress, done, sequence.size)
        next = sequence.firstOrNull { !setAt(it).done }
        val spot = next
        val title = if (spot == null) {
            getString(if (draft.exercises.isEmpty()) R.string.workout_empty_hint else R.string.workout_all_sets_done)
        } else {
            val ex = draft.exercises[spot.first]
            getString(R.string.workout_next_set, ex.name, spot.second + 1, ex.sets.size)
        }
        if (nextTitle.text.toString() != title) nextTitle.text = title
        val set = spot?.let(::setAt)
        val load = set?.load?.let(::decimal)?.takeIf { it in 0.0..1000.0 }
        val reps = set?.reps?.toIntOrNull()?.takeIf { it in 1..200 }
        nextDetails.visibility = if (set == null) View.GONE else View.VISIBLE
        nextDetails.text = when {
            set == null -> ""
            reps == null -> getString(R.string.workout_enter_reps)
            load == null && set.load.isNotEmpty() -> getString(R.string.workout_load_range)
            load == null -> getString(R.string.workout_next_reps, reps)
            else -> getString(R.string.workout_next_target, reps, kgText(load))
        }
        val before = set?.previous
        nextPrevious.visibility = if (before == null) View.GONE else View.VISIBLE
        nextPrevious.text = before?.let { getString(R.string.workout_prev_target, it) }.orEmpty()
        logNext.visibility = if (set == null) View.GONE else View.VISIBLE
        if (android.os.Build.VERSION.SDK_INT >= 30) logNext.stateDescription = title.takeIf { set != null }
        val camera = spot?.let { guides[it.first]?.let(::catalogueCamera) }
        countWithCamera.visibility = if (camera?.offersWorkoutCount() == true && athleteId() > 0) View.VISIBLE else View.GONE
        finish.isEnabled = done > 0
    }
    updateClock()
    updateNext()
    ticker(clockView) { updateClock() }
    if (sequence.none { setAt(it).done } || draft.beforeFeeling != null) beforeWorkoutReflection(draft, page) { save() }
    var letter = 'A'
    var member = 0
    draft.exercises.forEachIndexed { index, ex ->
        val previousGroup = draft.exercises.getOrNull(index - 1)?.superset
        val supersetTag = if (ex.superset == null) null else {
            if (previousGroup != ex.superset) { if (index > 0 && member > 0) letter++; member = 0 }
            member++
            "$letter$member"
        }
        val block = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(0, dp(18), 0, 0) }
        page.addView(block)
        val title = row(block, center = true)
        if (supersetTag != null) statusChip(supersetTag, R.color.tonal, R.color.accent, title).apply {
            (layoutParams as LinearLayout.LayoutParams).apply { marginStart = 0; marginEnd = dp(8) }
            contentDescription = getString(R.string.workout_superset_tag, supersetTag)
        }
        text(ex.name, 18, parent = title).apply { instrumentType(display = true); layoutParams = LinearLayout.LayoutParams(0, -2, 1f) }
        val restParent = if (compact) block else title
        fun restLabel() = getString(R.string.workout_rest_chip, clock(ex.rest * 1000L))
        fun restDescription() = getString(R.string.workout_rest_edit_named, ex.name, clock(ex.rest * 1000L))
        lateinit var rest: android.widget.Button
        rest = button(restLabel(), parent = restParent, look = ActionTone.TEXT) {
            workoutRestSheet(draft, ex, owner) {
                ex.rest = it
                save()
                rest.text = restLabel()
                rest.contentDescription = restDescription()
            }
        }.apply {
            tag = "workout-rest-edit-$index"
            minHeight = dp(48)
            contentDescription = restDescription()
            textSize = 14f
            layoutParams = LinearLayout.LayoutParams(if (compact) -1 else -2, -2)
        }
        iconButton("more", getString(R.string.workout_remove_exercise), title) {
            confirmSheet(R.string.workout_remove_exercise, R.string.workout_remove_confirm) {
                draft.exercises.removeAt(index)
                if (restExercise == ex.id && TimerState.kind == "rest") timerCommand(TimerService.STOP)
                save()
                workoutActive((page.parent as ScrollView).scrollY)
            }
        }.apply { layoutParams.width = dp(48); layoutParams.height = dp(48) }
        guides[index]?.let { exercise ->
            button(getString(R.string.guide_title), parent = block, look = ActionTone.TEXT) {
                exerciseGuideSheet(exercise, library, exerciseKit(), fromWorkout = true)
            }
        }
        fun inputHead(parent: LinearLayout) {
            headerCell(getString(R.string.unit_kg), 1f, parent).maxLines = 2
            headerCell(getString(R.string.workout_reps), 1f, parent).maxLines = 2
            headerCell(getString(R.string.workout_rpe), .85f, parent).maxLines = 2
        }
        if (!compact) {
            val columns = row(block).apply { setPadding(0, dp(6), 0, 0) }
            headerCell(getString(R.string.workout_set), .55f, columns, 0)
            headerCell(getString(R.string.workout_previous), 1.35f, columns)
            inputHead(columns)
            columns.addView(View(this), LinearLayout.LayoutParams(dp(48), 0).apply { marginStart = dp(6) })
        }
        ex.sets.forEachIndexed { setIndex, set ->
            if (set.clientId == reviewSetId) text(getString(R.string.workout_camera_review_reps), 14, parent = block)
            val setRow = row(block, top = 6, center = true)
            val identity = if (!compact) setRow else {
                setRow.orientation = LinearLayout.VERTICAL
                row(setRow, center = true)
            }
            fun paint() { setRow.background = if (set.done) shape(getColor(R.color.tonal), 10) else null }
            text(if (compact) getString(R.string.workout_set_number, setIndex + 1) else "${setIndex + 1}", 15,
                getColor(R.color.ink), identity).apply {
                instrumentType(numeric = true); gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(0, -2, if (compact) 1f else .55f)
            }
            text(set.previous?.let { if (compact) getString(R.string.workout_prev_target, it) else it } ?: "—", 13,
                getColor(R.color.muted), identity).apply {
                instrumentType(numeric = true); gravity = Gravity.CENTER; maxLines = if (compact) 3 else 1
                ellipsize = android.text.TextUtils.TruncateAt.END
                layoutParams = LinearLayout.LayoutParams(0, -2, 1.35f).apply { marginStart = dp(6) }
            }
            val inputs = if (!compact) setRow else {
                inputHead(row(setRow))
                row(setRow)
            }
            val load = smallInput(set.load, getString(R.string.unit_kg), true, inputs) {
                set.load = it; save(); updateNext()
            }.apply { tag = "workout-load-$index-$setIndex"; minHeight = dp(48) }
            val reps = smallInput(set.reps, getString(R.string.workout_reps), false, inputs) {
                set.reps = it; save(); updateNext()
            }.apply { tag = "workout-reps-$index-$setIndex"; minHeight = dp(48) }
            val effort = smallInput(set.rpe, getString(R.string.workout_rpe), true, inputs) { set.rpe = it; save() }.apply {
                tag = "workout-effort-$index-$setIndex"; minHeight = dp(48)
                layoutParams = LinearLayout.LayoutParams(0, -2, .85f).apply { marginStart = dp(6) }
            }
            val tick = object : android.widget.ImageButton(this) {
                var announceSelection = false

                override fun sendAccessibilityEvent(eventType: Int) {
                    // A header action also updates this row. A selection event here can move TalkBack to Undo.
                    if (eventType != AccessibilityEvent.TYPE_VIEW_SELECTED || announceSelection) {
                        super.sendAccessibilityEvent(eventType)
                    }
                }
            }.apply {
                tag = "workout-set-$index-$setIndex"
                scaleType = android.widget.ImageView.ScaleType.CENTER
                pressFeedback()
            }
            fun paintTick(fromRowButton: Boolean = false) {
                tick.setImageDrawable(lineIcon("check", getColor(if (set.done) R.color.on_action else R.color.muted)))
                tick.background = shape(getColor(if (set.done) R.color.signal else R.color.hover), 10)
                tick.contentDescription = getString(if (set.done) R.string.workout_undo_set_named else R.string.workout_log_set_named,
                    setIndex + 1, ex.name)
                tick.announceSelection = fromRowButton
                tick.isSelected = set.done
                tick.announceSelection = false
            }
            fun valid(): Boolean {
                val ordinal = (setIndex + 1).toString()
                if (setBody(draft.day, ex.id, null, listOf(ordinal, set.reps, set.load, set.rpe)) != null) return true
                val field = when {
                    setBody(draft.day, ex.id, null, listOf(ordinal, set.reps, "", "")) == null -> reps to R.string.workout_reps_range
                    setBody(draft.day, ex.id, null, listOf(ordinal, "1", set.load, "")) == null -> load to R.string.workout_load_range
                    else -> effort to R.string.workout_effort_range
                }
                field.first.apply {
                    error = getString(field.second)
                    requestFocus()
                    requestRectangleOnScreen(android.graphics.Rect(0, 0, width, height))
                }
                return false
            }
            validateLogged += { !set.done || valid() }
            var lastTap = -700L
            fun toggle(allowUndo: Boolean): Boolean {
                val now = SystemClock.uptimeMillis()
                if (now - lastTap < 700 || (set.done && !allowUndo) || (!set.done && !valid())) return false
                lastTap = now
                set.done = !set.done
                save(); paintTick(fromRowButton = allowUndo); paint(); updateNext()
                if (set.done && draft.restsAfter(index, setIndex)) startRest(ex)
                return true
            }
            rowActions[index to setIndex] = ::toggle
            tick.setOnClickListener { toggle(true) }
            identity.addView(tick, LinearLayout.LayoutParams(dp(48), dp(48)).apply { marginStart = dp(6) })
            paintTick()
            paint()
            if (set.clientId == reviewSetId) reps.post {
                reps.requestFocus()
                setRow.requestRectangleOnScreen(android.graphics.Rect(0, 0, setRow.width, setRow.height), true)
            }
        }
        val actions = row(block)
        fun rerender() { save(); workoutActive((page.parent as ScrollView).scrollY) }
        button(getString(R.string.workout_add_set), parent = actions, look = ActionTone.TEXT) {
            if (ex.sets.size >= 50) return@button snack(getString(R.string.workout_set_limit))
            val last = ex.sets.lastOrNull()
            ex.sets += LiftSet(last?.load.orEmpty(), last?.reps.orEmpty())
            rerender()
        }.layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
        if (index < draft.exercises.lastIndex) button(getString(if (ex.superset != null && ex.superset == draft.exercises[index + 1].superset)
                R.string.workout_unlink else R.string.workout_link), parent = actions, look = ActionTone.TEXT) {
            val next = draft.exercises[index + 1]
            if (ex.superset != null && ex.superset == next.superset) next.superset = null
            else { val group = ex.superset ?: ((draft.exercises.mapNotNull { it.superset }.maxOrNull() ?: 0) + 1); ex.superset = group; next.superset = group }
            if (draft.exercises.none { it !== ex && it.superset == ex.superset }) ex.superset = null
            rerender()
        }.layoutParams = LinearLayout.LayoutParams(0, -2, 1.3f)
    }
    button(getString(R.string.workout_add_exercise), look = ActionTone.TONAL) { exercisePicker() }.apply {
        compoundDrawablePadding = dp(8)
        setCompoundDrawablesRelativeWithIntrinsicBounds(lineIcon("plus", green), null, null, null)
        (layoutParams as LinearLayout.LayoutParams).topMargin = dp(20)
    }
    val notes = field(getString(R.string.workout_notes), draft.notes)
    notes.setSingleLine(false); notes.maxLines = 4
    notes.onChange { draft.notes = notes.value().take(1000); save() }
    button(getString(R.string.workout_discard), look = ActionTone.TEXT) {
        confirmSheet(R.string.workout_discard, R.string.workout_discard_confirm) {
            WorkoutDraft.clear(this)
            timerCommand(TimerService.STOP)
            workoutStart()
        }
    }
    restBar()
    if (scrollTo > 0) page.post { (page.parent as ScrollView).scrollTo(0, scrollTo) }
}

private fun MainActivity.workoutRestSheet(draft: WorkoutDraft, exercise: LiftExercise, owner: TodayAccount?, applyRest: (Int) -> Unit) {
    val host = page
    var remember = false
    lateinit var seconds: EditText
    bottomSheet(getString(R.string.workout_rest_edit), footer = { dialog, actions ->
        button(getString(R.string.workout_rest_save), primary = true, parent = actions) {
            val value = seconds.value().toIntOrNull()
            if (value == null || value !in 0..900) {
                seconds.error = getString(R.string.workout_rest_range)
                seconds.requestFocus()
                return@button
            }
            if (page === host && owner != null && owner == todayAccount() && WorkoutDraft.load(this)?.clientId == draft.clientId) {
                applyRest(value)
                if (remember) getSharedPreferences("workout", Context.MODE_PRIVATE)
                    .edit().putInt(owner.workoutRestKey(exercise.id), value).apply()
            }
            dialog.dismiss()
        }
    }) { dialog, panel ->
        text(exercise.name, 16, parent = panel)
        text(getString(R.string.workout_rest_next_sets), 14, parent = panel)
        seconds = field(getString(R.string.workout_rest_seconds), exercise.rest.toString(), InputType.TYPE_CLASS_NUMBER, panel)
        if (owner != null) {
            panel.addView(android.widget.CheckBox(this).apply {
                text = getString(R.string.workout_rest_remember)
                setTextColor(getColor(R.color.ink))
                minHeight = dp(48)
                setOnCheckedChangeListener { _, checked -> remember = checked }
            }, LinearLayout.LayoutParams(-1, -2))
            text(getString(R.string.workout_rest_prescribed), 13, parent = panel)
        }
        if (!getSystemService(NotificationManager::class.java).areNotificationsEnabled()) {
            button(getString(R.string.workout_rest_enable_notifications), parent = panel, look = ActionTone.TEXT) {
                dialog.dismiss()
                startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
            }
        }
    }
}

private fun MainActivity.startRest(ex: LiftExercise) {
    // Logging a set during an EMOM or Tabata must not replace that timer with a rest.
    if (TimerState.running && TimerState.kind != "rest") return
    if (ex.rest == 0) {
        if (TimerState.kind == "rest") timerCommand(TimerService.STOP)
        return
    }
    restExercise = ex.id
    startTimer("rest", listOf(getString(R.string.rest_title)), listOf(getString(R.string.rest_next, ex.name)),
        intArrayOf(ex.rest), booleanArrayOf(false))
}

/** The rest timer docked under the page: large countdown, −15 s, +15 s and Skip. Hidden when no rest runs. */
private fun MainActivity.restBar() {
    val shell = (page.parent as ScrollView).parent as LinearLayout
    val compact = resources.configuration.screenWidthDp < 360 || resources.configuration.fontScale > 1.3f
    val bar = LinearLayout(this).apply {
        orientation = if (compact) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = raisedSurface(hero = true).apply { cornerRadius = 0f }
        setPadding(dp(18), dp(10), dp(18), dp(10))
        visibility = View.GONE
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_NONE
    }
    shell.addView(bar, LinearLayout.LayoutParams(-1, -2))
    val label = LinearLayout(this).apply {
        orientation = if (compact) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
        gravity = Gravity.CENTER_VERTICAL
    }
    bar.addView(label, if (compact) LinearLayout.LayoutParams(-1, -2) else LinearLayout.LayoutParams(0, -2, 1f))
    text(getString(R.string.rest_title).uppercase(locale), 12, getColor(R.color.on_hero), label).apply {
        letterSpacing = .14f; setPadding(0, 0, if (compact) dp(8) else 0, 0)
        if (compact) layoutParams.width = LinearLayout.LayoutParams.WRAP_CONTENT
    }
    val countdown = TextView(this).apply {
        textSize = if (compact) 20f else 32f
        tag = "workout-rest-countdown"
        instrumentType(numeric = true); setTextColor(getColor(R.color.signal))
        label.addView(this)
    }
    val controls = if (compact) row(bar, center = true) else bar
    fun key(label: String, description: Int, action: () -> Unit) = styleButton(android.widget.Button(this), false, ActionTone.SECONDARY).apply {
        text = label; contentDescription = getString(description); textSize = 15f
        minHeight = dp(48); minWidth = dp(48); minimumWidth = dp(48)
        setPadding(dp(8), dp(6), dp(8), dp(6))
        background = shape(getColor(R.color.hero_top), 10, getColor(R.color.on_hero)); setTextColor(getColor(R.color.on_hero))
        setOnClickListener { action() }
        controls.addView(this, LinearLayout.LayoutParams(if (compact) 0 else -2, -2, if (compact) 1f else 0f)
            .apply { marginStart = dp(6) })
    }
    key("−15", R.string.rest_minus) { timerCommand(TimerService.ADJUST, -15) }
    key("+15", R.string.rest_plus) { timerCommand(TimerService.ADJUST, 15) }.tag = "workout-rest-more"
    key(getString(R.string.rest_skip), R.string.rest_skip) { timerCommand(TimerService.SKIP) }
    ticker(countdown) {
        val resting = TimerState.running && TimerState.kind == "rest"
        bar.visibility = if (resting) View.VISIBLE else View.GONE
        if (resting) countdown.text = clock(TimerState.remainingMs(SystemClock.elapsedRealtime()))
    }
}

/** The finish summary: duration, sets, volume and records hit, then the workout and its sets go through the queue. */
private fun MainActivity.finishWorkout(draft: WorkoutDraft) {
    val sets = draft.exercises.flatMap { ex ->
        ex.sets.mapIndexedNotNull { setIndex, set ->
            if (!set.done) return@mapIndexedNotNull null
            val body = setBody(draft.day, ex.id, draft.planId, listOf("${setIndex + 1}", set.reps, set.load, set.rpe))
                ?: return snack(getString(R.string.workout_set_invalid))
            body.put("workout_client_id", draft.clientId).put("client_id", set.clientId)
        }
    }
    if (sets.isEmpty()) return snack(getString(R.string.workout_nothing_done))
    val started = OffsetDateTime.parse(draft.startedAt)
    val ended = maxOf(OffsetDateTime.now(ZoneOffset.UTC).withNano(0), started)
    if (ended > started.plusHours(24)) {
        // Both the workout's UTC start date and its sets' local log day must fit the server's 30-day window.
        val earliest = ended.toLocalDate().minusDays(30)
        if (started.withOffsetSameInstant(ZoneOffset.UTC).toLocalDate() < earliest || LocalDate.parse(draft.day) < earliest) {
            return snack(getString(R.string.workout_recovery_expired))
        }
        bottomSheet(getString(R.string.workout_unfinished_title), footer = { dialog, actions ->
            button(getString(R.string.workout_save_without_duration), primary = true, parent = actions) {
                dialog.dismiss()
                saveWorkoutResult(draft, sets, ended = null)
            }
            button(getString(R.string.workout_keep_reviewing), parent = actions, look = ActionTone.TEXT) { dialog.dismiss() }
        }) { _, panel -> text(getString(R.string.workout_duration_limit), 16, parent = panel) }
        return
    }
    saveWorkoutResult(draft, sets, ended)
}

private fun MainActivity.saveWorkoutResult(draft: WorkoutDraft, sets: List<JSONObject>, ended: OffsetDateTime?) {
    WorkoutDraft.save(this, draft)
    val body = JSONObject().put("started_at", draft.startedAt).put("ended_at", ended?.toString() ?: JSONObject.NULL).put("title", draft.title)
        .put("template_id", draft.templateId ?: JSONObject.NULL).put("notes", draft.notes)
    if (TimerState.kind == "rest") timerCommand(TimerService.STOP)
    saveFeature(FeatureWrite.WORKOUT, body, day = draft.day, clientId = draft.clientId,
        more = sets.map { FeatureWrite.SET to it }) { status, message ->
        if (status == R.string.feature_saved || status == R.string.saved_pending) {
            WorkoutDraft.clear(this)
            workoutSummary(draft, ended?.let { Duration.between(OffsetDateTime.parse(draft.startedAt), it).toMillis() }, message)
        } else { workoutActive(); snack(message) }
    }
}

private fun MainActivity.workoutSummary(draft: WorkoutDraft, durationMs: Long?, message: String) {
    layout(getString(R.string.workout_done_title), "workout_summary")
    val done = draft.exercises.map { ex -> ex to ex.sets.filter { it.done } }.filter { it.second.isNotEmpty() }
    fun load(set: LiftSet) = decimal(set.load)
    val volume = done.sumOf { (_, sets) -> sets.sumOf { (load(it) ?: 0.0) * (it.reps.toIntOrNull() ?: 0) } }
    val records = done.count { (ex, sets) -> ex.best != null && (sets.mapNotNull(::load).maxOrNull() ?: 0.0) > ex.best }
    val hero = card(hero = true)
    text(draft.title, 14, getColor(R.color.on_hero), hero)
    if (durationMs == null) {
        text(getString(R.string.workout_duration_unknown), 18, getColor(R.color.on_hero), hero)
    } else {
        hero.addView(Measurement(this).apply {
            text = clock(durationMs); textSize = 56f; setTextColor(getColor(R.color.signal)); instrumentType(numeric = true)
            contentDescription = getString(R.string.workout_duration) + " " + clock(durationMs)
        })
        text(getString(R.string.workout_duration), 13, getColor(R.color.on_hero), hero)
    }
    afterWorkoutReflection(draft, page)
    statGrid(listOf(Triple(getString(R.string.workout_sets_done), done.sumOf { it.second.size }.toString(), ""),
        Triple(getString(R.string.workout_volume), metricNumber(volume, "load_kg", locale), getString(R.string.unit_kg)),
        Triple(getString(R.string.workout_records), records.toString(), ""),
        Triple(getString(R.string.workout_exercise_count), done.size.toString(), "")))
    if (records > 0) text(getString(R.string.workout_records_note), 13)
    val list = settingsGroup()
    done.forEachIndexed { index, (ex, sets) ->
        if (index > 0) divider(list, inset = false)
        val top = sets.maxByOrNull { load(it) ?: 0.0 }!!
        val best = if (load(top) == null) "${sets.size} × ${top.reps}" else "${sets.size} × ${top.reps} · ${kgText(load(top)!!)}"
        valueRow(ex.name, best, list).apply { setPadding(dp(16), dp(10), dp(16), dp(10)) }
    }
    notice(message, caution = message != getString(R.string.feature_saved))
    button(getString(R.string.workout_save_template), look = ActionTone.TONAL) {
        val items = JSONArray(done.map { (ex, sets) ->
            JSONObject().put("exercise_id", ex.id).put("sets", sets.size).put("reps", sets.last().reps.toInt())
                .put("load_kg", sets.mapNotNull(::load).maxOrNull() ?: JSONObject.NULL).put("rest_s", ex.rest)
                .put("superset", ex.superset ?: JSONObject.NULL)
        })
        val api = featureApi()
        work(getString(R.string.feature_saving), { api.post("/api/workout-templates", JSONObject().put("title", draft.title).put("items", items)) },
            { workoutStart(); snack(getString(R.string.workout_template_saved)) }, { workoutSummary(draft, durationMs, it) })
    }
    button(getString(R.string.workout_close), primary = true) { workoutStart() }
}

internal fun MainActivity.exercisePicker(query: String = "") {
    showExerciseCatalogue(query) { exercise ->
        val draft = WorkoutDraft.load(this) ?: return@showExerciseCatalogue workoutStart()
        draft.exercises += newExercise(exercise.getLong("id"), catalogueName(exercise))
        WorkoutDraft.save(this, draft)
        workoutActive(Int.MAX_VALUE / 2)
    }
}

/** Ready-made programs (SPEC 10.8); adopting one adds ordinary templates, shown on the start screen. */
internal fun MainActivity.programs(message: String? = null) {
    work(getString(R.string.feature_loading), { featureApi().array("/api/programs") }, { list ->
        layout(getString(R.string.programs_title), "programs")
        if (message != null) notice(message)
        val bg = locale.language == "bg"
        for (program in list) {
            text(program.getString(if (bg) "title_bg" else "title_en"), 20).apply {
                instrumentType(display = true); setPadding(0, dp(20), 0, 0)
                if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
            }
            text(program.getString(if (bg) "note_bg" else "note_en"), 13)
            for (day in program.getJSONArray("days").objects()) {
                val items = day.getJSONArray("items").objects()
                text(day.optString(if (bg) "name" else "name_en", day.getString("name")), 14, getColor(R.color.muted)).setPadding(0, dp(8), 0, 0)
                for (item in items) {
                    val dose = if (item.optBoolean("hold")) getString(R.string.programs_hold, item.getInt("sets")) else "${item.getInt("sets")}×${item.getInt("reps")}"
                    val line = text("${item.optString(if (bg) "exercise" else "exercise_en", item.getString("exercise"))}  $dose", 15)
                    // Underlined lines open the exercise guide.
                    catalogueExercise(item.getString("exercise"))?.let { exercise ->
                        line.paintFlags = line.paintFlags or android.graphics.Paint.UNDERLINE_TEXT_FLAG
                        line.minHeight = dp(48)
                        line.setOnClickListener { exerciseGuideSheet(exercise, gymData?.exercises ?: offlineExerciseLibrary(), exerciseKit()) }
                    }
                }
            }
            button(getString(R.string.programs_adopt)) {
                work(getString(R.string.feature_saving), { featureApi().post("/api/programs/${program.getString("key")}/adopt", JSONObject()) }, { result ->
                    val created = result.optJSONArray("created")?.length() ?: 0
                    programs(if (created == 0) getString(R.string.programs_already) else resources.getQuantityString(R.plurals.programs_added, created, created))
                }, { programs(it) })
            }
        }
        button(getString(R.string.programs_start), primary = true) { workoutStart() }
    }, { workoutStart() })
}
