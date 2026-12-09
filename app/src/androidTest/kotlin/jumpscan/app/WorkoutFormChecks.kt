@file:Suppress("DEPRECATION")

package jumpscan.app

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import android.view.View
import android.widget.EditText
import org.json.JSONArray
import org.json.JSONObject
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.util.UUID

/** Drive the real live-result callback with synthetic counts and inspect the editable set draft. */
internal fun workoutFormChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    withTestPreferences(account, context.getSharedPreferences("workout", 0)) {
        account.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "camera-workout-fixture")
            .putLong("user_id", 46_727L).commit()
        val host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val fixture = WorkoutDraft(UUID.randomUUID().toString(), OffsetDateTime.now(ZoneOffset.UTC).withNano(0).toString(),
            todayLocal(), "Camera fixture", null, null, "", mutableListOf(
                LiftExercise(46, "Back squat", 0, null, null,
                    mutableListOf(LiftSet("45", "8", "6"), LiftSet("50", "5", "7")))))
        val catalogue = JSONObject().put("id", 46L).put("name_en", "Back squat")
        val bridge = FormResultBridge()
        val metrics = JSONObject().put("exercise", "squat").put("mode", "reps").put("source", "live").put("view", "front")
            .put("warnings", JSONArray())
            .put("summary", JSONObject().put("repetition_count", 6).put("partial_count", 1).put("unclear_count", 0))
            .put("repetitions", JSONArray((1..7).map {
                JSONObject().put("index", it).put("status", if (it <= 6) "complete" else "partial").put("reasons", JSONArray())
            }))
        fun current() = checkNotNull(WorkoutDraft.load(host))
        fun showCapture(): WorkoutFormTarget {
            host.workoutActive()
            check(checkNotNull(host.page.findViewWithTag<View>("workout-camera-count")).isShown)
            check(host.page.findViewWithTag<View>("workout-camera-count").performClick())
            host.formChoice = FormChoice("squat", null)
            host.armWorkoutForm(host.formChoice)
            val armed = checkNotNull(host.pendingWorkoutFormTarget)
            check(WorkoutFormTarget.restore(armed.bundle()) == armed)
            return armed
        }
        fun deliver(body: JSONObject = metrics) = bridge.onActivityResult(1, Activity.RESULT_OK,
            Intent().putExtra("metrics", body.toString()))
        fun use() = host.page.findViewWithTag<View>("workout-camera-use-reps")
        try {
            test.runOnMainSync {
                host.fragmentManager.beginTransaction().add(bridge, "form-fixture").commitNow()
                host.gymData = GymData(listOf(catalogue), emptyList())
                WorkoutDraft.save(host, fixture)
                val origin = showCapture()
                check(origin.setId == fixture.exercises.first().sets.first().clientId)
                check(origin.completeReps(metrics) == 6)
                check(origin.completeReps(JSONObject(metrics.toString()).put("mode", "hold")) == null)
                check(origin.completeReps(JSONObject(metrics.toString()).put("source", "imported")) == null)
                check(origin.completeReps(JSONObject(metrics.toString()).apply { getJSONObject("summary").put("repetition_count", 6.5) }) == null)
                check(origin.completeReps(JSONObject(metrics.toString()).apply {
                    getJSONArray("repetitions").getJSONObject(0).put("status", "unclear")
                }) == null)
                deliver()
                val first = current().exercises.first().sets[0]
                check(first.reps == "8" && !first.done)
                check(use()?.performClick() == true)
                val returned = current().exercises.first().sets
                check(returned[0].reps == "6" && returned[0].load == "45" && returned[0].rpe == "6" && !returned[0].done)
                check(returned[1].reps == "5" && !returned[1].done)
                check(host.page.findViewWithTag<EditText>("workout-reps-0-0").value() == "6")
                check(host.getString(R.string.workout_camera_review_reps) in texts(host.page))
                val used = checkNotNull(host.lastForm)
                host.formResult(used.metrics, used)
                check(use() == null)

                showCapture()
                deliver()
                val staleAction = checkNotNull(use())
                val edited = current()
                edited.exercises.first().sets[0].reps = "7"
                WorkoutDraft.save(host, edited)
                check(staleAction.performClick() && current().exercises.first().sets[0].reps == "7")

                showCapture()
                val finished = current()
                finished.exercises.first().sets[0].done = true
                WorkoutDraft.save(host, finished)
                deliver()
                check(use() == null)

                showCapture() // The next open set now belongs to the second row.
                val differentServer = "http://127.0.0.1:8"
                account.edit().putString("server", differentServer).commit()
                WorkoutDraft.save(host, finished)
                deliver()
                check(use() == null && current().exercises.first().sets[1].reps == "5")
            }
        } finally {
            test.runOnMainSync { host.finish() }
        }
    }
}
