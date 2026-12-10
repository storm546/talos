package jumpscan.app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.time.LocalDate

internal data class DayPlan(val mode: String?, val plans: List<JSONObject>, val recentSets: List<JSONObject>,
                            val saved: Boolean = false)

private val dayPlanLock = Any()
private val dayPlanRevisions = mutableMapOf<Pair<String, Long>, Long>()
private var nextDayPlanRequest = 0L
private var lastSavedDayPlanRequest = 0L
private val TodayAccount.planScope get() = server to id

internal class DayPlanRequest(val owner: TodayAccount, val day: LocalDate) {
    private val issued = synchronized(dayPlanLock) { ++nextDayPlanRequest to (dayPlanRevisions[owner.planScope] ?: 0L) }

    fun current(context: Context): Boolean = synchronized(dayPlanLock) {
        owner == context.todayAccount() && day == LocalDate.now() &&
            issued.second == (dayPlanRevisions[owner.planScope] ?: 0L)
    }

    fun acceptForCache(context: Context): Boolean = synchronized(dayPlanLock) {
        if (owner.id <= 0 || !current(context) || issued.first < lastSavedDayPlanRequest) return@synchronized false
        lastSavedDayPlanRequest = issued.first
        true
    }
}

private fun Context.dayPlanPrefs() = getSharedPreferences("day_plan", Context.MODE_PRIVATE)

private fun Context.savedDayPlan(owner: TodayAccount, day: LocalDate): JSONObject? {
    val prefs = dayPlanPrefs()
    if (owner.id <= 0 || prefs.getLong("user", -1) != owner.id || prefs.getString("server", null) != owner.server) return null
    val raw = prefs.getString("body", null) ?: return null
    return runCatching { JSONObject(raw).takeIf { it.optString("day") == day.toString() } }.getOrNull()
}

/** Clear personal history as part of erasure. Bump the revision even when a read has yet to reach disk. */
internal fun Context.eraseDayPlan(server: String, ownerId: Long): Boolean = synchronized(dayPlanLock) {
    val scope = server to ownerId
    dayPlanRevisions[scope] = (dayPlanRevisions[scope] ?: 0L) + 1
    val prefs = dayPlanPrefs()
    if (prefs.getLong("user", -1) != ownerId || prefs.getString("server", null) != server) return@synchronized true
    prefs.edit().clear().commit()
}

internal fun Context.invalidateAdjustedDayPlan(owner: TodayAccount, day: LocalDate) {
    if (day == LocalDate.now()) eraseDayPlan(owner.server, owner.id)
}

internal fun dayMode(today: JSONObject): String? =
    today.optJSONObject("adjustment")?.opt("mode") as? String
        ?: today.optJSONObject("plan")?.opt("adjusted") as? String

/** A new Today reply can expose a Rest or Lighter choice made on another device. */
internal fun Context.reconcileDayPlan(owner: TodayAccount, day: LocalDate, fresh: JSONObject, prior: JSONObject?) {
    if (!fresh.has("plan") && !fresh.has("adjustment")) return
    synchronized(dayPlanLock) {
        val mode = dayMode(fresh)
        val saved = savedDayPlan(owner, day)
        if ((saved != null && (saved.opt("mode") as? String) != mode) || (prior != null && dayMode(prior) != mode)) {
            invalidateAdjustedDayPlan(owner, day)
        }
    }
}

private fun JSONObject.dayPlan(day: LocalDate, saved: Boolean = false): DayPlan {
    require(getString("day") == day.toString())
    val mode = opt("mode") as? String
    require(has("mode") && (mode == null || mode == "lighter" || mode == "rest"))
    val plans = getJSONArray("plans").objects()
    require(mode != "rest" || plans.isEmpty())
    plans.forEach { plan ->
        require(plan.getLong("id") > 0 && plan.getString("title").isNotBlank())
        val items = plan.getJSONArray("items").objects()
        require(items.isNotEmpty())
        items.forEach { item ->
            require(item.getLong("exercise_id") > 0 && item.getInt("sets") in 1..50 && item.getInt("reps") in 1..200)
            item.getString("exercise")
        }
    }
    return DayPlan(mode, plans, optJSONArray("recent_sets")?.objects().orEmpty(), saved)
}

