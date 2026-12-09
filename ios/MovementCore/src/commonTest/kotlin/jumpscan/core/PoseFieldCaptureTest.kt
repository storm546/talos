package jumpscan.core

import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class PoseFieldCaptureTest {
    @Test
    fun capturesTwoSeparateSideHoldsAndKeepsBothAngles() {
        val capture = PoseFieldCapture(1f, "knee_flexion")
        var progress = capture.feed(knee(0, 60.0, 0))
        for (frame in 1..129) progress = capture.feed(knee(frame * 40L, 60.0, 0))
        assertEquals("other_side", progress.guide)
        assertEquals(60.0, assertNotNull(progress.leftDeg), 0.001)
        for (frame in 130..188) progress = capture.feed(knee(frame * 40L, 50.0, 1))
        val json = assertNotNull(progress.resultJson)
        assertTrue(json.contains("\"joint\":\"knee_flexion\""))
        assertTrue(Regex("\"right_deg\":(\\d+(?:\\.\\d+)?)").find(json)?.groupValues?.get(1)?.toDouble()?.let {
            kotlin.math.abs(it - 50) < 0.001
        } == true)
        assertEquals(json, capture.stop().resultJson)
    }

    @Test
    fun balanceStartsWithAStableFrontViewAndStopsAtTouchdown() {
        val capture = PoseFieldCapture(1f, null)
        var progress = capture.feed(stance(0, 0f))
        for (frame in 1..215) {
            val lift = if (frame in 110..186) 0.1f else 0f
            progress = capture.feed(stance(frame * 40L, lift))
        }
        val json = assertNotNull(progress.resultJson)
        assertTrue(json.contains("\"leg\":\"R\""))
        assertTrue(json.contains("\"ended_by\":\"touch_down\""))
        assertTrue(json.contains("\"sway_velocity_pct\""))
    }

    private fun knee(time: Long, degrees: Double, side: Int): Frame {
        val radians = degrees * kotlin.math.PI / 180
        return pose(time, mapOf(
            11 to (0.50f to 0.2f), 12 to (0.505f to 0.2f),
            23 + side to (0.50f to 0.5f), 24 - side to (0.505f to 0.5f),
            25 + side to (0.50f to 0.7f),
            27 + side to ((0.5 + 0.2 * sin(radians)).toFloat() to (0.7 + 0.2 * cos(radians)).toFloat())
        ))
    }

    private fun stance(time: Long, lift: Float): Frame = pose(time, mapOf(
        11 to (0.38f to 0.2f), 12 to (0.62f to 0.2f),
        23 to (0.43f to 0.5f), 24 to (0.57f to 0.5f),
        25 to (0.43f to 0.7f - lift), 26 to (0.57f to 0.7f),
        27 to (0.43f to 0.9f - lift), 28 to (0.57f to 0.9f)
    ))

    private fun pose(time: Long, points: Map<Int, Pair<Float, Float>>): Frame = Frame(time, List(33) { index ->
        val point = points[index]
        if (point == null) Landmark(0f, 0f, 0f, 0f) else Landmark(point.first, point.second, 0f, 1f)
    }, emptyList())
}
