package jumpscan.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.LinearLayout
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.WeightRecord
import org.json.JSONArray
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

internal const val HUAWEI_IMPORT_REQUEST = 83
private const val PERSONAL_HEALTH = "personal-device"
private const val HUAWEI_HISTORY = "huawei.motion.history"

internal fun Context.healthSourceScope(): String? {
    todayAccount()?.takeIf { it.id > 0 }?.let { return it.healthKey }
    return PERSONAL_HEALTH.takeIf { getSharedPreferences("account", Context.MODE_PRIVATE).getString("token", "").isNullOrEmpty() }
}

internal fun Context.sourceLinked(scope: String?) = scope != null && scope == healthSourceScope() &&
    getSharedPreferences("health", Context.MODE_PRIVATE).getString(HEALTH_OWNER, null) == scope

internal fun Context.healthPublisher(): String? = scopedProfileStore("health-source").getString("health.publisher", null)
    ?.takeIf { it == SAMSUNG_HEALTH || it == MI_FITNESS }

internal fun Context.healthPublisherLabel(packageName: String): String = when (packageName) {
    SAMSUNG_HEALTH -> "Samsung Health"
    MI_FITNESS -> "Mi Fitness"
    "com.huawei.health" -> "Huawei Health"
    else -> runCatching { packageManager.getApplicationLabel(packageManager.getApplicationInfo(packageName, 0)).toString() }
        .getOrDefault(packageName)
}

internal fun MainActivity.healthSourceControls(parent: LinearLayout) {
    button(getString(R.string.hs_title), parent = parent, look = ActionTone.TONAL) {
        val scope = healthSourceScope()
        if (scope == null) snack(getString(R.string.hc_link_sign_in)) else healthSourceSheet(scope)
    }.tag = "health-apps"
    if (healthSourceScope() != PERSONAL_HEALTH) return
    val summary = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    parent.addView(summary)
    val profile = scopedProfileStore("health-source")
    val health = getSharedPreferences("health", Context.MODE_PRIVATE)
    val changes = android.content.SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == null || key in setOf(HUAWEI_HISTORY, "health.publisher", HEALTH_OWNER, HUAWEI_LIVE_OWNER)) personalHealthSummary(summary)
    }
    // A selection, import or unlink in the sheet updates the still-visible Today screen immediately.
    summary.addOnAttachStateChangeListener(object : android.view.View.OnAttachStateChangeListener {
        override fun onViewAttachedToWindow(view: android.view.View) {
            profile.registerOnSharedPreferenceChangeListener(changes)
            health.registerOnSharedPreferenceChangeListener(changes)
            personalHealthSummary(summary)
        }
        override fun onViewDetachedFromWindow(view: android.view.View) {
            profile.unregisterOnSharedPreferenceChangeListener(changes)
            health.unregisterOnSharedPreferenceChangeListener(changes)
        }
    })
    if (summary.isAttachedToWindow) {
        profile.registerOnSharedPreferenceChangeListener(changes)
        health.registerOnSharedPreferenceChangeListener(changes)
        personalHealthSummary(summary)
    }
}

internal fun huaweiActivityMinutes(sessions: List<HuaweiSession>, day: LocalDate, zone: ZoneId): Long {
    val dayStart = day.atStartOfDay(zone).toInstant().toEpochMilli()
    val dayEnd = day.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
    val totalMs = sessions.sumOf { session ->
        val start = session.start.toEpochMilli()
        (minOf(start + session.durationMs, dayEnd) - maxOf(start, dayStart)).coerceAtLeast(0L)
    }
    return totalMs / 60_000
}

private fun MainActivity.personalHealthSummary(summary: LinearLayout) {
    summary.removeAllViews()
    if (healthSourceScope() != PERSONAL_HEALTH) return
    val zone = ZoneId.systemDefault()
    val day = LocalDate.now(zone)
    val minutes = huaweiActivityMinutes(savedHuaweiSessions(), day, zone)
    if (minutes > 0) text(getString(R.string.hs_huawei_minutes, minutes), 14, parent = summary)
    huaweiTodaySteps(summary, PERSONAL_HEALTH)
    if (!sourceLinked(PERSONAL_HEALTH) || healthStatus() != HealthConnectClient.SDK_AVAILABLE) return
    val publisher = healthPublisher()
    val value = text("", 14, parent = summary).apply { visibility = android.view.View.GONE }
    val reader = HealthReader(applicationContext, publisher = publisher)
    value.post {
        later(value, { reader.steps(reader.granted()) }) { steps ->
            if (steps != null && sourceLinked(PERSONAL_HEALTH) && publisher == healthPublisher() && day == java.time.LocalDate.now()) {
                value.text = getString(R.string.hs_source_steps, steps, publisher?.let(::healthPublisherLabel) ?: getString(R.string.hc_title))
                value.visibility = android.view.View.VISIBLE
            }
        }
    }
}

