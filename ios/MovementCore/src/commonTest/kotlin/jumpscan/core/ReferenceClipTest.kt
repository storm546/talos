package jumpscan.core

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class ReferenceClipTest {
    @Test
    fun reproducesReferenceProbabilitiesOnFrontSideAndWebcamFootage() {
        val indices = listOf(11, 12, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32)
        for (name in listOf("twente-front.txt", "twente-side.txt", "webcam.txt")) {
            val rows = readReferenceClip(name).trim().lineSequence().map { row ->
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
}
