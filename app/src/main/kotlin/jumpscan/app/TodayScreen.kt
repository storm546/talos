package jumpscan.app

import android.content.Context
import android.content.SharedPreferences
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import org.json.JSONObject
import java.io.IOException
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter

// Today: the home screen (SPEC 10.2). One request to /api/me/today fills every card; the last good answer is cached
// on the phone with its time, so the screen works signed out and offline. Card order and hidden cards stay on the phone.

/** Today’s configurable readings. The main action and shortcuts sit outside the card layout. */
internal val TODAY_CARDS = listOf("readiness", "plan", "checkin", "sleep", "nutrition", "training", "weight", "steps", "body", "form",
    "week", "records", "next_session", "messages")
/** Server events that change a Today card; the whole aggregate is reloaded and only changed cards are redrawn. */
internal val TODAY_EVENTS = setOf("checkin", "jump", "form", "comment", "record", "measurement", "adjustment")

private fun Context.todayPrefs() = getSharedPreferences("today", Context.MODE_PRIVATE)

private fun TodayAccount.layoutKey(key: String) = "layout:$id:$server:$key"
private fun Context.todayLayoutOwner() = todayAccount()?.takeIf { it.id > 0 }

private fun Context.todayLayoutValue(key: String, owner: TodayAccount?) =
    owner?.let { todayPrefs().getString(it.layoutKey(key), null) }.orEmpty()

private fun Context.todayOrder(owner: TodayAccount?) =
    (todayLayoutValue("order", owner).split(',').filter { it in TODAY_CARDS } + TODAY_CARDS).distinct()

internal fun Context.todayOrder() = todayOrder(todayLayoutOwner())

private fun Context.hiddenCards(owner: TodayAccount?) =
    todayLayoutValue("hidden", owner).split(',').filter { it in TODAY_CARDS }.toSet()

internal fun Context.hiddenCards() = hiddenCards(todayLayoutOwner())

private fun Context.saveTodayLayout(owner: TodayAccount, order: List<String>, hidden: Set<String>) {
    if (owner != todayLayoutOwner()) return
    todayPrefs().edit().putString(owner.layoutKey("order"), order.joinToString(","))
        .putString(owner.layoutKey("hidden"), hidden.joinToString(",")).apply()
    TodayWidget.refresh(this)
}

private fun fixedTodayCards(figure: Boolean) = if (figure) listOf("readiness", "training", "nutrition", "steps", "week")
    else listOf("readiness", "nutrition", "training")

internal fun todayDrawOrder(keys: List<String>, figure: Boolean, weekFirst: Boolean = false): List<String> {
    val fixed = fixedTodayCards(figure)
    val ordered = fixed.filter { it in keys } + keys.filterNot { it in fixed }
    return if (weekFirst && "week" in keys) listOf("week") + ordered.filterNot { it == "week" } else ordered
}

private fun Context.weekPinned(owner: TodayAccount?) = owner != null && todayPrefs().getBoolean(owner.layoutKey("weekFirst"), false)

private fun Context.pinWeek(owner: TodayAccount, pin: Boolean) {
    if (owner == todayLayoutOwner()) todayPrefs().edit().putBoolean(owner.layoutKey("weekFirst"), pin).apply()
}

internal fun Context.weekPinEvidence(day: LocalDate): Int {
    val hidden = hiddenCards()
    val keys = todayDrawOrder(todayOrder(), figureStyle() != "off", weekPinned(todayLayoutOwner())).filterNot { it in hidden }
    if (!workoutLearningEnabled() || "week" !in keys || keys.first() == "week") return 0
    val first = day.minusDays(6)
    return workoutReflections().mapNotNull { runCatching { LocalDate.parse(it.day) }.getOrNull() }
        .filter { it in first..day }.distinct().size.takeIf { it >= 3 } ?: 0
}

private fun Context.movableTodayCards(keys: List<String>) = keys.filterNot { it in fixedTodayCards(figureStyle() != "off") }

