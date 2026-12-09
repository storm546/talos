package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.net.Uri
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.io.File
import java.time.LocalDate
import java.util.Locale

/** A `today` answer shaped like the server's (SPEC 10.2), for checks that must not depend on a network. */
internal fun todayFixture(): JSONObject = JSONObject("""{"day":"${todayLocal()}","role":"athlete",
 "readiness":{"status":"good","still_learning":false,"checked_in":true,"note":"","factors":[
  {"key":"wellbeing","value":18,"unit":"points","state":"better","baseline":{"n":20,"needed":7}},
  {"key":"sleep","value":83,"unit":"score","state":"usual","sleep":{"score":83,"hours":8.3}}]},
 "checkin":{"done":true,"wellbeing":18,"out_of":25},
 "findings":[{"card":"readiness","tone":"good","title":"Recovered well","text":"Better than usual: wellbeing 18/25."}],
 "plan":{"items":[{"plan_id":1,"plan":"Strength","exercise":"Back squat","sets":3,"reps":6,"reps_max":8,"load_kg":60}],"more":0,"logged":false},
 "training":{"sessions":[{"id":1,"kind":"gym","minutes":60,"rpe":7,"load":420,"source":"session"}],"total_load":420,
  "acute_chronic":{"ready":true,"ratio":1.07,"band":"similar","still_learning":false}},
 "nutrition":{"eaten":{"kcal":1480,"protein_g":92,"carbs_g":180,"fat_g":40},"target":{"kcal":2200,"protein_g":130,"carbs_g":275,"fat_g":73},"logs":5},
 "weight":{"day":"${todayLocal()}","kg":64.3,"trend_kg":64.2,"trend_day":"${todayLocal()}"},
 "records":[{"measure":"jump_height","value":38.6,"unit":"cm","date":"${todayLocal()}T07:10:00+00:00"}],
 "next_session":null,"unread":2}""")

internal fun texts(view: View): List<String> = when (view) {
    is TextView -> listOf(view.text.toString())
    is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
    else -> emptyList()
}

internal fun Instrumentation.screenOf(host: MainActivity, expected: String): String {
    val state = MainActivity::class.java.getDeclaredField("screen").apply { isAccessible = true }
    var actual = ""
    val end = SystemClock.uptimeMillis() + 15000
    do {
        runOnMainSync { actual = state.get(host).toString() }
        if (actual == expected) break
        SystemClock.sleep(150)
    } while (SystemClock.uptimeMillis() < end)
    return actual
}

