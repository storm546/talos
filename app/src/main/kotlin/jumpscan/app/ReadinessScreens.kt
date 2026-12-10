package jumpscan.app

import android.app.TimePickerDialog
import android.text.InputType
import android.widget.LinearLayout
import android.widget.RadioButton
import org.json.JSONObject
import java.util.concurrent.Executors
import kotlin.math.exp

// Readiness, sessions per day and load (SPEC 9). The server computes every number; these views show them.

private val readinessWork = Executors.newSingleThreadExecutor()
internal val sessionKinds = listOf("practice" to R.string.rd_kind_practice, "gym" to R.string.rd_kind_gym,
    "match" to R.string.rd_kind_match, "conditioning" to R.string.rd_kind_conditioning, "other" to R.string.rd_kind_other)

/** Load in the background and show the result only while `view` is still on screen. */
internal fun <T> MainActivity.later(view: android.view.View, load: () -> T, show: (T?) -> Unit) {
    val host = page
    readinessWork.submit {
        val result = runCatching(load).getOrNull()
        runOnUiThread { if (!isDestroyed && page === host && view.isAttachedToWindow) {
            // An unexpected reply shows the offline state instead of closing the app.
            try { show(result) } catch (_: Exception) { if (result != null) runCatching { show(null) } }
        } }
    }
}

internal fun MainActivity.readinessLabel(status: String) = getString(when (status) {
    "good" -> R.string.rd_good
    "take_care" -> R.string.rd_take_care
    "still_learning" -> R.string.rd_still_learning
    "no_data" -> R.string.rd_no_data
    else -> R.string.rd_normal
})

private fun MainActivity.readinessChip(status: String, parent: LinearLayout) = when (status) {
    "good" -> statusChip(readinessLabel(status), R.color.ready_surface, R.color.ready, parent)
    "take_care" -> statusChip(readinessLabel(status), R.color.notice, R.color.warning, parent)
    "normal" -> statusChip(readinessLabel(status), R.color.hover, R.color.ink, parent)
    else -> statusChip(readinessLabel(status), R.color.hover, R.color.muted, parent)
}

internal fun MainActivity.factorValue(factor: JSONObject): String? {
    if (factor.isNull("value")) return null
    val value = factor.getDouble("value")
    return when (factor.getString("key")) {
        "wellbeing" -> getString(R.string.rd_value_points, metricNumber(value, "training_minutes", locale))
        "resting_hr" -> getString(R.string.rd_value_bpm, metricNumber(value, "training_minutes", locale))
        "hrv" -> getString(R.string.rd_value_ms, metricNumber(exp(value), "training_minutes", locale))
        "jump" -> getString(R.string.rd_value_cm, metricNumber(value, "jump_height_cm", locale))
        else -> getString(R.string.rd_value_sleep, metricNumber(value, "training_minutes", locale),
            metricNumber(factor.getJSONObject("sleep").getDouble("hours"), "hours", locale))
    }
}

internal fun MainActivity.factorState(factor: JSONObject): String = when (factor.getString("state")) {
    "better" -> getString(R.string.rd_state_better)
    "worse" -> getString(R.string.rd_state_worse)
    "usual" -> getString(R.string.rd_state_usual)
    "learning" -> factor.getJSONObject("baseline").let { getString(R.string.rd_state_learning, it.getInt("n"), it.getInt("needed")) }
    else -> getString(R.string.rd_state_missing)
}

internal val factorLabels = mapOf("wellbeing" to R.string.rd_wellbeing, "resting_hr" to R.string.rd_resting_hr,
    "hrv" to R.string.rd_hrv, "jump" to R.string.rd_jump, "sleep" to R.string.rd_sleep)

