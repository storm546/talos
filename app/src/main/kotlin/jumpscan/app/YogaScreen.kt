package jumpscan.app

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Bundle
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.speech.tts.TextToSpeech
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

// Guided yoga. Every pose has a side-view figure in the same 0-100 box as the exercise guides
// (head, shoulder, elbow, hand, hip, knee, ankle, optionally a second knee and ankle drawn muted).
// Poses that need the floor, a head-down position, lying on the back or front have a chair alternative,
// so the same session works for someone who cannot get down to the floor, is pregnant or has high blood pressure.

internal enum class YogaProp { NONE, SEAT, SUPPORT, WALL, LYING }

internal enum class Pose(val title: Int, val how: Int, val easier: Int?, val figure: IntArray?, val prop: YogaProp = YogaProp.NONE,
                         val sides: Boolean = false, val floor: Boolean = false, val headDown: Boolean = false,
                         val onBack: Boolean = false, val onFront: Boolean = false) {
    SEATED_REST(R.string.yoga_p_seated_rest, R.string.yoga_p_seated_rest_how, null,
        intArrayOf(40, 24, 40, 38, 44, 54, 54, 68, 40, 70, 62, 70, 62, 98), YogaProp.SEAT),
    SEATED_MOUNTAIN(R.string.yoga_p_seated_mountain, R.string.yoga_p_seated_mountain_how, null,
        intArrayOf(40, 22, 40, 36, 41, 53, 50, 64, 40, 70, 62, 70, 62, 98), YogaProp.SEAT),
    SHOULDER_ROLLS(R.string.yoga_shoulders, R.string.yoga_seated_shoulders, null,
        intArrayOf(40, 20, 40, 33, 41, 50, 50, 62, 40, 70, 62, 70, 62, 98), YogaProp.SEAT),
    SEATED_SIDE(R.string.yoga_p_seated_side, R.string.yoga_p_seated_side_how, R.string.yoga_p_seated_side_easy,
        intArrayOf(42, 24, 40, 38, 44, 22, 52, 10, 40, 70, 62, 70, 62, 98), YogaProp.SEAT, sides = true),
    SEATED_CAT_COW(R.string.yoga_p_seated_cat_cow, R.string.yoga_p_seated_cat_cow_how, null,
        intArrayOf(50, 34, 46, 44, 54, 58, 60, 68, 40, 70, 62, 70, 62, 98), YogaProp.SEAT),
    SEATED_TWIST(R.string.yoga_p_seated_twist, R.string.yoga_p_seated_twist_how, R.string.yoga_p_seated_twist_easy,
        intArrayOf(38, 24, 40, 38, 32, 52, 30, 66, 40, 70, 62, 70, 62, 98), YogaProp.SEAT, sides = true),
    SEATED_FOLD(R.string.yoga_p_seated_fold, R.string.yoga_p_seated_fold_how, R.string.yoga_p_seated_fold_easy,
        intArrayOf(66, 62, 58, 52, 62, 68, 64, 86, 40, 70, 62, 70, 62, 98), YogaProp.SEAT, headDown = true),
    ANKLE_CIRCLES(R.string.yoga_p_ankles, R.string.yoga_p_ankles_how, null,
        intArrayOf(40, 24, 40, 38, 40, 55, 36, 70, 40, 70, 62, 70, 82, 80, 62, 70, 62, 98), YogaProp.SEAT, sides = true),
    SEATED_OPENER(R.string.yoga_p_seated_opener, R.string.yoga_p_seated_opener_how, R.string.yoga_p_seated_opener_easy,
        intArrayOf(42, 22, 42, 36, 36, 50, 32, 64, 40, 70, 62, 70, 62, 98), YogaProp.SEAT),
    SEATED_KNEE_HUG(R.string.yoga_p_knee_hug, R.string.yoga_p_knee_hug_how, R.string.yoga_p_knee_hug_easy,
        intArrayOf(40, 24, 40, 38, 52, 50, 58, 48, 40, 70, 58, 52, 60, 74, 62, 70, 62, 98), YogaProp.SEAT, sides = true),
    SEATED_MARCH(R.string.yoga_p_march, R.string.yoga_p_march_how, null,
        intArrayOf(40, 24, 40, 38, 42, 54, 48, 66, 40, 70, 60, 60, 62, 86, 62, 70, 62, 98), YogaProp.SEAT),
    MOUNTAIN(R.string.yoga_p_mountain, R.string.yoga_p_mountain_how, null,
        intArrayOf(50, 12, 50, 26, 50, 42, 51, 58, 50, 56, 50, 77, 50, 98)),
    UPWARD_SALUTE(R.string.yoga_p_salute, R.string.yoga_p_salute_how, R.string.yoga_p_salute_easy,
        intArrayOf(50, 20, 50, 32, 52, 18, 54, 4, 50, 60, 50, 79, 50, 98)),
    TREE(R.string.yoga_p_tree, R.string.yoga_p_tree_how, R.string.yoga_p_tree_easy,
        intArrayOf(52, 12, 52, 26, 42, 38, 30, 46, 52, 56, 52, 77, 52, 98, 66, 70, 54, 76), YogaProp.SUPPORT, sides = true),
    WARRIOR(R.string.yoga_p_warrior, R.string.yoga_p_warrior_how, R.string.yoga_p_warrior_easy,
        intArrayOf(50, 14, 50, 28, 36, 28, 22, 28, 50, 58, 68, 72, 72, 98, 36, 78, 24, 98), sides = true),
    HEEL_RAISES(R.string.yoga_p_heels, R.string.yoga_p_heels_how, R.string.yoga_p_heels_easy,
        intArrayOf(54, 8, 54, 22, 42, 34, 30, 46, 54, 52, 54, 73, 54, 94), YogaProp.SUPPORT),
    HALF_FOLD(R.string.yoga_p_half_fold, R.string.yoga_p_half_fold_how, R.string.yoga_p_half_fold_easy,
        intArrayOf(24, 46, 34, 52, 30, 48, 27, 46, 60, 56, 60, 77, 60, 98), YogaProp.SUPPORT, headDown = true),
    CAT_COW(R.string.yoga_p_cat_cow, R.string.yoga_p_cat_cow_how, R.string.yoga_p_cat_cow_easy,
        intArrayOf(20, 58, 30, 66, 30, 82, 30, 98, 64, 66, 64, 98, 86, 98), floor = true),
    CHILD(R.string.yoga_p_child, R.string.yoga_p_child_how, R.string.yoga_p_child_easy,
        intArrayOf(36, 86, 46, 90, 30, 97, 14, 98, 72, 84, 56, 98, 82, 98), YogaProp.LYING, floor = true, headDown = true),
    COBRA(R.string.yoga_p_cobra, R.string.yoga_p_cobra_how, R.string.yoga_p_cobra_easy,
        intArrayOf(20, 66, 28, 78, 30, 90, 32, 98, 56, 96, 74, 98, 92, 98), YogaProp.LYING, floor = true, onFront = true),
    BRIDGE(R.string.yoga_p_bridge, R.string.yoga_p_bridge_how, R.string.yoga_p_bridge_easy,
        intArrayOf(14, 86, 28, 90, 38, 96, 48, 97, 53, 70, 73, 69, 82, 98), YogaProp.LYING, floor = true, onBack = true),
    SUPINE_TWIST(R.string.yoga_p_supine_twist, R.string.yoga_p_supine_twist_how, R.string.yoga_p_supine_twist_easy,
        intArrayOf(12, 90, 24, 94, 34, 96, 44, 96, 54, 96, 68, 84, 82, 92), YogaProp.LYING, sides = true, floor = true, onBack = true),
    KNEES_CHEST(R.string.yoga_p_knees_chest, R.string.yoga_p_knees_chest_how, R.string.yoga_p_knees_chest_easy,
        intArrayOf(14, 90, 26, 94, 40, 86, 52, 80, 54, 96, 54, 76, 70, 74), YogaProp.LYING, floor = true, onBack = true),
    LEGS_WALL(R.string.yoga_p_legs_wall, R.string.yoga_p_legs_wall_how, R.string.yoga_p_legs_wall_easy,
        intArrayOf(18, 92, 30, 96, 42, 98, 50, 98, 64, 96, 70, 74, 72, 52), YogaProp.WALL, floor = true, onBack = true),
    RELAXATION(R.string.yoga_p_relax, R.string.yoga_p_relax_how, R.string.yoga_p_relax_easy,
        intArrayOf(12, 92, 24, 96, 36, 98, 48, 98, 56, 97, 74, 97, 92, 97), YogaProp.LYING, floor = true, onBack = true),
    QUIET_SETTLE(R.string.yoga_settle, R.string.yoga_quiet_settle, null, null),
    QUIET_NOTICE(R.string.yoga_notice, R.string.yoga_quiet_notice, null, null),
    LONG_EXHALE(R.string.yoga_p_exhale, R.string.yoga_p_exhale_how, null, null),
    QUIET_REST(R.string.yoga_rest, R.string.yoga_rest_instruction, null, null);

    /** The chair version used when the floor, lying down or a head-down position is not right today. */
    val inChair: Pose get() = when (this) {
        MOUNTAIN -> SEATED_MOUNTAIN
        UPWARD_SALUTE, WARRIOR -> SEATED_SIDE
        TREE, HEEL_RAISES -> SEATED_MARCH
        HALF_FOLD, CHILD -> SEATED_FOLD
        CAT_COW -> SEATED_CAT_COW
        COBRA -> SEATED_OPENER
        BRIDGE -> SEATED_MARCH
        SUPINE_TWIST -> SEATED_TWIST
        KNEES_CHEST -> SEATED_KNEE_HUG
        SEATED_FOLD, LEGS_WALL, RELAXATION -> SEATED_REST
        else -> this
    }
}

