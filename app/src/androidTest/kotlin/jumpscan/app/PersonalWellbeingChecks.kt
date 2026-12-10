package jumpscan.app

import android.app.Instrumentation
import java.time.LocalDate

/** Deterministic logic checks for the local sleep and energy card; no UI or clock dependence. */
internal fun personalWellbeingChecks(test: Instrumentation) {
    val context = test.targetContext
    val today = LocalDate.of(2026, 12, 10)
    fun d(back: Long) = today.minusDays(back)
    fun rows(vararg r: Triple<Long, Int, Int>) = r.associate { d(it.first) to WellbeingDay(it.second, it.third) }

    check(summarizeWellbeing(emptyMap(), today).let { it.energyMean == null && it.energyDays == 0 && it.pattern == null }) { "empty must stay unknown" }
    val week = summarizeWellbeing(rows(Triple(0, 0, 4), Triple(6, 3, 2), Triple(7, 3, 5)), today)
    check(week.energyDays == 2 && week.energyMean == 3.0) { "last 7 days only: $week" }

    val both = rows(Triple(0, 1, 2), Triple(1, 2, 2), Triple(2, 4, 4), Triple(3, 5, 4),
        Triple(21, 2, 1), Triple(22, 1, 2), Triple(23, 4, 3), Triple(24, 5, 4))
    val pattern = checkNotNull(summarizeWellbeing(both, today).pattern) { "pattern expected" }
    check(pattern.lowDays == 4 && pattern.goodDays == 4 && pattern.recentLow == 2 && pattern.priorGood == 2) { "counts: $pattern" }
    check(summarizeWellbeing(both - d(24), today).pattern == null) { "one period short must abstain" }
    check(summarizeWellbeing(both + (d(2) to WellbeingDay(4, 3)) + (d(3) to WellbeingDay(5, 2)), today).pattern == null) { "gap under 1 must abstain" }
    check(summarizeWellbeing(both.mapKeys { it.key.minusDays(21) }, today).pattern == null) { "only older than 42 days must abstain" }

    check(wellbeingEditable(d(6), today) && !wellbeingEditable(d(7), today) && !wellbeingEditable(today.plusDays(1), today)) { "editable window" }
    val many = (0L..60L).associate { d(it) to WellbeingDay(3, 3) }
    check(trimWellbeing(many, today).size == 42 && d(41) in trimWellbeing(many, today) && d(42) !in trimWellbeing(many, today)) { "keep 42" }
    check(trimWellbeing(mapOf(d(70) to WellbeingDay(3, 3)), today).isEmpty()) { "sparse old data expires" }
    check(parseWellbeing(encodeWellbeing(both)) == both) { "round trip" }

    val store = context.starterStore()
    withTestPreferences(store) {
        context.clearWellbeing()
        check(context.saveWellbeing(d(1), WellbeingDay(2, 0), today) && context.saveWellbeing(d(1), WellbeingDay(0, 5), today)) { "save" }
        check(context.wellbeingDays(today) == mapOf(d(1) to WellbeingDay(0, 5))) { "correction replaces the day" }
        check(!context.saveWellbeing(d(8), WellbeingDay(3, 3), today) && !context.saveWellbeing(d(1), WellbeingDay(), today)) { "guards" }
        check(context.removeWellbeing(d(1), today) && context.wellbeingDays(today).isEmpty()) { "remove" }
    }
}
