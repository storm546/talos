package jumpscan.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.util.Random

/**
 * Hard clips (package jump, 2026-12-03). Every case ends either in a flight whose timing bracket holds the true
 * flight (up to the floor-clearance offset below), with height exactly g t^2 / 8 of the reported time, or in a plain refusal: `no_flight_detected`, or an
 * IllegalArgumentException that the app shows as "too few clear frames, please retake". Never a wrong number.
 */
private const val CLEARANCE_MS = 20.0

class JumpRobustnessTest {
    private val trueFlightMs = 500.0
    private fun rules(frames: List<Frame>, test: String = "cmj") = JumpAnalyzer.analyzeRulesWithLanding(frames, test)

    private fun assertHonest(result: JumpAnalyzer.Analysis, flightMs: Double = trueFlightMs) {
        val m = result.metrics
        val min = result.flightTimeMinMs!!.toDouble()
        val max = result.flightTimeMaxMs!!.toDouble()
        // Feet within the 2.5 % leg-length clearance count as on the floor (SPEC 2). These synthetic feet spend
        // about 9 ms inside it at each edge, so above 60 fps the bracket can end up to about 19 ms short.
        assertTrue(flightMs in min..(max + CLEARANCE_MS), "true $flightMs outside [$min, $max + $CLEARANCE_MS]")
        assertTrue(m.flightTimeMs!! in min..max)
        assertEquals(9.81 * (m.flightTimeMs!! / 1000).let { it * it } / 8 * 100, m.jumpHeightCm!!, 1e-9)
    }

    private fun assertNoNumber(m: JumpMetrics) {
        assertTrue("no_flight_detected" in m.warnings, m.warnings.toString())
        assertNull(m.flightTimeMs)
        assertNull(m.jumpHeightCm)
    }

    private fun hide(f: Frame, indices: Iterable<Int> = 0 until 33) =
        f.copy(landmarks = f.landmarks.mapIndexed { i, p -> if (i in indices) p.copy(visibility = 0f) else p })

    @Test
    fun commonFrameRatesBracketTheTrueFlight() {
        for (fps in listOf(24, 25, 30, 60, 120, 240)) {
            val result = rules(clip(fps, 2.5, parabola(1.0, 0.5)))
            assertEquals(1, result.flightCount, "$fps fps")
            assertHonest(result)
            assertTrue("low_fps" !in result.metrics.warnings, "$fps fps")
            // The bracket is at most one frame interval wider on each side.
            assertTrue(result.flightTimeMaxMs!! - result.flightTimeMinMs!! <= 2 * 1000 / fps + 2, "$fps fps")
        }
    }

    @Test
    fun variableFrameRateKeepsAnHonestBracket() {
        val rnd = Random(7)
        var t = 0L
        val times = List(90) { t.also { t += 25 + rnd.nextInt(21) } }   // 25-45 ms steps, as phones record
        val frames = clip(1000, 3.5, parabola(1.0, 0.5)).let { dense ->
            times.map { ms -> dense[ms.toInt()].copy(tMs = ms) }
        }
        val result = rules(frames)
        assertEquals(1, result.flightCount)
        assertHonest(result)
    }

    @Test
    fun tooShortClipIsRefusedAndLongClipStillFindsTheJump() {
        assertThrows<IllegalArgumentException> { rules(clip(30, 0.3, { 0.0 })) }
        val long = rules(clip(30, 60.0, parabola(55.0, 0.5)))
        assertEquals(1, long.flightCount)
        assertHonest(long)
    }

    @Test
    fun feetOutOfFrameAreRefusedNotGuessed() {
        // Lower legs cut off by the frame edge for the whole clip: no foot, no floor.
        val cut = clip(60, 2.0, parabola(0.8, 0.5)).map { hide(it, 25..32) }
        assertThrows<IllegalArgumentException> { rules(cut) }
        // Feet leave the frame for most of the flight: the long gap cannot verify one flight.
        val partly = clip(60, 2.0, parabola(0.8, 0.5)).map { if (it.tMs in 850..1250) hide(it, 27..32) else it }
        assertNoNumber(rules(partly).metrics)
    }

    @Test
    fun personLeavingAfterLandingKeepsTheMeasuredJump() {
        val frames = clip(60, 2.5, parabola(0.8, 0.5)).map { if (it.tMs > 1900) hide(it) else it }
        assertHonest(rules(frames))
    }

    @Test
    fun trackerSwitchingToASecondPersonIsNotAFlight() {
        // A second person stands further back and to the side: smaller, feet higher in the image. The tracker
        // jumps to them for 200 ms and back, which looks like both feet leaving the floor.
        val frames = clip(60, 2.5, { 0.0 }).map { f ->
            if (f.tMs !in 1000..1200) f else f.copy(landmarks = f.landmarks.map { p ->
                p.copy(x = 0.15f + p.x * 0.6f, y = 0.1f + p.y * 0.6f)
            })
        }
        assertNoNumber(rules(frames).metrics)
        // The same switch after a real jump leaves the real jump measured.
        val afterJump = clip(60, 3.0, parabola(0.6, 0.5)).map { f ->
            if (f.tMs !in 2000..2200) f else f.copy(landmarks = f.landmarks.map { p ->
                p.copy(x = 0.15f + p.x * 0.6f, y = 0.1f + p.y * 0.6f)
            })
        }
        assertHonest(rules(afterJump))
    }

    @Test
    fun scatteredDropoutsKeepAnHonestBracket() {
        val rnd = Random(3)
        val frames = clip(60, 2.5, parabola(1.0, 0.5)).filter { rnd.nextDouble() > 0.2 }   // 20% frames lost
        val result = rules(frames)
        assertEquals(1, result.flightCount)
        assertHonest(result)
    }

    @Test
    fun lowLightWarnsOrRefuses() {
        // Dim: landmarks found with low confidence, so the number comes with a visibility warning.
        val dim = rules(clip(30, 2.5, parabola(1.0, 0.5), visibility = 0.55f, noise = 0.002))
        assertTrue("low_visibility" in dim.metrics.warnings)
        if (dim.metrics.flightTimeMs != null) assertHonest(dim) else assertNoNumber(dim.metrics)
        // Dark: below the visibility floor every frame is skipped and the clip is refused.
        assertThrows<IllegalArgumentException> { rules(clip(30, 2.5, parabola(1.0, 0.5), visibility = 0.3f)) }
    }

    @Test
    fun clipsWithoutAJumpGiveNoNumber() {
        // Standing still with tracker noise.
        assertNoNumber(rules(clip(30, 3.0, { 0.0 }, noise = 0.002)).metrics)
        // Stepping on the spot: one foot is always down.
        val step = clip(30, 3.0, { 0.0 }).map { f ->
            val up = (f.tMs / 400) % 2 == 0L
            val foot = if (up) listOf(27, 29, 31) else listOf(28, 30, 32)
            f.copy(landmarks = f.landmarks.mapIndexed { i, p -> if (i in foot) p.copy(y = p.y - 0.05f) else p })
        }
        assertNoNumber(rules(step).metrics)
    }

    @Test
    fun frontAndSideViewsBothBracketTheFlight() {
        assertHonest(rules(clip(60, 2.5, parabola(1.0, 0.5))))
        val side = JumpAnalyzer.analyzeRulesWithLanding(clip(60, 2.5, parabola(1.0, 0.5)), "cmj", view = JumpAnalyzer.View.SIDE)
        assertHonest(side)
        assertTrue("single_leg_view" in side.metrics.warnings)
        assertNull(side.metrics.kneeAnkleRatio)
        assertNull(side.metrics.flexionAsymmetryPct)
    }
}