internal class YogaStep(val pose: Pose, val seconds: Int)

internal enum class YogaOption(val tag: String, val title: Int, val setup: Int, val plan: List<Pair<Pose, Int>>) {
    SEATED("yoga-seated", R.string.yoga_seated, R.string.yoga_seated_setup, listOf(
        Pose.SEATED_MOUNTAIN to 60, Pose.SHOULDER_ROLLS to 45, Pose.SEATED_SIDE to 60, Pose.SEATED_CAT_COW to 60,
        Pose.SEATED_TWIST to 60, Pose.ANKLE_CIRCLES to 45, Pose.SEATED_FOLD to 45, Pose.SEATED_REST to 90)),
    STANDING("yoga-standing", R.string.yoga_standing, R.string.yoga_standing_setup, listOf(
        Pose.MOUNTAIN to 45, Pose.UPWARD_SALUTE to 45, Pose.HEEL_RAISES to 45, Pose.TREE to 60,
        Pose.WARRIOR to 60, Pose.HALF_FOLD to 45, Pose.SEATED_REST to 60)),
    MORNING("yoga-morning", R.string.yoga_morning, R.string.yoga_morning_setup, listOf(
        Pose.CAT_COW to 60, Pose.CHILD to 60, Pose.COBRA to 45, Pose.CHILD to 45, Pose.MOUNTAIN to 30,
        Pose.UPWARD_SALUTE to 45, Pose.WARRIOR to 60, Pose.HALF_FOLD to 45, Pose.MOUNTAIN to 60)),
    BACK("yoga-back", R.string.yoga_back, R.string.yoga_back_setup, listOf(
        Pose.CAT_COW to 60, Pose.CHILD to 60, Pose.COBRA to 45, Pose.BRIDGE to 60, Pose.KNEES_CHEST to 60,
        Pose.SUPINE_TWIST to 90, Pose.RELAXATION to 180)),
    EVENING("yoga-evening", R.string.yoga_evening, R.string.yoga_evening_setup, listOf(
        Pose.CHILD to 90, Pose.KNEES_CHEST to 60, Pose.SUPINE_TWIST to 90, Pose.LEGS_WALL to 180, Pose.RELAXATION to 240)),
    QUIET("yoga-quiet", R.string.yoga_quiet, R.string.yoga_quiet_setup, listOf(
        Pose.QUIET_SETTLE to 45, Pose.QUIET_NOTICE to 90, Pose.LONG_EXHALE to 90, Pose.QUIET_REST to 60));
}

