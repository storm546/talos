package jumpscan.app

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.ScrollView
import jumpscan.core.JumpAnalyzer
import jumpscan.core.JumpMetrics
import org.json.JSONObject
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.time.LocalDate
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** Checks without a server: check-in fields, legacy queued check-ins, sessions and readiness jumps. */
internal fun Instrumentation.readinessChecks() {
    check(clockTime("7:05") == "07:05" && clockTime("23:59") == "23:59" && clockTime("24:00") == null)
    val full = checkinBody(List(5) { 3 }, "", "", "52", "85,5", "23:10", "7:05")
    check(full.getInt("resting_hr") == 52 && full.getDouble("hrv_rmssd") == 85.5 && full.getString("wake_time") == "07:05")
    check(checkinBody(List(5) { 3 }, "", "").isNull("bedtime"))
    for ((hr, hrv, bed, wake) in listOf(listOf("10", "", "", ""), listOf("", "0", "", ""), listOf("", "", "23:00", ""),
            listOf("", "", "25:00", "07:00"))) {
        try { checkinBody(List(5) { 3 }, "", "", hr, hrv, bed, wake); error("Invalid readiness field accepted") }
        catch (e: AppError) { check(e.resource == R.string.rd_checkin_invalid) }
    }
    val root = targetContext.cacheDir.resolve("readiness-checks").apply { deleteRecursively() }
    try {
        val queue = PendingUploads(root, "https://club.example", 1)
        val day = todayLocal()
        // A check-in queued by the previous version has only the base keys and must still send.
        val legacy = JSONObject().put("sleep", 3).put("fatigue", 3).put("soreness", 3).put("stress", 3).put("mood", 3)
            .put("training_minutes", 40).put("rpe", 6)
        queue.enqueueCheckin(day, legacy)
        queue.enqueueCheckin(todayLocal(java.time.Clock.offset(java.time.Clock.systemDefaultZone(), java.time.Duration.ofDays(-1))), full)
        var sent = 0
        queue.send(linkedMapOf(), put = { _, body -> check(body.has("sleep")); sent++ }) { error("Not a jump") }
        check(sent == 2 && queue.count() == 0)
        val name = queue.enqueueFeature(FeatureWrite.SESSION, day, JSONObject().put("day", day).put("kind", "gym")
            .put("minutes", 45).put("rpe", 7), java.util.UUID.randomUUID().toString())
        queue.send(linkedMapOf(), featureSend = { kind, path, body ->
            check(kind == FeatureWrite.SESSION && path == "/api/training-sessions" && body.getString("kind") == "gym"); 5L
        }) { error("Not a jump") }
        check(!queue.featurePending(name))
        val metrics = JumpMetrics("cmj", 60.0, 400.0, 19.6, 20.0, 21.0, 60.0, 61.0, null, null, null, null, .9, emptyList())
        val jump = queue.enqueue(metrics, readiness = true)
        queue.sendJump(jump) { check(it.getString("test") == "readiness"); 9L }
        val observed = java.time.OffsetDateTime.parse("2026-11-24T00:00:00+02:00")
        val observedJump = queue.enqueue(metrics, readiness = true, observation = JumpObservation(observed))
        var original: String? = null
        val offline = runCatching { queue.sendJump(observedJump) {
            original = it.toString()
            throw java.io.IOException("offline")
        } }
        check(offline.exceptionOrNull() is java.io.IOException)
        queue.sendJump(observedJump) {
            check(it.toString() == original && it.getString("observation_source") == "camera")
            check(it.getString("observed_at") == "2026-11-24T00:00:00+02:00")
            10L
        }
        val unknownJump = queue.enqueue(metrics, readiness = true, observation = JumpObservation(null))
        var sends = 0
        queue.sendJump(unknownJump) {
            check(it.getString("client_id") == unknownJump.removeSuffix(".json"))
            if (sends++ == 0) {
                check(it.getString("test") == "readiness" && it.getString("observation_source") == "unknown")
                throw ApiError(422, """{"detail":[{"type":"extra_forbidden","loc":["body","observation_source"]}]}""")
            }
            check(it.getString("test") == "cmj" && !it.has("observation_source") && !it.has("observed_at"))
            11L
        }
        check(sends == 2 && queue.count() == 0)
    } finally { root.deleteRecursively() }
    check(testLabel("readiness") == R.string.rd_test && testLabel("cmj") == R.string.cmj)
}