/** Today from a fixture with no reachable server: cards, hide and reorder, deep links and the widget (SPEC 10.2). */
internal fun todayChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val today = context.getSharedPreferences("today", 0)
    account.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "fixture")
        .putString("name", "Ana Test").putLong("user_id", 7).commit()
    today.edit().clear().commit()
    val requestAccount = checkNotNull(context.todayAccount())
    val localDay = todayLocal()
    val yesterday = LocalDate.parse(localDay).minusDays(1).toString()
    val localLanguage = context.todayLanguage()
    val otherLanguage = if (localLanguage == "bg") "en" else "bg"
    val otherContext = context.createConfigurationContext(Configuration(context.resources.configuration).apply {
        setLocale(Locale.forLanguageTag(otherLanguage))
    })
    val reply = todayFixture().put("language", localLanguage)
    check(context.saveToday(reply, requestAccount))
    check(context.cachedToday()?.first?.optString("language") == localLanguage)
    check(otherContext.cachedToday() == null) { "A cache from another language was reused" }
    check(!context.saveToday(todayFixture().put("language", otherLanguage), requestAccount))
    check(!context.saveToday(reply, requestAccount, day = yesterday)) { "A refresh started yesterday was accepted" }
    val oldReply = todayFixture().put("day", yesterday).put("language", localLanguage)
    check(!context.saveToday(oldReply, requestAccount, day = yesterday))
    check(context.cachedToday()?.first?.optString("day") == localDay) { "A late reply replaced today's cache" }
    today.edit().putString("scoped_body", oldReply.toString()).commit()
    check(context.cachedToday() == null) { "Yesterday's persisted cache was reused" }
    test.runOnMainSync {
        val widget = TodayWidget.views(context).apply(context, FrameLayout(context))
        check(widget.findViewById<TextView>(R.id.widget_readiness).text == context.getString(R.string.today_no_data))
        check(widget.findViewById<View>(R.id.widget_finding).visibility == View.GONE)
    }
    check(context.saveToday(reply, requestAccount))
    account.edit().putString("token", "different-fixture").putLong("user_id", 8).commit()
    check(context.cachedToday() == null)
    check(!context.saveToday(todayFixture(), requestAccount))
    check(context.cachedToday() == null)
    account.edit().putString("token", "fixture").putLong("user_id", 7).commit()
    var host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
    try {
        // Fixture cards in displayed order, including the figure or its plain-ring alternative.
        fun cardOrder(): List<String> {
            var keys = emptyList<String>()
            fun walk(view: View): List<String> = (listOfNotNull((view.tag as? String)?.takeIf { it.startsWith("card-") }?.removePrefix("card-")) +
                ((view as? ViewGroup)?.let { group -> (0 until group.childCount).flatMap { walk(group.getChildAt(it)) } } ?: emptyList()))
            test.runOnMainSync { keys = walk(host.page.findViewWithTag<LinearLayout>("today-cards")) }
            return keys
        }
        val metricRows = listOf("plan", "checkin", "sleep", "weight", "records", "messages")
        check(test.screenOf(host, "home") == "home")
        check(cardOrder() == listOf("readiness", "figure") + metricRows) { "default order: ${cardOrder()}" }
        var shown = emptyList<String>()
        test.runOnMainSync { shown = texts(host.page) }
        test.runOnMainSync { check(host.page.findViewWithTag<View>("card-readiness").contentDescription.contains(host.getString(R.string.rd_good))) }
        test.runOnMainSync {
            val cards = host.page.findViewWithTag<LinearLayout>("today-cards")
            val readiness = checkNotNull(cards.findViewWithTag<ViewGroup>("card-readiness"))
            check(readiness.findViewWithTag<TextView>("today-primary-action").text == host.getString(R.string.today_start_plan))
            check(cards.indexOfChild(readiness) < cards.indexOfChild(cards.findViewWithTag<View>("today-briefing")))
            val figure = checkNotNull(cards.findViewWithTag<View>("card-figure"))
            for ((label, reading) in listOf(
                R.string.figure_kcal to "${metricNumber(1480.0, "kcal", host.locale)}/${metricNumber(2200.0, "kcal", host.locale)} ${host.getString(R.string.unit_kcal)}",
                R.string.figure_protein to "${metricNumber(92.0, "kcal", host.locale)}/${metricNumber(130.0, "kcal", host.locale)} g",
                R.string.today_steps to "—",
                R.string.figure_streak to host.resources.getQuantityString(R.plurals.workout_streak_weeks, 0, 0)
            )) {
                val matches = arrayListOf<View>()
                figure.findViewsWithText(matches, "${host.getString(label)}: $reading", View.FIND_VIEWS_WITH_CONTENT_DESCRIPTION)
                check(matches.single().isClickable) { "missing figure action: $reading" }
            }
        }
        test.runOnMainSync {
            host.page.tag = yesterday // The app was paused while the date changed.
            check(host.refreshTodayAfterDateChange())
            check(host.page.tag == localDay)
            check(!host.refreshTodayAfterDateChange())
            val status = host.page.findViewWithTag<TextView>("today-status").text.toString()
            check(status.startsWith(localDate(localDay, host.locale)))
            check(host.getString(R.string.today_saved_loading, "TIME").substringAfter("TIME") in status) {
                "The saved cache appeared freshly updated before the request finished: $status"
            }
        }
        for (expected in listOf("Recovered well", host.wellbeingAverage(18.0), "Back squat", host.short(64.3),
                host.getString(R.string.today_messages_unread, 2), host.getString(R.string.today_quick_photo),
                host.getString(R.string.today_check_in), host.getString(R.string.today_sleep), host.getString(R.string.ui_technique)))
            check(shown.any { expected in it }) { "missing $expected in $shown" }
        // The figure-off preference substitutes nutrition and training rings; the metric rows stay available.
        test.runOnMainSync { today.edit().putString("figure", "off").apply(); host.home() }
        check(cardOrder() == listOf("readiness", "nutrition", "training") + metricRows) { "ring order: ${cardOrder()}" }
        today.edit().remove("figure").commit()
        // Hide and reorder are stored on the phone and survive a restart of the screen.
        context.moveCard("checkin", -1)
        context.hideCard("weight", true)
        test.runOnMainSync { host.finish() }
        host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        check(test.screenOf(host, "home") == "home")
        check(cardOrder() == listOf("readiness", "figure", "checkin", "plan", "sleep", "records", "messages")) { "stored order: ${cardOrder()}" }
        test.runOnMainSync { shown = texts(host.page) }
        check(shown.any { it.equals(host.getString(R.string.today_hidden), ignoreCase = true) }) { "no hidden list in $shown" }
        context.hideCard("weight", false)
        context.moveCard("checkin", 1)
        check(context.todayOrder() == TODAY_CARDS && context.hiddenCards().isEmpty())
        // Deep links open the tool with that key; an unknown key opens Today.
        for ((link, screen) in listOf("talos://tool/calculators" to "calculators", "talos://tool/timer" to "interval_timer",
                "talos://tool/no-such-tool" to "home")) {
            test.runOnMainSync { host.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link)).setClass(context, MainActivity::class.java)) }
            check(test.screenOf(host, screen) == screen) { "$link opened ${test.screenOf(host, screen)}" }
        }
        // The widget renders the cached answer.
        test.runOnMainSync {
            val widget = TodayWidget.views(context).apply(context, FrameLayout(context))
            fun label(id: Int) = widget.findViewById<TextView>(id).also { check(it.visibility == View.VISIBLE) }.text.toString()
            check(host.getString(R.string.rd_good) in label(R.id.widget_readiness))
            check(localDate(localDay, host.locale) in label(R.id.widget_title))
            check(label(R.id.widget_checkin) == host.getString(R.string.widget_checkin_done))
            check(label(R.id.widget_finding) == "Recovered well")
            check(label(R.id.widget_kcal) == host.getString(R.string.widget_kcal,
                metricNumber(1480.0, "kcal", host.locale), metricNumber(2200.0, "kcal", host.locale)))
            check(widget.findViewById<View>(R.id.widget_check_in).visibility == View.GONE)
            account.edit().remove("token").apply()
            val signedOut = TodayWidget.views(context).apply(context, FrameLayout(context))
            check(signedOut.findViewById<TextView>(R.id.widget_readiness).text == host.getString(R.string.widget_signed_out))
            for (id in listOf(R.id.widget_checkin, R.id.widget_finding, R.id.widget_kcal, R.id.widget_check_in))
                check(signedOut.findViewById<View>(id).visibility == View.GONE)
        }
    } finally {
        test.runOnMainSync { host.finish() }
        account.edit().clear().commit()
        today.edit().clear().commit()
    }
}