/** Hold length, nudged by how the last session felt. */
internal enum class YogaPace(val factor: Double, val label: Int) {
    SHORT(0.6, R.string.yoga_pace_short), USUAL(1.0, R.string.yoga_pace_usual), LONG(1.5, R.string.yoga_pace_long)
}

internal class YogaSettings(val chairOnly: Boolean, val pace: YogaPace, val voice: Boolean, val chime: Boolean)

internal fun Context.yogaStore() = scopedProfileStore("yoga")

internal fun Context.yogaSettings(): YogaSettings {
    val prefs = yogaStore()
    return YogaSettings(prefs.getBoolean("chair_only", false),
        YogaPace.entries.firstOrNull { it.name == prefs.getString("pace", null) } ?: YogaPace.USUAL,
        prefs.getBoolean("voice", true), prefs.getBoolean("chime", true))
}

/** Swaps poses that do not suit today's answers for their chair version; a repeated pose in a row is dropped. */
internal fun yogaSteps(option: YogaOption, settings: YogaSettings, conditions: Set<String>): List<YogaStep> {
    fun suits(pose: Pose) = !(settings.chairOnly && (pose.floor || pose.prop == YogaProp.SUPPORT || pose.figure != null && pose.prop == YogaProp.NONE)) &&
        !("pregnancy" in conditions && (pose.onBack || pose.onFront)) &&
        !("hypertension" in conditions && pose.headDown) &&
        !("joint_pain" in conditions && pose.floor)
    val steps = mutableListOf<YogaStep>()
    for ((planned, seconds) in option.plan) {
        var pose = planned
        while (!suits(pose) && pose.inChair != pose) pose = pose.inChair
        if (steps.lastOrNull()?.pose == pose) continue
        steps += YogaStep(pose, maxOf(20, (seconds * settings.pace.factor).toInt() / 5 * 5))
    }
    return steps
}