/** Replace camera media with a fixture to exercise the activity result and recreation paths without requiring a camera. */
internal fun Instrumentation.readinessJumpRecreationChecks() {
    val context = targetContext
    val account = context.getSharedPreferences("account", 0)
    withTestPreferences(account, context.getSharedPreferences("today", 0)) {
        account.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "readiness-fixture")
            .putLong("user_id", 127L).putString("jump_test", "drop_jump").commit()
        var host = startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val camera = addMonitor(JumpCaptureActivity::class.java.name, null, true)
        val readiness = MainActivity::class.java.getDeclaredField("readinessRun").apply { isAccessible = true }
        val test = MainActivity::class.java.getDeclaredField("test").apply { isAccessible = true }
        val analysis = MainActivity::class.java.getDeclaredField("analysis").apply { isAccessible = true }
        val uploaded = MainActivity::class.java.getDeclaredField("uploadedId").apply { isAccessible = true }
        val resultScreen = MainActivity::class.java.getDeclaredMethod("result", String::class.java).apply { isAccessible = true }
        val returnVideo = MainActivity::class.java.getDeclaredMethod("onActivityResult",
            Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, Intent::class.java).apply { isAccessible = true }
        val directory = File(context.cacheDir, "jump-capture").apply { mkdirs() }
        val clip = File(directory, "jump-${SystemClock.elapsedRealtimeNanos()}.mp4").apply { check(createNewFile()) }
        val data = Intent().putExtra("clip", clip.name).putExtra("fps", 60)
        val bitmap = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888)
        val metrics = JumpMetrics("cmj", 60.0, null, null, null, null, null, null, null, null, null, null, .9, emptyList())
        val fixture = Analysis(JumpAnalyzer.Analysis(metrics, null, 0), false, bitmap, false,
            emptyList(), emptyList(), Uri.fromFile(clip), 1f, null, null)
        fun pendingScope(): String? = Bundle().also { callActivityOnSaveInstanceState(host, it) }.getString("readiness_capture_scope")
        fun recreate() {
            val monitor = addMonitor(MainActivity::class.java.name, null, false)
            try {
                runOnMainSync { host.recreate() }
                val next = waitForMonitorWithTimeout(monitor, 6000) as? MainActivity
                check(next != null && next !== host) { "Readiness activity did not recreate" }
                host = next
            } finally { removeMonitor(monitor) }
        }
        try {
            runOnMainSync {
                host.readinessCheck()
                host.startReadinessJump()
                check(camera.hits == 1 && pendingScope() == host.diaryScope())
                check(test.get(host) == "drop_jump") { "Readiness changed the normal jump selection" }
            }
            recreate()
            check(screenOf(host, "readiness") == "readiness")
            runOnMainSync {
                check(pendingScope() == host.diaryScope())
                returnVideo.invoke(host, 14, Activity.RESULT_CANCELED, null)
                check(pendingScope() == null)
                host.startReadinessJump()
                account.edit().putLong("user_id", 128L).apply()
                returnVideo.invoke(host, 14, Activity.RESULT_OK, data)
                check(pendingScope() == null && !readiness.getBoolean(host)) { "Another account received the readiness capture" }
                account.edit().putLong("user_id", 127L).apply()
                host.startReadinessJump()
                returnVideo.invoke(host, 14, Activity.RESULT_OK, data)
                check(pendingScope() == null && readiness.getBoolean(host))
            }
            // The empty capture exercises result dispatch. Use a known result for the UI recreation assertion.
            check(screenOf(host, "jump") == "jump")
            runOnMainSync {
                analysis.set(host, fixture)
                uploaded.set(host, 9L)
                resultScreen.invoke(host, null)
            }
            recreate()
            check(screenOf(host, "result") == "result")
            runOnMainSync {
                val visible = texts(host.page)
                check(host.getString(R.string.rd_test) in visible && host.getString(R.string.rd_back_check) in visible)
                check(test.get(host) == "drop_jump")
                returnVideo.invoke(host, 10, Activity.RESULT_OK, data)
                check(!readiness.getBoolean(host)) { "The next normal capture was treated as a readiness jump" }
            }
        } finally {
            removeMonitor(camera)
            runOnMainSync { host.finish() }
            clip.delete()
        }
    }
}