/** Move a row within the configurable group. Fixed and hidden cards keep their places. */
internal fun Context.moveCard(key: String, by: Int) {
    val owner = todayLayoutOwner() ?: return
    val order = todayOrder(owner).toMutableList()
    val hidden = hiddenCards(owner)
    val visible = movableTodayCards(order.filterNot { it in hidden })
    val index = visible.indexOf(key)
    if (index < 0 || by !in listOf(-1, 1)) return
    val neighbour = visible.getOrNull(index + by) ?: return
    val (a, b) = order.indexOf(key) to order.indexOf(neighbour)
    order[a] = neighbour; order[b] = key
    saveTodayLayout(owner, order, hidden)
}

internal fun Context.hideCard(key: String, hidden: Boolean) {
    if (key !in TODAY_CARDS) return
    val owner = todayLayoutOwner() ?: return
    val cards = hiddenCards(owner)
    val next = if (hidden) cards + key else cards - key
    saveTodayLayout(owner, todayOrder(owner), next)
}

internal data class TodayAccount(val id: Long, val server: String, val token: String)

internal fun Context.todayAccount(): TodayAccount? {
    val account = getSharedPreferences("account", Context.MODE_PRIVATE).all
    val token = (account["token"] as? String)?.takeIf { it.isNotEmpty() } ?: return null
    val server = (account["server"] as? String)?.takeIf { it.isNotEmpty() } ?: return null
    return TodayAccount(account["user_id"] as? Long ?: 0, server, token)
}

internal fun Context.todayLanguage() = if (resources.configuration.locales[0].language == "bg") "bg" else "en"

/** Reuse the last answer only for the same account, local day and language. */
internal fun Context.cachedToday(): Pair<JSONObject, Long>? = synchronized(todayCacheLock) {
    val account = todayAccount()?.takeIf { it.id > 0 } ?: return@synchronized null
    val prefs = todayPrefs()
    if (prefs.getLong("user", -1) != account.id || prefs.getString("server", null) != account.server) return@synchronized null
    val body = prefs.getString("scoped_body", null) ?: return@synchronized null
    runCatching {
        val data = JSONObject(body)
        val language = prefs.getString("language", null) ?: data.optString("language")
        val savedAt = prefs.getLong("at", 0)
        if (savedAt > 0 && data.optString("day") == todayLocal() && language == todayLanguage() &&
            data.optString("language", language) == language) data to savedAt else null
    }.getOrNull()
}

private val todayCacheLock = Any()
private val todayRevisions = mutableMapOf<Pair<String, Long>, Long>()

internal fun todayRevision(owner: TodayAccount?) = synchronized(todayCacheLock) {
    owner?.let { todayRevisions[it.server to it.id] } ?: 0L
}

private fun SharedPreferences.removeBriefings(server: String, ownerId: Long): SharedPreferences.Editor {
    val key = Regex(Regex.escape("$server-$ownerId-") + """\d{4}-\d{2}-\d{2}-(en|bg)""")
    return edit().also { editor -> all.keys.filter(key::matches).forEach { editor.remove(it) } }
}

internal fun Context.invalidateErasedToday(server: String, ownerId: Long) {
    synchronized(todayCacheLock) {
        val scope = server to ownerId
        todayRevisions[scope] = (todayRevisions[scope] ?: 0L) + 1
        val today = todayPrefs()
        val edit = today.edit()
        if (today.getString("server", null) == server && today.getLong("user", -1) == ownerId) {
            edit.remove("body").remove("scoped_body").remove("at").remove("user").remove("server").remove("language")
        }
        val briefing = getSharedPreferences("briefing", Context.MODE_PRIVATE)
        val briefingEdit = briefing.removeBriefings(server, ownerId)
        // Run both commits even on retry: a failed disk write can already be visible in memory.
        val todaySaved = edit.commit()
        val briefingSaved = briefingEdit.commit()
        val planSaved = eraseDayPlan(server, ownerId)
        if (!todaySaved || !briefingSaved || !planSaved) throw IOException("Could not erase the cached Today data")
    }
    TodayWidget.refresh(this)
}

internal fun Context.clearTodayCache() = synchronized(todayCacheLock) {
    todayPrefs().edit().remove("body").remove("scoped_body").remove("at").remove("user").remove("server").remove("language").apply()
}

