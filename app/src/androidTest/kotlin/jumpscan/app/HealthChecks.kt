package jumpscan.app

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import android.graphics.Bitmap
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.ScrollView
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.health.connect.client.units.Mass
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

/** Fake Health Connect data written by the test APK (debug builds hold the write permissions; release reads only). */
private class HealthFixture(private val test: Instrumentation) {
    val context = test.targetContext
    val zone: ZoneId = ZoneId.systemDefault()
    val now: Instant = Instant.now()
    private val today = LocalDate.now(zone).atStartOfDay(zone).toInstant()
    // Wake at 06:55 today, or just before now early in the morning, so the sleep always ends today.
    val wake: Instant = ZonedDateTime.of(LocalDate.now(zone), java.time.LocalTime.of(6, 55), zone).toInstant()
        .let { if (it.isBefore(now.minus(Duration.ofMinutes(30)))) it else now.minus(Duration.ofMinutes(5)) }
        .let { if (it.isBefore(today)) minOf(today.plusSeconds(30), now) else it }  // a run just after midnight
    val bed: Instant = wake.minus(Duration.ofMinutes(495))
    val workoutStart: Instant = now.minus(Duration.ofMinutes(60))
    private val client = HealthConnectClient.getOrCreate(context)
    private val types = healthTypes.map { it.first }
    private val writes = types.map { HealthPermission.getWritePermission(it) }

    /** On API 35, select Talos in Health Connect > Manage data > Data sources and priority > Activity.
     * Raw pm grants alone do not add a writer to step totals. Revoke read permissions before the run. */
    fun grant() = (HEALTH_READ + writes).forEach {
        val result = test.uiAutomation.executeShellCommand("pm grant ${context.packageName} $it")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(result).use { stream -> stream.readBytes() }
    }

    fun insert(resting: Boolean) = runBlocking {
        val offset = zone.rules.getOffset(now)
        // Night heart rate once a minute two hours after bedtime: the lowest 5-minute mean is 49.6, so the estimate is 50.
        val night = bed.plus(Duration.ofHours(2))
        val rates = listOf(60, 58, 50, 48, 49, 50, 51, 57, 59, 60)
        val records = mutableListOf<Record>(
            SleepSessionRecord(bed, offset, wake, offset, Metadata.manualEntry()),
            HeartRateRecord(night, offset, night.plus(Duration.ofMinutes(10)), offset,
                rates.mapIndexed { i, bpm -> HeartRateRecord.Sample(night.plus(Duration.ofMinutes(i.toLong())), bpm.toLong()) }, Metadata.manualEntry()),
            HeartRateVariabilityRmssdRecord(wake.minus(Duration.ofMinutes(10)), offset, 68.24, Metadata.manualEntry()),
            WeightRecord(now.minus(Duration.ofDays(1)), offset, Mass.kilograms(70.0), Metadata.manualEntry()),
            WeightRecord(now, offset, Mass.kilograms(64.3), Metadata.manualEntry()),
            StepsRecord(maxOf(today, now.minus(Duration.ofMinutes(30))), offset, now.minus(Duration.ofSeconds(5)), offset, 4412, Metadata.manualEntry()),
            ExerciseSessionRecord(workoutStart, offset, workoutStart.plus(Duration.ofMinutes(42)), offset, Metadata.manualEntry(),
                ExerciseSessionRecord.EXERCISE_TYPE_RUNNING))
        if (resting) records += RestingHeartRateRecord(wake, offset, 53, Metadata.manualEntry())
        client.insertRecords(records)
    }

    /** Deletes only the records this app wrote. */
    fun clear() = runBlocking {
        types.forEach { client.deleteRecords(it, TimeRangeFilter.between(now.minus(Duration.ofDays(3)), now.plus(Duration.ofDays(1)))) }
    }

    fun clock(at: Instant): String = at.atZone(zone).format(DateTimeFormatter.ofPattern("HH:mm"))
}

private fun <T : View> views(view: View, type: Class<T>): List<T> = when {
    type.isInstance(view) -> listOf(type.cast(view)!!)
    view is ViewGroup -> (0 until view.childCount).flatMap { views(view.getChildAt(it), type) }
    else -> emptyList()
}

private fun Instrumentation.waitFor(what: String, condition: () -> Boolean) {
    val end = SystemClock.uptimeMillis() + 15000
    var met = false
    while (!met && SystemClock.uptimeMillis() < end) { runOnMainSync { met = condition() }; if (!met) SystemClock.sleep(150) }
    check(met) { "timed out waiting for $what" }
}