internal fun yogaAdapted(option: YogaOption, steps: List<YogaStep>) = steps.map { it.pose } != option.plan.map { it.first }

// History: the last 60 sessions, kept on the phone in the account's profile store.
internal class YogaEntry(val at: Instant, val option: String, val seconds: Int)

internal fun Context.yogaHistory(): List<YogaEntry> = runCatching {
    val list = JSONArray(yogaStore().getString("history", "[]"))
    (0 until list.length()).map { list.getJSONObject(it) }.map { YogaEntry(Instant.ofEpochSecond(it.getLong("at")), it.getString("option"), it.getInt("seconds")) }
}.getOrDefault(emptyList())

private fun Context.recordYoga(entry: YogaEntry) {
    val kept = (yogaHistory() + entry).takeLast(60)
    val list = JSONArray()
    kept.forEach { list.put(JSONObject().put("at", it.at.epochSecond).put("option", it.option).put("seconds", it.seconds)) }
    yogaStore().edit().putString("history", list.toString()).putString("last", entry.option).apply()
}

/** Sessions and minutes since Monday, and consecutive days with practice ending today or yesterday. */
internal fun yogaWeek(history: List<YogaEntry>, today: LocalDate, zone: ZoneId): Triple<Int, Int, Int> {
    val monday = today.minusDays((today.dayOfWeek.value - 1).toLong())
    val days = history.map { it.at.atZone(zone).toLocalDate() }
    val week = history.filter { it.at.atZone(zone).toLocalDate() >= monday }
    var streak = 0
    var day = if (today in days) today else today.minusDays(1)
    while (day in days) { streak++; day = day.minusDays(1) }
    return Triple(week.size, (week.sumOf { it.seconds } + 30) / 60, streak)
}

/** The Today entry to yoga, carrying this week's practice once there is any. */
internal fun Context.yogaTodayLabel(): String {
    val (sessions, minutes) = yogaWeek(yogaHistory(), LocalDate.now(), ZoneId.systemDefault())
    return if (sessions == 0) getString(R.string.yoga_title) else getString(R.string.yoga_today_week, sessions, minutes)
}

