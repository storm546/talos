package jumpscan.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.location.LocationManager
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.text.InputFilter
import android.util.Base64
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import kotlin.math.roundToInt

// Food photos, pantry recipes and nearby stores (SPEC 10.6). A photo leaves the phone only when the user starts the
// analysis, downscaled and re-encoded here (no EXIF); the server forwards it to the model and keeps nothing.

internal const val FOOD_CAMERA = 70
internal const val FOOD_GALLERY = 71
internal val FOOD_REQUESTS = FOOD_CAMERA..FOOD_GALLERY
private const val MODEL_TIMEOUT_MS = 120_000

internal class CookState(val ingredients: MutableList<String> = mutableListOf(), var goal: String = "any",
                         var stores: List<JSONObject>? = null, var recipes: List<JSONObject>? = null)

internal enum class PhotoPurpose { MEAL, PANTRY, PROGRESS }

internal data class PendingPhoto(val purpose: PhotoPurpose, val scope: String, val day: String, val meal: String) {
    fun save(state: android.os.Bundle) {
        state.putString("photo_purpose", purpose.name)
        state.putString("photo_scope", scope)
        state.putString("photo_day", day)
        state.putString("photo_meal", meal)
    }

    companion object {
        fun restore(state: android.os.Bundle?): PendingPhoto? {
            state ?: return null
            val purpose = PhotoPurpose.entries.firstOrNull { it.name == state.getString("photo_purpose") } ?: return null
            return PendingPhoto(purpose, state.getString("photo_scope") ?: return null,
                state.getString("photo_day") ?: return null, state.getString("photo_meal") ?: return null)
        }
    }
}

/** At most [max] px on the long side, upright, re-encoded as JPEG so no EXIF (location, device, time) survives. */
internal fun foodJpeg(input: ByteArray, max: Int = 1024): ByteArray {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(input, 0, input.size, bounds)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw AppError(R.string.food_photo_unreadable)
    var sample = 1
    while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= max) sample *= 2
    val decoded = BitmapFactory.decodeByteArray(input, 0, input.size, BitmapFactory.Options().apply { inSampleSize = sample })
        ?: throw AppError(R.string.food_photo_unreadable)
    val degrees = when (runCatching { ExifInterface(ByteArrayInputStream(input)).getAttributeInt(
        ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)) {
        ExifInterface.ORIENTATION_ROTATE_90 -> 90f
        ExifInterface.ORIENTATION_ROTATE_180 -> 180f
        ExifInterface.ORIENTATION_ROTATE_270 -> 270f
        else -> 0f
    }
    val scale = minOf(1f, max.toFloat() / maxOf(decoded.width, decoded.height))
    val upright = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height,
        Matrix().apply { postScale(scale, scale); postRotate(degrees) }, true)
    return ByteArrayOutputStream().use { out ->
        upright.compress(Bitmap.CompressFormat.JPEG, 85, out)
        if (upright !== decoded) upright.recycle()
        decoded.recycle()
        out.toByteArray()
    }
}

private fun MainActivity.photoNoticeSeen() = getSharedPreferences("food", 0).getBoolean("photo_notice", false)

/** The one-time privacy notice; [next] runs once it is accepted. */
internal fun MainActivity.photoNotice(next: () -> Unit) {
    layout(getString(R.string.food_privacy_title), "food_privacy")
    val panel = card()
    text(getString(R.string.food_privacy_text), 15, getColor(R.color.ink), panel)
    text(getString(R.string.food_privacy_minor), 14, parent = panel)
    button(getString(R.string.food_privacy_accept), primary = true) {
        getSharedPreferences("food", 0).edit().putBoolean("photo_notice", true).apply()
        next()
    }
    button(getString(R.string.cancel)) { nutritionBack() }
}

internal fun MainActivity.foodPhoto(day: String = diaryDay, message: String? = null) {
    diaryDay = day
    if (!photoNoticeSeen()) return photoNotice { foodPhoto(day) }
    layout(getString(R.string.food_photo_title), "food_photo")
    featureError(message)
    text("${mealName(diaryMeal)} · ${localDate(day, locale)}", 14)
    text(getString(R.string.food_photo_note), 15, getColor(R.color.ink))
    photoButtons()
    button(getString(R.string.food_photo_add_manually), look = ActionTone.TEXT) { foods(day) }
}

