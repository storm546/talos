package jumpscan.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.ViewGroup
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import jumpscan.core.NightHeartRate
import kotlinx.coroutines.runBlocking
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.reflect.KClass

// Health Connect (SPEC 10.5). What is read stays on the phone until the person saves a check-in, weigh-in or training
// session through the normal routes; steps are never uploaded. The only write is an exercise session the person
// finished in Talos and chose to copy, so other health apps count it too.

internal const val HEALTH_REQUEST = 60
internal const val HEALTH_PROVIDER = "com.google.android.apps.healthdata"
internal const val SAMSUNG_HEALTH = "com.sec.android.app.shealth"
internal const val MI_FITNESS = "com.xiaomi.wearable"

/** Read permission of each record type, with the words the Profile row lists it by. */
internal val healthTypes: List<Pair<KClass<out Record>, Int>> = listOf(RestingHeartRateRecord::class to R.string.hc_p_resting,
    HeartRateRecord::class to R.string.hc_p_heart, HeartRateVariabilityRmssdRecord::class to R.string.hc_p_hrv,
    SleepSessionRecord::class to R.string.hc_p_sleep, StepsRecord::class to R.string.hc_p_steps,
    WeightRecord::class to R.string.hc_p_weight, ExerciseSessionRecord::class to R.string.hc_p_exercise)
internal val HEALTH_READ: Set<String> = healthTypes.map { HealthPermission.getReadPermission(it.first) }.toSet()
internal val HEALTH_WRITE_EXERCISE: String = HealthPermission.getWritePermission(ExerciseSessionRecord::class)
internal const val YOGA_SESSION = ExerciseSessionRecord.EXERCISE_TYPE_YOGA

/** Copies one finished session; false when Health Connect refused it. */
internal fun Context.writeExerciseSession(start: Instant, end: Instant, title: String, type: Int): Boolean = runCatching {
    val rules = ZoneId.systemDefault().rules
    runBlocking {
        HealthConnectClient.getOrCreate(this@writeExerciseSession).insertRecords(listOf(ExerciseSessionRecord(
            start, rules.getOffset(start), end, rules.getOffset(end), Metadata.activelyRecorded(Device(type = Device.TYPE_PHONE)),
            type, title)))
    }
}.isSuccess

/** True when Talos runs in a work profile, Secure Folder or private space, where Health Connect cannot be used. */
internal fun Context.inHealthProfile() = android.os.Build.VERSION.SDK_INT >= 34 &&
    runCatching { getSystemService(android.os.UserManager::class.java).isProfile }.getOrDefault(false)

internal fun Context.healthStatus() = HealthConnectClient.getSdkStatus(this, HEALTH_PROVIDER)

/** Check-in values from Health Connect, already inside the server's bounds (server/main.py Checkin). */
internal data class HealthObservation(val publisher: String, val at: Instant)

internal class HealthCheckin(val restingHr: Int?, val estimated: Boolean, val hrv: Double?, val bedtime: String?,
                             val wakeTime: String?, val skipped: List<Pair<String, String>>,
                             val sources: List<Pair<Int, HealthObservation>>)

/** A value outside the server's bounds is skipped with a note, never clamped. */
internal fun healthCheckin(resting: Long?, estimate: Int?, rmssd: Double?, sleep: Pair<Instant, Instant>?, zone: ZoneId,
                           sources: List<Pair<Int, HealthObservation>> = emptyList()): HealthCheckin {
    val skipped = mutableListOf<Pair<String, String>>()
    val hr = resting?.toInt() ?: estimate
    val hrv = rmssd?.let { Math.round(it * 10) / 10.0 }
    if (hr != null && hr !in 25..150) skipped += "resting_hr" to "$hr"
    if (hrv != null && !(hrv > 0 && hrv <= 300)) skipped += "hrv_rmssd" to "$hrv"
    val clock = DateTimeFormatter.ofPattern("HH:mm")
    return HealthCheckin(hr?.takeIf { it in 25..150 }, resting == null && hr != null, hrv?.takeIf { it > 0 && it <= 300 },
        sleep?.first?.atZone(zone)?.format(clock), sleep?.second?.atZone(zone)?.format(clock), skipped, sources)
}

internal class HealthSession(val start: Instant, val minutes: Int, val type: Int, val title: String?, val origin: String)

/** Sessions whose start is not within 5 minutes of a start Talos already knows. */
internal fun unknownSessions(sessions: List<HealthSession>, known: List<Instant>) =
    sessions.filter { session -> known.none { Duration.between(it, session.start).abs().seconds <= 300 } }

