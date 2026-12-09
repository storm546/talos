package jumpscan.app

import android.view.View
import android.widget.LinearLayout
import androidx.health.connect.client.HealthConnectClient
import java.time.LocalDate
import java.time.LocalTime
import java.time.temporal.ChronoUnit
import kotlin.math.roundToInt

private data class SleepNight(val bedtime: String, val wake: String, val minutes: Int)

private fun sleepNight(bedtime: String, wake: String): SleepNight? {
    val start = runCatching { LocalTime.parse(bedtime) }.getOrNull() ?: return null
    val end = runCatching { LocalTime.parse(wake) }.getOrNull() ?: return null
    val minutes = (start.until(end, ChronoUnit.MINUTES).toInt() + 1440) % 1440
    return SleepNight(bedtime, wake, minutes)
}

private fun MainActivity.timeInBed(minutes: Int) =
    getString(R.string.sleep_duration, minutes / 60, minutes % 60)

internal fun MainActivity.sleepDetail(message: String? = null) {
    val owner = todayAccount()?.takeIf { it.id > 0 } ?: return login()
    val today = LocalDate.now()
    val week = (0L..6L).map(today::minusDays)
    val referenceStart = today.minusDays(34)
    val api = FeatureApi(owner.server, owner.token)

    layout(getString(R.string.rd_sleep), "sleep")
    if (message != null) notice(message, caution = true)
    text(getString(R.string.sleep_detail_intro), 14)
    button(getString(R.string.sleep_log), primary = true) { checkin(fromSleep = true) }
    if (healthStatus() == HealthConnectClient.SDK_AVAILABLE) text(getString(R.string.sleep_health_connect_hint), 13)

    val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    page.addView(body)
    text(getString(R.string.sleep_loading), 14, parent = body).accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    later(body, {
        api.array("/api/checkins?athlete_id=${owner.id}&from=$referenceStart&to=$today").mapNotNull { checkin ->
            val day = LocalDate.parse(checkin.getString("day"))
            sleepNight(checkin.optString("bedtime"), checkin.optString("wake_time"))?.let { day to it }
        }.toMap()
    }) { nights ->
        if (todayAccount() != owner) return@later
        body.removeAllViews()
        if (nights == null) {
            text(getString(R.string.sleep_unavailable), 14, parent = body).accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            button(getString(R.string.sleep_retry), parent = body, look = ActionTone.TEXT) { sleepDetail() }
            return@later
        }

        val thisWeek = week.mapNotNull(nights::get)
        val reference = nights.filterKeys { it >= referenceStart && it < week.last() }.values
        card(body).apply {
            section(R.string.sleep_time_in_bed, this)
            fun average(label: Int, entries: Collection<SleepNight>, days: Int) {
                val value = if (entries.isEmpty()) getString(R.string.sleep_none)
                else timeInBed(entries.map { it.minutes }.average().roundToInt())
                valueRow(getString(label), value, this)
                text(getString(R.string.sleep_nights_logged, entries.size, days), 13, parent = this)
            }
            average(R.string.sleep_week_average, thisWeek, 7)
            divider(this)
            average(R.string.sleep_reference_average, reference, 28)
        }
        card(body).apply {
            section(R.string.sleep_last_week, this)
            week.forEachIndexed { index, day ->
                if (index > 0) divider(this)
                val night = nights[day]
                valueRow(localDate(day.toString(), locale), night?.let { timeInBed(it.minutes) }
                    ?: getString(R.string.sleep_missing), this)
                if (night != null) text(getString(R.string.sleep_time_range, night.bedtime, night.wake), 13, parent = this)
            }
        }
        text(getString(R.string.sleep_history_source), 13, parent = body)
    }
}
