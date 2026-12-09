package jumpscan.app

import android.os.Bundle
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.util.UUID

internal const val PHOTO_REVIEW_MAX_ITEMS = 15
private const val PHOTO_REVIEW_MAX_SOURCES = 16

internal data class PhotoReviewItem(val food: JSONObject, var grams: String, var selected: Boolean,
                                    val replaced: Boolean = false, val clientId: String = UUID.randomUUID().toString())

internal class PhotoReviewDraft(val location: DiaryLocation, var meal: String, val items: MutableList<PhotoReviewItem>) {
    var earlierSources: Map<String, Set<String>> = emptyMap()
    var sending = false
    var scrollY = 0
    var message: String? = null

    fun bundle(scrollY: Int) = Bundle().apply {
        putString("scope", location.scope)
        putString("day", location.day)
        putString("meal", meal)
        putString("message", message)
        putBoolean("sending", sending)
        putInt("scroll", scrollY)
        putString("items", JSONArray(items.map { row ->
            JSONObject().put("food", photoReviewFood(row.food)).put("grams", row.grams.take(32))
                .put("selected", row.selected).put("replaced", row.replaced).put("client_id", row.clientId)
        }).toString())
        putString("sources", JSONObject(earlierSources.mapValues { JSONArray(it.value) }).toString())
    }

    companion object {
        fun restore(saved: Bundle, scope: String): PhotoReviewDraft? = runCatching {
            require(saved.getString("scope") == scope)
            val date = LocalDate.parse(checkNotNull(saved.getString("day"))).toString()
            val meal = checkNotNull(saved.getString("meal"))
            require(meal in listOf("breakfast", "lunch", "dinner", "snack"))
            val items = JSONArray(checkNotNull(saved.getString("items")))
            require(items.length() <= PHOTO_REVIEW_MAX_ITEMS)
            val rows = items.objects().map { row ->
                val id = row.getString("client_id")
                require(UUID.fromString(id).toString() == id)
                PhotoReviewItem(photoReviewFood(row.getJSONObject("food")), row.getString("grams"),
                    row.getBoolean("selected"), row.getBoolean("replaced"), id)
            }.toMutableList()
            require(rows.map { it.clientId }.distinct().size == rows.size)
            val sources = JSONObject(checkNotNull(saved.getString("sources")))
            PhotoReviewDraft(DiaryLocation(date, scope), meal, rows).apply {
                earlierSources = rows.mapNotNull { row ->
                    val array = sources.optJSONArray(row.clientId) ?: return@mapNotNull null
                    row.clientId to (0 until array.length().coerceAtMost(PHOTO_REVIEW_MAX_SOURCES))
                        .map(array::getString).toSet()
                }.toMap()
                message = saved.getString("message")
                scrollY = saved.getInt("scroll")
            }
        }.getOrNull()
    }
}

internal fun PhotoReviewDraft.attemptedSources(current: Map<String, String>): Map<String, Set<String>> =
    earlierSources + current.mapValues { (id, source) ->
        val known = earlierSources[id].orEmpty()
        if (known.size < PHOTO_REVIEW_MAX_SOURCES) known + source else known
    }

/** Snapshot only the food facts this form reads. Photo bytes and unrecognised response fields stay out of SavedState. */
internal fun photoReviewFood(food: JSONObject): JSONObject = JSONObject().apply {
    val fields = listOf("id", "food_id", "catalog_id", "name_bg", "name_en", "label", "label_bg", "name",
        "grams", "confidence", "source", "owner_id", "club_id") + nutrients.keys
    for (field in fields) {
        val value = food.opt(field)
        if (value is String) put(field, value.take(600))
        else if (value is Number) put(field, value)
    }
}
