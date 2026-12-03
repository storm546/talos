package jumpscan.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class MuscleLoadTest {
    @Test
    fun secondaryMusclesCountHalf() {
        assertEquals(0.0, MuscleLoad.sets(0, 0))
        assertEquals(4.5, MuscleLoad.sets(3, 3))
        assertEquals(0.5, MuscleLoad.sets(0, 1))
    }

    @Test
    fun setsFallOnTheFiveStepScale() {
        val cases = listOf(0.0 to MuscleLoad.NONE, 0.5 to MuscleLoad.LITTLE, 1.0 to MuscleLoad.LITTLE,
            4.5 to MuscleLoad.LITTLE, 5.0 to MuscleLoad.WORKING, 9.5 to MuscleLoad.WORKING, 10.0 to MuscleLoad.WELL,
            20.0 to MuscleLoad.WELL, 20.5 to MuscleLoad.LOT, 40.0 to MuscleLoad.LOT)
        cases.forEach { (sets, level) -> assertEquals(level, MuscleLoad.level(sets), "sets $sets") }
    }
}
