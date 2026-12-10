package jumpscan.app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

internal fun JSONObject.guideStrings(key: String) = optJSONArray(key)?.let { values ->
    List(values.length()) { values.getString(it) }
}.orEmpty()

// Names identify Talos's original library entries, never server IDs (which differ by club).
private object GuideAssets {
    private var guides: Map<String, JSONObject>? = null

    @Synchronized fun find(context: Context, name: String): JSONObject? {
        return all(context)[name]
    }

    @Synchronized fun all(context: Context): Map<String, JSONObject> {
        val library = guides ?: context.assets.open("exercise-guides.json").bufferedReader().use { reader ->
            val rows = JSONArray(reader.readText())
            buildMap {
                for (index in 0 until rows.length()) {
                    val entry = rows.getJSONObject(index)
                    put(entry.getString("name"), entry)
                    put(entry.getString("name_en"), entry)
                }
            }
        }.also { guides = it }
        return library
    }
}

internal fun Context.offlineExerciseLibrary(): List<JSONObject> =
    GuideAssets.all(this).values.distinct().mapIndexed { i, exercise ->
        JSONObject(exercise.toString()).put("id", -(i + 1))
    }

internal fun Context.builtInGuide(exercise: JSONObject): JSONObject? =
    if (!exercise.isNull("owner_id")) null else GuideAssets.find(this, exercise.optString("name"))
        ?.takeIf { it.optString("name") == exercise.optString("name") }

internal fun Context.offlineExerciseGuide(name: String, id: Long): JSONObject? =
    GuideAssets.find(this, name)?.let { JSONObject(it.toString()).put("id", id) }

/** Older servers still provide working exercise IDs. Add local descriptions for their stock rows. */
internal fun Context.exerciseGuideData(rows: List<JSONObject>): List<JSONObject> = rows.map { row ->
    val guide = if (row.has("equipment")) null else builtInGuide(row)
    if (guide == null) row else JSONObject(row.toString()).also { enriched ->
        for (key in listOf("name_en", "equipment", "muscles_primary", "muscles_secondary", "measure", "cues_bg", "cues_en")) {
            enriched.put(key, guide.get(key))
        }
    }
}

private val homeKit = setOf("dumbbell", "pullup_bar")
private val neighbourhoodKit = homeKit + setOf("barbell", "rack", "bench", "machine", "cable", "dip_bars")
private val commercialKit = neighbourhoodKit + setOf("kettlebell", "smith", "band", "trap_bar", "ez_bar", "low_bar",
    "jump_rope", "rower", "assisted_station", "wearable_weights", "back_extension", "treadmill", "exercise_bike", "elliptical")
internal val kitKeys = commercialKit.toList().sorted()
private val presets = listOf(
    R.string.guide_any_equipment to null,
    R.string.guide_home_kit to homeKit,
    R.string.guide_local_kit to neighbourhoodKit,
    R.string.guide_commercial_kit to commercialKit,
    R.string.guide_bodyweight_kit to emptySet()
)

private fun Context.kitPreferences() = getSharedPreferences("exercise_equipment", Context.MODE_PRIVATE)

internal fun Context.equipmentOwner() = todayAccount()?.takeIf { it.id > 0 }?.bodyScope() ?: "personal"

// Legacy device-wide presets belong to the personal profile. Signed-in accounts start with their own kit.
internal fun Context.exerciseKit(): Set<String>? {
    val owner = equipmentOwner()
    val key = if (owner == "personal") "kit" else "kit:$owner"
    return kitPreferences().getStringSet(key, null)?.intersect(commercialKit)
}

internal fun Context.saveExerciseKit(owner: String, kit: Set<String>?): Boolean {
    if (owner != equipmentOwner()) return false
    val key = if (owner == "personal") "kit" else "kit:$owner"
    kitPreferences().edit().putStringSet(key, kit?.intersect(commercialKit)).apply()
    return true
}

internal fun Context.kitTitle(kit: Set<String>?): String =
    getString(presets.firstOrNull { (_, keys) -> keys == kit }?.first ?: R.string.guide_custom_selection)

