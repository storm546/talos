package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.URI
import java.net.InetAddress
import java.net.ServerSocket
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.FutureTask

/** Use a disposable seeded loopback API. Erase only a new athlete created by this check. */
internal fun erasedReplayChecks(test: Instrumentation, server: String) {
    require(URI(server).host == "127.0.0.1")
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    require(account.getString("token", "").isNullOrEmpty())
    fun login(email: String, password: String) = JSONObject(api(server, "/api/auth/login", "POST", body =
        JSONObject().put("email", email).put("password", password))).getString("token")
    val coach = login("coach@demo.test", "demo1234")
    val email = "replay-${UUID.randomUUID()}@example.test"
    val password = UUID.randomUUID().toString()
    val user = JSONObject(api(server, "/api/users", "POST", coach, JSONObject()
        .put("email", email).put("name", "Replay test").put("password", password).put("role", "athlete"))).getLong("id")
    api(server, "/api/users/$user/consent", "PATCH", coach,
        JSONObject().put("consent_recorded", true).put("consent_by", "Synthetic fixture"))
    val phone = login(email, password)
    val dashboard = login(email, password)
    val date = todayLocal()
    fun food(label: String) = JSONObject().put("day", date).put("meal", "breakfast").put("label", label)
        .put("kcal", 100).put("protein_g", 5).put("fat_g", 4).put("carbs_g", 11)
    fun logs() = JSONArray(api(server, "/api/food-logs?from=$date&to=$date", token = dashboard))
    val briefing = context.getSharedPreferences("briefing", 0)
    withTestPreferences(account, context.getSharedPreferences("today", 0), briefing) {
        val host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        try {
            account.edit().putString("server", server).putString("token", phone).putLong("user_id", user).commit()
            val queue = PendingUploads(context.filesDir.resolve("pending"), server, user)
            val lostId = UUID.randomUUID().toString()
            queue.enqueueFeature(FeatureWrite.FOOD, date, food("Original"), lostId)
            val dropped = IOException("Simulate loss of a successful response before local acknowledgement")
            try {
                queue.send(mutableMapOf(), featureSend = { kind, path, body ->
                    api(server, path, kind.method, phone, body)
                    throw dropped
                }) { error("Unexpected jump") }
                error("Expected the simulated connection loss")
            } catch (e: IOException) {
                check(e === dropped)
            }
            check(queue.count() == 1 && logs().length() == 1)
            check(context.saveToday(JSONObject().put("day", date).put("marker", "pre-erasure")))
            val briefingKey = "$server-$user-$date-en"
            briefing.edit().putString(briefingKey, "Pre-erasure fixture").commit()
            api(server, "/api/me/data", "DELETE", dashboard)
            check(logs().length() == 0)
            val freshId = UUID.randomUUID().toString()
            val finished = CountDownLatch(1)
            var status: Int? = null
            test.runOnMainSync {
                host.saveFeature(FeatureWrite.FOOD, food("Fresh"), date, freshId) { result, _ ->
                    status = result
                    finished.countDown()
                }
            }
            check(finished.await(25, TimeUnit.SECONDS) && status == R.string.feature_saved) { "New meal did not sync: $status" }
            check(queue.count() == 0 && queue.rejectedCount() == 0) { "Erased payload remains on the phone" }
            check(context.cachedToday() == null && !briefing.contains(briefingKey))
            val saved = logs()
            check(saved.length() == 1 && saved.getJSONObject(0).getString("label") == "Fresh")
            verifyWidgetErasure(context)
        } finally {
            test.runOnMainSync { host.finish() }
        }
    }
}

/** Hold a real widget response while a background receipt arrives for its now-inactive owner. */
private fun verifyWidgetErasure(context: Context) {
    val account = context.getSharedPreferences("account", 0)
    val today = context.getSharedPreferences("today", 0)
    val briefing = context.getSharedPreferences("briefing", 0)
    ServerSocket(0, 4, InetAddress.getByName("127.0.0.1")).use { api ->
        api.soTimeout = 5000
        val server = "http://127.0.0.1:${api.localPort}"
        fun switch(id: Long) = account.edit().putString("server", server).putString("token", "widget-$id")
            .putLong("user_id", id).commit()
        val oldKey = "$server-41-${todayLocal()}-en"
        val otherKey = "$server-42-${todayLocal()}-bg"
        check(switch(41))
        val old = JSONObject().put("day", todayLocal()).put("marker", "erased")
        check(context.saveToday(old))
        check(briefing.edit().putString(oldKey, "Old briefing").putString(otherKey, "Other briefing").commit())
        val response = FutureTask { TodayWidget.reload(context) }
        Thread(response, "delayed-widget-read").start()
        api.accept().use { client ->
            client.soTimeout = 4000
            val reader = client.getInputStream().bufferedReader()
            check(reader.readLine().startsWith("GET /api/me/today?"))
            while (!reader.readLine().isNullOrEmpty()) { /* drain headers */ }
            check(switch(42))
            context.invalidateErasedToday(server, 41)
            check(!today.contains("scoped_body") && !briefing.contains(oldKey) && briefing.contains(otherKey))
            val other = JSONObject().put("day", todayLocal()).put("marker", "other")
            check(context.saveToday(other))
            context.invalidateErasedToday(server, 41)
            check(context.cachedToday()?.first?.optString("marker") == "other" && briefing.contains(otherKey))
            check(switch(41))
            val bytes = old.toString().toByteArray()
            client.getOutputStream().write(("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n" +
                "Content-Length: ${bytes.size}\r\nConnection: close\r\n\r\n").toByteArray() + bytes)
        }
        check(!response.get(6, TimeUnit.SECONDS) && context.cachedToday() == null) {
            "The in-flight widget reply restored pre-erasure data"
        }
    }
}