internal fun Context.saveToday(body: JSONObject, account: TodayAccount? = todayAccount(), revision: Long = todayRevision(account),
                               day: String = todayLocal(), language: String = todayLanguage()): Boolean {
    synchronized(todayCacheLock) {
        if (account == null || account.id <= 0 || account != todayAccount() || revision != todayRevision(account)) return false
        if (day != todayLocal() || language != todayLanguage() || body.optString("day") != day ||
            body.optString("language", language) != language) return false
        reconcileDayPlan(account, LocalDate.parse(day), body, cachedToday()?.first)
        todayPrefs().edit().remove("body").putString("scoped_body", body.toString())
            .putLong("at", System.currentTimeMillis()).putLong("user", account.id).putString("server", account.server)
            .putString("language", language).apply()
    }
    TodayWidget.refresh(this)
    return true
}

private fun MainActivity.stamp(state: String) = localDate(todayLocal(), locale) + "  ·  " + state

private fun clockOf(at: Long) = java.time.Instant.ofEpochMilli(at).atZone(java.time.ZoneId.systemDefault())
    .format(DateTimeFormatter.ofPattern("HH:mm"))

internal fun MainActivity.home(message: String? = null) {
    healthSteps = null
    val signedIn = token().isNotEmpty()
    val simple = starterProfile().enabled
    val owner = todayLayoutOwner()
    layout(getString(R.string.ui_today), "home", headline = false, menu = if (!signedIn || simple) null else { anchor ->
        android.widget.PopupMenu(this, anchor).apply {
            menu.add(R.string.today_refresh).setOnMenuItemClickListener { pullRefresh(); true }
            menu.add(R.string.everyday_personal_home).setOnMenuItemClickListener {
                starterStore().edit().putBoolean("enabled", true).apply()
                home()
                true
            }
            if (owner != null) menu.add(R.string.today_arrange_all).setOnMenuItemClickListener { arrangeAll(owner); true }
        }.show()
    })
    val day = todayLocal()
    page.tag = day
    val hour = LocalTime.now().hour
    val greeting = getString(when { hour < 12 -> R.string.today_morning; hour < 18 -> R.string.today_afternoon; else -> R.string.today_evening })
    val name = getSharedPreferences("account", Context.MODE_PRIVATE).getString("name", "").orEmpty().substringBefore(' ')
    val compact = signedIn && !simple
    text(if (signedIn && name.isNotEmpty()) getString(R.string.today_greeting_named, greeting, name) else greeting,
        if (compact) 14 else 22).apply {
        instrumentType(display = !compact); setPadding(0, dp(10), 0, 0)
        if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
    }
    text(localDate(day, locale), 12).apply { tag = "today-status"; instrumentType(numeric = true); setPadding(0, dp(2), 0, 0) }
    if (message != null) notice(message, caution = true)
    if (!signedIn || simple) {
        val intentionsEnabled = "eating_disorder" !in selectedStarterConditions()
        val choice = if (intentionsEnabled) starterStore().everydayChoice(LocalDate.now())?.action else null
        val updateSuggestion = if (intentionsEnabled) everydayToday(page) else null
        val pin = if (signedIn) null else pinnedGuestPractice()
        val availablePin = pin?.takeIf { it.available(this) }
        fun movement() {
            when {
                availablePin != null -> guestPracticeCard(availablePin, page)
                choice != null && activeStarterWorkout() == null -> {
                    button(getString(R.string.everyday_movement_options), look = ActionTone.TEXT) {
                        starterWorkout()
                    }.tag = "starter-workout-open"
                }
                else -> starterWorkoutCard(page)
            }
            if (!signedIn && availablePin == null) guestPracticeControl(pin)
        }
        when (choice) {
            null -> {
                movement()
                starterFoodCard()
                personalWellbeingCard(page, updateSuggestion)
            }
            EverydayAction.MEAL -> {
                starterFoodCard()
                personalWellbeingCard(page, updateSuggestion)
                movement()
            }
            else -> {
                personalWellbeingCard(page, updateSuggestion)
                starterFoodCard()
                movement()
            }
        }
        if (!simple) phoneTools(showYoga = availablePin?.yoga == null)
        else if (availablePin?.yoga == null) button(getString(R.string.yoga_title), look = ActionTone.TONAL) {
            yogaHome()
        }.tag = "today-yoga"
        button(getString(R.string.guide_equipment_title), look = ActionTone.TEXT) {
            editExerciseKit { home() }
        }.tag = "everyday-equipment"
        healthSourceControls(page)
        if (!setupDone()) setupCard(page)
        else button(getString(R.string.starter_choices), look = ActionTone.TEXT) { gettingStarted() }
        if (!signedIn) button(getString(R.string.everyday_club_signin), look = ActionTone.TEXT) { login() }
        else button(getString(R.string.everyday_club_home), look = ActionTone.TEXT) {
            starterStore().edit().putBoolean("enabled", false).apply()
            home()
        }.tag = "everyday-club-home"
        return
    }
    val cards = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; tag = "today-cards" }
    page.addView(cards)
    if (hiddenCards().isEmpty() && !nutritionTargetsHidden()) briefingCard(cards)
    val cached = cachedToday()
    drawToday(cards, cached?.first)
    if (!setupDone()) setupCard(page)
    val hidden = if (owner == null) emptyList() else todayDrawOrder(todayOrder(), figureStyle() != "off").filter { it in hiddenCards() }
    if (hidden.isNotEmpty()) {
        eyebrow(getString(R.string.today_hidden))
        val group = settingsGroup()
        hidden.forEachIndexed { index, key ->
            if (index > 0) divider(group)
            settingRow(cardIcon(key), getString(cardTitle(key)), getString(R.string.today_show), group) {
                if (owner == todayLayoutOwner()) { hideCard(key, false); home() }
            }
        }
    }
    if (resumed) healthToday(cards)
    pendingControls()
    refreshToday()
    // Pull down at the top of the page to reload; the system overscroll stretch is the visual, the status line the answer.
    val scroll = page.parent as android.widget.ScrollView
    var lastY = Float.NaN
    var pulled = 0f
    scroll.setOnTouchListener { _, event ->
        when (event.actionMasked) {
            android.view.MotionEvent.ACTION_MOVE -> {
                pulled = if (!lastY.isNaN() && scroll.scrollY == 0) pulled + event.rawY - lastY else 0f
                lastY = event.rawY
                if (pulled > dp(96)) { pulled = Float.NEGATIVE_INFINITY; pullRefresh() }
            }
            android.view.MotionEvent.ACTION_UP, android.view.MotionEvent.ACTION_CANCEL -> { lastY = Float.NaN; pulled = 0f }
        }
        false
    }
}

