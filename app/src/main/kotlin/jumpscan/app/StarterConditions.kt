package jumpscan.app

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri

internal val conditionTopics: Map<String, Int> = mapOf(
    "diabetes" to R.string.cg_diabetes,
    "food_allergy" to R.string.cg_allergy,
    "celiac" to R.string.cg_celiac,
    "joint_pain" to R.string.cg_joints,
    "pregnancy" to R.string.cg_pregnancy,
    "eating_disorder" to R.string.cg_eating,
    "hypertension" to R.string.cg_pressure,
    "chronic_kidney_disease" to R.string.cg_kidney,
    "asthma" to R.string.cg_asthma,
    "lactose_intolerance" to R.string.cg_lactose
)

private data class Guidance(val words: Int, val linkLabel: Int, val url: String)
private const val DIABETES_SOURCE = "https://www.niddk.nih.gov/health-information/diabetes/overview/healthy-living-with-diabetes"
private const val EATING_SOURCE = "https://www.nimh.nih.gov/health/topics/eating-disorders"

private val movementAdvice = mapOf(
    "diabetes" to Guidance(R.string.cg_diabetes_move, R.string.cg_link_niddk, DIABETES_SOURCE),
    "joint_pain" to Guidance(R.string.cg_joints_move, R.string.cg_link_joints, "https://www.nhs.uk/conditions/joint-pain/"),
    "pregnancy" to Guidance(R.string.cg_pregnancy_move, R.string.cg_link_pregnancy_move, "https://www.nhs.uk/pregnancy/keeping-well/exercise/"),
    "eating_disorder" to Guidance(R.string.cg_eating_move, R.string.cg_link_eating, EATING_SOURCE),
    "asthma" to Guidance(R.string.cg_asthma_move, R.string.cg_link_asthma, "https://www.nhs.uk/conditions/asthma/")
)
private val foodAdvice = mapOf(
    "diabetes" to Guidance(R.string.cg_diabetes_food, R.string.cg_link_niddk, DIABETES_SOURCE),
    "food_allergy" to Guidance(R.string.cg_allergy_food, R.string.cg_link_allergy, "https://www.nhs.uk/conditions/food-allergy/"),
    "celiac" to Guidance(R.string.cg_celiac_food, R.string.cg_link_celiac, "https://www.nhs.uk/conditions/coeliac-disease/treatment/"),
    "pregnancy" to Guidance(R.string.cg_pregnancy_food, R.string.cg_link_pregnancy_food, "https://www.nhs.uk/pregnancy/keeping-well/foods-to-avoid/"),
    "eating_disorder" to Guidance(R.string.cg_eating_food, R.string.cg_link_eating, EATING_SOURCE),
    "hypertension" to Guidance(R.string.cg_pressure_food, R.string.cg_link_pressure, "https://www.nhs.uk/live-well/eat-well/food-types/salt-in-your-diet/"),
    "chronic_kidney_disease" to Guidance(R.string.cg_kidney_food, R.string.cg_link_kidney, "https://www.niddk.nih.gov/health-information/kidney-disease/chronic-kidney-disease-ckd/healthy-eating-adults-chronic-kidney-disease"),
    "lactose_intolerance" to Guidance(R.string.cg_lactose_food, R.string.cg_link_lactose, "https://www.niddk.nih.gov/health-information/digestive-diseases/lactose-intolerance/eating-diet-nutrition")
)

internal fun Context.selectedStarterConditions(): Set<String> =
    starterStore().getStringSet("condition_topics", emptySet()).orEmpty().intersect(conditionTopics.keys)

internal fun Set<String>.offersPersonalMovement() = any(movementAdvice::containsKey)

internal fun Context.hasStarterGuidance(movement: Boolean): Boolean {
    val advice = if (movement) movementAdvice else foodAdvice
    return selectedStarterConditions().any(advice::containsKey)
}

/** Guidance is bundled with the app. A patient resource opens only when its link is tapped. */
internal fun MainActivity.starterConditionGuidance(selected: Set<String>, movement: Boolean) {
    val advice = if (movement) movementAdvice else foodAdvice
    val area = if (movement) "movement" else "food"
    for ((id, entry) in advice) {
        if (id !in selected) continue
        val panel = card().apply { tag = "starter-condition-$area-$id" }
        section(conditionTopics.getValue(id), panel)
        text(getString(entry.words), 16, parent = panel)
        button(getString(entry.linkLabel), parent = panel, look = ActionTone.TEXT) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(entry.url)))
            } catch (_: ActivityNotFoundException) {
                snack(getString(R.string.cg_link_unavailable))
            }
        }.tag = "starter-condition-source-$id"
    }
}
