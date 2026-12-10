package jumpscan.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class SpeedFieldCaptureTest {
    @Test
    fun twoCrossingsUseTheSharedInterpolationAndIgnoreSetupMotion() {
        val run = SpeedFieldCapture("agility", "crossing", 20.0, "505", 0)
        for (t in 0L..1_350L step 50) run.feed(t, if (t == 500L) 0.6 else 0.0)
        assertEquals("running", run.feed(1_400, 0.24).guide)
        for (t in 1_450L..2_100L step 50) run.feed(t, 0.0)
        val result = run.feed(2_150, 0.24)
        assertEquals(750L, result.elapsedMs)
        assertTrue(assertNotNull(result.resultJson).contains("\"precision_ms\":50.0"))
        assertTrue(assertNotNull(result.resultJson).contains("\"test\":\"505\""))
    }

    @Test
    fun reactionRequiresQuietAndRejectsMovementBeforeTheCue() {
        fun ready() = SpeedFieldCapture("reaction", "cue", 20.0, "505", 0).also { run ->
            for (t in 0L..2_450L step 50) assertFalse(run.feed(t, 0.0).requestCue)
            assertTrue(run.feed(2_500, 0.0).requestCue)
            run.setCue(3_200)
        }
        val early = ready()
        for (t in 2_550L..3_050L step 50) early.feed(t, 0.0)
        assertEquals("false_start", early.feed(3_100, 0.05).guide)

        val valid = ready()
        for (t in 2_550L..3_350L step 50) valid.feed(t, 0.0)
        assertEquals(200L, valid.feed(3_400, 0.05).elapsedMs)

        val interrupted = ready()
        assertEquals("camera_gap", interrupted.feed(3_000, 0.05).guide)
    }

    @Test
    fun cueSprintAccountsForSoundTravel() {
        val run = SpeedFieldCapture("sprint", "cue", 34.3, "505", 0)
        run.setCue(3_000)
        for (t in 0L..4_100L step 50) run.feed(t, 0.0)
        val result = run.feed(4_150, 0.24)
        assertEquals(1_025L, result.elapsedMs)
        assertTrue(assertNotNull(result.resultJson).contains("\"start\":\"cue\""))
    }
}