internal fun MainActivity.editExerciseKit(changed: (Set<String>?) -> Unit) {
    val owner = equipmentOwner()
    fun save(kit: Set<String>?) {
        if (saveExerciseKit(owner, kit)) changed(kit)
    }

    val signedIn = todayAccount()?.id?.let { it > 0 } == true
    val choices = presets.map { getString(it.first) } + listOf(getString(R.string.guide_custom_kit),
        getString(R.string.gym_scan_labels)) + if (signedIn) listOf(getString(R.string.gym_scan_title)) else emptyList()
    choiceSheet(R.string.guide_equipment_title, choices, presets.indexOfFirst { it.second == exerciseKit() }) { index ->
        if (owner != equipmentOwner()) return@choiceSheet
        if (index > presets.size) {
            gymScanSaved = { if (owner == equipmentOwner()) changed(exerciseKit()) }
            startActivityForResult(android.content.Intent(this, GymScanActivity::class.java)
                .putExtra("owner", owner).putExtra("language", locale.language)
                .putExtra("labels_only", index == presets.size + 1), GYM_SCAN_REQUEST)
        } else if (index < presets.size) save(presets[index].second)
        else {
            val current = exerciseKit().orEmpty()
            val checked = BooleanArray(kitKeys.size) { kitKeys[it] in current }
            checklistSheet(R.string.guide_custom_kit, kitKeys.map { catalogueLabel("equipment", it) }, checked,
                R.string.guide_save_kit) {
                save(kitKeys.filterIndexed { i, _ -> checked[i] }.toSet())
            }
        }
    }
}

internal fun Context.exerciseNeeds(exercise: JSONObject): Set<String>? {
    val equipment = exercise.optString("equipment")
    val guide = builtInGuide(exercise)
    if (guide?.optString("equipment") == equipment) return guide.guideStrings("required").toSet()
    return when (equipment) {
        "bodyweight" -> emptySet()
        in commercialKit -> setOf(equipment)
        else -> null
    }
}

internal fun Context.fitsExerciseKit(exercise: JSONObject, kit: Set<String>?): Boolean =
    kit == null || exerciseNeeds(exercise)?.let { kit.containsAll(it) } == true

internal fun Context.exerciseAlternatives(exercise: JSONObject, candidates: List<JSONObject>, kit: Set<String>?): List<JSONObject> {
    val movement = builtInGuide(exercise)?.optString("movement") ?: return emptyList()
    val primary = exercise.guideStrings("muscles_primary").toSet()
    return candidates.filter {
        it.optLong("id") != exercise.optLong("id") && fitsExerciseKit(it, kit) &&
            builtInGuide(it)?.optString("movement") == movement && it.guideStrings("muscles_primary").any(primary::contains)
    }.sortedWith(compareByDescending<JSONObject> { it.guideStrings("muscles_primary").count(primary::contains) }
        .thenBy { exerciseNeeds(it)?.size ?: Int.MAX_VALUE }).take(3)
}

internal fun catalogueCamera(exercise: JSONObject): jumpscan.core.FormExercise? {
    if (!exercise.isNull("owner_id")) return null
    return jumpscan.core.FormExercises.forCatalogue(exercise.optString("name_en"))
}

/** The catalogue entry for a name shown elsewhere (plans, history), loaded or built in. */
internal fun MainActivity.catalogueExercise(name: String): JSONObject? =
    (gymData?.exercises.orEmpty() + offlineExerciseLibrary()).firstOrNull { it.optString("name") == name || it.optString("name_en") == name }

/** The built-in exercise a camera exercise tracks; the form ids are read at runtime, never listed here. */
internal fun MainActivity.catalogueExercise(camera: jumpscan.core.FormExercise): JSONObject? =
    offlineExerciseLibrary().firstOrNull { catalogueCamera(it)?.id == camera.id }

/** A quiet "Exercise guide" action wherever an exercise is named; nothing when no entry is known. */
internal fun MainActivity.guideAction(exercise: JSONObject?, parent: android.widget.LinearLayout) {
    exercise ?: return
    button(getString(R.string.guide_title), parent = parent, look = ActionTone.TEXT) {
        exerciseGuideSheet(exercise, gymData?.exercises ?: offlineExerciseLibrary(), exerciseKit())
    }.contentDescription = getString(R.string.guide_title) + ": " + catalogueName(exercise)
}
