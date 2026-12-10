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

private data class PairedRating(val age: Int, val week: LocalDate, val weekday: Int, val higher: Boolean, val energy: Int)

private class EnergyContrast(rows: List<PairedRating>) {
    val lower = rows.filter { !it.higher }.map { it.energy }
    val higher = rows.filter { it.higher }.map { it.energy }
    val gap = higher.average() - lower.average()

    fun repeats(minimum: Int) = lower.size >= minimum && higher.size >= minimum && gap >= 1.0

    // Use four estimated standard errors as a conservative guard for noisy self-ratings.
    fun aboveNoise(): Boolean {
        if (!repeats(4)) return false
        fun varianceOfMean(values: List<Int>): Double {
            val n = values.size
            val sum = values.sum()
            val sumSquares = values.sumOf { it * it }
            return (n * sumSquares - sum * sum).toDouble() / (n * n * (n - 1))
        }
        return gap > 4 * kotlin.math.sqrt(varianceOfMean(lower) + varianceOfMean(higher))
    }
}

private fun sleepEnergyPattern(rows: List<PairedRating>): WellbeingPattern? {
    if (rows.isEmpty() || rows.maxOf { it.age } - rows.minOf { it.age } < 21) return null
    val recent = EnergyContrast(rows.filter { it.age < 21 })
    val prior = EnergyContrast(rows.filter { it.age >= 21 })
    val all = EnergyContrast(rows)
    if (!recent.repeats(2) || !prior.repeats(2) || !all.aboveNoise()) return null

    // Compare like days within the same calendar week. A recurring weekend schedule
    // or a good month followed by a bad month can otherwise separate the two means.
    val repeated = rows.groupBy { it.weekday >= 5 }.values.any { sameType ->
        EnergyContrast(sameType).aboveNoise() &&
            sameType.groupBy { it.weekday }.values.any { EnergyContrast(it).repeats(2) } &&
            sameType.groupBy { it.week }.values.count { EnergyContrast(it).repeats(1) } >= 3
    }
    if (!repeated) return null
    return WellbeingPattern(all.lower.size, all.higher.size, all.lower.average(), all.higher.average(),
        recent.lower.size, recent.higher.size, prior.lower.size, prior.higher.size)
}

internal fun summarizeWellbeing(days: Map<LocalDate, WellbeingDay>, today: LocalDate): WellbeingSummary {
    val week = (0L..6L).mapNotNull { days[today.minusDays(it)]?.energy?.takeIf { e -> e in 1..5 } }
    val pairs = (0 until WELLBEING_KEEP).mapNotNull { age ->
        val date = today.minusDays(age.toLong())
        val row = days[date] ?: return@mapNotNull null
        if (row.sleep !in 1..5 || row.sleep == 3 || row.energy !in 1..5) return@mapNotNull null
        val weekday = date.dayOfWeek.value - 1
        PairedRating(age, date.minusDays(weekday.toLong()), weekday, row.sleep >= 4, row.energy)
    }
    return WellbeingSummary(if (week.isEmpty()) null else week.average(), week.size, sleepEnergyPattern(pairs))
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