private fun MainActivity.photoButtons() =
    toolRow(UiTile(R.string.food_photo_camera, "camera") { takeFoodPhoto(PhotoPurpose.MEAL) },
        UiTile(R.string.food_photo_gallery, "gallery") { pickFoodPhoto(PhotoPurpose.MEAL) })

private fun MainActivity.cameraFile() = File(cacheDir, "food-photo/photo.jpg")

internal fun MainActivity.takeFoodPhoto(purpose: PhotoPurpose) {
    if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
        requestPermissions(arrayOf(Manifest.permission.CAMERA), 66)
        return snack(getString(R.string.food_camera_needed))
    }
    val file = cameraFile().apply { parentFile?.mkdirs(); delete() }
    val uri = FileProvider.getUriForFile(this, "$packageName.diagnostic-files", file)
    pendingPhoto = PendingPhoto(purpose, bodyScope(), diaryDay, diaryMeal)
    launchVideo(Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, uri)
        .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION), FOOD_CAMERA)
}

internal fun MainActivity.pickFoodPhoto(purpose: PhotoPurpose) {
    val pick = if (Build.VERSION.SDK_INT >= 33) Intent(MediaStore.ACTION_PICK_IMAGES)
        else Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE)
    pendingPhoto = PendingPhoto(purpose, bodyScope(), diaryDay, diaryMeal)
    launchVideo(pick.setType("image/*"), FOOD_GALLERY)
}

internal fun MainActivity.foodPhotoResult(request: Int, result: Int, uri: Uri?) {
    val photo = pendingPhoto
    pendingPhoto = null
    val file = cameraFile()
    if (photo == null || photo.scope != bodyScope()) {
        if (request == FOOD_CAMERA) file.delete()
        return
    }
    diaryDay = photo.day
    diaryMeal = photo.meal
    if (result != android.app.Activity.RESULT_OK) {
        if (request == FOOD_CAMERA) file.delete()
        return when (photo.purpose) {
            PhotoPurpose.MEAL -> foodPhoto(photo.day)
            PhotoPurpose.PANTRY -> cook(photo.day)
            PhotoPurpose.PROGRESS -> body()
        }
    }
    val read = {
        if (request == FOOD_CAMERA) {
            try { file.readBytes() } finally { file.delete() }
        } else {
            contentResolver.openInputStream(checkNotNull(uri))!!.use { it.readBytes() }
                .also { if (it.size > 40 * 1024 * 1024) throw AppError(R.string.food_photo_unreadable) }
        }
    }
    if (photo.purpose == PhotoPurpose.PROGRESS) {
        val destination = progressPhotos()
        return work(getString(R.string.feature_saving), {
            saveProgressPhoto(read(), destination)
        }, { body(getString(R.string.body_photo_saved)) }, { body(it) })
    }
    analyseFoodPhoto(photo.day, photo.purpose, read)
}

/** Shrinks a meal or pantry photo and sends it for analysis. Progress photos are handled locally. */
internal fun MainActivity.analyseFoodPhoto(day: String, purpose: PhotoPurpose, read: () -> ByteArray) {
    require(purpose != PhotoPurpose.PROGRESS)
    val api = featureApi()
    val meal = purpose == PhotoPurpose.MEAL
    val mealSlot = diaryMeal
    work(getString(if (meal) R.string.food_photo_working else R.string.cook_working), {
        val body = JSONObject().put("image_jpeg_base64", Base64.encodeToString(foodJpeg(read()), Base64.NO_WRAP))
        if (meal) api.post("/api/me/nutrition/photo", body.put("meal", mealSlot), MODEL_TIMEOUT_MS)
        else api.post("/api/me/nutrition/pantry", body, MODEL_TIMEOUT_MS)
    }, { response ->
        if (meal) photoReview(day, response.optJSONArray("items")?.objects().orEmpty())
        else {
            for (item in response.optJSONArray("ingredients")?.objects().orEmpty()) addIngredient(modelWords(item))
            cookState.recipes = null
            cook(day)
        }
    }, { if (meal) foodPhoto(day, it) else cook(day, it) })
}

private fun matched(item: JSONObject) = !item.isNull("food_id") || !item.isNull("catalog_id")

/** Nutrition from a catalogue food, a printed label or the model's estimate. */
private fun hasValues(item: JSONObject) = !item.isNull("kcal")

/** The model's own words in the app's language. */
private fun MainActivity.modelWords(item: JSONObject): String =
    item.optString("label_bg").takeIf { locale.language == "bg" && it.isNotBlank() && !item.isNull("label_bg") } ?: item.optString("label")

