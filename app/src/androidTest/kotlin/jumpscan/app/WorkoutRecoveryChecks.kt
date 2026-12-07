package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.TextView
import org.json.JSONObject
import java.io.File
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.UUID

/** An old draft is reviewed from Training, finished offline by consent, then replayed by the upload queue. */
internal fun workoutRecoveryChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val address = "http://127.0.0.1:9"
    val owner = 46_725L
    val queue = PendingUploads(File(context.filesDir, "pending"), address, owner)
    check(queue.count() == 0 && queue.rejectedCount() == 0) { "Use a clean recovery fixture" }
    withTestPreferences(account, context.getSharedPreferences("workout", 0)) {
        account.edit().clear().putString("server", address).putString("token", "recovery-fixture")
            .putLong("user_id", owner).commit()
        val host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        fun tap(labelId: Int, root: View = host.page) = test.runOnMainSync {
            val label = host.getString(labelId)
            val hits = ArrayList<View>()
            root.findViewsWithText(hits, label, View.FIND_VIEWS_WITH_TEXT)
            val text = hits.filterIsInstance<TextView>().last { it.text.toString() == label }
            check(generateSequence<View>(text) { it.parent as? View }.first { it.isClickable }.performClick())
        }
        fun tapSheet(labelId: Int) {
            val label = host.getString(labelId)
            val deadline = SystemClock.uptimeMillis() + 5000
            do {
                val match = test.uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
                    ?.firstOrNull { it.isClickable && it.text?.toString()?.equals(label, ignoreCase = true) == true }
                if (match?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true) {
                    test.waitForIdleSync()
                    return
                }
                SystemClock.sleep(80)
            } while (SystemClock.uptimeMillis() < deadline)
            error("Missing workout recovery choice: $label")
        }
        fun seed(hours: Long): WorkoutDraft {
            val start = OffsetDateTime.now(ZoneOffset.UTC).minusHours(hours).withNano(0)
            val draft = WorkoutDraft(UUID.randomUUID().toString(), start.toString(),
                start.atZoneSameInstant(ZoneId.systemDefault()).toLocalDate().toString(), "Recovery fixture",
                null, null, "Keep this note", mutableListOf(LiftExercise(1L, "Fixture exercise", 60, null, null,
                    mutableListOf(LiftSet("20", "8", "6", done = true), LiftSet("10", "4", "5", done = false)))))
            test.runOnMainSync { WorkoutDraft.save(host, draft); host.home() }
            tap(R.string.tab_training, host.window.decorView)
            if (draft.day != todayLocal()) tap(R.string.workout_resume)
            check(test.screenOf(host, "workout") == "workout")
            return draft
        }
        fun replay(draft: WorkoutDraft, unknown: Boolean) {
            val sent = mutableListOf<Pair<FeatureWrite, JSONObject>>()
            queue.send(mutableMapOf(), featureSend = { kind, _, body -> sent += kind to body; 42L }) {
                error("Unexpected jump")
            }
            check(sent.map { it.first } == listOf(FeatureWrite.WORKOUT, FeatureWrite.SET))
            val workout = sent[0].second
            check(workout.getString("client_id") == draft.clientId && workout.getString("notes") == draft.notes)
            check(workout.getString("started_at") == draft.startedAt && workout.has("ended_at"))
            check(workout.isNull("ended_at") == unknown)
            if (!unknown) check(OffsetDateTime.parse(workout.getString("ended_at")) >= OffsetDateTime.parse(draft.startedAt))
            val set = sent[1].second
            check(set.getString("workout_client_id") == draft.clientId && set.getString("day") == draft.day)
            check(set.getString("client_id") == draft.exercises.single().sets.first().clientId && set.getInt("reps") == 8)
            check(queue.count() == 0)
            queue.send(mutableMapOf(), featureSend = { _, _, _ -> error("Duplicate upload") }) { error("Unexpected jump") }
        }
        try {
            val old = seed(25)
            tap(R.string.workout_finish)
            tapSheet(R.string.workout_keep_reviewing)
            check(WorkoutDraft.load(host)?.clientId == old.clientId && queue.count() == 0)
            tap(R.string.workout_finish)
            tapSheet(R.string.workout_save_without_duration)
            check(test.screenOf(host, "workout_summary") == "workout_summary")
            test.runOnMainSync {
                check(host.getString(R.string.workout_duration_unknown) in texts(host.page))
                check(host.getString(R.string.saved_pending) in texts(host.page))
            }
            check(WorkoutDraft.load(host) == null)
            replay(old, unknown = true)

            val recent = seed(1)
            tap(R.string.workout_finish)
            check(test.screenOf(host, "workout_summary") == "workout_summary")
            test.runOnMainSync { check(host.getString(R.string.workout_duration_unknown) !in texts(host.page)) }
            replay(recent, unknown = false)

            val expired = seed(32 * 24)
            tap(R.string.workout_finish)
            check(WorkoutDraft.load(host)?.clientId == expired.clientId && queue.count() == 0)
        } finally {
            test.runOnMainSync { host.finish() }
            queue.send(mutableMapOf(), featureSend = { _, _, _ -> 1L }) { 1L }
        }
    }
}