private fun Instrumentation.click(host: MainActivity, label: String) = runOnMainSync {
    views(host.page, Button::class.java).first { it.text.toString() == label }.performClick()
}

/** SPEC 10.5: availability, denied access, the mapping of fake records into the check-in, weigh-in and Today. */
internal fun healthChecks(test: Instrumentation) {
    // Mapping and bounds without Health Connect.
    val sofia = ZoneId.of("Europe/Sofia")
    val bed = ZonedDateTime.of(2026, 11, 23, 22, 40, 0, 0, sofia).toInstant()
    val wake = ZonedDateTime.of(2026, 11, 24, 6, 55, 0, 0, sofia).toInstant()
    healthCheckin(52, 47, 68.24, bed to wake, sofia).let {
        check(it.restingHr == 52 && !it.estimated && it.hrv == 68.2 && it.bedtime == "22:40" && it.wakeTime == "06:55" && it.skipped.isEmpty())
    }
    healthCheckin(null, 47, null, null, sofia).let { check(it.restingHr == 47 && it.estimated && it.hrv == null && it.bedtime == null) }
    healthCheckin(160, null, 320.0, null, sofia).let {
        check(it.restingHr == null && it.hrv == null && it.skipped == listOf("resting_hr" to "160", "hrv_rmssd" to "320.0")) { "${it.skipped}" }
    }
    val run = HealthSession(wake, 42, ExerciseSessionRecord.EXERCISE_TYPE_RUNNING, null, "x")
    check(unknownSessions(listOf(run), listOf(wake.plusSeconds(299))).isEmpty())
    check(unknownSessions(listOf(run), listOf(wake.plusSeconds(360), wake.minusSeconds(400))) == listOf(run))

    val context = test.targetContext
    check(context.healthStatus() == HealthConnectClient.SDK_AVAILABLE) { "Health Connect status ${context.healthStatus()} on the API 34 emulator" }
    val fixture = HealthFixture(test)
    val account = context.getSharedPreferences("account", 0)
    val today = context.getSharedPreferences("today", 0)
    val health = context.getSharedPreferences("health", 0)
    account.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "fixture")
        .putString("name", "Ana Test").putLong("user_id", 7).commit()
    today.edit().clear().commit(); health.edit().clear().commit()
    check(context.linkHealth(checkNotNull(context.todayAccount())))
    var host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
    try {
        // Denied or revoked (the run script revokes before the checks): nothing is read, the Profile row offers to
        // connect, and a refused request reports no access.
        val reader = HealthReader(context)
        check(reader.granted().none { it in HEALTH_READ }) { "Health Connect access must be revoked before the checks" }
        reader.checkin(reader.granted()).let { check(it.restingHr == null && it.hrv == null && it.bedtime == null) }
        check(reader.steps(emptySet()) == null && reader.sessions(emptySet()).isEmpty() && reader.weight(emptySet()) == null)
        test.runOnMainSync { host.profile() }
        test.waitFor("profile row") { texts(host.page).contains(host.getString(R.string.hc_allowed_none)) }
        check(texts(host.page).contains(host.getString(R.string.hc_state_connect)))
        var refused: Set<String>? = null
        test.runOnMainSync { host.healthResult = { refused = it }; host.healthPermissionResult(Activity.RESULT_CANCELED, null) }
        check(refused == emptySet<String>() && host.healthResult == null)

        // Granted, with fake records and no resting value: the estimate from night heart rate fills the field.
        fixture.grant()
        fixture.clear()
        fixture.insert(resting = false)
        val granted = reader.granted()
        check(granted.containsAll(HEALTH_READ)) { "granted $granted" }
        reader.checkin(granted).let {
            check(it.restingHr == 50 && it.estimated && it.hrv == 68.2 && it.bedtime == fixture.clock(fixture.bed) &&
                it.wakeTime == fixture.clock(fixture.wake)) { "estimate ${it.restingHr} ${it.hrv} ${it.bedtime} ${it.wakeTime}" }
        }
        val weight = reader.weight(granted)
        check(weight == 64.3) { "Expected today’s weight of 64.3 kg, got $weight" }
        val stepCount = reader.steps(granted)
        check(stepCount == 4412L) { "Expected 4412 steps, got $stepCount" }
        val sessions = reader.sessions(granted)
        check(sessions.size == 1 && sessions[0].minutes == 42 && sessions[0].type == ExerciseSessionRecord.EXERCISE_TYPE_RUNNING) { "sessions $sessions" }

        // The check-in form: tap Fill, the fields carry the values and the source label.
        test.runOnMainSync { host.checkin() }
        check(test.screenOf(host, "checkin") == "checkin")
        val morningFields = listOf(R.string.rd_resting_hr_field, R.string.rd_hrv_field, R.string.rd_bedtime_field, R.string.rd_wake_field)
        var inputs = emptyList<EditText>()
        test.runOnMainSync {
            val captions = views(host.page, android.widget.TextView::class.java)
            inputs = morningFields.map { label ->
                val caption = captions.single { it.text == host.getString(label) && it.labelFor != View.NO_ID }
                checkNotNull(host.page.findViewById<EditText>(caption.labelFor))
            }
        }
        test.click(host, host.getString(R.string.hc_fill))
        test.waitFor("check-in prefill") { inputs.first().text.isNotEmpty() }
        test.runOnMainSync {
            val fields = inputs.map { it.text.toString() }
            check(fields == listOf("50", host.short(68.2), fixture.clock(fixture.bed), fixture.clock(fixture.wake))) { "fields $fields" }
            val shown = texts(host.page)
            for (label in listOf(host.getString(R.string.hc_resting_estimated), host.getString(R.string.rd_hrv_field),
                    host.getString(R.string.rd_bedtime_field), host.getString(R.string.rd_wake_field)))
                check(host.getString(R.string.hc_source, label) in shown) { "no source on $label in $shown" }
            // Editing a value removes its source label.
            inputs[1].setText("70")
            check(host.getString(R.string.rd_hrv_field) in texts(host.page))
        }

        // A shared resting value wins over the estimate.
        runBlocking { HealthConnectClient.getOrCreate(context).insertRecords(listOf(RestingHeartRateRecord(fixture.wake,
            fixture.zone.rules.getOffset(fixture.wake), 53, Metadata.manualEntry()))) }
        reader.checkin(granted).let { check(it.restingHr == 53 && !it.estimated) }

        // A historical weigh-in stays manual even when today has a provider reading.
        lateinit var kg: EditText
        val formDay = todayLocal()
        val previousDay = LocalDate.parse(formDay).minusDays(1).toString()
        test.runOnMainSync {
            host.layout(host.getString(R.string.tool_weight), "weigh_check")
            kg = host.decimalField(R.string.nutr_weight_kg, "62")
            host.healthWeightButton(kg, previousDay)
            check(host.getString(R.string.hc_fill) !in texts(host.page) && kg.text.toString() == "62")

            host.healthWeightButton(kg, formDay)
            val owner = checkNotNull(host.todayAccount())
            host.showHealthWeight(kg, previousDay, owner, 69.5)
            check(kg.text.toString() == "62")
            withTestPreferences(account, health) {
                account.edit().putLong("user_id", owner.id + 1).commit()
                check(host.linkHealth(checkNotNull(host.todayAccount())))
                host.showHealthWeight(kg, formDay, owner, 69.5)
                check(kg.text.toString() == "62")
            }
        }
        test.click(host, host.getString(R.string.hc_fill))
        test.waitFor("weight prefill") { kg.text.toString() == host.short(64.3) }
        test.runOnMainSync { check(host.getString(R.string.hc_source, host.getString(R.string.nutr_weight_kg)) in texts(host.page)) }

        // Today: steps in their own tile (SPEC 10.9) and the run offered as a session; turning it down keeps it away.
        context.saveToday(todayFixture())
        test.runOnMainSync { host.finish() }
        host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        check(test.screenOf(host, "home") == "home")
        val offer = host.getString(R.string.hc_session_offer, context.applicationInfo.loadLabel(context.packageManager),
            host.getString(R.string.hc_run), 42)
        val steps = String.format(host.locale, "%,d", 4412)
        test.waitFor("Today suggestion and steps") { texts(host.page).let { offer in it && steps in it } }
        test.runOnMainSync {
            val tile = host.page.findViewWithTag<View>("card-steps")
            check(tile != null && steps in texts(tile)) { "steps tile missing" }
        }
        test.click(host, host.getString(R.string.hc_session_dismiss))
        check(context.handledSessions().any { Duration.between(it, fixture.workoutStart).abs().seconds < 1 })
        test.runOnMainSync { host.home() }
        test.waitFor("steps after reload") { steps in texts(host.page) }
        SystemClock.sleep(1000)
        test.runOnMainSync { check(offer !in texts(host.page)) { "dismissed session offered again" } }
    } finally {
        test.runOnMainSync { host.finish() }
        fixture.clear()
        account.edit().clear().commit(); today.edit().clear().commit(); health.edit().clear().commit()
    }
}