/** The morning jump check: today's trials, the best valid one against the usual, and the record button. */
internal fun MainActivity.readinessCheck() {
    val requestedDay = todayLocal()
    layout(getString(R.string.rd_check), "readiness")
    page.tag = requestedDay
    text(getString(R.string.rd_check_intro), 14)
    glossary(R.string.glossary_term_starting_point, R.string.glossary_starting_point)
    val status = text(getString(R.string.rd_loading), 14)
    val ruler = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    page.addView(ruler)
    button(getString(R.string.rd_record), primary = true) { startReadinessJump() }.apply { minHeight = dp(56) }
    val api = featureApi(); val id = athleteId()
    later(status, { api.obj("/api/athletes/$id/readiness?days=1&day=$requestedDay").getJSONArray("days").getJSONObject(0) }) { day ->
        if (refreshReadinessAfterDateChange()) return@later
        if (day == null || day.optString("day") != requestedDay) {
            status.text = getString(R.string.rd_offline)
            return@later
        }
        val jump = day.getJSONArray("factors").objects().first { it.getString("key") == "jump" }
        val base = jump.getJSONObject("baseline")
        val usual = if (base.getBoolean("ready")) base.getDouble("mean") else null
        status.text = if (jump.isNull("value")) getString(R.string.rd_no_jump_today) else factorState(jump).replaceFirstChar { it.titlecase(locale) }
        if (!jump.isNull("value")) ruler.addView(HeightRule(this, recordJump(jump.getDouble("value")), listOfNotNull(usual)),
            LinearLayout.LayoutParams(-1, dp(138)))
        val group = settingsGroup(ruler)
        valueRow(getString(R.string.rd_jump), factorValue(jump) ?: "—", group).setPadding(dp(16), dp(10), dp(16), dp(4))
        text(getString(R.string.rd_today_trials, jump.getInt("trials")) + "  ·  " + getString(R.string.rd_today_excluded, jump.getInt("excluded")),
            13, parent = group).setPadding(dp(16), 0, dp(16), dp(4))
        text(if (usual != null) getString(R.string.rd_usual, metricNumber(usual, "jump_height_cm", locale),
                metricNumber(jump.optDouble("threshold", 0.0), "jump_height_cm", locale))
            else getString(R.string.rd_usual_learning, base.getInt("n"), base.getInt("needed")), 13, parent = group)
            .setPadding(dp(16), 0, dp(16), dp(12))
        readinessChip(day.getString("status"), row(ruler, top = 10, center = true))
    }
    text(getString(R.string.rd_not_advice), 12)
}

