package jumpscan.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class MovementAnalysisTest {
    @Test
    fun loadsTheSharedCatalogueAndLearnedModel() {
        val curl = FormExercises["biceps_curl"]
        assertEquals("biceps_curl", curl.id)
        assertTrue(curl.nameBg.any { it in 'А'..'я' })
        val probabilities = LearnedFlight.probabilities(Array(20) { DoubleArray(37) })
        assertEquals(20, probabilities.size)
        assertTrue(probabilities.all { it in 0.0..1.0 })
    }

    @Test
    fun resolvesCameraViewNamesUsedBySwift() {
        assertEquals(JumpAnalyzer.View.AUTO, MovementAnalysis.cameraView("auto"))
        assertEquals(JumpAnalyzer.View.FRONT, MovementAnalysis.cameraView("front"))
        assertEquals(JumpAnalyzer.View.SIDE, MovementAnalysis.cameraView("side"))
        assertFailsWith<IllegalArgumentException> { MovementAnalysis.cameraView("unknown") }
    }

    @Test
    fun measuredFramesRetainManualTimingAndValidateCaptureInput() {
        val frames = List(48) { index ->
            val t = index * 1000L / 30
            val lift = if (t in 460..740) 0.08f else 0f
            val points = List(33) { landmark ->
                when (landmark) {
                    23, 24 -> Landmark(if (landmark == 23) 0.6f else 0.4f, 0.37f - lift, 0f, 1f)
                    25, 26 -> Landmark(if (landmark == 25) 0.6f else 0.4f, 0.57f - lift, 0f, 1f)
                    27, 28, 29, 30, 31, 32 ->
                        Landmark(if (landmark % 2 == 1) 0.6f else 0.4f, 0.77f - lift, 0f, 1f)
                    else -> Landmark(0.5f, 0.3f - lift, 0f, 1f)
                }
            }
            Frame(t, points, points)
        }
        val result = MovementAnalysis.reviewJump(frames, "cmj", 1f, JumpAnalyzer.View.FRONT,
            takeoffMs = 466, landingMs = 766)
        assertEquals(300.0, result.metrics.flightTimeMs)
        assertNotNull(result.metrics.jumpHeightCm)
        assertTrue(MovementAnalysis.jumpJson(result).contains("\"flight_time_ms\":300"))
        assertFailsWith<IllegalArgumentException> {
            MovementAnalysis.jump(emptyList(), "cmj", 1f, JumpAnalyzer.View.FRONT)
        }
    }
}