internal fun MainActivity.healthSourceSheet(scope: String) {
    if (healthSourceScope() != scope) return
    bottomSheet(getString(R.string.hs_title)) { dialog, panel ->
        val selected = healthPublisher()
        val name = selected?.let(::healthPublisherLabel) ?: getString(R.string.hs_all)
        text(getString(R.string.hs_source_now, name), 17, parent = panel)
        text(getString(R.string.hs_vendor_hint), 14, parent = panel)
        for (source in listOf(SAMSUNG_HEALTH, MI_FITNESS, null)) {
            val label = source?.let(::healthPublisherLabel) ?: getString(R.string.hs_all)
            button(label, parent = panel, look = if (selected == source) ActionTone.TONAL else ActionTone.TEXT) {
                if (healthSourceScope() == scope) {
                    scopedProfileStore("health-source").edit().putString("health.publisher", source).apply()
                    healthSteps = null
                    dialog.dismiss()
                    healthSourceSheet(scope)
                }
            }
        }
        val sdk = healthStatus()
        if (sdk == HealthConnectClient.SDK_AVAILABLE) {
            button(getString(if (sourceLinked(scope)) R.string.hs_read else R.string.hs_allow), primary = true, parent = panel) {
                if (healthSourceScope() != scope) return@button
                dialog.dismiss()
                if (sourceLinked(scope)) showProviderPreview(scope) else {
                    bottomSheet(getString(R.string.hc_link_title)) { link, body ->
                        text(getString(R.string.hs_link_note), 16, parent = body)
                        button(getString(R.string.hc_link_confirm), primary = true, parent = body) {
                            link.dismiss()
                            if (scope == healthSourceScope()) {
                                getSharedPreferences("health", Context.MODE_PRIVATE).edit().putString(HEALTH_OWNER, scope).apply()
                                showProviderPreview(scope)
                            }
                        }
                    }
                }
            }
            button(getString(R.string.hs_permissions), parent = panel, look = ActionTone.TEXT) {
                try { startActivity(Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS)) }
                catch (_: android.content.ActivityNotFoundException) { snack(getString(R.string.hc_unavailable)) }
            }
        } else text(getString(if (inHealthProfile()) R.string.hc_profile else R.string.hs_hc_missing), 14, parent = panel)
        if (sourceLinked(scope)) button(getString(R.string.hc_unlink), parent = panel, look = ActionTone.TEXT) {
            if (healthSourceScope() == scope) { unlinkHealth(); healthSteps = null; dialog.dismiss(); healthSourceSheet(scope) }
        }
        huaweiLiveControls(panel, scope) { dialog.dismiss() }
        text(getString(R.string.hs_huawei_hint), 14, parent = panel)
        button(getString(R.string.hs_huawei_open), parent = panel) {
            if (healthSourceScope() != scope) return@button
            val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
            huaweiImportOwner = scope
            dialog.dismiss()
            if (runCatching { startActivityForResult(pick, HUAWEI_IMPORT_REQUEST) }.isFailure) {
                huaweiImportOwner = null; snack(getString(R.string.hs_file_error))
            }
        }
        if (savedHuaweiSessions().isNotEmpty()) button(getString(R.string.hs_huawei_history), parent = panel) {
            if (scope == healthSourceScope()) { dialog.dismiss(); reviewHuawei(scope, savedHuaweiSessions(), saved = true) }
        }
    }
}

private data class ProviderPreview(val steps: Long?, val checkin: HealthCheckin, val sessions: List<HealthSession>)

private fun MainActivity.showProviderPreview(scope: String) {
    if (!sourceLinked(scope)) return
    val publisher = healthPublisher()
    bottomSheet(getString(R.string.hs_read)) { _, panel ->
        val output = text(getString(R.string.feature_loading), 15, parent = panel)
        val reader = HealthReader(applicationContext, publisher = publisher)
        val needed = HEALTH_READ - HealthPermission.getReadPermission(WeightRecord::class)
        fun refresh(ask: Boolean) {
            if (!sourceLinked(scope) || healthPublisher() != publisher) return
            later(output, { reader.granted() }) { granted ->
                if (!sourceLinked(scope) || healthPublisher() != publisher) return@later
                when {
                    granted == null -> output.text = getString(R.string.hc_failed)
                    ask && granted.none { it in needed } -> requestHealth(needed) { refresh(false) }
                    granted.none { it in needed } -> output.text = getString(R.string.hc_denied)
                    else -> later(output, {
                        check(sourceLinked(scope))
                        ProviderPreview(reader.steps(granted), reader.checkin(granted), reader.sessions(granted))
                    }) receive@{ found ->
                        if (!sourceLinked(scope) || publisher != healthPublisher()) return@receive
                        if (found == null) { output.text = getString(R.string.hc_failed); return@receive }
                        val values = mutableListOf<String>()
                        found.steps?.let { values += getString(R.string.hs_today_steps, it) }
                        val checkin = found.checkin
                        val recorded = listOfNotNull(
                            checkin.restingHr?.let { R.string.hc_p_resting to getString(if (checkin.estimated) R.string.hs_estimated_pulse else R.string.hs_pulse, it) },
                            checkin.hrv?.let { R.string.hc_p_hrv to getString(R.string.hs_hrv, short(it)) },
                            checkin.bedtime?.let { R.string.hc_p_sleep to getString(R.string.hs_sleep, it, checkin.wakeTime) })
                        for ((label, value) in recorded) {
                            val source = checkin.sources.firstOrNull { it.first == label }?.second ?: continue
                            values += getString(R.string.hs_with_source, value, healthPublisherLabel(source.publisher),
                                localDateTime(source.at.toString(), locale))
                        }
                        found.sessions.distinctBy { it.start }.sortedByDescending { it.start }.take(5).forEach {
                            values += getString(R.string.hs_with_source, getString(R.string.hs_session, sessionName(it), it.minutes),
                                healthPublisherLabel(it.origin), localDateTime(it.start.toString(), locale))
                        }
                        output.text = if (values.isEmpty()) getString(R.string.hs_empty) else values.joinToString("\n\n")
                    }
                }
            }
        }
        output.post { refresh(true) }
    }
}