// The running session survives an activity recreate (rotation, dark mode) because it lives with the process.
private class YogaRun(val option: YogaOption, val steps: List<YogaStep>, var index: Int, var left: Long,
                      var paused: Boolean = true, var started: Instant? = null, var active: Long = 0,
                      var switched: Boolean = false, var spoken: Int = -1)

private var yogaRun: YogaRun? = null
private var yogaVoice: TextToSpeech? = null
private var yogaVoiceReady = false

private data class YogaPosition(val option: YogaOption, val index: Int)

internal fun MainActivity.saveYogaPractice(state: Bundle) {
    val position = page.tag as? YogaPosition ?: return
    state.putString("yoga_option", position.option.tag)
    state.putInt("yoga_step", position.index)
}

internal fun MainActivity.restoreYogaPractice(state: Bundle?) {
    val option = YogaOption.entries.firstOrNull { it.tag == state?.getString("yoga_option") }
    val index = state?.getInt("yoga_step", -1) ?: -1
    if (option == null || index < 0) return yogaHome()
    yogaPractice(option, index)
}

private fun Context.speak(text: String) {
    if (!yogaSettings().voice) return
    val voice = yogaVoice
    if (voice == null) {
        yogaVoice = TextToSpeech(applicationContext) { status ->
            yogaVoiceReady = status == TextToSpeech.SUCCESS && yogaVoice?.setLanguage(resources.configuration.locales[0])
                ?.let { it >= TextToSpeech.LANG_AVAILABLE } == true
            if (yogaVoiceReady) yogaVoice?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "yoga")
        }
    } else if (yogaVoiceReady) voice.speak(text, TextToSpeech.QUEUE_FLUSH, null, "yoga")
}

private fun stopYogaVoice() {
    yogaVoice?.shutdown()
    yogaVoice = null
    yogaVoiceReady = false
}

private fun Context.chime(long: Boolean = false) {
    if (!yogaSettings().chime) return
    runCatching {
        val tone = ToneGenerator(AudioManager.STREAM_MUSIC, 70)
        tone.startTone(if (long) ToneGenerator.TONE_PROP_ACK else ToneGenerator.TONE_PROP_BEEP, if (long) 300 else 150)
        android.os.Handler(mainLooper).postDelayed({ tone.release() }, 600)
    }
    runCatching { getSystemService(Vibrator::class.java)?.vibrate(VibrationEffect.createOneShot(if (long) 250 else 120, VibrationEffect.DEFAULT_AMPLITUDE)) }
}