/** The matched food's name, or the model's words when nothing matched. */
private fun MainActivity.photoLabel(item: JSONObject): String = if (matched(item)) foodName(item) else modelWords(item)

/** Review: each recognised food with editable grams. Chosen catalogue foods go to the batch route by id; label
 *  and estimated values go as quick adds scaled to the grams. */
internal fun MainActivity.photoReview(day: String, items: List<JSONObject>) {
    val scope = diaryScope()?.takeIf { token().isNotEmpty() } ?: return openTool("nutrition")
    val review = items.take(PHOTO_REVIEW_MAX_ITEMS).map { item ->
        val amount = item.optDouble("grams").takeIf { it.isFinite() && it > 0 }
        PhotoReviewItem(photoReviewFood(item), amount?.let { short(it).replace(',', '.') }.orEmpty(), hasValues(item))
    }.toMutableList()
    val draft = PhotoReviewDraft(DiaryLocation(day, scope), diaryMeal, review)
    photoReviewDraft = draft
    photoReviewForm(draft)
}

internal fun MainActivity.restoreFoodReview(saved: Bundle) {
    val state = saved.getBundle("food_review_draft")
    val scope = diaryScope()?.takeIf { token().isNotEmpty() }
    val draft = if (state != null && scope != null) PhotoReviewDraft.restore(state, scope) else null
    if (draft == null) return openTool("nutrition")
    photoReviewDraft = draft
    if (state?.getBoolean("sending") == true) draft.message = getString(R.string.food_photo_interrupted)
    showRestoredFoodReview(draft)
}

internal fun MainActivity.retryInterruptedFoodReview() {
    val draft = photoReviewDraft ?: return leaveFoodReview()
    if (draft.location.scope != diaryScope() || token().isEmpty()) return leaveFoodReview()
    draft.sending = false
    draft.message = getString(R.string.food_photo_interrupted)
    showRestoredFoodReview(draft)
}

private fun MainActivity.showRestoredFoodReview(draft: PhotoReviewDraft) {
    photoReviewForm(draft)
    val scroll = page.parent as ScrollView
    scroll.post { scroll.scrollTo(0, draft.scrollY) }
}

internal fun MainActivity.leaveFoodReview() {
    val day = photoReviewDraft?.location?.takeIf { it.scope == diaryScope() }?.day
        ?: (page.tag as? DiaryLocation)?.takeIf { it.scope == diaryScope() }?.day
    photoReviewDraft = null
    if (day == null || token().isEmpty()) openTool("nutrition") else nutritionHome(day)
}

private fun photoSource(item: JSONObject): Int? = when (item.optString("source")) {
    "label" -> R.string.food_photo_from_label
    "estimate" -> R.string.food_photo_ai_estimate
    else -> null
}