internal fun MainActivity.handleHuaweiFile(resultCode: Int, uri: Uri?) {
    val scope = huaweiImportOwner
    huaweiImportOwner = null
    if (resultCode != Activity.RESULT_OK || uri?.scheme != "content" || scope == null || scope != healthSourceScope()) return
    val host = page
    later(host, {
        contentResolver.openInputStream(uri)?.use { readHuaweiSessions(it) } ?: error("No stream")
    }) { records ->
        if (scope != healthSourceScope()) return@later
        when {
            records == null -> snack(getString(R.string.hs_file_error))
            records.isEmpty() -> snack(getString(R.string.hs_huawei_empty))
            else -> reviewHuawei(scope, records, saved = false)
        }
    }
}

internal fun Context.savedHuaweiSessions(): List<HuaweiSession> {
    val rows = runCatching { JSONArray(scopedProfileStore("health-source").getString(HUAWEI_HISTORY, "[]")) }.getOrNull() ?: return emptyList()
    val now = Instant.now()
    return (0 until rows.length()).mapNotNull { i ->
        val row = rows.optJSONObject(i) ?: return@mapNotNull null
        HuaweiSession.from(row.optLong("startTime"), row.optLong("totalTime"), row.optInt("sportType", -1), now)
    }.sortedByDescending { it.start }
}

internal fun Context.storeHuaweiSessions(scope: String, records: List<HuaweiSession>) {
    if (scope != healthSourceScope()) return
    val newest = (records + savedHuaweiSessions()).distinctBy { it.start }.sortedByDescending { it.start }.take(HUAWEI_PREVIEW_LIMIT)
    scopedProfileStore("health-source").edit().putString(HUAWEI_HISTORY, JSONArray(newest.map { it.json() }).toString()).apply()
}

private fun MainActivity.reviewHuawei(scope: String, records: List<HuaweiSession>, saved: Boolean) {
    if (scope != healthSourceScope()) return
    bottomSheet(getString(if (saved) R.string.hs_huawei_history else R.string.hs_huawei_preview)) { dialog, panel ->
        text(getString(R.string.hs_huawei_review, records.size), 14, parent = panel)
        if (!saved) button(getString(R.string.hs_save_local), primary = true, parent = panel) {
            if (scope != healthSourceScope()) return@button
            storeHuaweiSessions(scope, records)
            dialog.dismiss()
            reviewHuawei(scope, savedHuaweiSessions(), saved = true)
        }
        if (saved) button(getString(R.string.hs_forget), parent = panel, look = ActionTone.TEXT) {
            bottomSheet(getString(R.string.hs_forget)) { confirm, box ->
                button(getString(R.string.hs_forget_confirm), parent = box) {
                    if (scope == healthSourceScope()) scopedProfileStore("health-source").edit().remove(HUAWEI_HISTORY).apply()
                    confirm.dismiss(); dialog.dismiss()
                }
            }
        }
        val handled = if (todayAccount()?.id?.let { it > 0 } == true) handledSessions().toSet() else emptySet()
        records.forEach { row ->
            val kind = getString(when (row.sport) {
                5, 2, 282 -> R.string.hc_walk
                4, 101 -> R.string.hc_run
                3 -> R.string.hc_bike
                102, 104, 262 -> R.string.hc_swim
                else -> R.string.hc_workout
            })
            text(getString(R.string.hs_with_source, getString(R.string.hs_session, kind, row.minutes), "Huawei Health",
                localDateTime(row.start.toString(), locale)), 15, parent = panel)
            if (saved && todayAccount()?.id?.let { it > 0 } == true &&
                handled.none { kotlin.math.abs(it.epochSecond - row.start.epochSecond) <= 300 }) {
                button(getString(R.string.hs_use_log), parent = panel, look = ActionTone.TEXT) {
                    if (healthSourceScope() != scope) return@button
                    dialog.dismiss()
                    sessionsScreen(row.start.atZone(ZoneId.systemDefault()).toLocalDate().toString(),
                        minutes = row.minutes.toString(), healthStart = row.start, healthOrigin = "Huawei Health")
                }
            }
        }
    }
}