internal class HealthReader(context: Context, private val zone: ZoneId = ZoneId.systemDefault(),
                            publisher: String? = null) {
    private val own = context.packageName
    private val origins = publisher?.let { setOf(DataOrigin(it)) }.orEmpty()
    private val client by lazy { HealthConnectClient.getOrCreate(context) }
    private fun startOf(day: LocalDate) = day.atStartOfDay(zone).toInstant()

    fun granted(): Set<String> = runBlocking { client.permissionController.getGrantedPermissions() }

    private fun <T : Record> read(type: KClass<T>, granted: Set<String>, from: Instant, to: Instant): List<T> {
        if (HealthPermission.getReadPermission(type) !in granted) return emptyList()
        return runBlocking {
            val all = mutableListOf<T>()
            var token: String? = null
            do {
                // Health Connect returns at most `pageSize` records per call (default 1000); follow the page
                // token so a long history (a night's heart-rate samples, months of sessions) is not cut off.
                val page = client.readRecords(ReadRecordsRequest(
                    type, TimeRangeFilter.between(from, to),
                    dataOriginFilter = origins, ascendingOrder = false, pageSize = 1000, pageToken = token))
                all.addAll(page.records)
                token = page.pageToken
            } while (!token.isNullOrEmpty())
            all
        }
    }

    /** Resting HR (latest in 24 h, else the night estimate), HRV (latest night or morning value in 24 h), longest sleep ending today. */
    fun checkin(granted: Set<String>, now: Instant = Instant.now()): HealthCheckin {
        val today = startOf(now.atZone(zone).toLocalDate())
        val sleep = read(SleepSessionRecord::class, granted, today.minus(Duration.ofDays(1)), now)
            .filter { it.endTime >= today && it.endTime <= now }.maxByOrNull { Duration.between(it.startTime, it.endTime) }
        val resting = read(RestingHeartRateRecord::class, granted, now.minus(Duration.ofHours(24)), now).maxByOrNull { it.time }
        val estimate = if (resting != null || sleep == null) null else {
            val samples = read(HeartRateRecord::class, granted, sleep.startTime, sleep.endTime)
                .groupBy { it.metadata.dataOrigin.packageName }.mapValues { (_, records) ->
                    records.flatMap { it.samples }.filter { it.time >= sleep.startTime && it.time < sleep.endTime }
                        .map { it.time.toEpochMilli() to it.beatsPerMinute.toDouble() }
                }
            NightHeartRate.fromPublisher(samples, sleep.metadata.dataOrigin.packageName)
        }
        val hrv = read(HeartRateVariabilityRmssdRecord::class, granted, now.minus(Duration.ofHours(24)), now)
            .filter { it.time.atZone(zone).hour !in 12..19 }.maxByOrNull { it.time }
        val sources = buildList {
            val pulse = resting?.let { HealthObservation(it.metadata.dataOrigin.packageName, it.time) }
                ?: estimate?.let { HealthObservation(it.second, checkNotNull(sleep).endTime) }
            if (pulse != null) add(R.string.hc_p_resting to pulse)
            if (hrv != null) add(R.string.hc_p_hrv to HealthObservation(hrv.metadata.dataOrigin.packageName, hrv.time))
            if (sleep != null) add(R.string.hc_p_sleep to HealthObservation(sleep.metadata.dataOrigin.packageName, sleep.endTime))
        }
        return healthCheckin(resting?.beatsPerMinute, estimate?.first, hrv?.heartRateVariabilityMillis,
            sleep?.let { it.startTime to it.endTime }, zone, sources)
    }

    /** Today's latest weight in kg, rounded to 0.1. An older reading would be saved as today's weigh-in. */
    fun weight(granted: Set<String>, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Double? =
        read(WeightRecord::class, granted, now.atZone(zone).toLocalDate().atStartOfDay(zone).toInstant(), now).maxByOrNull { it.time }
            ?.let { Math.round(it.weight.inKilograms * 10) / 10.0 }

    /** Today's steps; the aggregate removes duplicates between apps. */
    fun steps(granted: Set<String>, now: Instant = Instant.now()): Long? =
        if (HealthPermission.getReadPermission(StepsRecord::class) !in granted) null
        else runBlocking { client.aggregate(AggregateRequest(setOf(StepsRecord.COUNT_TOTAL),
            TimeRangeFilter.between(startOf(now.atZone(zone).toLocalDate()), now), dataOriginFilter = origins))[StepsRecord.COUNT_TOTAL] }

    /** Exercise sessions of today and yesterday that fit a training session (1 to 600 minutes). */
    fun sessions(granted: Set<String>, now: Instant = Instant.now()): List<HealthSession> =
        read(ExerciseSessionRecord::class, granted, startOf(now.atZone(zone).toLocalDate().minusDays(1)), now)
            .filter { it.metadata.dataOrigin.packageName != own }.map {
            HealthSession(it.startTime, Duration.between(it.startTime, it.endTime).toMinutes().toInt(), it.exerciseType, it.title,
                it.metadata.dataOrigin.packageName)
        }.filter { it.minutes in 1..600 }
}

/** The previous device-wide "handled" list had no owner. Each signed-in athlete starts with a fresh list. */
private fun Context.handledKey() = todayAccount()?.takeIf { it.id > 0 }?.let { "handled:${it.id}:${it.server}" }

internal fun Context.handledSessions(): List<Instant> {
    val key = handledKey() ?: return emptyList()
    return getSharedPreferences("health", Context.MODE_PRIVATE).getString(key, "").orEmpty()
        .split(',').mapNotNull { it.toLongOrNull()?.let(Instant::ofEpochSecond) }
}

internal fun Context.handleSession(start: Instant) {
    val key = handledKey() ?: return
    val kept = (handledSessions() + start).map { it.epochSecond }.distinct().takeLast(50).joinToString(",")
    getSharedPreferences("health", Context.MODE_PRIVATE).edit().putString(key, kept).apply()
}

// Android grants access to the installed app, not to a Talos account. Records are read only for the one
// (server, athlete) this phone has been confirmed to belong to; a new confirmation replaces it.
internal const val HEALTH_OWNER = "owner"
internal val TodayAccount.healthKey get() = "$id:$server"

internal fun Context.healthLinked(owner: TodayAccount? = todayAccount()): Boolean = owner != null && owner.id > 0 &&
    owner == todayAccount() && getSharedPreferences("health", Context.MODE_PRIVATE).getString(HEALTH_OWNER, null) == owner.healthKey

/** False for a guest, an unverified account or a sign-in that is no longer current. */
internal fun Context.linkHealth(owner: TodayAccount): Boolean {
    if (owner.id <= 0 || owner != todayAccount()) return false
    getSharedPreferences("health", Context.MODE_PRIVATE).edit().putString(HEALTH_OWNER, owner.healthKey).apply()
    return true
}

internal fun Context.unlinkHealth() = getSharedPreferences("health", Context.MODE_PRIVATE).edit().remove(HEALTH_OWNER).apply()

/** Runs `then` for the linked account, asking the athlete to confirm the link first when there is none. */
private fun MainActivity.asHealthOwner(then: (TodayAccount) -> Unit) {
    val owner = todayAccount()?.takeIf { it.id > 0 } ?: return snack(getString(R.string.hc_link_sign_in))
    if (healthLinked(owner)) return then(owner)
    bottomSheet(getString(R.string.hc_link_title), footer = { dialog, actions ->
        button(getString(R.string.hc_link_confirm), primary = true, parent = actions) {
            dialog.dismiss()
            if (linkHealth(owner)) then(owner)
        }
        button(getString(R.string.cancel), parent = actions, look = ActionTone.TEXT) { dialog.dismiss() }
    }) { _, panel -> text(getString(R.string.hc_link_message), 16, parent = panel) }
}

internal fun MainActivity.requestHealth(permissions: Set<String> = HEALTH_READ, then: (Set<String>) -> Unit) {
    val owner = healthSourceScope()
    if (!sourceLinked(owner)) return
    healthResult = { if (sourceLinked(owner)) then(it) }
    try { startActivityForResult(PermissionController.createRequestPermissionResultContract().createIntent(this, permissions), HEALTH_REQUEST) }
    catch (_: ActivityNotFoundException) { healthResult = null; snack(getString(R.string.hc_unavailable)) }
}

internal fun MainActivity.healthPermissionResult(resultCode: Int, data: Intent?) {
    val granted = PermissionController.createRequestPermissionResultContract().parseResult(resultCode, data)
    healthResult.also { healthResult = null }?.invoke(granted)
}

/** Profile action: ask for access, or open the Play Store page when Health Connect is missing or outdated (Android 9-13). */
internal fun MainActivity.connectHealth(done: () -> Unit) {
    val scope = healthSourceScope()
    // Without a club account the phone itself is the owner; its sheet links Health Connect and picks a source.
    if (scope != null && todayAccount()?.takeIf { it.id > 0 } == null) return healthSourceSheet(scope)
    if (healthStatus() == HealthConnectClient.SDK_AVAILABLE) return asHealthOwner {
        requestHealth { granted -> snack(getString(if (granted.isEmpty()) R.string.hc_denied else R.string.hc_connected)); done() }
    }
    if (android.os.Build.VERSION.SDK_INT >= 34) {
        // Built into the system here; the Play Store page would only say the app is not compatible.
        return snack(getString(if (inHealthProfile()) R.string.hc_profile else R.string.hc_unavailable))
    }
    val store = Uri.parse("market://details?id=$HEALTH_PROVIDER&url=healthconnect%3A%2F%2Fonboarding")
    try { startActivity(Intent(Intent.ACTION_VIEW, store).setPackage("com.android.vending")) }
    catch (_: ActivityNotFoundException) {
        try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$HEALTH_PROVIDER"))) }
        catch (_: ActivityNotFoundException) { snack(getString(R.string.hc_unavailable)) }
    }
}

/** The Profile row: availability, which data may be read, and the Samsung Health note once connected. */
internal fun MainActivity.healthProfile() {
    eyebrow(getString(R.string.hc_title)).setPadding(0, dp(22), 0, 0)
    val group = settingsGroup()
    val value = statusRow("checkin", getString(R.string.hc_title), group) { connectHealth { profile() } }
    val linked = sourceLinked(healthSourceScope())
    if (linked) {
        divider(group)
        settingRow("signout", getString(R.string.hc_unlink), null, group, subtle = true) {
            unlinkHealth(); healthResult = null; healthSteps = null
            snack(getString(R.string.hc_unlinked)); profile()
        }
    }
    val allowed = text("", 13).apply { tag = "health-allowed" }
    healthSourceControls(page)
    when (healthStatus()) {
        HealthConnectClient.SDK_AVAILABLE -> {
            value.text = getString(R.string.hc_state_connect)
            later(value, { HealthReader(applicationContext).granted() }) { granted ->
                val shown = healthTypes.filter { HealthPermission.getReadPermission(it.first) in granted.orEmpty() }
                if (linked && shown.isNotEmpty()) value.text = getString(R.string.hc_state_connected, shown.size, healthTypes.size)
                allowed.text = if (shown.isEmpty()) getString(R.string.hc_allowed_none)
                    else getString(R.string.hc_allowed, shown.joinToString(", ") { getString(it.second) })
            }
        }
        HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> value.text = getString(R.string.hc_state_update)
        else -> value.text = getString(when {
            inHealthProfile() -> R.string.hc_state_profile
            android.os.Build.VERSION.SDK_INT >= 34 -> R.string.hc_state_unavailable
            else -> R.string.hc_state_missing
        })
    }
    value.visibility = android.view.View.VISIBLE
}

/** Reads in the background for the linked account, after asking once for any access this action still lacks. */
internal fun <T> MainActivity.withHealth(view: android.view.View, types: List<KClass<out Record>>,
                                         read: (HealthReader, Set<String>) -> T, show: (T) -> Unit) = asHealthOwner { owner ->
    val publisher = healthPublisher()
    val reader = HealthReader(applicationContext, publisher = publisher)
    val needed = types.map { HealthPermission.getReadPermission(it) }.toSet()
    fun attempt(mayAsk: Boolean) {
        later(view, { reader.granted() }) { granted ->
            when {
                !healthLinked(owner) || healthPublisher() != publisher -> Unit
                granted == null -> snack(getString(R.string.hc_failed))
                mayAsk && !granted.containsAll(needed) -> requestHealth(needed - granted) { attempt(false) }
                needed.none { it in granted } -> snack(getString(R.string.hc_denied))
                else -> later(view, { if (healthLinked(owner)) read(reader, granted) else null }) { result ->
                    if (healthLinked(owner) && healthPublisher() == publisher) { if (result == null) snack(getString(R.string.hc_failed)) else show(result) }
                }
            }
        }
    }
    attempt(true)
}

/** Fill a field and mark its caption "from Health Connect" until the athlete changes the value. */
internal fun MainActivity.fillFromHealth(field: EditText, value: String, label: String? = null) {
    val parent = field.parent as ViewGroup
    val caption = parent.getChildAt(parent.indexOfChild(field) - 1) as TextView
    val original = (caption.tag as? String) ?: caption.text.toString().also { caption.tag = it }
    field.setText(value)
    caption.text = getString(R.string.hc_source, label ?: original)
    field.addTextChangedListener(object : TextWatcher {
        override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
        override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
        override fun afterTextChanged(s: Editable?) {
            if (s.toString() != value) { caption.text = original; field.removeTextChangedListener(this) }
        }
    })
}

/** The check-in's "Fill from Health Connect" button and its notes (SPEC 10.5). */
internal fun MainActivity.healthCheckinButton(slot: LinearLayout, restingHr: EditText, hrv: EditText, bedtime: EditText, wakeTime: EditText) {
    if (healthStatus() != HealthConnectClient.SDK_AVAILABLE) return
    lateinit var notes: TextView
    button(getString(R.string.hc_fill), parent = slot) {
        withHealth(slot, listOf(RestingHeartRateRecord::class, HeartRateRecord::class, HeartRateVariabilityRmssdRecord::class,
            SleepSessionRecord::class), { reader, granted -> reader.checkin(granted) }) { found ->
            found.restingHr?.let { fillFromHealth(restingHr, "$it", if (found.estimated) getString(R.string.hc_resting_estimated) else null) }
            found.hrv?.let { fillFromHealth(hrv, short(it)) }
            if (found.bedtime != null && found.wakeTime != null) { fillFromHealth(bedtime, found.bedtime); fillFromHealth(wakeTime, found.wakeTime) }
            val labels = mapOf("resting_hr" to R.string.rd_resting_hr_field, "hrv_rmssd" to R.string.rd_hrv_field)
            val sources = found.sources.map { (label, observation) ->
                val publisher = healthPublisherLabel(observation.publisher)
                getString(R.string.hc_observation, getString(label), publisher, localDateTime(observation.at.toString(), locale))
            }
            notes.text = (sources + found.skipped.map { (key, value) -> getString(R.string.hc_skipped, getString(labels.getValue(key)), value) } +
                listOfNotNull(getString(R.string.hc_no_hrv).takeIf { found.hrv == null },
                    getString(R.string.hc_nothing).takeIf { found.restingHr == null && found.hrv == null && found.bedtime == null }))
                .joinToString("\n")
            notes.visibility = if (notes.text.isEmpty()) android.view.View.GONE else android.view.View.VISIBLE
        }
    }
    notes = text("", 13, parent = slot).apply { visibility = android.view.View.GONE }
}

/** The weigh-in's fill button reads only the current local day. Historical entries remain manually editable. */
internal fun MainActivity.healthWeightButton(kg: EditText, day: String) {
    if (day != todayLocal() || healthStatus() != HealthConnectClient.SDK_AVAILABLE) return
    val owner = todayAccount()
    val slot = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    page.addView(slot)
    button(getString(R.string.hc_fill), parent = slot) {
        if (day != todayLocal() || owner != todayAccount()) return@button
        withHealth(slot, listOf(WeightRecord::class), { reader, granted -> reader.weight(granted) ?: Double.NaN }) { found ->
            showHealthWeight(kg, day, owner, found)
        }
    }
}

internal fun MainActivity.showHealthWeight(kg: EditText, day: String, owner: TodayAccount?, found: Double) {
    if (day != todayLocal() || !healthLinked(owner)) return
    when {
        found.isNaN() -> snack(getString(R.string.hc_nothing))
        found !in 20.0..400.0 -> snack(getString(R.string.hc_skipped, getString(R.string.nutr_weight_kg), short(found)))
        else -> fillFromHealth(kg, short(found))
    }
}

internal fun MainActivity.sessionName(session: HealthSession): String = session.title?.takeIf { it.isNotBlank() } ?: getString(when (session.type) {
    ExerciseSessionRecord.EXERCISE_TYPE_RUNNING, ExerciseSessionRecord.EXERCISE_TYPE_RUNNING_TREADMILL -> R.string.hc_run
    ExerciseSessionRecord.EXERCISE_TYPE_WALKING, ExerciseSessionRecord.EXERCISE_TYPE_HIKING -> R.string.hc_walk
    ExerciseSessionRecord.EXERCISE_TYPE_BIKING, ExerciseSessionRecord.EXERCISE_TYPE_BIKING_STATIONARY -> R.string.hc_bike
    ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING, ExerciseSessionRecord.EXERCISE_TYPE_WEIGHTLIFTING -> R.string.hc_strength
    ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_POOL, ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_OPEN_WATER -> R.string.hc_swim
    else -> R.string.hc_workout
})

internal fun MainActivity.clearHealthToday(cards: LinearLayout) {
    page.findViewWithTag<LinearLayout>("health-sessions")?.let { page.removeView(it) }
    if (healthSteps != null) {
        healthSteps = null
        redrawCard(cards, "steps")
    }
}

/** Ignore a late read from a previous account or day. A missing or revoked reading clears the count. */
internal fun MainActivity.applyHealthSteps(cards: LinearLayout, owner: TodayAccount, day: LocalDate, steps: Long?): Boolean {
    if (owner != todayAccount() || day != LocalDate.now()) return false
    if (steps != healthSteps) { healthSteps = steps; redrawCard(cards, "steps") }
    return true
}

/** Today shows the current step count and offers workouts the athlete has not handled yet. */
internal fun MainActivity.healthToday(cards: LinearLayout) {
    clearHealthToday(cards)
    val owner = todayAccount() ?: return
    if (!healthLinked(owner) || healthStatus() != HealthConnectClient.SDK_AVAILABLE) return
    val slot = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; tag = "health-sessions" }
    page.addView(slot, page.indexOfChild(cards)) // above the cards: it asks for a decision
    val publisher = healthPublisher()
    val reader = HealthReader(applicationContext, publisher = publisher); val api = featureApi(); val handled = handledSessions()
    val today = LocalDate.now()
    later(slot, {
        check(healthLinked(owner))
        val granted = reader.granted()
        val sessions = reader.sessions(granted)
        // Workouts logged in Talos count as known; offline, only the phone's own list is used.
        val workouts = if (sessions.isEmpty()) emptyList() else runCatching {
            api.array("/api/workouts?from=${today.minusDays(2)}&to=$today&limit=100")
                .map { java.time.OffsetDateTime.parse(it.getString("started_at")).toInstant() }
        }.getOrDefault(emptyList())
        check(healthLinked(owner)) // the workout request can outlast the link
        reader.steps(granted) to unknownSessions(sessions, handled + workouts)
    }) { found ->
        if (!healthLinked(owner) || healthPublisher() != publisher || !applyHealthSteps(cards, owner, today, found?.first)) return@later
        val sessions = found?.second.orEmpty()
        if (sessions.isEmpty()) return@later
        eyebrow(getString(R.string.hc_title), slot).setPadding(0, dp(18), 0, 0)
        sessions.sortedByDescending { it.start }.take(3).forEach { session ->
            val source = healthPublisherLabel(session.origin)
            val panel = card(slot)
            text(getString(R.string.hc_session_offer, source, sessionName(session), session.minutes), 16, getColor(R.color.ink), panel)
            text(localDateTime(session.start.toString(), locale), 13, parent = panel)
            val strip = row(panel)
            button(getString(R.string.hc_session_add), parent = strip, look = ActionTone.TONAL) {
                sessionsScreen(session.start.atZone(java.time.ZoneId.systemDefault()).toLocalDate().toString(),
                    minutes = "${session.minutes}", healthStart = session.start)
            }.layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply { topMargin = dp(10) }
            button(getString(R.string.hc_session_dismiss), parent = strip, look = ActionTone.TEXT) {
                handleSession(session.start); slot.removeView(panel)
            }.layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply { topMargin = dp(10); marginStart = dp(8) }
        }
    }
}

/** Shown by Health Connect before access is asked for, and from the Android 14 permission usage screen. */
class HealthRationaleActivity : Activity() {
    override fun attachBaseContext(base: Context) = super.attachBaseContext(base.instrumentTheme())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pad = (20 * resources.displayMetrics.density).toInt()
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(pad, pad * 2, pad, pad) }
        column.addView(TextView(this).apply {
            text = getString(R.string.hc_privacy_title); textSize = 24f; setTextColor(getColor(R.color.ink)); instrumentType(display = true)
            if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        })
        column.addView(TextView(this).apply {
            text = getString(R.string.hc_privacy_text); textSize = 16f; setTextColor(getColor(R.color.ink)); setPadding(0, pad, 0, pad)
            setLineSpacing(0f, 1.2f)
        })
        column.addView(android.widget.Button(this).apply {
            text = getString(R.string.hc_close); minHeight = pad * 2 + pad / 2; setOnClickListener { finish() }
        })
        setContentView(ScrollView(this).apply { setBackgroundColor(getColor(R.color.paper)); addView(column) })
    }
}