internal fun MainActivity.yogaHome() {
    yogaRun = null
    stopYogaVoice()
    layout(getString(R.string.yoga_title), "yoga")
    text(getString(R.string.yoga_intro), 16)
    val settings = yogaSettings()
    val conditions = selectedStarterConditions()
    val history = yogaHistory()
    val zone = ZoneId.systemDefault()
    val (sessions, minutes, streak) = yogaWeek(history, LocalDate.now(zone), zone)
    if (history.isNotEmpty()) {
        val summary = card()
        section(R.string.yoga_week, summary)
        text(getString(R.string.yoga_week_value, sessions, minutes), 16, parent = summary).tag = "yoga-week"
        if (streak > 1) text(getString(R.string.yoga_streak, streak), 15, parent = summary)
        val last = YogaOption.entries.firstOrNull { it.tag == yogaStore().getString("last", null) }
        if (last != null) button(getString(R.string.yoga_again, getString(last.title)), primary = true, parent = summary) {
            yogaPractice(last, 0)
        }.tag = "yoga-again"
    }

    eyebrow(getString(R.string.yoga_today)).setPadding(0, dp(18), 0, 0)
    val choices = settingsGroup().apply { setPadding(dp(16), dp(8), dp(16), dp(12)) }
    fun toggle(label: Int, key: String, value: Boolean, tag: String) = android.widget.CheckBox(this).apply {
        text = getString(label)
        isChecked = value
        minHeight = dp(48)
        this.tag = tag
        setTextColor(getColor(R.color.ink))
        setOnCheckedChangeListener { _, checked -> yogaStore().edit().putBoolean(key, checked).apply(); yogaHome() }
        choices.addView(this)
    }
    toggle(R.string.yoga_chair_only, "chair_only", settings.chairOnly, "yoga-chair-only")
    toggle(R.string.yoga_voice, "voice", settings.voice, "yoga-voice")
    toggle(R.string.yoga_chime, "chime", settings.chime, "yoga-chime")
    val paces = row(choices, top = 6)
    YogaPace.entries.forEach { pace ->
        button(getString(pace.label), parent = paces, look = if (pace == settings.pace) ActionTone.TONAL else ActionTone.SECONDARY) {
            yogaStore().edit().putString("pace", pace.name).apply(); yogaHome()
        }.apply {
            tag = "yoga-pace-${pace.name.lowercase()}"
            layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply { if (pace != YogaPace.SHORT) marginStart = dp(6); topMargin = dp(6) }
            contentDescription = getString(R.string.yoga_pace_label, getString(pace.label))
        }
    }
    if (conditions.any { it in setOf("pregnancy", "hypertension", "joint_pain") }) text(getString(R.string.yoga_adapted_note), 14, parent = choices)

    // One grouped list of sessions (DESIGN.md: rows, not cards); the week summary above is the leading panel.
    eyebrow(getString(R.string.yoga_sessions)).setPadding(0, dp(18), 0, 0)
    val list = settingsGroup()
    YogaOption.entries.forEachIndexed { at, option ->
        val steps = yogaSteps(option, settings, conditions)
        val total = steps.sumOf { it.seconds }
        val detail = buildString {
            append(getString(R.string.yoga_length, (total + 30) / 60, steps.size)).append('\n').append(getString(option.setup))
            if (yogaAdapted(option, steps) && option != YogaOption.QUIET) append('\n').append(getString(R.string.yoga_adapted))
        }
        if (at > 0) divider(list)
        settingRow("checkin", getString(option.title), detail, list) { yogaPractice(option, 0) }.apply {
            tag = option.tag
            contentDescription = getString(R.string.yoga_begin, getString(option.title)) + ". " + detail
            (getChildAt(1) as? LinearLayout)?.getChildAt(1)?.let { (it as TextView).maxLines = 4 }
        }
    }
    text(getString(R.string.yoga_privacy), 14)
}

