package jumpscan.core

private object CoreAssets

internal fun readCoreAsset(path: String): String =
    checkNotNull(CoreAssets::class.java.getResourceAsStream("/$path")).bufferedReader().use { it.readText() }

internal fun coreRound(value: Double): Long = Math.round(value)

internal fun coreRint(value: Double): Double = Math.rint(value)

internal fun coreDegrees(radians: Double): Double = Math.toDegrees(radians)

internal fun learnedPrediction(frames: List<Frame>, aspect: Float): LearnedFlight.Prediction? = try {
    LearnedFlight.predict(frames, aspect)
} catch (_: RuntimeException) {
    null
} catch (_: LinkageError) {
    null
}