/** Local account and date regression checks, including the Today row shown for an actual read result. */
internal fun healthScopeCheck(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val health = context.getSharedPreferences("health", 0)
    check(listOf("token", "user_id", "server").none(account::contains) && health.all.isEmpty()) { "Use a clean test profile" }
    val host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
    try {
        test.runOnMainSync {
            val today = LocalDate.now()
            val session = Instant.ofEpochSecond(1_700_000_000L)
            val server = "http://127.0.0.1:9"
            fun signIn(id: Long, address: String = server): TodayAccount {
                account.edit().putString("server", address).putLong("user_id", id).putString("token", "test-token").apply()
                return checkNotNull(context.todayAccount())
            }
            val first = signIn(41)
            health.edit().putString("handled", session.epochSecond.toString()).apply()
            check(context.handledSessions().isEmpty())
            context.handleSession(session)
            host.home()
            var cards = checkNotNull(host.page.findViewWithTag<LinearLayout>("today-cards"))
            check(host.applyHealthSteps(cards, first, today, 4412L))
            val tile = checkNotNull(cards.findViewWithTag<View>("card-steps"))
            check(tile.contentDescription?.contains(String.format(host.locale, "%,d", 4412)) == true)
            val refused = HealthReader(context).steps(emptySet())
            check(refused == null && host.applyHealthSteps(cards, first, today, refused))
            check(cards.findViewWithTag<View>("card-steps") == null)

            val second = signIn(42)
            host.home()
            cards = checkNotNull(host.page.findViewWithTag<LinearLayout>("today-cards"))
            check(context.handledSessions().isEmpty() && cards.findViewWithTag<View>("card-steps") == null)
            check(!host.applyHealthSteps(cards, first, today, 9900L))
            check(!host.applyHealthSteps(cards, second, today.minusDays(1), 4412L))
            check(cards.findViewWithTag<View>("card-steps") == null)
            check(host.applyHealthSteps(cards, second, today, 0L))
            check(cards.findViewWithTag<View>("card-steps") != null)
            host.clearHealthToday(cards)
            check(cards.findViewWithTag<View>("card-steps") == null)
            signIn(41, "http://127.0.0.1:10")
            check(context.handledSessions().isEmpty())
            signIn(41)
            check(context.handledSessions() == listOf(session))

            // Health records belong to one confirmed (server, athlete) at a time.
            val owner = signIn(41)
            check(!context.healthLinked(owner))
            check(context.linkHealth(owner) && context.healthLinked(owner))
            val other = signIn(42)
            check(!context.healthLinked(other) && !context.healthLinked(owner) && !context.linkHealth(owner))
            check(!context.healthLinked(signIn(41, "http://127.0.0.1:10")))
            check(context.healthLinked(signIn(41)))
            check(context.linkHealth(signIn(42)) && context.healthLinked())
            check(!context.healthLinked(signIn(41))) { "a replaced link came back" }
            check(!context.linkHealth(signIn(0)) && !context.healthLinked())
            val previous = signIn(42)
            account.edit().putString("token", "next-token").apply()
            check(!context.healthLinked(previous) && !context.linkHealth(previous) && context.healthLinked())
            context.unlinkHealth()
            check(!context.healthLinked())
            account.edit().remove("token").apply()
            check(context.todayAccount() == null && !context.healthLinked())
        }
        test.runOnMainSync {
            account.edit().putString("token", "profile-fixture").putLong("user_id", 41).commit()
            host.profile()
            check(checkNotNull(host.page.findViewWithTag<View>("profile-current-server")).performClick())
        }
        fun tapDialog(label: Int) {
            val name = host.getString(label)
            val deadline = SystemClock.uptimeMillis() + 4000
            while (SystemClock.uptimeMillis() < deadline) {
                val control = test.uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(name)
                    ?.firstOrNull { it.isClickable && it.text?.toString()?.equals(name, ignoreCase = true) == true }
                if (control?.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK) == true) return
                SystemClock.sleep(80)
            }
            error("Missing server dialog action $name")
        }
        check(context.todayAccount()?.token == "profile-fixture")
        tapDialog(R.string.profile_switch_server)
        tapDialog(R.string.cancel)
        check(context.todayAccount()?.token == "profile-fixture" && test.screenOf(host, "profile") == "profile")
        test.runOnMainSync { host.checkin() }
        check(test.screenOf(host, "checkin") == "checkin")
        test.waitForIdleSync()
        test.runOnMainSync {
            val question = host.getString(R.string.checkin_rpe)
            val effort = views(host.page, RadioButton::class.java).filter { it.contentDescription?.startsWith("$question: ") == true }
            val clear = views(host.page, Button::class.java).single { it.text == host.getString(R.string.scale_clear_effort) }
            check(effort.map { it.text.toString() } == (0..10).map(Int::toString))
            check(effort.map { it.parent }.toSet().size > 1 || host.resources.configuration.screenWidthDp >= 625)
            check(effort.all { it.width >= host.dp(48) && it.height >= host.dp(48) }) {
                "Effort target sizes: ${effort.map { it.width to it.height }}"
            }
            check(effort.all { it.createAccessibilityNodeInfo().isCheckable } && !clear.isEnabled)
            check(effort.first().performClick() && effort.first().createAccessibilityNodeInfo().isChecked)
            check(effort.last().performClick())
            check(effort.count { it.isChecked } == 1 && effort.last().isChecked)
            check(clear.isEnabled && clear.performClick())
            check(effort.none { it.isChecked } && !clear.isEnabled)
        }
    } finally {
        test.runOnMainSync {
            account.edit().remove("server").remove("user_id").remove("token").apply()
            health.edit().clear().apply()
            host.finish()
        }
    }
}

