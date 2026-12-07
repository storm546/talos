package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.TextView
import java.net.InetAddress
import java.net.ServerSocket
import java.time.LocalDate
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutorService
import java.util.concurrent.TimeUnit

internal fun diaryRestoreChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    require(account.getString("token", "").isNullOrEmpty())
    withTestPreferences(account) {
        val hostIntent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        var host = test.startActivitySync(hostIntent) as MainActivity
        val today = todayLocal()
        val historical = LocalDate.parse(today).minusDays(8).toString()
        fun recreate() {
            val monitor = test.addMonitor(MainActivity::class.java.name, null, false)
            try {
                test.runOnMainSync { host.recreate() }
                val next = test.waitForMonitorWithTimeout(monitor, 6000) as? MainActivity
                check(next != null && next !== host) { "Diary activity did not recreate" }
                host = next
            } finally { test.removeMonitor(monitor) }
        }
        fun checkDay(day: String) {
            check(test.screenOf(host, "nutrition") == "nutrition")
            test.runOnMainSync {
                val label = if (day == today) host.getString(R.string.ui_today) else localDate(day, host.locale)
                val hits = ArrayList<View>()
                host.page.findViewsWithText(hits, label, View.FIND_VIEWS_WITH_TEXT)
                check(hits.filterIsInstance<TextView>().any { it.text.toString() == label && it.isClickable }) {
                    "Expected the diary date picker to display $day"
                }
            }
        }
        try {
            // Hold the summary request open so the first recreation happens during a real read.
            ServerSocket(0, 16, InetAddress.getByName("127.0.0.1")).use { stalled ->
                stalled.soTimeout = 6000
                account.edit().putString("server", "http://127.0.0.1:${stalled.localPort}")
                    .putLong("user_id", 127L).putString("token", "diary-fixture").commit()
                test.runOnMainSync { host.nutritionHome(historical) }
                stalled.accept().use { pending ->
                    pending.soTimeout = 3000
                    val request = pending.getInputStream().bufferedReader().readLine()
                    check(request.startsWith("GET /api/athletes/127/nutrition/summary?day=$historical "))
                    recreate()
                }
            }
            // Closing the fixture makes both requests finish on the ordinary offline diary screen.
            checkDay(historical)
            recreate()
            checkDay(historical)
            test.runOnMainSync { host.page.findViewWithTag<View>("starter-shopping-open").performClick() }
            recreate()
            check(test.screenOf(host, "starter_shopping") == "starter_shopping")
            test.runOnMainSync { host.onBackPressed() }
            checkDay(historical)
            test.runOnMainSync { host.openTool("nutrition") }
            checkDay(today)
            test.runOnMainSync { host.nutritionHome(historical) }
            checkDay(historical)
            account.edit().putLong("user_id", 128L).commit()
            recreate()
            checkDay(today)
            test.runOnMainSync { host.nutritionHome(historical) }
            checkDay(historical)
            account.edit().remove("token").remove("user_id").commit()
            recreate()
            test.runOnMainSync {
                check(host.page.tag == "guest-food")
                check(host.diaryDay == today)
                // Generic work may be a write. It must keep its ordinary, non-replayable busy state.
                host.work("Fixture", { Unit }, {}, {})
                val saved = Bundle()
                test.callActivityOnSaveInstanceState(host, saved)
                check(saved.getString("screen") == "busy" && !saved.containsKey("diary_day"))
            }
            val switched = CountDownLatch(1)
            val late401: () -> Unit = {
                check(switched.await(4, TimeUnit.SECONDS))
                throw ApiError(401)
            }
            val unexpected: (String) -> Unit = { error("Stale callback reached the current UI: $it") }
            test.runOnMainSync {
                account.edit().putString("token", "old-session").putLong("user_id", 127L).commit()
                host.work("Fixture", late401, { unexpected("success") }, unexpected)
                host.workInline(late401, { unexpected("inline success") }, unexpected)
                account.edit().putString("token", "new-session").commit()
                switched.countDown()
            }
            // Both executors belong to this finishing fixture. Drain their posted UI callbacks before asserting.
            for (name in listOf("executor", "inlineExecutor")) {
                val field = MainActivity::class.java.getDeclaredField(name).apply { isAccessible = true }
                val executor = field.get(host) as ExecutorService
                executor.shutdown()
                check(executor.awaitTermination(6, TimeUnit.SECONDS))
            }
            test.runOnMainSync {
                check(host.token() == "new-session" && host.athleteId() == 127L) {
                    "A 401 from the old session signed out the replacement session"
                }
            }
        } finally { test.runOnMainSync { host.finish() } }
    }
}