private fun MainActivity.photoReviewForm(draft: PhotoReviewDraft) {
    val day = draft.location.day
    val items = draft.items
    diaryDay = day
    diaryMeal = draft.meal
    layout(getString(R.string.food_photo_review), "food_photo_review")
    page.tag = draft.location
    featureError(draft.message)
    fun addManually() {
        photoReviewDraft = null
        foods(day)
    }
    text(localDate(day, locale) + " · " + getString(R.string.food_photo_estimates), 13)
    if (items.isEmpty()) {
        text(getString(R.string.food_photo_nothing), 15, getColor(R.color.ink))
        photoButtons()
        button(getString(R.string.food_photo_add_manually), look = ActionTone.TEXT) { addManually() }
        return
    }
    mealGrid(draft.meal) { draft.meal = it; diaryMeal = it }
    val fields = arrayOfNulls<EditText>(items.size)
    lateinit var total: TextView
    lateinit var confirm: Button
    fun grams(index: Int) = decimal(items[index].grams) ?: 0.0
    fun scaled(index: Int, key: String): Double {
        val food = items[index].food
        val reference = food.optDouble("grams", 1.0).coerceAtLeast(1.0)
        return food.optDouble(key, 0.0) * grams(index) / reference
    }
    fun kcal(index: Int) = scaled(index, "kcal")
    fun refresh() {
        val selected = items.indices.filter { items[it].selected }
        total.text = getString(R.string.food_photo_total, kcalText(selected.sumOf { kcal(it) }))
        confirm.isEnabled = selected.isNotEmpty()
    }
    eyebrow(getString(R.string.ai_entry_proposal))
    items.forEachIndexed { index, review ->
        val item = review.food
        val name = photoLabel(item)
        val line = row(center = true).apply { setPadding(0, dp(6), 0, dp(6)) }
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        line.addView(column, LinearLayout.LayoutParams(0, -2, 1f))
        text(name, 15, getColor(R.color.ink), column).setPadding(0, 0, 0, 0)
        val detail = text("", 13, parent = column).apply { setPadding(0, dp(2), 0, 0) }
        button(getString(if (hasValues(item)) R.string.food_photo_replace else R.string.food_photo_find), look = ActionTone.TEXT) {
            photoMatchSearch(name) { replacement ->
                val scrollY = (page.parent as ScrollView).scrollY
                val match = photoReviewFood(replacement).put("food_id", replacement.opt("id")).put("grams", 100.0)
                for (key in nutrients.keys) match.put(key, replacement.optDouble(key, 0.0))
                items[index] = review.copy(food = match, selected = review.selected || !hasValues(item), replaced = true)
                photoReviewForm(draft)
                val scroll = page.parent as ScrollView
                scroll.post { scroll.scrollTo(0, scrollY) }
            }
        }.apply {
            tag = "food-photo-match-$index"
            contentDescription = getString(R.string.food_photo_find_named, name)
        }
        if (!hasValues(item)) {
            detail.text = listOfNotNull(decimal(review.grams)?.let { gramText(it) }, getString(R.string.food_photo_not_found)).joinToString(" · ")
            detail.setTextColor(getColor(R.color.warning))
            divider(page, inset = false)
            return@forEachIndexed
        }
        val confidence = item.optDouble("confidence", 1.0)
        val origin = if (review.replaced) getString(R.string.food_photo_selected_source, sourceLabel(item))
            else photoSource(item)?.let { getString(it) }
        fun describe() { detail.text = listOfNotNull(kcalText(kcal(index)), "${getString(R.string.macro_p)} ${gramText(scaled(index, "protein_g"))}",
            origin, if (confidence < 0.5) getString(R.string.food_photo_uncertain) else null).joinToString(" · ") }
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        line.addView(box, LinearLayout.LayoutParams(dp(92), -2).apply { marginStart = dp(8) })
        fields[index] = decimalField(R.string.unit_grams, review.grams, box).apply {
            tag = "food-photo-grams-$index"
            filters = arrayOf(InputFilter.LengthFilter(32))
            onChange { review.grams = value(); describe(); refresh() }
        }
        line.addView(android.widget.Switch(this).apply {
            instrumentSwitch(); isChecked = review.selected; contentDescription = name
            tag = "food-photo-include-$index"
            setOnCheckedChangeListener { _, on -> review.selected = on; refresh() }
        }, LinearLayout.LayoutParams(-2, -2).apply { marginStart = dp(8) })
        describe()
        divider(page, inset = false)
    }
    total = text("", 17, getColor(R.color.ink)).apply { instrumentType(numeric = true) }
    confirm = button(getString(R.string.ai_entry_confirm), primary = true) {
        if (photoReviewDraft !== draft || draft.location.scope != diaryScope() || token().isEmpty()) return@button leaveFoodReview()
        val entries = JSONArray()
        for (index in items.indices) {
            if (!items[index].selected) continue
            val amount = grams(index)
            if (amount <= 0 || amount > 5000) { fields[index]?.error = getString(R.string.nutr_invalid_grams); return@button }
            val item = items[index].food
            val entry = JSONObject().put("day", day).put("meal", draft.meal).put("client_id", items[index].clientId)
            when {
                !item.isNull("food_id") -> entry.put("food_id", item.getLong("food_id")).put("grams", amount)
                !item.isNull("catalog_id") -> entry.put("catalog_id", item.getString("catalog_id")).put("grams", amount)
                else -> {
                    val origin = photoSource(item)?.let { " · ${getString(it)}" }.orEmpty()
                    val suffix = " (${gramText(amount)})$origin"
                    entry.put("label", photoLabel(item).take((100 - suffix.length).coerceAtLeast(1)) + suffix)
                    for (key in listOf("kcal", "protein_g", "carbs_g", "fat_g")) entry.put(key, Math.round(scaled(index, key) * 10) / 10.0)
                }
            }
            entries.put(entry)
        }
        if (entries.length() == 0) return@button
        val api = featureApi()
        val requested = entries.objects().associateBy { it.getString("client_id") }
        val omitted = draft.earlierSources.keys - requested.keys
        val sources = draft.attemptedSources(requested.mapValues { (_, entry) -> entry.photoSourceRef() })
        // Retain attempted IDs before launching the request. Recreation can interrupt its response after the write.
        draft.earlierSources = sources
        draft.sending = true
        draft.scrollY = (page.parent as ScrollView).scrollY
        work(getString(R.string.feature_saving), {
            val response = api.send("POST", "/api/food-logs/batch", JSONObject().put("entries", entries))
            val received = runCatching { JSONArray(response).objects() }.getOrDefault(emptyList())
            val saved = received.filter { it.optLong("id") > 0 && it.optString("client_id") in requested }
            val complete = saved.size == requested.size && received.size == saved.size &&
                saved.map { it.getString("client_id") }.toSet() == requested.keys
            // After a lost reply, omitted rows may already be in the diary.
            val extras = if (omitted.isEmpty()) emptyList() else runCatching { api.savedPhotoRows(day, omitted) }.getOrNull()
            val matches = complete && extras?.isEmpty() == true && saved.all { row ->
                val id = row.getString("client_id")
                row.matchesPhotoRequest(requested.getValue(id), sources.getValue(id))
            }
            PhotoBatchReceipt(saved + extras.orEmpty(), matches, complete && extras != null)
        }, { receipt ->
            photoReviewDraft = null
            if (receipt.matches) nutritionHome(day, getString(R.string.ai_entry_logged, receipt.rows.size))
            else photoReceiptReview(day, receipt)
        }, { error ->
            if (photoReviewDraft === draft) {
                draft.sending = false
                draft.message = error
                photoReviewForm(draft)
            }
        }, requireSamePage = true)
    }.apply { tag = "food-photo-confirm" }
    refresh()
    button(getString(R.string.food_photo_add_manually), look = ActionTone.TEXT) { addManually() }
}

