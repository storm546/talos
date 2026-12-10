package jumpscan.app

import android.app.AlertDialog
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.Spinner
import org.json.JSONObject
import java.time.LocalDate
import java.util.Locale

/** Optional 1-5 self-ratings for one day; 0 means not rated. */
internal data class WellbeingDay(val sleep: Int = 0, val energy: Int = 0)

internal data class WellbeingSummary(val energyMean: Double?, val energyDays: Int, val pattern: WellbeingPattern?)

internal data class WellbeingPattern(val lowDays: Int, val goodDays: Int, val lowEnergy: Double, val goodEnergy: Double,
    val recentLow: Int, val recentGood: Int, val priorLow: Int, val priorGood: Int)

private const val WELLBEING_KEY = "wellbeing_days"
internal const val WELLBEING_KEEP = 42

internal fun parseWellbeing(raw: String?): Map<LocalDate, WellbeingDay> = runCatching {
    val json = JSONObject(raw ?: return emptyMap())
    json.keys().asSequence().mapNotNull { key ->
        val row = json.optJSONArray(key) ?: return@mapNotNull null
        val day = WellbeingDay(row.optInt(0).takeIf { it in 1..5 } ?: 0, row.optInt(1).takeIf { it in 1..5 } ?: 0)
        if (day.sleep == 0 && day.energy == 0) null else LocalDate.parse(key) to day
    }.toMap()
}.getOrDefault(emptyMap())

/** Retain the last six calendar weeks, including today. Missing dates do not extend retention. */
internal fun trimWellbeing(days: Map<LocalDate, WellbeingDay>, today: LocalDate): Map<LocalDate, WellbeingDay> =
    days.filterKeys { it in today.minusDays(WELLBEING_KEEP - 1L)..today }

internal fun encodeWellbeing(days: Map<LocalDate, WellbeingDay>): String {
    val json = JSONObject()
    days.forEach { (date, day) -> json.put(date.toString(), org.json.JSONArray().put(day.sleep).put(day.energy)) }
    return json.toString()
}

/** Only the last 7 local days (today included) may be written or removed. */
internal fun wellbeingEditable(day: LocalDate, today: LocalDate) = !day.isAfter(today) && !day.isBefore(today.minusDays(6))

internal fun summarizeWellbeing(days: Map<LocalDate, WellbeingDay>, today: LocalDate): WellbeingSummary {
    val week = (0L..6L).mapNotNull { days[today.minusDays(it)]?.energy?.takeIf { e -> e > 0 } }
    fun span(from: Long, to: Long) = days.filter { (d, v) ->
        !d.isAfter(today.minusDays(from)) && !d.isBefore(today.minusDays(to)) && v.sleep > 0 && v.energy > 0
    }.values
    val recent = span(0, 20)
    val prior = span(21, 41)
    fun low(rows: Collection<WellbeingDay>) = rows.filter { it.sleep <= 2 }
    fun good(rows: Collection<WellbeingDay>) = rows.filter { it.sleep >= 4 }
    fun mean(rows: List<WellbeingDay>) = rows.sumOf { it.energy }.toDouble() / rows.size
    val periods = listOf(recent, prior)
    val ok = periods.all { low(it).size >= 2 && good(it).size >= 2 && mean(good(it)) - mean(low(it)) >= 1.0 }
    val pattern = if (!ok) null else {
        val lows = periods.flatMap { low(it) }
        val goods = periods.flatMap { good(it) }
        WellbeingPattern(lows.size, goods.size, mean(lows), mean(goods),
            low(recent).size, good(recent).size, low(prior).size, good(prior).size)
    }
    return WellbeingSummary(if (week.isEmpty()) null else week.average(), week.size, pattern)
}

internal fun android.content.Context.wellbeingDays(today: LocalDate = LocalDate.now()): Map<LocalDate, WellbeingDay> {
    val store = starterStore()
    val days = parseWellbeing(store.getString(WELLBEING_KEY, null))
    val recent = trimWellbeing(days, today)
    if (recent.size != days.size) store.edit().putString(WELLBEING_KEY, encodeWellbeing(recent)).apply()
    return recent
}

/** Returns false (and writes nothing) when the day is outside the editable week or nothing was chosen. */
internal fun android.content.Context.saveWellbeing(day: LocalDate, value: WellbeingDay, today: LocalDate): Boolean {
    if (!wellbeingEditable(day, today) || value.sleep !in 0..5 || value.energy !in 0..5 || (value.sleep == 0 && value.energy == 0)) return false
    starterStore().edit().putString(WELLBEING_KEY, encodeWellbeing(wellbeingDays(today) + (day to value))).apply()
    return true
}

internal fun android.content.Context.removeWellbeing(day: LocalDate, today: LocalDate): Boolean {
    if (!wellbeingEditable(day, today)) return false
    starterStore().edit().putString(WELLBEING_KEY, encodeWellbeing(wellbeingDays(today) - day)).apply()
    return true
}