/** A paused Today screen can miss the date-change broadcast. */
internal fun MainActivity.refreshTodayAfterDateChange(): Boolean {
    val shownDay = page.tag as? String ?: return false
    if (shownDay == todayLocal() || page.findViewWithTag<View>("today-status") == null) return false
    home()
    return true
}

private fun MainActivity.pullRefresh() {
    page.performHapticFeedback(android.view.HapticFeedbackConstants.CONTEXT_CLICK)
    page.findViewWithTag<LinearLayout>("today-cards")?.let { healthToday(it) }
    refreshToday()
}

/** Reload the aggregate; redraw only the cards whose section changed. Offline keeps the cached cards and says so. */
internal fun MainActivity.refreshToday() {
    val cards = page.findViewWithTag<LinearLayout>("today-cards") ?: return
    if (refreshTodayAfterDateChange()) return
    val status = page.findViewWithTag<android.widget.TextView>("today-status")
    val account = todayAccount() ?: return
    val api = FeatureApi(account.server, account.token)
    val revision = todayRevision(account)
    val day = todayLocal()
    val language = todayLanguage()
    val cached = cachedToday()
    status?.text = stamp(if (cached == null) getString(R.string.today_loading) else getString(R.string.today_saved_loading, clockOf(cached.second)))
    later(cards, { api.obj("/api/me/today?day=$day&language=$language") }) { fresh ->
        if (account != todayAccount() || revision != todayRevision(account)) return@later
        if (day != todayLocal() || language != todayLanguage()) {
            home()
            return@later
        }
        if (fresh == null || !saveToday(fresh, account, revision, day, language)) {
            val saved = cachedToday()
            status?.text = stamp(if (saved == null) getString(R.string.today_offline_empty) else getString(R.string.today_offline, clockOf(saved.second)))
            drawToday(cards, saved?.first)
            if (saved == null && page.findViewWithTag<View>("phone-tools") == null) phoneTools()
            return@later
        }
        status?.text = stamp(getString(R.string.today_updated, clockOf(System.currentTimeMillis())))
        drawToday(cards, fresh)
        prefetchDayPlan(cards, account, LocalDate.parse(day), fresh)
    }
}