internal fun MainActivity.yogaPractice(option: YogaOption, index: Int = 0) {
    val session = yogaRun?.takeIf { it.option == option && it.index == index }
        ?: yogaSteps(option, yogaSettings(), selectedStarterConditions()).let { steps ->
            YogaRun(option, steps, index, steps.getOrNull(index)?.seconds?.times(1000L) ?: 0L)
        }
    yogaRun = session
    layout(getString(option.title), "yoga_practice")
    page.keepScreenOn = true
    val step = session.steps.getOrNull(index) ?: return yogaFinished(session)
    page.tag = YogaPosition(option, index)

    val panel = card().apply { tag = "yoga-step" }
    text(getString(R.string.sw_step, index + 1, session.steps.size), 14, parent = panel)
    step.pose.figure?.let { figure ->
        panel.addView(YogaFigure(this, figure, step.pose.prop).apply {
            background = shape(getColor(R.color.paper), 12)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams(-1, dp(150)))
    }
    section(step.pose.title, panel)
    text(getString(step.pose.how), 16, parent = panel)
    step.pose.easier?.let { text(getString(R.string.yoga_easier, getString(it)), 15, getColor(R.color.muted), panel) }

    val clock = text("", 40, parent = panel).apply {
        gravity = Gravity.CENTER
        tag = "yoga-clock"
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_NONE
    }
    val sideNote = text("", 15, getColor(R.color.ink), panel).apply { gravity = Gravity.CENTER; visibility = View.GONE }
    val pause = button("", primary = true, parent = panel) {
        session.paused = !session.paused
        if (!session.paused && session.started == null) session.started = Instant.now()
        if (!session.paused && session.spoken != index) { session.spoken = index; speak(getString(step.pose.title) + ". " + getString(step.pose.how)) }
    }.apply { tag = "yoga-pause" }
    val controls = row(panel, top = 4)
    if (index > 0) button(getString(R.string.yoga_previous), parent = controls, look = ActionTone.SECONDARY) {
        session.next(this, index - 1)
    }.apply { tag = "yoga-previous"; layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply { marginEnd = dp(6); topMargin = dp(10) } }
    button(getString(if (index == session.steps.lastIndex) R.string.yoga_finish else R.string.yoga_next), parent = controls, look = ActionTone.SECONDARY) {
        session.next(this, index + 1)
    }.apply { tag = "yoga-next"; layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply { topMargin = dp(10) } }
    button(getString(R.string.yoga_end), look = ActionTone.TEXT) { yogaHome() }.tag = "yoga-end"

    fun show() {
        val seconds = ((session.left + 999) / 1000).toInt()
        clock.text = getString(R.string.yoga_clock, seconds / 60, seconds % 60)
        pause.text = getString(if (session.paused) (if (session.spoken == index || index > 0) R.string.yoga_resume else R.string.yoga_start) else R.string.yoga_pause)
        if (step.pose.sides && session.switched) { sideNote.visibility = View.VISIBLE; sideNote.text = getString(R.string.yoga_switch) }
    }
    if (index > 0 && !session.paused && session.spoken != index) { session.spoken = index; speak(getString(step.pose.title) + ". " + getString(step.pose.how)) }
    show()
    val host = page
    var last = SystemClock.elapsedRealtime()
    clock.post(object : Runnable {
        override fun run() {
            if (page !== host || !clock.isAttachedToWindow) { if (yogaRun !== session) stopYogaVoice(); return }
            val now = SystemClock.elapsedRealtime()
            if (!session.paused) {
                session.left -= now - last
                if (step.pose.sides && !session.switched && session.left <= step.seconds * 500L) {
                    session.switched = true; chime(); speak(getString(R.string.yoga_switch))
                }
                session.active += now - last
                if (session.left <= 0) { chime(long = true); session.next(this@yogaPractice, index + 1); return }
            }
            last = now
            show()
            clock.postDelayed(this, 200)
        }
    })
}

private fun YogaRun.next(activity: MainActivity, to: Int) {
    val target = to.coerceIn(0, steps.size)
    index = target
    left = steps.getOrNull(target)?.seconds?.times(1000L) ?: 0L
    switched = false
    yogaRun = this
    activity.yogaPractice(option, target)
}

private fun MainActivity.yogaFinished(session: YogaRun) {
    page.keepScreenOn = false
    stopYogaVoice()
    val end = Instant.now()
    val start = session.started
    val seconds = (session.active / 1000).toInt()
    // Tapping through without practising is not a session.
    val counted = start != null && seconds >= 30
    if (counted && yogaHistory().none { it.at.epochSecond == start!!.epochSecond }) recordYoga(YogaEntry(start!!, session.option.tag, seconds))
    yogaRun = null
    val panel = card().apply { tag = "yoga-step" }
    section(R.string.yoga_finished, panel)
    if (counted) text(getString(R.string.yoga_done_minutes, maxOf(1, (seconds + 30) / 60)), 16, parent = panel)
    text(getString(R.string.yoga_feel), 16, parent = panel)
    val pace = yogaSettings().pace
    val answers = listOf(
        Triple(R.string.yoga_feel_easy, "yoga-feel-easy", YogaPace.entries.getOrElse(pace.ordinal + 1) { pace }),
        Triple(R.string.yoga_feel_right, "yoga-feel-right", pace),
        Triple(R.string.yoga_feel_hard, "yoga-feel-hard", YogaPace.entries.getOrElse(pace.ordinal - 1) { pace }))
    for ((label, tag, next) in answers) button(getString(label), parent = panel, look = ActionTone.SECONDARY) {
        yogaStore().edit().putString("pace", next.name).apply()
        snack(getString(if (next == pace) R.string.yoga_pace_kept else R.string.yoga_pace_changed, getString(next.label)))
        yogaHome()
    }.tag = tag
    if (counted) healthSaveButton(panel, start!!, end, getString(session.option.title))
    button(getString(R.string.yoga_choices), primary = true, parent = panel) { yogaHome() }.tag = "yoga-return"
}

/** Offers to copy the session to Health Connect when this phone's health data is linked to the current person. */
private fun MainActivity.healthSaveButton(panel: LinearLayout, start: Instant, end: Instant, title: String) {
    if (healthStatus() != androidx.health.connect.client.HealthConnectClient.SDK_AVAILABLE) return
    if (!sourceLinked(healthSourceScope()) || java.time.Duration.between(start, end).seconds < 60) return
    val save = button(getString(R.string.yoga_hc_save), parent = panel, look = ActionTone.TONAL) {}
    save.tag = "yoga-health-save"
    save.setOnClickListener {
        save.isEnabled = false
        fun write() = later(save, { writeExerciseSession(start, end, title, YOGA_SESSION) }) { saved ->
            if (saved == true) { save.text = getString(R.string.yoga_hc_saved) } else { save.isEnabled = true; snack(getString(R.string.hc_failed)) }
        }
        later(save, { HealthReader(applicationContext).granted() }) { granted ->
            when {
                granted == null -> { save.isEnabled = true; snack(getString(R.string.hc_failed)) }
                HEALTH_WRITE_EXERCISE in granted -> write()
                else -> requestHealth(setOf(HEALTH_WRITE_EXERCISE)) { now ->
                    if (HEALTH_WRITE_EXERCISE in now) write() else { save.isEnabled = true; snack(getString(R.string.hc_denied)) }
                }
            }
        }
    }
}

/** Side view of a pose, with the chair, support or wall it uses. */
private class YogaFigure(context: Context, private val pose: IntArray, private val prop: YogaProp) : View(context) {
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND }
    private val ink = context.getColor(R.color.ink)
    private val accent = context.getColor(R.color.accent)
    private val muted = context.getColor(R.color.muted)

    private fun Canvas.line(x: Float, y: Float, x2: Float, y2: Float, colour: Int, width: Float = 4f) {
        pen.color = colour; pen.strokeWidth = width; drawLine(x, y, x2, y2, pen)
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val factor = minOf(width / 112f, height / 112f)
        canvas.save()
        canvas.translate((width - 100 * factor) / 2, (height - 110 * factor) / 2)
        canvas.scale(factor, factor)
        fun x(i: Int) = pose[2 * i].toFloat()
        fun y(i: Int) = pose[2 * i + 1].toFloat()
        fun link(i: Int, j: Int, colour: Int = ink) = canvas.line(x(i), y(i), x(j), y(j), colour)
        canvas.line(4f, 102f, 98f, 102f, muted, 1f)
        when (prop) {
            YogaProp.SEAT -> { canvas.line(26f, 74f, 50f, 74f, muted, 3f); canvas.line(26f, 40f, 26f, 102f, muted, 3f); canvas.line(48f, 74f, 48f, 102f, muted, 3f) }
            YogaProp.SUPPORT -> { canvas.line(26f, 44f, 26f, 102f, muted, 3f); canvas.line(10f, 72f, 26f, 72f, muted, 3f); canvas.line(10f, 72f, 10f, 102f, muted, 3f) }
            YogaProp.WALL -> canvas.line(78f, 30f, 78f, 102f, muted, 3f)
            else -> Unit
        }
        if (pose.size == 18) { link(4, 7, muted); link(7, 8, muted) }
        link(1, 4, accent)
        link(1, 2); link(2, 3)
        link(4, 5); link(5, 6)
        if (prop != YogaProp.LYING && prop != YogaProp.WALL) canvas.line(x(6), y(6), x(6) + 8, y(6), ink)
        pen.color = ink
        pen.style = Paint.Style.STROKE
        pen.strokeWidth = 3f
        canvas.drawCircle(x(0), y(0), 6f, pen)
        pen.style = Paint.Style.FILL
        canvas.restore()
    }
}