internal fun android.content.Context.clearWellbeing() = starterStore().edit().remove(WELLBEING_KEY).apply()

internal fun MainActivity.personalWellbeingCard(parent: LinearLayout, onEnergyChanged: ((Int?) -> Unit)?) {
    val owner = todayAccount()
    val locale = resources.configuration.locales[0] ?: Locale.getDefault()
    val panel = card(parent).apply { tag = "wellbeing-card" }
    section(R.string.wb_title, panel)
    text(getString(R.string.wb_intro), 14, parent = panel)
    val live = { owner == todayAccount() }
    val today = { LocalDate.now() }
    val days = (0L..6L).map { today().minusDays(it) }
    val start = today()
    val summary = text("", 15, parent = panel).apply { tag = "wellbeing-summary" }
    val pattern = text("", 14, parent = panel).apply { tag = "wellbeing-pattern" }
    val picker = Spinner(this).apply {
        tag = "wellbeing-day"
        contentDescription = getString(R.string.wb_day)
        adapter = ArrayAdapter(this@personalWellbeingCard, android.R.layout.simple_spinner_dropdown_item,
            days.map { localDate(it.toString(), locale) })
    }
    panel.addView(picker, LinearLayout.LayoutParams(-1, -2))

    fun scale(name: String, tag: String, low: Int, high: Int): RadioGroup {
        text(getString(R.string.wb_scale, name), 15, parent = panel)
        val group = RadioGroup(this).apply { orientation = RadioGroup.HORIZONTAL; this.tag = tag }
        (1..5).forEach { n ->
            group.addView(RadioButton(this).apply {
                id = View.generateViewId(); text = n.toString(); this.tag = "$tag-$n"
                contentDescription = getString(R.string.wb_value, name, n, 5)
            })
        }
        panel.addView(group, LinearLayout.LayoutParams(-1, -2))
        text(getString(R.string.wb_endpoints, getString(low), getString(high)), 12, parent = panel)
        return group
    }
    val sleep = scale(getString(R.string.wb_sleep), "wellbeing-sleep", R.string.wb_sleep_low, R.string.wb_sleep_high)
    val energy = scale(getString(R.string.wb_energy), "wellbeing-energy", R.string.wb_energy_low, R.string.wb_energy_high)
    fun value(group: RadioGroup, tag: String) = (1..5).firstOrNull { group.findViewWithTag<RadioButton>("$tag-$it")?.isChecked == true } ?: 0
    fun selected() = days[picker.selectedItemPosition.coerceIn(0, 6)]
    fun refresh(edited: Boolean = true) {
        val data = wellbeingDays()
        if (edited) onEnergyChanged?.invoke(data[today()]?.energy)
        val s = summarizeWellbeing(data, today())
        summary.text = if (s.energyMean == null) getString(R.string.wb_unknown)
            else getString(R.string.wb_mean, String.format(locale, "%.1f", s.energyMean), s.energyDays)
        val p = s.pattern
        pattern.text = if (p == null) getString(R.string.wb_abstain) else getString(R.string.wb_pattern, p.goodDays, p.lowDays,
            String.format(locale, "%.1f", p.goodEnergy), String.format(locale, "%.1f", p.lowEnergy))
    }
    fun load() {
        val row = wellbeingDays()[selected()] ?: WellbeingDay()
        sleep.clearCheck(); energy.clearCheck()
        if (row.sleep > 0) sleep.findViewWithTag<RadioButton>("wellbeing-sleep-${row.sleep}").isChecked = true
        if (row.energy > 0) energy.findViewWithTag<RadioButton>("wellbeing-energy-${row.energy}").isChecked = true
    }
    picker.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
        override fun onItemSelected(p: AdapterView<*>?, v: View?, i: Int, id: Long) { if (live()) load() }
        override fun onNothingSelected(p: AdapterView<*>?) {}
    }
    button(getString(R.string.wb_save), primary = true, parent = panel) {
        if (!live()) return@button
        if (saveWellbeing(selected(), WellbeingDay(value(sleep, "wellbeing-sleep"), value(energy, "wellbeing-energy")), start)) refresh()
        else summary.text = getString(R.string.wb_choose)
    }.tag = "wellbeing-save"
    button(getString(R.string.wb_remove), parent = panel) {
        if (live() && removeWellbeing(selected(), start)) { load(); refresh() }
    }.tag = "wellbeing-remove"
    button(getString(R.string.wb_clear), look = ActionTone.TEXT, parent = panel) {
        if (!live()) return@button
        AlertDialog.Builder(this).setMessage(R.string.wb_clear_confirm)
            .setNegativeButton(R.string.cancel, null)
            .setPositiveButton(R.string.wb_clear) { _, _ ->
                // The dialog may outlive an account switch; never clear another athlete's days.
                if (live()) { clearWellbeing(); load(); refresh() }
            }.show()
    }.tag = "wellbeing-clear"
    load(); refresh(edited = false)
}