/** The findings for one card, in the server's order. */
private fun findingsFor(key: String, data: JSONObject?) = data?.optJSONArray("findings")?.objects().orEmpty().filter { it.optString("card") == key }

private fun sectionOf(key: String, data: JSONObject?): String? = when (key) {
    "jump" -> ""
    "messages" -> data?.opt("unread")?.toString()
    // The flag changes the readiness and plan cards too.
    "readiness", "plan" -> data?.opt(key)?.toString() + data?.opt("adjustment")
    else -> data?.opt(key)?.toString()
} + findingsFor(key, data).joinToString()

/** Draw Today again, for phone-only additions such as Health Connect steps. */
internal fun MainActivity.redrawCard(cards: LinearLayout, @Suppress("UNUSED_PARAMETER") key: String) = drawToday(cards, cachedToday()?.first)

/** The whole Today, redrawn when the aggregate or the phone's steps change. */
private fun MainActivity.drawToday(cards: LinearLayout, data: JSONObject?) {
    // A reply or an older cached copy the cards cannot read falls back to the empty cards, never a closed app.
    try { drawTodayCards(cards, data) } catch (e: Exception) {
        if (data == null) throw e
        cards.setTag(R.id.today_sections, null); drawTodayCards(cards, null)
    }
}

private fun MainActivity.drawTodayCards(cards: LinearLayout, data: JSONObject?) {
    val hasDraft = WorkoutDraft.load(this) != null
    val reflections = workoutReflections()
    val hasReflections = reflections.isNotEmpty()
    val figure = figureStyle() != "off"
    val hidden = hiddenCards()
    val hideTargets = nutritionTargetsHidden()
    val keys = todayOrder().filterNot { it in hidden }
    val pinned = "week" in keys && weekPinned(todayLayoutOwner())
    val visible = if (pinned) keys.toSet() - "week" else keys.toSet()
    val day = LocalDate.parse(todayLocal())
    val weekRatings = if ("week" in keys) {
        val weekStart = mondayOf(day).toString()
        workoutRatingSummary(reflections.filter { it.day in weekStart..day.toString() })
    } else null
    val section = TODAY_CARDS.joinToString { sectionOf(it, data).toString() } + healthSteps + data?.opt("figure") + figure +
        todayPrefs().getString("figure_sex", "") + hasDraft + hasReflections + weekRatings + pinned + day + keys + hideTargets
    if (cards.getTag(R.id.today_sections) == section) return
    cards.setTag(R.id.today_sections, section)
    val briefing = cards.findViewWithTag<View>("today-briefing")
    cards.removeAllViews()
    val current = data?.takeIf { it.optString("day") == todayLocal() }
    val hiddenFactors = buildSet {
        if ("checkin" in hidden) add("wellbeing")
        if ("sleep" in hidden) add("sleep")
    }
    if (pinned) {
        metricRows(listOf("week"), data, { findingsFor(it, data) }, { getString(cardTitle(it)) },
            cards, weekRatings, showEmptyWeek = true) { openCard(it) }
    }
    val readiness = if ("readiness" !in visible) null else {
        val notes = findingsFor("readiness", data).takeIf { hiddenFactors.isEmpty() }.orEmpty()
        vitalsPanel(data, notes, cards, hiddenFactors, { panel ->
            todayPrimaryAction(panel, current, hasDraft)
            adjustment(panel, current)
        }) { openCard("readiness") }
    }
    if (readiness == null) {
        todayPrimaryAction(cards, current, hasDraft)
        if (current != null) adjustment(cards, current, hero = false)
    }
    actionChips(UiTile(R.string.today_quick_photo, "camera") { openTool("photo") }, UiTile(R.string.ui_technique, "form") { formHome() },
        UiTile(R.string.today_check_in, "checkin") { checkin() }, UiTile(R.string.today_sleep, "checkin") { sleepDetail() },
        parent = cards, primaryFirst = false)
    if (hasReflections) button(getString(R.string.reflection_history), parent = cards, look = ActionTone.TEXT) {
        workoutReflectionHistory { if (cards.isAttachedToWindow) redrawCard(cards, "week") }
    }.tag = "today-workout-reflections"
    if (hidden.isEmpty() && !hideTargets) briefing?.let { cards.addView(it) }
    if (!figure && data != null) figureHead(cards)
    if (!figure || data == null) dayRings(data, visible, { key ->
        if (key == "nutrition" && hideTargets) emptyList() else findingsFor(key, data)
    }, cards) { openCard(it) }
    else if (fixedTodayCards(figure).any { it in visible }) figureCard(data, cards, visible) { openCard(it) }
    metricRows(keys.filter { it in visible && it !in setOf("readiness", "nutrition", "training") }, data, { findingsFor(it, data) },
        { getString(cardTitle(it)) }, cards, weekRatings) { openCard(it) }
    cards.arrive()
}