/** A day change replaces the displayed jump and a wrong-day response cannot fill the replacement. */
internal fun Instrumentation.readinessRolloverChecks() {
    val context = targetContext
    val account = context.getSharedPreferences("account", 0)
    val day = todayLocal()
    val yesterday = LocalDate.parse(day).minusDays(1).toString()
    val requests = LinkedBlockingQueue<String>()
    ServerSocket(0, 8, InetAddress.getByName("127.0.0.1")).use { server ->
        thread(isDaemon = true, name = "readiness-rollover-fixture") {
            var replyDay = day
            while (!server.isClosed) {
                val client = runCatching { server.accept() }.getOrNull() ?: break
                client.use {
                    it.soTimeout = 4000
                    runCatching {
                        val reader = it.getInputStream().bufferedReader()
                        val request = reader.readLine().orEmpty()
                        while (!reader.readLine().isNullOrEmpty()) { /* drain headers */ }
                        val response = if (request.startsWith("GET /api/athletes/127/readiness?")) {
                            requests.add(request)
                            """{"days":[{"day":"$replyDay","status":"normal","factors":[{"key":"jump","value":42,
                                "state":"usual","trials":3,"excluded":0,"baseline":{"ready":false,"n":1,"needed":3}}]}]}"""
                                .also { replyDay = yesterday }
                        } else "{}"
                        val bytes = response.toByteArray()
                        it.getOutputStream().write(("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n" +
                            "Content-Length: ${bytes.size}\r\nConnection: close\r\n\r\n").toByteArray() + bytes)
                    }
                }
            }
        }
        withTestPreferences(account, context.getSharedPreferences("today", 0)) {
            account.edit().clear().putString("server", "http://127.0.0.1:${server.localPort}")
                .putString("token", "rollover-fixture").putLong("user_id", 127L).commit()
            val host = startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
            fun awaitText(expected: String) {
                val deadline = SystemClock.uptimeMillis() + 5000
                do {
                    var visible = false
                    runOnMainSync { visible = texts(host.page).any { expected in it } }
                    if (visible) return
                    SystemClock.sleep(50)
                } while (SystemClock.uptimeMillis() < deadline)
                error("Morning jump check did not display $expected")
            }
            try {
                val trialCount = host.getString(R.string.rd_today_trials, 3)
                val expectedRequest = "GET /api/athletes/127/readiness?days=1&day=$day "
                runOnMainSync { host.readinessCheck() }
                check(requests.poll(5, TimeUnit.SECONDS)?.startsWith(expectedRequest) == true)
                awaitText(trialCount)
                runOnMainSync {
                    val oldPage = host.page
                    oldPage.tag = yesterday
                    check(host.refreshReadinessAfterDateChange())
                    check(host.page !== oldPage && host.page.tag == day)
                    check(!host.refreshReadinessAfterDateChange())
                    check(texts(host.page).none { trialCount in it })
                }
                check(requests.poll(5, TimeUnit.SECONDS)?.startsWith(expectedRequest) == true)
                awaitText(host.getString(R.string.rd_offline))
                runOnMainSync { check(texts(host.page).none { trialCount in it }) }
            } finally { runOnMainSync { host.finish() } }
        }
    }
}