private data class PhotoBatchReceipt(val rows: List<JSONObject>, val matches: Boolean, val complete: Boolean)

private fun JSONObject.photoSourceRef() = when {
    !isNull("food_id") -> "food:${getLong("food_id")}"
    !isNull("catalog_id") -> "catalogue:${getString("catalog_id")}"
    else -> "quick"
}

private fun JSONObject.matchesPhotoRequest(entry: JSONObject, possibleSources: Set<String>): Boolean {
    if (optString("day") != entry.optString("day") || optString("meal") != entry.optString("meal")) return false
    if (!entry.isNull("food_id")) return optLong("food_id") == entry.getLong("food_id") &&
        optDouble("grams") == entry.getDouble("grams")
    if (!entry.isNull("catalog_id")) {
        // Existing servers return the materialised food id. If the catalogue choice changed, the id alone is ambiguous.
        val catalogMatches = if (isNull("catalog_id")) possibleSources.size == 1
            else optString("catalog_id") == entry.getString("catalog_id")
        return optLong("food_id") > 0 && optDouble("grams") == entry.getDouble("grams") && catalogMatches
    }
    return isNull("food_id") && isNull("grams") && optString("label") == entry.getString("label") &&
        listOf("kcal", "protein_g", "carbs_g", "fat_g").all { optDouble(it) == entry.getDouble(it) }
}

private fun FeatureApi.savedPhotoRows(day: String, ids: Set<String>): List<JSONObject> = buildList {
    var offset = 0
    while (size < ids.size) {
        val rows = array("/api/food-logs?from=$day&to=$day&limit=100&offset=$offset")
        addAll(rows.filter { it.optLong("id") > 0 && it.optString("client_id") in ids })
        if (rows.size < 100) break
        offset += rows.size
    }
}

