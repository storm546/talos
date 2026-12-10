package jumpscan.app

import android.app.Instrumentation
import java.time.LocalDate

/** Deterministic logic checks for the local sleep and energy card; no UI or clock dependence. */
internal fun personalWellbeingChecks(test: Instrumentation) {
    val context = test.targetContext
    val today = LocalDate.of(2026, 12, 10)
    fun d(back: Long) = today.minusDays(back)
    val both = wellbeingEvidenceChecks(today)
    wellbeingRollingChecks()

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

internal fun wellbeingEvidenceChecks(today: LocalDate): Map<LocalDate, WellbeingDay> {
    fun ratings(make: (LocalDate) -> WellbeingDay) =
        (0L..41L).map { today.minusDays(it) }.associateWith(make)
    fun summary(rows: Map<LocalDate, WellbeingDay>) = summarizeWellbeing(rows, today)
    check(summary(emptyMap()).let { it.energyMean == null && it.energyDays == 0 && it.pattern == null })
    val week = summary(mapOf(today to WellbeingDay(0, 4), today.minusDays(6) to WellbeingDay(3, 2),
        today.minusDays(7) to WellbeingDay(3, 5)))
    check(week.energyDays == 2 && week.energyMean == 3.0)

    // Rotate high and low sleep across the same weekdays instead of encoding a weekly schedule.
    fun slot(date: LocalDate): Int {
        val weekday = date.dayOfWeek.value
        if (date.get(java.time.temporal.IsoFields.WEEK_OF_WEEK_BASED_YEAR) % 2 == 0) return weekday
        return when (weekday) { 1 -> 2; 2 -> 1; 3 -> 4; 4 -> 3; else -> weekday }
    }
    val linked = ratings { date ->
        when (slot(date)) {
            1, 3 -> WellbeingDay(2, 1)
            2 -> WellbeingDay(4, 3)
            4 -> WellbeingDay(5, 5)
            else -> WellbeingDay(3, 2)
        }
    }
    val observed = checkNotNull(summary(linked).pattern)
    check(observed.lowDays == 12 && observed.goodDays == 12 && observed.lowEnergy == 1.0 && observed.goodEnergy == 4.0)
    check(observed.recentLow == 6 && observed.priorGood == 6)
    check(summary(linked.filterKeys { it >= today.minusDays(20) }).pattern == null)
    check(summary(linked.mapKeys { it.key.plusDays(42) }).pattern == null)
    check(summary(linked.mapValues { (_, v) -> if (v.sleep <= 2) v.copy(energy = 0) else v.copy(sleep = 0) }).pattern == null)

    val weekends = ratings { if (it.dayOfWeek.value >= 6) WellbeingDay(5, 5) else WellbeingDay(1, 1) }
    check(summary(weekends).pattern == null) { "weekend schedule alone" }
    val weekendOnly = ratings {
        when (it.dayOfWeek.value) { 6 -> WellbeingDay(1, 1); 7 -> WellbeingDay(5, 5); else -> WellbeingDay() }
    }
    check(summary(weekendOnly).pattern == null) { "Saturday versus Sunday alone" }
    val monday = today.minusDays(today.dayOfWeek.value - 1L)
    val bursts = linked.filterKeys { it in monday.minusWeeks(1)..monday.minusDays(1) ||
        it in monday.minusWeeks(4)..monday.minusWeeks(3).minusDays(1) }
    check(summary(bursts).pattern == null) { "only two short bursts" }
    val noisy = ratings {
        when (slot(it)) {
            1 -> WellbeingDay(2, 1)
            2 -> WellbeingDay(4, 5)
            3 -> WellbeingDay(2, 5)
            4 -> WellbeingDay(4, 3)
            else -> WellbeingDay()
        }
    }
    check(summary(noisy).pattern == null) { "scattered ratings with a one-point gap" }
    return linked
}

/** One look each day, including sparse opening weeks. Each synthetic person supplies only past and current ratings. */
internal fun wellbeingRollingChecks() {
    val population = 96
    val start = LocalDate.of(2026, 1, 5)
    val ever = IntArray(2)
    val windows = IntArray(2)
    // Fixed evaluation seed. Both native suites use the same generator, histories and daily missingness.
    for (person in 0 until population) {
        var state = 318211L + person * 1009L
        fun draw(bound: Int): Int {
            state = state * 48271L % 2147483647L
            return (state % bound).toInt()
        }
        var sleepBase = 3
        var energyBase = 3
        val diaries = List(2) { mutableMapOf<LocalDate, WellbeingDay>() }
        val flagged = BooleanArray(2)
        for (day in 0 until 120) {
            val date = start.plusDays(day.toLong())
            val weekend = date.dayOfWeek.value >= 6
            // Independent, persistent ratings with a shared weekend lift in the null case.
            if (draw(100) >= 35) sleepBase = 1 + draw(5)
            if (draw(100) >= 45) energyBase = 1 + draw(5)
            val sleep = (sleepBase + if (weekend) 1 else 0).coerceIn(1, 5)
            val independent = (energyBase + if (weekend) 1 else 0).coerceIn(1, 5)
            val linked = (sleep + draw(3) - 1).coerceIn(1, 5)
            val logs = draw(100) >= if (weekend) 15 else 25
            val sleepRated = draw(100) >= 10
            val energyRated = draw(100) >= 15
            listOf(independent, linked).forEachIndexed { index, energy ->
                if (logs) diaries[index][date] = WellbeingDay(if (sleepRated) sleep else 0, if (energyRated) energy else 0)
                if (summarizeWellbeing(diaries[index], date).pattern != null) {
                    flagged[index] = true
                    windows[index]++
                }
            }
        }
        for (i in flagged.indices) if (flagged[i]) ever[i]++
    }
    println("Phone sleep/energy, seed 318211, $population people, 120 daily looks: independent ${ever[0]} people / ${windows[0]} windows; linked ${ever[1]} people / ${windows[1]} windows.")
    check(ever[0] <= 4 && ever[1] >= 72) { "four-month person-level specificity and sensitivity: ${ever.toList()}" }
}
