package jumpscan.core

import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/** Marks are newest first, as the app passes them. */
class KneeCheckTest {
    private fun m(ratio: Double?, vararg warnings: String) = KneeCheck.Mark(ratio, warnings.toList())

    @Test
    fun needsThreeUsableFrontJumpsInARowWithKneesCavingIn() {
        assertTrue(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.55), m(0.59))))
        assertFalse(KneeCheck.suggestCheckup(emptyList()))
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5))))
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.5))))
        // Two of three is not a run: the earlier median rule fired here.
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.55), m(0.9))))
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.9), m(0.5))))
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.9), m(1.1))))
    }

    @Test
    fun thresholdIsStrict() {
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.5), m(KneeCheck.RATIO_BELOW))))
        assertTrue(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.5), m(0.5999))))
    }

    @Test
    fun ignoresSideViewAndUnreliableJumps() {
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(null), m(0.5, "uncertain_timing"), m(1.2), m(1.2))))
        assertTrue(KneeCheck.suggestCheckup(listOf(m(0.5), m(null), m(0.5, "manual_edges"), m(0.4))))
        // Skipped jumps neither count nor break the run.
        for (warning in listOf("low_fps", "low_visibility", "no_flight_detected", "uncertain_timing", "single_leg_view"))
            assertTrue(KneeCheck.suggestCheckup(listOf(m(0.5), m(1.2, warning), m(0.5), m(0.5))), warning)
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.5), m(0.5, "low_fps"), m(0.5, "single_leg_view"))))
    }

    @Test
    fun aGoodLandingResetsTheRun() {
        val run = listOf(m(0.5), m(0.5), m(0.5))
        assertTrue(KneeCheck.suggestCheckup(run))
        // A newer good landing switches the signal off ...
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.8)) + run))
        // ... and it stays off until three new flagged landings follow it.
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.8)) + run))
        assertFalse(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.5), m(0.8)) + run))
        assertTrue(KneeCheck.suggestCheckup(listOf(m(0.5), m(0.5), m(0.5), m(0.8)) + run))
    }

    @Test
    fun onlyTheNewestJumpsCount() {
        assertFalse(KneeCheck.suggestCheckup(listOf(m(1.1), m(1.2), m(1.0), m(0.4), m(0.4), m(0.4))))
    }
}