private fun MainActivity.todayPrimaryAction(panel: LinearLayout, data: JSONObject?, hasDraft: Boolean) {
    val plan = data?.optJSONObject("plan")
    val mode = data?.optJSONObject("adjustment")?.optString("mode") ?: plan?.optString("adjusted")
    val items = plan?.optJSONArray("items")?.objects().orEmpty()
    val hasPlan = items.isNotEmpty() && plan?.optBoolean("logged") != true
    val choosePlan = items.map { it.optLong("plan_id") }.distinct().size > 1 || (plan?.optInt("more") ?: 0) > 0
    val label = when {
        hasDraft -> R.string.workout_resume
        mode == "rest" -> R.string.today_view_rest
        hasPlan && choosePlan -> R.string.today_choose_plan
        hasPlan && mode == "lighter" -> R.string.today_start_lighter
        hasPlan -> R.string.today_start_plan
        data?.optJSONObject("checkin")?.optBoolean("done") != true -> R.string.today_check_in
        else -> R.string.today_open_workouts
    }
    button(getString(label), primary = true, parent = panel) {
        when (label) {
            R.string.today_view_rest -> trainingHome()
            R.string.today_check_in -> checkin()
            R.string.today_start_lighter, R.string.today_start_plan, R.string.today_choose_plan -> workoutStart(startTodayPlan = true)
            else -> workoutStart()
        }
    }.tag = "today-primary-action"
    val load = data?.optJSONObject("training")
    if (label == R.string.today_view_rest && load?.has("logged_load") == true && load.isNull("logged_load")) {
        button(getString(R.string.today_log_rest), parent = panel, look = ActionTone.TONAL) {
            sessionsScreen(prefillRest = true)
        }.tag = "today-log-rest"
    }
}

/** "Not feeling 100%?" and the flag when set: a quiet line at the foot of the readiness panel. */
private fun MainActivity.adjustment(panel: LinearLayout, data: JSONObject?, hero: Boolean = true) {
    val flag = data?.optJSONObject("adjustment")
    if (flag != null) text(getString(R.string.adj_flag, adjustLabel(flag.getString("reason")).lowercase(locale),
        adjustLabel(flag.getString("mode")).lowercase(locale)), 13, getColor(if (hero) R.color.on_hero else R.color.ink), panel).setPadding(0, dp(8), 0, 0)
    button(getString(if (flag == null) R.string.adj_question else R.string.adj_change), parent = panel, look = ActionTone.TEXT) { adjustmentSheet(flag) }.apply {
        setTextColor(getColor(if (hero) R.color.signal else R.color.accent)); gravity = Gravity.START or Gravity.CENTER_VERTICAL; setPadding(0, 0, 0, 0)
        (layoutParams as LinearLayout.LayoutParams).topMargin = dp(2)
    }
}

