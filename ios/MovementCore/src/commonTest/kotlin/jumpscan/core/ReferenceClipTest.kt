package jumpscan.core

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class ReferenceClipTest {
    @Test
    fun reproducesReferenceProbabilitiesOnFrontSideAndWebcamFootage() {
        val indices = listOf(11, 12, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32)
        for (name in listOf("twente-front.txt", "twente-side.txt", "webcam.txt")) {
            val rows = readReferenceClip("learned/$name").trim().lineSequence().map { row ->
                row.split(' ').map(String::toDouble)
            }.iterator()
            val (observations, samples, aspect) = rows.next()
            val frames = List(observations.toInt()) {
                val row = rows.next()
                val points = MutableList(33) { Landmark(0f, 0f, 0f, 1f) }
                for ((index, joint) in indices.withIndex()) {
                    val column = 1 + 3 * index
                    points[joint] = Landmark(row[column].toFloat(), row[column + 1].toFloat(), 0f, row[column + 2].toFloat())
                }
                Frame(row[0].toLong(), points, points)
            }
            val features = assertNotNull(LearnedFlight.features(frames, aspect.toFloat(), fps = 33.0), name)
            val actual = LearnedFlight.probabilities(features.features)
            assertEquals(samples.toInt(), actual.size, name)
            for (index in actual.indices) {
                val (time, probability) = rows.next()
                assertEquals(time, features.times[index], 1e-8, "$name time[$index]")
                assertTrue(abs(probability - actual[index]) <= 1e-6,
                    "$name probability[$index]: expected $probability, got ${actual[index]}")
            }
            assertTrue(!rows.hasNext(), "$name has unused reference samples")
        }
    }

    @Test
    fun keepsPlantedSquatsOutOfJumpReadinessAndMatchesTheRecordedFormRecount() {
        val lines = readReferenceClip("squat_jumps_one_person.csv.gz").trim().lineSequence().drop(1)
        val aspect = 400f / 720f
        val frames = lines.map { line ->
            val cells = line.split(',')
            assertEquals(266, cells.size)
            assertEquals(aspect, cells[1].toFloat())
            fun landmarks(start: Int) = List(33) { joint ->
                val i = start + joint * 4
                Landmark(cells[i].toFloat(), cells[i + 1].toFloat(), cells[i + 2].toFloat(), cells[i + 3].toFloat())
            }
            Frame(cells[0].toLong(), landmarks(2), landmarks(134))
        }.toList()
        assertEquals(300, frames.size)
        val jump = MovementAnalysis.jump(frames, "cmj", aspect, JumpAnalyzer.View.AUTO).metrics
        assertEquals(listOf("no_flight_detected"), jump.warnings)
        assertNull(jump.flightTimeMs)
        assertNull(jump.jumpHeightCm)

        val recorded = MovementAnalysis.form(frames, "squat", null, aspect, JumpAnalyzer.View.AUTO)
        val live = FormStream("squat", null, aspect)
        frames.forEach { live.feed(it) }
        assertTrue(recorded.summary.repetitionCount > 0)
        assertEquals(MovementAnalysis.formJson(recorded), MovementAnalysis.formJson(live.finish()))

        val bridged = MovementAnalysis.startForm("squat", null, aspect)
        val observedCount = frames.maxOf { MovementAnalysis.trackForm(bridged, it).complete }
        assertTrue(observedCount > 0)
        val result = MovementAnalysis.finishForm(bridged)
        assertTrue(result.contains("\"repetition_count\":${recorded.summary.repetitionCount},"))
        assertTrue(result.contains("\"mode\":\"reps\",\"source\":\"live\""))
    }
}
