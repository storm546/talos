package jumpscan.core

/**
 * Resting heart rate estimated from the heart rate measured during sleep (SPEC 10.5), for phones whose health app
 * shares heart rate but not a resting value. Every window of [WINDOW_MS] that starts at a sample holds the samples
 * from that time up to (not including) the window end; windows with fewer than [MIN_SAMPLES] samples are ignored.
 * The estimate is the lowest window mean, rounded to a whole beat; null when no window qualifies.
 * Both constants are design choices, not checked against a reference measurement.
 */
object NightHeartRate {
    const val WINDOW_MS = 5 * 60_000L
    const val MIN_SAMPLES = 3

    /** [samples] are (epoch milliseconds, beats per minute) pairs in any order; non-finite or non-positive rates are dropped. */
    fun restingEstimate(samples: List<Pair<Long, Double>>): Int? {
        val sorted = samples.filter { it.second.isFinite() && it.second > 0 }.sortedBy { it.first }
        var lowest: Double? = null
        var end = 0
        var total = 0.0
        for (start in sorted.indices) {
            while (end < sorted.size && sorted[end].first - sorted[start].first < WINDOW_MS) {
                total += sorted[end].second
                end++
            }
            val count = end - start
            if (count >= MIN_SAMPLES) {
                val mean = total / count
                if (lowest == null || mean < lowest) lowest = mean
            }
            total -= sorted[start].second
        }
        return lowest?.let { Math.round(it).toInt() }
    }

    /**
     * Estimate from one publisher. Prefer the sleep publisher when it has a usable window,
     * then the publisher with the most distinct valid timestamps. Drop conflicts at a timestamp.
     */
    fun fromPublisher(samples: Map<String, List<Pair<Long, Double>>>, sleepPublisher: String): Pair<Int, String>? =
        samples.mapNotNull { (publisher, readings) ->
            val unique = readings.filter { it.second.isFinite() && it.second > 0 }.groupBy { it.first }
                .mapNotNull { (at, values) -> values.map { it.second }.distinct().singleOrNull()?.let { at to it } }
            restingEstimate(unique)?.let { Triple(it, publisher, unique.size) }
        }.minWithOrNull(compareBy<Triple<Int, String, Int>> { it.second != sleepPublisher }
            .thenByDescending { it.third }.thenBy { it.second })?.let { it.first to it.second }
}
