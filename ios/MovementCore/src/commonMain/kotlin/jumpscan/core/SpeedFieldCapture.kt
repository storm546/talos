package jumpscan.core

import kotlin.math.roundToLong

class SpeedFieldProgress(
    val guide: String,
    val elapsedMs: Long = 0,
    val requestCue: Boolean = false,
    val resultJson: String? = null,
)

/** Timing state uses camera timestamps and the shared Android luminance rules. */
class SpeedFieldCapture(
    private val kind: String,
    private val start: String,
    private val distanceMetres: Double,
    private val test: String,
    private val startedMs: Long,
) {
    val bandFraction: Double get() = LineCrossing.BAND
    val pixelChange: Int get() = LineCrossing.PIXEL_CHANGE

    private val detector = LineCrossing.Detector()
    private val stamps = ArrayDeque<Long>(120)
    private val cueSprint = kind == "sprint" && start == "cue"
    private var quietSince: Long? = null
    private var cueRequested = false
    private var cueMs: Long? = null
    private var firstCrossing: Long? = null
    private var terminal: SpeedFieldProgress? = null

    fun setCue(timeMs: Long) {
        if (terminal == null && (cueSprint || cueRequested) && cueMs == null) cueMs = timeMs
    }

    fun feed(timeMs: Long, activity: Double): SpeedFieldProgress {
        terminal?.let { return it }
        val previous = stamps.lastOrNull()
        if (timeMs < startedMs || (previous != null && timeMs <= previous)) return waiting()
        if (timeMs - startedMs >= 1_000 && previous != null && timeMs - previous > 300)
            return finish("camera_gap")
        if (stamps.size == 120) stamps.removeFirst()
        stamps.addLast(timeMs)
        if (timeMs - startedMs < 1_000) return waiting()

        return if (kind == "reaction") reaction(timeMs, activity) else crossing(timeMs, activity)
    }

    private fun reaction(timeMs: Long, activity: Double): SpeedFieldProgress {
        val moved = activity >= LineCrossing.MOTION
        val cue = cueMs
        if (cue != null && timeMs > cue) {
            val elapsed = timeMs - cue
            if (elapsed > LineCrossing.REACTION_MAX_MS) return finish("too_slow")
            return when {
                !moved -> SpeedFieldProgress("go", elapsed)
                elapsed < 50 -> finish("false_start")
                else -> result(elapsed)
            }
        }
        if (cueRequested) return if (moved) finish("false_start") else waiting()
        if (moved) quietSince = null
        else {
            val quiet = quietSince ?: timeMs.also { quietSince = it }
            if (timeMs - quiet >= 1_500) {
                cueRequested = true
                return SpeedFieldProgress("reaction_wait", requestCue = true)
            }
        }
        return waiting()
    }

    private fun crossing(timeMs: Long, activity: Double): SpeedFieldProgress {
        val startAt = if (cueSprint) cueMs else firstCrossing
        val maximum = if (kind == "agility") 60_000L else 120_000L
        val soundTravel = if (cueSprint) (distanceMetres / 343 * 1_000).roundToLong() else 0
        val elapsed = startAt?.let { timeMs - it - soundTravel }
        if (elapsed != null && elapsed > maximum) return finish("too_slow")
        if (detector.feed(timeMs, activity) != null) {
            val crossing = detector.crossingMs.roundToLong()
            if (cueSprint) {
                if (startAt != null && crossing - startAt - soundTravel in 100L..maximum)
                    return result(crossing - startAt - soundTravel)
            } else if (startAt == null) {
                firstCrossing = crossing
                return SpeedFieldProgress("running")
            } else if (crossing - startAt in 500L..maximum) return result(crossing - startAt)
        }
        return if (elapsed != null && elapsed >= 0) SpeedFieldProgress("running", elapsed) else waiting()
    }

    private fun waiting(): SpeedFieldProgress = SpeedFieldProgress(when {
        kind == "reaction" -> "reaction_wait"
        cueSprint -> "cue_wait"
        else -> "crossing_wait"
    })

    private fun result(elapsed: Long): SpeedFieldProgress {
        val precision = LineCrossing.precisionMs(stamps.toList())
        if (precision <= 0) return finish("camera_gap")
        val extras = when (kind) {
            "sprint" -> listOf("distance_m" to distanceMetres, "start" to start)
            "agility" -> listOf("test" to test)
            else -> emptyList()
        }
        return finish("done", elapsed, LineCrossing.json(kind, elapsed, precision, 1_000 / precision, extras))
    }

    private fun finish(guide: String, elapsed: Long = 0, json: String? = null): SpeedFieldProgress =
        SpeedFieldProgress(guide, elapsed, resultJson = json).also { terminal = it }
}