/** Readiness, morning check, check-in and sessions screens against a seeded server, saved as files/readiness-<language>-<name>.png. */
internal class ReadinessStudio(private val test: Instrumentation) {
    fun screens(server: String) {
        val context = test.targetContext
        fun signIn(account: String) {
            val login = JSONObject(api(server, "/api/auth/login", "POST", body = JSONObject().put("email", "$account@demo.test").put("password", "demo1234")))
            val user = login.getJSONObject("user")
            context.getSharedPreferences("account", 0).edit().clear().putString("server", server)
                .putString("token", login.getString("token")).putString("name", user.getString("name"))
                .putLong("user_id", user.getLong("id")).commit()
        }
        signIn("athlete1")
        var host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val language = host.resources.configuration.locales[0].language
        val state = MainActivity::class.java.getDeclaredField("screen").apply { isAccessible = true }
        fun shot(name: String, expected: String) {
            val end = SystemClock.uptimeMillis() + 20000
            var actual = ""
            do {
                test.runOnMainSync { actual = state.get(host).toString() }
                if (actual == expected) break
                SystemClock.sleep(150)
            } while (SystemClock.uptimeMillis() < end)
            check(actual == expected) { "$name: expected $expected, got $actual" }
            SystemClock.sleep(1500) // the cards load in the background
            test.requireAppWindow(name)
            val bitmap = checkNotNull(test.uiAutomation.takeScreenshot())
            File(context.filesDir, "readiness-$language-$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
        }
        fun scrollDown() = test.runOnMainSync { (host.page.parent as ScrollView).fullScroll(View.FOCUS_DOWN) }
        fun scrollTo(fraction: Float) = test.runOnMainSync {
            val scroll = host.page.parent as ScrollView
            scroll.scrollTo(0, ((host.page.height - scroll.height) * fraction).toInt())
        }
        try {
            test.runOnMainSync { host.home() }; SystemClock.sleep(1500); scrollDown(); shot("home-card", "home")
            test.runOnMainSync { host.readinessCheck() }; shot("check", "readiness")
            test.runOnMainSync { host.checkin() }; shot("checkin", "checkin")
            scrollTo(.62f); shot("checkin-morning", "checkin")
            scrollDown(); shot("checkin-end", "checkin")
            test.runOnMainSync { host.sessionsScreen() }; shot("sessions", "sessions")
            scrollDown(); shot("sessions-load", "sessions")
            val owner = checkNotNull(host.todayAccount())
            val rows = FeatureApi(owner.server, owner.token).obj("/api/athletes/${owner.id}/load?days=28&day=${todayLocal()}")
                .getJSONArray("daily").objects()
            val covered = rows.count { !it.isNull("logged_load") }
            test.runOnMainSync {
                check(host.getString(R.string.rd_logged_days, covered, rows.size) in texts(host.page))
            }
            val rest = rows.last { it.isNull("logged_load") }.getString("day")
            val api = FeatureApi(owner.server, owner.token)
            val restPath = "/api/training-sessions?from=$rest&to=$rest"
            check(api.array(restPath).isEmpty())
            var restId: Long? = null
            try {
                test.runOnMainSync {
                    host.sessionsScreen(rest)
                    check(checkNotNull(host.page.findViewWithTag<View>("training-mark-rest")).performClick())
                    val actions = ArrayList<View>()
                    host.page.findViewsWithText(actions, host.getString(R.string.rd_save_session), View.FIND_VIEWS_WITH_TEXT)
                    check(actions.first { it is android.widget.Button && it.isClickable }.performClick())
                }
                check(test.screenOf(host, "sessions") == "sessions")
                val logged = api.array(restPath).single()
                restId = logged.getLong("id")
                check(logged.getInt("minutes") == 0 && logged.getInt("load") == 0 && logged.getString("source") == "manual")
            } finally {
                restId?.let { api.send("DELETE", "/api/training-sessions/$it") }
            }
            test.runOnMainSync { host.finish() }
            signIn("athlete2")
            host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
            test.runOnMainSync { host.home() }; SystemClock.sleep(1500); scrollDown(); shot("home-card-take-care", "home")
            test.runOnMainSync { host.readinessCheck() }; shot("check-take-care", "readiness")
            test.runOnMainSync { host.finish() }
            notifications(server, ::signIn, ::shot) { host = it }
        } finally {
            test.runOnMainSync { host.finish() }
        }
    }

    /** The daily reminder and, while the app is open, the coach's nudge arrive as notifications. */
    private fun notifications(server: String, signIn: (String) -> Unit, shot: (String, String) -> Unit, opened: (MainActivity) -> Unit) {
        val context = test.targetContext
        val manager = context.getSystemService(android.app.NotificationManager::class.java)
        manager.cancelAll()
        val owner = checkNotNull(context.todayAccount())
        context.setReminder(owner, 7 * 60 + 30)
        val alarm = Intent("jumpscan.app.REMINDER").putExtra(REMINDER_OWNER, owner.reminderScope)
        ReminderReceiver().onReceive(context, alarm)
        val reminderDeadline = SystemClock.uptimeMillis() + 3000
        while (manager.activeNotifications.none { it.id == 1 } && SystemClock.uptimeMillis() < reminderDeadline) SystemClock.sleep(80)
        check(manager.activeNotifications.any { it.id == 1 }) { "Reminder notification missing" }
        manager.cancel(1)
        signIn("athlete7") // has not checked in today in the seed
        val other = checkNotNull(context.todayAccount())
        check(other.reminderScope != owner.reminderScope && context.reminderMinutes(other) == null)
        ReminderReceiver().onReceive(context, alarm)
        check(manager.activeNotifications.none { it.id == 1 }) { "An old account's reminder survived the switch" }
        signIn("athlete2")
        val returned = checkNotNull(context.todayAccount())
        check(returned.reminderScope == owner.reminderScope && context.reminderMinutes(returned) == 7 * 60 + 30)
        context.setReminder(returned, null)
        ReminderReceiver().onReceive(context, alarm)
        check(manager.activeNotifications.none { it.id == 1 }) { "A disabled reminder still fired" }
        signIn("athlete7")
        val host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        opened(host)
        SystemClock.sleep(3000) // the events stream connects in onResume
        val coach = JSONObject(api(server, "/api/auth/login", "POST", body = JSONObject().put("email", "coach@demo.test").put("password", "demo1234"))).getString("token")
        val athlete = context.getSharedPreferences("account", 0).getLong("user_id", 0)
        val result = JSONObject(api(server, "/api/team/nudge", "POST", coach, JSONObject().put("athlete_ids", org.json.JSONArray().put(athlete))))
        if (result.getJSONArray("sent").length() == 1) { // a nudge is sent at most once a day; later runs skip this part
            val end = SystemClock.uptimeMillis() + 15000
            while (manager.activeNotifications.none { it.id == 2 } && SystemClock.uptimeMillis() < end) SystemClock.sleep(200)
            check(manager.activeNotifications.any { it.id == 2 }) { "Nudge notification missing" }
            test.uiAutomation.executeShellCommand("cmd statusbar expand-notifications").close()
            SystemClock.sleep(1500)
            val bitmap = checkNotNull(test.uiAutomation.takeScreenshot())
            File(context.filesDir, "readiness-${host.resources.configuration.locales[0].language}-notifications.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
            test.uiAutomation.executeShellCommand("cmd statusbar collapse").close()
        }
        manager.cancelAll()
    }
}
