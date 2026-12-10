package jumpscan.core

import kotlin.math.round
import kotlin.math.roundToLong

internal fun coreRound(value: Double): Long = if (value.isNaN()) 0 else value.roundToLong()

internal fun coreRint(value: Double): Double = round(value)

// Use the same multiplier as JVM Math.toDegrees.
internal fun coreDegrees(radians: Double): Double = radians * 57.29577951308232

internal fun learnedPrediction(frames: List<Frame>, aspect: Float): LearnedFlight.Prediction? = try {
    LearnedFlight.predict(frames, aspect)
} catch (_: RuntimeException) {
    null
}