private fun MainActivity.photoReceiptReview(day: String, receipt: PhotoBatchReceipt) {
    layout(getString(R.string.food_photo_saved_review), "food_photo_receipt")
    notice(getString(if (receipt.complete) R.string.food_photo_saved_differs else R.string.food_photo_saved_unconfirmed),
        caution = true)
    if (receipt.rows.isNotEmpty()) section(R.string.food_photo_saved_values)
    for (row in receipt.rows) {
        val grams = row.optDouble("grams").takeIf { it.isFinite() && it > 0 }
        val energy = row.optDouble("kcal").takeIf { it.isFinite() }?.let { kcalText(it) }
        val macros = if (grams != null) emptyList() else listOf(
            "protein_g" to R.string.macro_p, "carbs_g" to R.string.macro_c, "fat_g" to R.string.macro_f
        ).mapNotNull { (key, label) ->
            row.optDouble(key).takeIf { it.isFinite() }?.let { "${getString(label)} ${gramText(it)}" }
        }
        val date = row.optString("day").takeIf { it.isNotBlank() }?.let { localDate(it, locale) }
        val meal = runCatching { mealName(row.getString("meal")) }.getOrNull()
        val details = listOfNotNull(date, meal, grams?.let { gramText(it) }, energy) + macros
        val panel = card()
        text(foodName(row), 16, parent = panel)
        text(details.joinToString(" · "), 14, parent = panel)
    }
    val actualDay = receipt.rows.map { it.optString("day") }.distinct().singleOrNull()
        ?.takeIf { runCatching { java.time.LocalDate.parse(it) }.isSuccess }
    page.tag = DiaryLocation(actualDay ?: day, diaryScope())
    button(getString(R.string.food_photo_open_diary), primary = true) { nutritionHome(actualDay ?: day) }
        .tag = "food-photo-open-diary"
}

private fun MainActivity.photoMatchSearch(name: String, selected: (JSONObject) -> Unit) {
    val host = page
    val owner = todayAccount()
    val api = featureApi()
    bottomSheet(getString(R.string.food_photo_replace)) { dialog, panel ->
        val query = field(getString(R.string.nutr_search_label), name.take(100), parent = panel).apply {
            filters = arrayOf(InputFilter.LengthFilter(100))
            imeOptions = EditorInfo.IME_ACTION_SEARCH
        }
        lateinit var status: TextView
        val results = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        var revision = 0
        fun search() {
            val key = query.value()
            if (key.isBlank()) {
                query.error = getString(R.string.food_photo_search_required)
                return
            }
            val request = ++revision
            results.removeAllViews()
            status.text = getString(R.string.nutr_searching)
            workInline({ api.searchDiaryFoods(key) }, { found ->
                if (!dialog.isShowing || request != revision) return@workInline
                val available = found.filter { !it.isNull("id") || !it.isNull("catalog_id") }
                status.text = if (available.isEmpty()) getString(R.string.nutr_no_foods) else ""
                available.forEach { food ->
                    foodRow(food, results) {
                        dialog.dismiss()
                        if (page === host && todayAccount() == owner) selected(food)
                    }
                }
            }, { if (dialog.isShowing && request == revision) status.text = it })
        }
        button(getString(R.string.nutr_search), primary = true, parent = panel) { search() }
        status = text("", 14, parent = panel).apply { accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE }
        panel.addView(results)
        query.setOnEditorActionListener { _, action, _ ->
            (action == EditorInfo.IME_ACTION_SEARCH).also { if (it) search() }
        }
        query.onChange {
            revision++
            results.removeAllViews()
            status.text = ""
        }
    }
}

private fun MainActivity.addIngredient(name: String) {
    val clean = name.trim().take(60)
    if (clean.isNotEmpty() && cookState.ingredients.none { it.equals(clean, ignoreCase = true) } && cookState.ingredients.size < 30)
        cookState.ingredients += clean
}

internal fun MainActivity.startCook(day: String = diaryDay) { cookState = CookState(); cook(day) }

