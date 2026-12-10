package jumpscan.app

import java.util.Locale

/** Recognize printed equipment names with word boundaries. Unlabelled equipment needs visual or manual review. */
internal fun gymLabels(text: String): Set<String> {
    val words = " " + text.lowercase(Locale.ROOT).replace(Regex("[^a-z0-9]+"), " ").trim() + " "
    val aliases = mapOf(
        "dumbbell" to listOf("dumbbell", "dumbbells"), "pullup_bar" to listOf("pull up bar", "pullup bar"),
        "barbell" to listOf("barbell", "barbells"), "rack" to listOf("squat rack", "power rack"),
        "bench" to listOf("flat bench", "incline bench", "adjustable bench", "weight bench"),
        "machine" to listOf("leg press", "chest press machine", "leg extension machine"),
        "cable" to listOf("cable machine", "cable crossover", "functional trainer"),
        "dip_bars" to listOf("dip bars", "dip station"), "kettlebell" to listOf("kettlebell", "kettlebells"),
        "smith" to listOf("smith machine"), "band" to listOf("resistance band", "resistance bands"),
        "trap_bar" to listOf("trap bar", "hex bar"), "ez_bar" to listOf("ez curl bar", "ez bar"),
        "low_bar" to listOf("low bar"), "jump_rope" to listOf("jump rope", "skipping rope"),
        "rower" to listOf("rower", "rowing machine", "rowing ergometer"),
        "assisted_station" to listOf("assisted pull up", "assisted dip"),
        "wearable_weights" to listOf("ankle weights", "weighted vest"),
        "back_extension" to listOf("back extension", "roman chair"),
        "treadmill" to listOf("treadmill", "treadmills"), "exercise_bike" to listOf("exercise bike", "upright bike", "recumbent bike", "indoor cycle"),
        "elliptical" to listOf("elliptical", "cross trainer")
    )
    return aliases.filterValues { names -> names.any { " $it " in words } }.keys
}