internal fun Context.cachedDayPlan(request: DayPlanRequest): DayPlan? = synchronized(dayPlanLock) {
    if (!request.current(this)) return@synchronized null
    runCatching { savedDayPlan(request.owner, request.day)?.dayPlan(request.day, saved = true) }.getOrNull()
}

private fun FeatureApi.legacyDayPlan(day: LocalDate, language: String): JSONObject {
    val today = obj("/api/me/today?day=$day&language=$language")
    require(today.getString("day") == day.toString())
    val mode = dayMode(today)
    val plans = if (mode == "rest") emptyList() else array("/api/plans").mapNotNull { plan ->
        val items = planDays(plan, weekStart(day), day, mode).filter { it.first == day }.map { it.second }
        items.takeIf { it.isNotEmpty() }?.let {
            JSONObject().put("id", plan.getLong("id")).put("title", plan.getString("title"))
                .put("notes", plan.optString("notes")).put("items", JSONArray(it))
        }
    }
    val logs = if (plans.isEmpty()) emptyList() else optionalPlanRead {
        array("/api/set-logs?to=$day&limit=500")
    }.orEmpty()
    val exercises = plans.flatMap { it.getJSONArray("items").objects() }.map { it.getLong("exercise_id") }.toSet()
    val fields = listOf("id", "day", "exercise_id", "workout_id", "set_no", "reps", "load_kg")
    val recent = logs.filter { it.optLong("exercise_id") in exercises }.map { row ->
        JSONObject().apply { fields.forEach { field -> put(field, row.opt(field) ?: JSONObject.NULL) } }
    }
    return JSONObject().put("day", day.toString()).put("mode", mode ?: JSONObject.NULL)
        .put("plans", JSONArray(plans)).put("recent_sets", JSONArray(recent))
}

/** An optional read may fail offline while the prescription remains usable. */
internal fun <T> optionalPlanRead(load: () -> T): T? = try {
    load()
} catch (error: IOException) {
    if (error is AppError || (error is ApiError && error.status in listOf(401, 403))) throw error
    null
} catch (_: org.json.JSONException) {
    null
} catch (_: IllegalArgumentException) {
    null
}

internal fun Context.loadDayPlan(request: DayPlanRequest, language: String): DayPlan {
    val (owner, day) = request.owner to request.day
    val api = FeatureApi(owner.server, owner.token)
    return try {
        val body = try {
            api.obj("/api/me/day-plan?day=$day&include_recent=true", readTimeoutMs = 8_000)
        } catch (error: ApiError) {
            if (error.status != 404 && error.status != 405) throw error
            api.legacyDayPlan(day, language)
        }
        val plan = body.dayPlan(day)
        synchronized(dayPlanLock) {
            if (request.acceptForCache(this)) {
                if (plan.mode != "lighter") clearWorkoutChoice(owner, day)
                dayPlanPrefs().edit().putString("server", owner.server).putLong("user", owner.id)
                    .putString("body", body.toString()).putLong("at", System.currentTimeMillis()).apply()
            }
        }
        plan
    } catch (error: IOException) {
        if (error is ApiError || error is AppError) throw error
        cachedDayPlan(request) ?: throw error
    }
}

internal fun MainActivity.prefetchDayPlan(cards: android.view.View, owner: TodayAccount, day: LocalDate, fresh: JSONObject) {
    val plan = fresh.optJSONObject("plan") ?: return
    if (dayMode(fresh) != "rest" && (plan.optJSONArray("items")?.length() ?: 0) == 0) return
    val request = DayPlanRequest(owner, day)
    val language = todayLanguage()
    later(cards, {
        val missing = synchronized(dayPlanLock) {
            request.current(this) && (savedDayPlan(owner, day) == null ||
                System.currentTimeMillis() - dayPlanPrefs().getLong("at", 0) > 5 * 60_000)
        }
        if (missing) loadDayPlan(request, language) else null
    }) { }
}