/** "What can I cook?": ingredients from a photo or typed, a goal, optional nearby stores, then up to 3 recipe cards. */
internal fun MainActivity.cook(day: String = diaryDay, message: String? = null) {
    diaryDay = day
    val state = cookState
    layout(getString(R.string.cook_title), "cook")
    if (message != null) notice(message)
    text(getString(R.string.cook_note), 14)
    toolRow(UiTile(R.string.food_photo_camera, "camera") { if (photoNoticeSeen()) takeFoodPhoto(PhotoPurpose.PANTRY) else photoNotice { cook(day) } },
        UiTile(R.string.food_photo_gallery, "gallery") { if (photoNoticeSeen()) pickFoodPhoto(PhotoPurpose.PANTRY) else photoNotice { cook(day) } })
    section(R.string.cook_ingredients).setPadding(0, dp(18), 0, dp(2))
    if (state.ingredients.isEmpty()) text(getString(R.string.cook_no_ingredients), 14)
    state.ingredients.chunked(3).forEach { names ->
        val line = row()
        for (name in names) chip("$name  ×", line).apply {
            textSize = 14f; minHeight = dp(40); gravity = Gravity.CENTER_VERTICAL
            contentDescription = getString(R.string.cook_remove, name); isClickable = true
            setOnClickListener { state.ingredients.remove(name); state.recipes = null; cook(day) }
        }
    }
    val input = field(getString(R.string.cook_ingredient)).apply { filters = arrayOf(InputFilter.LengthFilter(60)) }
    button(getString(R.string.cook_add)) {
        input.value().split(',').forEach { addIngredient(it) }
        state.recipes = null; cook(day)
    }
    text(getString(R.string.cook_goal), 14).setPadding(0, dp(14), 0, 0)
    val goals = listOf("high_protein", "light", "any")
    val results = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    segments(listOf(getString(R.string.cook_goal_protein), getString(R.string.cook_goal_light), getString(R.string.cook_goal_any)),
        goals.indexOf(state.goal)) { index ->
        if (state.goal != goals[index]) {
            state.goal = goals[index]
            state.recipes = null
            results.removeAllViews()
        }
    }
    storesBlock(day, state)
    lateinit var suggest: Button
    lateinit var progress: TextView
    if (state.ingredients.isNotEmpty()) {
        suggest = button(getString(R.string.cook_suggest), primary = true) {
            suggest.isEnabled = false
            progress.setText(R.string.cook_working)
            progress.visibility = View.VISIBLE
            val goal = state.goal
            suggestRecipes(state, { recipes ->
                if (state.goal == goal) {
                    state.recipes = recipes
                    drawRecipes(day, recipes, results)
                }
                progress.visibility = View.GONE
                suggest.isEnabled = true
            }, { error ->
                progress.text = error
                suggest.isEnabled = true
            })
        }
        progress = text("", 14).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
    }
    page.addView(results)
    state.recipes?.let { drawRecipes(day, it, results) }
}

private fun MainActivity.drawRecipes(day: String, recipes: List<JSONObject>, parent: LinearLayout) {
    parent.removeAllViews()
    section(R.string.cook_recipes, parent).setPadding(0, dp(22), 0, dp(4))
    if (recipes.isEmpty()) text(getString(R.string.cook_none), 14, parent = parent)
    for (recipe in recipes) recipeCard(day, recipe, parent)
}

private fun MainActivity.storesBlock(day: String, state: CookState) {
    val stores = state.stores
    if (stores == null) {
        button(getString(R.string.cook_stores)) { nearbyStores(day) }
        text(getString(R.string.cook_stores_note), 13)
        return
    }
    section(R.string.cook_stores).setPadding(0, dp(18), 0, dp(2))
    if (stores.isEmpty()) text(getString(R.string.cook_stores_none), 14)
    for (store in stores.take(6)) text("${store.optString("name")} · ${distanceText(store.optInt("distance_m"))}", 15, getColor(R.color.ink))
        .setPadding(0, dp(3), 0, dp(3))
    text(getString(R.string.cook_stores_attribution), 12)
}

private fun MainActivity.distanceText(metres: Int) = if (metres < 1000) getString(R.string.cook_distance_m, (metres / 10.0).roundToInt() * 10)
    else getString(R.string.cook_distance_km, String.format(locale, "%.1f", metres / 1000.0))

private fun MainActivity.nearbyStores(day: String) {
    val granted = listOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION)
        .any { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    if (!granted) {
        requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION), 67)
        return snack(getString(R.string.cook_location_needed))
    }
    val manager = getSystemService(LocationManager::class.java)
    val last = listOf(LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER, LocationManager.GPS_PROVIDER)
        .mapNotNull { runCatching { manager.getLastKnownLocation(it) }.getOrNull() }.maxByOrNull { it.time }
    if (last != null) return loadStores(day, last.latitude, last.longitude)
    val scope = bodyScope()
    if (Build.VERSION.SDK_INT >= 30) runCatching {
        manager.getCurrentLocation(LocationManager.NETWORK_PROVIDER, null, mainExecutor) { found ->
            if (isDestroyed || scope != bodyScope()) return@getCurrentLocation
            if (found != null) loadStores(day, found.latitude, found.longitude)
            else snack(getString(R.string.cook_location_unknown))
        }
    }.onFailure { snack(getString(R.string.cook_location_unknown)) }
    else snack(getString(R.string.cook_location_unknown))
}

/** The position is rounded to 2 decimals (about 1 km) here, before it leaves the phone. */
internal fun MainActivity.loadStores(day: String, lat: Double, lon: Double) {
    val api = featureApi()
    val body = JSONObject().put("lat", Math.round(lat * 100) / 100.0).put("lon", Math.round(lon * 100) / 100.0)
    work(getString(R.string.feature_loading), { api.post("/api/stores/nearby", body).optJSONArray("stores")?.objects().orEmpty() },
        { cookState.stores = it; cook(day) }, { cook(day, it) })
}