/** Today screens against a seeded server, signed in and signed out, saved as files/today-<language>-<name>.png. */
internal class TodayStudio(private val test: Instrumentation, private val server: String) {
    fun screens() {
        val context = test.targetContext
        val login = JSONObject(api(server, "/api/auth/login", "POST", body = JSONObject().put("email", "athlete1@demo.test").put("password", "demo1234")))
        val user = login.getJSONObject("user")
        context.getSharedPreferences("account", 0).edit().clear().putString("server", server).putString("token", login.getString("token"))
            .putString("name", user.getString("name")).putLong("user_id", user.getLong("id")).commit()
        context.getSharedPreferences("today", 0).edit().clear().commit()
        val host = test.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val language = host.resources.configuration.locales[0].language
        fun shot(name: String, screen: String) {
            check(test.screenOf(host, screen) == screen) { "$name: expected $screen" }
            SystemClock.sleep(900)
            test.requireAppWindow(name)
            val bitmap = checkNotNull(test.uiAutomation.takeScreenshot())
            File(context.filesDir, "today-$language-$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
        }
        fun scroll(to: Int) = test.runOnMainSync { (host.page.parent as ScrollView).smoothScrollTo(0, to) }
        fun scrollEnd() = test.runOnMainSync { (host.page.parent as ScrollView).fullScroll(View.FOCUS_DOWN) }
        try {
            // Wait for the live answer, not the empty first draw.
            val end = SystemClock.uptimeMillis() + 20000
            while (context.cachedToday() == null && SystemClock.uptimeMillis() < end) SystemClock.sleep(200)
            check(context.cachedToday() != null) { "today did not load from $server" }
            shot("signed-in", "home")
            scroll(1400); shot("signed-in-middle", "home")
            scrollEnd(); shot("signed-in-end", "home")
            test.runOnMainSync {
                host.layout(host.getString(R.string.widget_description), "widget_preview")
                host.page.addView(TodayWidget.views(context).apply(context, host.page),
                    LinearLayout.LayoutParams(host.dp(260), -2).apply { topMargin = host.dp(16) })
            }
            shot("widget", "widget_preview")
            test.runOnMainSync { host.intervalTimer("intervals") }; scrollEnd(); shot("timer-voice", "interval_timer")
            context.getSharedPreferences("account", 0).edit().remove("token").commit()
            test.runOnMainSync { host.home() }; shot("signed-out", "home")
            scrollEnd(); shot("signed-out-end", "home")
        } finally {
            test.runOnMainSync { host.finish() }
        }
    }
}