/** Sessions of one day with type, minutes and RPE; adding one goes through the offline queue. */
internal fun MainActivity.sessionsScreen(day: String = todayLocal(), message: String? = null, minutes: String = "",
                                        healthStart: java.time.Instant? = null, prefillRest: Boolean = false, healthOrigin: String? = null) {
    layout(getString(R.string.rd_sessions_title), "sessions")
    dayPicker(day) { sessionsScreen(it) }
    featureError(message)
    val list = card()
    section(R.string.rd_sessions_day, list)
    val loading = text(getString(R.string.feature_loading), 14, parent = list)
    val api = featureApi()
    later(list, { api.array("/api/training-sessions?from=$day&to=$day") }) { rows ->
        loading.text = when { rows == null -> getString(R.string.rd_offline); rows.isEmpty() -> getString(R.string.rd_sessions_empty); else -> "" }
        if (rows.isNullOrEmpty()) return@later
        list.removeView(loading)
        rows.forEach { session ->
            val line = row(list, center = true).apply { setPadding(0, dp(6), 0, dp(6)) }
            val rest = session.getInt("minutes") == 0 && session.getInt("rpe") == 0
            val label = getString(if (rest) R.string.rd_logged_rest else
                sessionKinds.firstOrNull { it.first == session.getString("kind") }?.second ?: R.string.rd_kind_other)
            val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            line.addView(column, LinearLayout.LayoutParams(0, -2, 1f))
            text(if (session.getString("source") == "checkin") label + " · " + getString(R.string.rd_from_checkin) else label, 16, parent = column).setPadding(0, 0, 0, 0)
            text(getString(R.string.rd_session_line, session.getInt("minutes"), session.getInt("rpe"), session.getInt("load")), 13, parent = column)
                .apply { instrumentType(numeric = true); setPadding(0, 0, 0, 0) }
            if (session.getString("source") != "checkin") button(getString(R.string.rd_delete), parent = line, look = ActionTone.TEXT) {
                work(getString(R.string.feature_saving), { api.send("DELETE", "/api/training-sessions/${session.getLong("id")}") },
                    { sessionsScreen(day) }, { sessionsScreen(day, it) })
            }.layoutParams = LinearLayout.LayoutParams(-2, -2)
        }
    }
    val form = card()
    section(R.string.rd_add_session, form)
    if (healthStart != null) text(healthOrigin?.let { getString(R.string.hs_import_note, it) } ?: getString(R.string.hc_session_note), 14, parent = form)
    var kind = if (prefillRest) "other" else "practice"
    val choices = mutableListOf<RadioButton>()
    sessionKinds.chunked(3).forEach { chunk ->
        val line = row(form).apply { setPadding(0, dp(4), 0, 0) }
        chunk.forEach { (key, label) ->
            val choice = RadioButton(this).apply {
                tag = key; text = getString(label); textSize = 14f; isChecked = key == kind; segment()
                setOnClickListener { kind = key; choices.forEach { other -> other.isChecked = other === this } }
            }
            choices += choice
            line.addView(choice, LinearLayout.LayoutParams(0, -2, 1f).apply { marginEnd = dp(4) })
        }
        repeat(3 - chunk.size) { line.addView(android.view.View(this), LinearLayout.LayoutParams(0, 0, 1f)) }
    }
    val minutesField = field(getString(R.string.rd_minutes), if (prefillRest) "0" else minutes, InputType.TYPE_CLASS_NUMBER, form)
    val rpe = field(getString(R.string.rd_rpe), if (prefillRest) "0" else "", InputType.TYPE_CLASS_NUMBER, form)
    if (healthStart == null) button(getString(R.string.rd_mark_no_training), parent = form, look = ActionTone.TEXT) {
        kind = "other"
        choices.forEach { it.isChecked = it.tag == kind }
        minutesField.setText("0")
        rpe.setText("0")
    }.tag = "training-mark-rest"
    button(getString(R.string.rd_save_session), primary = true, parent = form) {
        val m = minutesField.value().toIntOrNull(); val r = rpe.value().toIntOrNull()
        if (m == null || m !in 0..600 || r == null || r !in 0..10) { snack(getString(R.string.rd_session_invalid)); return@button }
        saveFeature(FeatureWrite.SESSION, JSONObject().put("day", day).put("kind", kind).put("minutes", m).put("rpe", r), day) { status, note ->
            if (status == R.string.feature_saved || status == R.string.saved_pending) healthStart?.let { handleSession(it) }
            sessionsScreen(day, note)
        }
    }
    loadChart(day)
}