private fun MainActivity.suggestRecipes(state: CookState, success: (List<JSONObject>) -> Unit, failure: (String) -> Unit) {
    val body = JSONObject().put("ingredients", JSONArray(state.ingredients)).put("goal", state.goal).put("servings", 2)
        .put("language", if (locale.language == "bg") "bg" else "en")
    state.stores?.let { stores -> body.put("stores", JSONArray(stores.take(20).map { store ->
        JSONObject().put("name", store.optString("name")).put("brand", store.optString("brand")).put("distance_m", store.optDouble("distance_m", 0.0))
    })) }
    val api = featureApi()
    workInline({ api.post("/api/me/nutrition/recipe-ideas", body, MODEL_TIMEOUT_MS).optJSONArray("recipes")?.objects().orEmpty() },
        success, failure)
}

private fun MainActivity.recipeCard(day: String, recipe: JSONObject, parent: LinearLayout) {
    val panel = card(parent)
    text(recipe.optString("name"), 18, getColor(R.color.ink), panel)
    val per = recipe.optJSONObject("per_serving") ?: JSONObject()
    val minutes = recipe.optInt("minutes", 0)
    text(if (minutes > 0) getString(R.string.cook_summary, minutes, kcalText(per.optDouble("kcal", 0.0)), gramText(per.optDouble("protein_g", 0.0)))
        else getString(R.string.cook_summary_no_time, kcalText(per.optDouble("kcal", 0.0)), gramText(per.optDouble("protein_g", 0.0))),
        14, getColor(R.color.accent), panel)
    if (!recipe.optBoolean("nutrition_complete", true)) text(getString(R.string.cook_incomplete), 13, getColor(R.color.warning), panel)
    fun names(key: String) = recipe.optJSONArray(key)?.let { list -> List(list.length()) { list.optString(it) } }.orEmpty()
    if (names("uses_from_pantry").isNotEmpty()) text(getString(R.string.cook_uses, names("uses_from_pantry").joinToString(", ")), 14, parent = panel)
    if (names("missing").isNotEmpty()) text(getString(R.string.cook_missing, names("missing").joinToString(", ")), 14, getColor(R.color.ink), panel)
    recipe.optString("stores_line").takeIf { it.isNotBlank() && !recipe.isNull("stores_line") }?.let { text(it, 13, parent = panel) }
    text(getString(R.string.cook_steps), 13, getColor(R.color.ink), panel).setPadding(0, dp(10), 0, dp(2))
    names("steps").forEachIndexed { index, step -> text("${index + 1}. $step", 14, parent = panel).setPadding(0, dp(2), 0, dp(2)) }
    val actions = row(panel)
    button(getString(R.string.cook_save), parent = actions) { saveIdea(day, recipe, log = false) }.layoutParams =
        LinearLayout.LayoutParams(0, -2, 1f).apply { topMargin = dp(10) }
    button(getString(R.string.cook_log), parent = actions) { saveIdea(day, recipe, log = true) }.layoutParams =
        LinearLayout.LayoutParams(0, -2, 1f).apply { topMargin = dp(10); marginStart = dp(8) }
}

/** Saves the idea through the existing recipes route (matched ingredients only); logging opens the usual serving picker. */
private fun MainActivity.saveIdea(day: String, recipe: JSONObject, log: Boolean) {
    val items = JSONArray()
    for (item in recipe.optJSONArray("ingredients")?.objects().orEmpty()) {
        if (!matched(item)) continue
        val entry = JSONObject().put("grams", item.getDouble("grams"))
        if (!item.isNull("food_id")) entry.put("food_id", item.getLong("food_id")) else entry.put("catalog_id", item.getString("catalog_id"))
        items.put(entry)
    }
    if (items.length() == 0) return cook(day, getString(R.string.cook_nothing_to_save))
    val name = recipe.optString("name").take(100)
    val body = JSONObject().put("name", name).put("servings_count", recipe.optInt("servings", 2)).put("items", items)
    val api = featureApi()
    work(getString(R.string.feature_saving), { api.post("/api/recipes", body) },
        { saved -> if (log) foodLog(day, recipeAsFood(saved)) else cook(day, getString(R.string.cook_saved, name)) }, { cook(day, it) })
}
