package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.ParcelFileDescriptor
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.metadata.Metadata
import kotlinx.coroutines.runBlocking
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

private fun checkHuaweiDayMinutes() {
    val zone = ZoneId.of("Europe/Sofia")
    for (day in listOf(LocalDate.of(2026, 3, 29), LocalDate.of(2026, 10, 25))) {
        fun session(date: LocalDate, hour: Int, minute: Int, seconds: Long) =
            HuaweiSession(date.atTime(hour, minute).atZone(zone).toInstant(), seconds * 1_000, 5)
        val overnight = session(day.minusDays(1), 23, 50, 30 * 60L)
        val late = session(day, 23, 40, 45 * 60L)
        check(huaweiActivityMinutes(listOf(overnight), day, zone) == 20L)
        check(huaweiActivityMinutes(listOf(late), day, zone) == 20L)
        check(huaweiActivityMinutes(listOf(late), day.plusDays(1), zone) == 25L)
        val short = listOf(session(day, 10, 0, 90), session(day, 11, 0, 90))
        check(huaweiActivityMinutes(short, day, zone) == 3L)
        check(huaweiActivityMinutes(short, day.minusDays(1), zone) == 0L)
    }
}

/** Exercise all supported Huawei summary layouts and the real Android Health Connect origin filter. */
internal fun healthSourceChecks(test: Instrumentation) {
    checkHuaweiDayMinutes()
    val now = Instant.parse("2026-10-30T16:00:00Z")
    val rows = """[
        {"recordDay":20261028,"motionPathData":[{"startTime":1793239200000,"totalTime":1800000,"sportType":5,"attribute":"ignored GPS"}]},
        {"startTime":1793239200000,"totalTime":1800000,"sportType":5},
        {"summaryData":"{\"startTime\":1793325600000,\"totalTime\":2400000,\"sportType\":3}","detailData":"ignored GPS"},
        {"startTime":1793325600,"totalTime":45,"sportType":4},
        {"startTime":1993325600000,"totalTime":1800000,"sportType":5}
    ]"""
    val parsed = readHuaweiSessions(rows.byteInputStream(), now)
    check(parsed.map { it.minutes } == listOf(40, 30) && parsed.map { it.sport } == listOf(3, 5))
    check(readHuaweiSessions("[]".byteInputStream(), now).isEmpty())
    check(runCatching { readHuaweiSessions("[{".byteInputStream(), now) }.isFailure)
    check(runCatching { readHuaweiSessions((rows + " junk").byteInputStream(), now) }.isFailure)

    val context = test.targetContext
    val accounts = context.getSharedPreferences("account", 0)
    val health = context.getSharedPreferences("health", 0)
    withTestPreferences(accounts, health, context.getSharedPreferences("health-source-guest", 0)) {
        accounts.edit().clear().commit()
        context.getSharedPreferences("health-source-guest", 0).edit().clear().commit()
        val guest = checkNotNull(context.healthSourceScope())
        check(!context.bindHuaweiAuthorization(guest, granted = false))
        check(!context.huaweiLiveLinked(guest))
        check(context.bindHuaweiAuthorization(guest, granted = true))
        check(context.huaweiLiveLinked(guest))
        context.storeHuaweiSessions(guest, parsed)
        context.storeHuaweiSessions(guest, parsed.reversed())
        check(context.savedHuaweiSessions() == parsed)
        health.edit().putString(HEALTH_OWNER, guest).commit()
        check(context.sourceLinked(guest))
        accounts.edit().putLong("user_id", 710L).putString("server", "http://127.0.0.1:9").putString("token", "fixture").commit()
        val linkedAccount = checkNotNull(context.healthSourceScope())
        check(!context.huaweiLiveLinked(guest) && !context.huaweiLiveLinked(linkedAccount))
        check(!context.bindHuaweiAuthorization(guest, granted = true))
        withTestPreferences(context.scopedProfileStore("health-source")) {
            context.scopedProfileStore("health-source").edit().clear().commit()
            check(linkedAccount != guest && !context.sourceLinked(guest) && context.savedHuaweiSessions().isEmpty())
            context.storeHuaweiSessions(guest, parsed)
            check(context.savedHuaweiSessions().isEmpty())
        }
        accounts.edit().clear().commit()
        check(context.savedHuaweiSessions() == parsed)
    }

    val activity = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    val client = HealthConnectClient.getOrCreate(context)
    val read = HealthPermission.getReadPermission(ExerciseSessionRecord::class)
    val write = HealthPermission.getWritePermission(ExerciseSessionRecord::class)
    for (permission in listOf(read, write)) {
        ParcelFileDescriptor.AutoCloseInputStream(test.uiAutomation.executeShellCommand(
            "pm grant ${context.packageName} $permission")).use { it.readBytes() }
    }
    val start = Instant.now().minusSeconds(7200)
    val zone = ZoneId.systemDefault().rules.getOffset(start)
    val title = "Talos provider fixture " + UUID.randomUUID()
    val record = ExerciseSessionRecord(start, zone, start.plusSeconds(1800), zone,
        Metadata.manualEntry(), ExerciseSessionRecord.EXERCISE_TYPE_WALKING, title = title)
    try {
        runBlocking {
            val inserted = client.insertRecords(listOf(record)).recordIdsList
            try {
                check(HealthReader(context, publisher = context.packageName).sessions(setOf(read)).any {
                    it.title == title && it.origin == context.packageName && it.minutes == 30 })
                for (other in listOf(SAMSUNG_HEALTH, MI_FITNESS))
                    check(HealthReader(context, publisher = other).sessions(setOf(read)).none { it.title == title })
            } finally { client.deleteRecords(ExerciseSessionRecord::class, inserted, emptyList()) }
        }
    } finally { test.runOnMainSync { activity.finish() } }
}