private fun cardTitle(key: String) = when (key) {
    "readiness" -> R.string.rd_title
    "plan" -> R.string.today_plan
    "checkin" -> R.string.today_checkin
    "nutrition" -> R.string.nutrition_title
    "training" -> R.string.today_training
    "weight" -> R.string.tool_weight
    "records" -> R.string.today_records
    "next_session" -> R.string.today_next_session
    "messages" -> R.string.today_messages
    "week" -> R.string.week_title
    "sleep" -> R.string.today_sleep
    "steps" -> R.string.today_steps
    "body" -> R.string.body_title
    "form" -> R.string.ui_technique
    else -> R.string.tool_jump
}

private fun cardIcon(key: String) = when (key) {
    "readiness", "jump" -> "legs"
    "plan", "training" -> "training"
    "checkin" -> "checkin"
    "nutrition" -> "food"
    "weight", "records", "week", "body" -> "insights"
    "sleep" -> "checkin"
    "steps" -> "conditioning"
    "form" -> "form"
    "next_session" -> "club"
    else -> "assistant"
}

private fun MainActivity.openCard(key: String) = when (key) {
    "readiness" -> readinessCheck()
    "plan" -> trainingHome()
    "checkin" -> checkin()
    "nutrition" -> nutritionHome(todayLocal())
    "training" -> sessionsScreen()
    "weight" -> insights(days = 30)
    "records" -> records()
    "next_session" -> clubHome()
    "messages" -> feedback()
    "week" -> weekScreen()
    "sleep" -> sleepDetail()
    "steps" -> profile()
    "body" -> body()
    "form" -> techniqueHistory()
    else -> jumpHome()
}

internal fun MainActivity.recordLabel(record: JSONObject): String = when (record.getString("measure")) {
    "jump_height" -> getString(R.string.records_height) + recordQualifier(record)
    "flight_time" -> getString(R.string.records_flight) + recordQualifier(record)
    "balance_stance" -> getString(R.string.ft_balance)
    "sprint_time" -> getString(R.string.ft_speed)
    "agility_time" -> getString(R.string.ft_agility)
    else -> record.optString(if (locale.language == "bg") "name_bg" else "name_en").takeIf { it.isNotBlank() && it != "null" }
        ?: record.optString("exercise").takeIf { it.isNotBlank() && it != "null" } ?: getString(R.string.ft_records)
}

