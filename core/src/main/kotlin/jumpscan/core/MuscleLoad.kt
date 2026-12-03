package jumpscan.core

/**
 * How much a muscle was trained this week, for the Talos figure. A set counts 1 for each primary muscle of its
 * exercise and 0.5 for each secondary one; the total falls on a five-step scale: none, a little (under 5),
 * working (5 to under 10), well trained (10 to 20) and a lot (over 20).
 */
object MuscleLoad {
    const val NONE = 0
    const val LITTLE = 1
    const val WORKING = 2
    const val WELL = 3
    const val LOT = 4

    fun sets(direct: Int, assisting: Int): Double = direct + assisting * 0.5

    fun level(sets: Double): Int = when {
        sets <= 0.0 -> NONE
        sets < 5.0 -> LITTLE
        sets < 10.0 -> WORKING
        sets <= 20.0 -> WELL
        else -> LOT
    }
}