/** Health Connect screens against a seeded server, saved as files/health-<language>-<name>.png. */
internal class HealthStudio(private val test: Instrumentation, private val server: String) {
    fun screens() {
        val context = test.targetContext
        val fixture = HealthFixture(test)
        fixture.grant()
        fixture.clear()
        fixture.insert(resting = false)
        val login = JSONObject(api(server, "/api/auth/login", "POST", body = JSONObject().put("email", "athlete1@demo.test").put("password", "demo1234")))
        val user = login.getJSONObject("user")
        context.getSharedPreferences("account", 0).edit().clear().putString("server", server).putString("token", login.getString("token"))
            .putString("name", user.getString("name")).putLong("user_id", user.getLong("id")).commit()
        context.getSharedPreferences("today", 0).edit().clear().commit()
        context.getSharedPreferences("health", 0).edit().clear().commit()
        check(context.linkHealth(checkNotNull(context.todayAccount())))
        val host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val language = host.resources.configuration.locales[0].language
        fun shot(name: String) {
            SystemClock.sleep(900)
            test.requireAppWindow(name)
            val bitmap = checkNotNull(test.uiAutomation.takeScreenshot())
            File(context.filesDir, "health-$language-$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
        }
        fun scrollTo(view: View) = test.runOnMainSync {
            var top = 0; var at: View = view
            while (at !== host.page) { top += at.top; at = at.parent as View }
            (host.page.parent as ScrollView).scrollTo(0, (top - host.dp(24)).coerceAtLeast(0))
        }
        try {
            check(test.screenOf(host, "home") == "home")
            val offer = host.getString(R.string.hc_session_offer, context.applicationInfo.loadLabel(context.packageManager),
            host.getString(R.string.hc_run), 42)
            test.waitFor("Today suggestion") { offer in texts(host.page) && context.cachedToday() != null }
            shot("today")
            test.runOnMainSync { host.profile() }
            test.waitFor("profile row") { texts(host.page).any { it.startsWith(host.getString(R.string.hc_allowed, "").dropLast(1)) } }
            lateinit var row: View
            test.runOnMainSync { row = views(host.page, android.widget.TextView::class.java).first { it.text.toString() == host.getString(R.string.hc_title) } }
            scrollTo(row); shot("profile")
            test.runOnMainSync { host.checkin() }
            check(test.screenOf(host, "checkin") == "checkin")
            test.click(host, host.getString(R.string.hc_fill))
            test.waitFor("check-in prefill") { texts(host.page).contains(host.getString(R.string.hc_source, host.getString(R.string.hc_resting_estimated))) }
            lateinit var morning: View
            test.runOnMainSync { morning = views(host.page, android.widget.TextView::class.java).first { it.text.toString() == host.getString(R.string.rd_morning) } }
            scrollTo(morning); shot("checkin")
            test.runOnMainSync { host.sessionsScreen(todayLocal(), minutes = "42", healthStart = fixture.workoutStart) }
            check(test.screenOf(host, "sessions") == "sessions")
            lateinit var add: View
            test.runOnMainSync { add = views(host.page, android.widget.TextView::class.java).first { it.text.toString() == host.getString(R.string.hc_session_note) } }
            scrollTo(add.parent as View); shot("session")
        } finally {
            test.runOnMainSync { host.finish() }
            fixture.clear()
            context.getSharedPreferences("health", 0).edit().clear().commit()
        }
    }
}