private fun MainActivity.loadChart(day: String) {
    val panel = card()
    section(R.string.rd_load_chart, panel)
    val api = featureApi(); val id = athleteId()
    val status = text(getString(R.string.feature_loading), 14, parent = panel)
    later(panel, { api.obj("/api/athletes/$id/load?days=28&day=$day") }) { load ->
        if (load == null) { status.text = getString(R.string.rd_offline); return@later }
        panel.removeView(status)
        val daily = load.getJSONArray("daily").objects()
        val short = java.time.format.DateTimeFormatter.ofPattern(if (locale.language == "bg") "dd.MM" else "d MMM", locale)
        fun label(row: JSONObject) = java.time.LocalDate.parse(row.getString("day")).format(short)
        val values = daily.map { row ->
            if (row.has("logged_load")) (row.opt("logged_load") as? Number)?.toDouble()
            else row.optDouble("load").takeIf { it.isFinite() && (it != 0.0 || row.optInt("sessions") > 0) }
        }
        text(getString(R.string.rd_logged_days, values.count { it != null }, values.size), 14, parent = panel)
        if (values.any { it != null }) {
            panel.addView(SeriesPlot(this, values, dots = values.map { it?.takeIf { it == 0.0 } },
                first = label(daily.first()), last = label(daily.last())), LinearLayout.LayoutParams(-1, dp(170)))
            button(getString(R.string.rd_load_values), parent = panel, look = ActionTone.TEXT) {
                bottomSheet(getString(R.string.rd_load_values)) { _, detail ->
                    daily.indices.reversed().forEach { index ->
                        valueRow(label(daily[index]), values[index]?.let { metricNumber(it, "training_minutes", locale) }
                            ?: getString(R.string.rd_load_unlogged), detail)
                    }
                }
            }
        } else text(getString(R.string.rd_load_empty), 14, parent = panel)
        val week = load.getJSONArray("weeks").objects().lastOrNull()
        val ratio = load.getJSONObject("acute_chronic")
        fun number(value: Any?, key: String) = (value as? Number)?.let { metricNumber(it.toDouble(), key, locale) } ?: "—"
        statGrid(listOf(
            Triple(getString(R.string.rd_week_load),
                number(week?.takeUnless { it.optInt("logged_days", -1) == 0 }?.opt("load"), "training_minutes"), ""),
            Triple(getString(R.string.rd_monotony), number(week?.opt("monotony")?.takeIf { it != JSONObject.NULL }, "knee_ankle_ratio"), ""),
            Triple(getString(R.string.rd_strain), number(week?.opt("strain")?.takeIf { it != JSONObject.NULL }, "training_minutes"), ""),
            Triple(getString(R.string.rd_ratio), if (ratio.getBoolean("ready")) number(ratio.opt("ratio")?.takeIf { it != JSONObject.NULL }, "knee_ankle_ratio")
                else getString(R.string.rd_ratio_learning, ratio.getInt("days")), "")), parent = panel)
        text(getString(R.string.rd_load_note), 12, parent = panel)
        glossary(R.string.glossary_term_load, R.string.glossary_load, panel)
    }
}

/** Daily reminder time, kept on the phone; the alarm posts a local notification (no push service). */
internal fun MainActivity.reminderControl(parent: LinearLayout = page) {
    val owner = todayAccount()?.takeIf { it.id > 0 } ?: return
    val minutes = reminderMinutes(owner) ?: -1
    val group = settingsGroup(parent)
    val value = if (minutes < 0) getString(R.string.rd_reminder_off) else getString(R.string.rd_reminder_at, "%02d:%02d".format(minutes / 60, minutes % 60))
    fun pick(start: Int) {
        TimePickerDialog(this, { _, hour, minute ->
            if (owner != todayAccount()) return@TimePickerDialog
            setReminder(owner, hour * 60 + minute)
            if (android.os.Build.VERSION.SDK_INT >= 33 &&
                checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED)
                requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 41)
            checkin()
        }, start / 60, start % 60, true).show()
    }
    settingRow("checkin", getString(R.string.rd_reminder), value, group) {
        pick(if (minutes < 0) 7 * 60 + 30 else minutes)
    }
    val timing = LinearLayout(this).also { it.orientation = LinearLayout.VERTICAL; group.addView(it) }
    val offer = LinearLayout(this).also { it.orientation = LinearLayout.VERTICAL; timing.addView(it) }
    fun showOffer() {
        offer.removeAllViews()
        val suggested = suggestedReminder(owner) ?: return
        if (suggested != minutes) button(getString(R.string.adaptive_reminder_offer,
            "%02d:00".format(suggested / 60)), parent = offer) { pick(suggested) }
    }
    val toggle = android.widget.CheckBox(this).apply {
        text = getString(R.string.adaptive_reminder_learn)
        isChecked = reminderLearning(owner)
        setOnCheckedChangeListener { _, checked ->
            setReminderLearning(owner, checked)
            showOffer()
        }
    }
    timing.addView(toggle, 0)
    text(getString(R.string.adaptive_reminder_note), 14, parent = timing)
    showOffer()
    if (minutes >= 0) {
        divider(group)
        settingRow("signout", getString(R.string.rd_reminder_stop), null, group, subtle = true) {
            if (owner == todayAccount()) { setReminder(owner, null); checkin() }
        }
    }
}