private fun MainActivity.briefingCard(cards: LinearLayout) {
    val panel = card(cards).apply { tag = "today-briefing" }
    section(R.string.today_briefing, panel)
    val body = text("", parent = panel).apply { maxLines = 2; ellipsize = android.text.TextUtils.TruncateAt.END }
    val byline = text(getString(R.string.today_briefing_by), 12, parent = panel)
    val status = text(getString(R.string.today_briefing_loading), 14, parent = panel).apply {
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    val ask = button(getString(R.string.today_ask), parent = panel, look = ActionTone.TEXT) {
        assistantScreen(draft = getString(R.string.today_ask_draft))
    }.apply { textSize = 13f; layoutParams = LinearLayout.LayoutParams(-2, dp(48)) }
    var expanded = false
    lateinit var more: android.widget.Button
    fun showAdvice(advice: String?) {
        body.text = advice.orEmpty()
        body.maxLines = if (expanded) Int.MAX_VALUE else 2
        body.visibility = if (advice == null) View.GONE else View.VISIBLE
        byline.visibility = if (advice != null && expanded) View.VISIBLE else View.GONE
        ask.visibility = byline.visibility
        more.visibility = body.visibility
        more.setText(if (expanded) R.string.today_briefing_less else R.string.today_briefing_more)
    }
    more = button(getString(R.string.today_briefing_more), parent = panel, look = ActionTone.TEXT) {
        expanded = !expanded
        showAdvice(body.text.toString())
    }.apply { textSize = 13f; layoutParams = LinearLayout.LayoutParams(-2, dp(48)) }
    val cache = getSharedPreferences("briefing", Context.MODE_PRIVATE)
    val owner = todayAccount() ?: return
    val revision = todayRevision(owner)
    val day = todayLocal()
    val language = todayLanguage()
    val key = "${owner.server}-${owner.id}-$day-$language"
    val cached = cache.getString(key, null)
    showAdvice(cached)
    val api = FeatureApi(owner.server, owner.token)
    val host = page
    val path = "/api/me/briefing?day=$day&language=$language"
    briefingWork.submit {
        val result = runCatching { api.obj(path, readTimeoutMs = 75_000) }
        val answer = result.getOrNull()
        val forbidden = (result.exceptionOrNull() as? ApiError)?.takeIf { it.status == 403 }
        val said = answer?.optString("text")?.takeIf { !answer.isNull("text") && it.isNotBlank() }
        runOnUiThread {
            if (isDestroyed || page !== host || !panel.isAttachedToWindow) return@runOnUiThread
            if (day != todayLocal() || language != todayLanguage()) return@runOnUiThread
            synchronized(todayCacheLock) {
                if (owner != todayAccount() || revision != todayRevision(owner)) return@runOnUiThread
                if (said != null) cache.removeBriefings(owner.server, owner.id).putString(key, said).apply()
            }
            val advice = if (answer == null && forbidden == null) cached else said
            showAdvice(advice)
            if (advice == null) status.text = getString(if (forbidden?.detail?.contains("under 18") == true) R.string.minor_cloud_blocked else R.string.today_briefing_unavailable)
            else status.visibility = View.GONE
        }
    }
}

private val briefingWork = java.util.concurrent.Executors.newSingleThreadExecutor()

/** Phone-only tools for signed-out or offline use: each works without an account. */
private fun MainActivity.phoneTools(showYoga: Boolean = true) {
    eyebrow(getString(R.string.today_phone_tools)).tag = "phone-tools"
    toolRow(*listOf("timer", "calculators", "cardio", "form").mapNotNull { Tools[it] }
        .map { tool -> UiTile(tool.label, tool.icon) { openTool(tool) } }.toTypedArray())
    if (showYoga) button(getString(R.string.yoga_title), look = ActionTone.TONAL) { yogaHome() }.tag = "today-yoga"
}

/** The header menu's "Arrange cards": pick a visible card, then move or hide it in its own sheet. */
internal fun MainActivity.arrangeAll(owner: TodayAccount) {
    if (owner != todayLayoutOwner()) return
    bottomSheet(getString(R.string.today_arrange_all)) { dialog, panel ->
        val day = LocalDate.parse(todayLocal())
        val evidence = weekPinEvidence(day)
        if (evidence > 0) {
            text(getString(R.string.today_week_pin_reason, evidence), 14, parent = panel)
            button(getString(R.string.today_week_pin), parent = panel, look = ActionTone.TONAL) {
                dialog.dismiss()
                if (owner == todayLayoutOwner() && weekPinEvidence(LocalDate.parse(todayLocal())) > 0) {
                    pinWeek(owner, true)
                    home()
                }
            }.tag = "today-pin-week"
        }
        todayDrawOrder(todayOrder(), figureStyle() != "off", weekPinned(owner)).filterNot { it in hiddenCards() }.forEachIndexed { index, key ->
            if (index > 0) divider(panel, inset = false)
            settingRow(cardIcon(key), getString(cardTitle(key)), null, panel) { dialog.dismiss(); arrangeSheet(key, owner) }
                .contentDescription = getString(R.string.today_arrange, getString(cardTitle(key)))
        }
    }
}

private fun MainActivity.arrangeSheet(key: String, owner: TodayAccount) {
    if (owner != todayLayoutOwner()) return
    val order = movableTodayCards(todayOrder().filterNot { it in hiddenCards() })
    val at = order.indexOf(key)
    bottomSheet(getString(cardTitle(key))) { dialog, panel ->
        fun choice(label: Int, enabled: Boolean, action: () -> Unit) = button(getString(label), parent = panel) {
            dialog.dismiss()
            if (owner == todayLayoutOwner()) { action(); home() }
        }.apply { isEnabled = enabled }
        if (key == "week" && weekPinned(owner)) {
            choice(R.string.today_week_unpin, true) { pinWeek(owner, false) }.tag = "today-unpin-week"
        } else if (at < 0) text(getString(R.string.today_card_fixed), 14, parent = panel)
        else {
            choice(R.string.today_move_up, at > 0) { moveCard(key, -1) }
            choice(R.string.today_move_down, at < order.lastIndex) { moveCard(key, 1) }
        }
        choice(R.string.today_hide, true) { hideCard(key, true) }
    }
}
