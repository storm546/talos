package jumpscan.app

import android.app.Instrumentation
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate

/** No device sensors or server are used by this replay. */
internal fun adaptiveWorkoutChecks(test: Instrumentation) {
    val replay = test.context.assets.open("adaptive-workout-replay.json").bufferedReader().use { JSONObject(it.readText()) }
    val fixtureDay = LocalDate.parse(replay.getString("today"))
    fun ids(array: JSONArray) = List(array.length()) { array.getLong(it) }
    val routine = ids(replay.getJSONArray("plan"))
    for (case in replay.getJSONArray("cases").objects()) {
        val history = case.getJSONArray("history").objects().mapIndexed { index, row ->
            val day = fixtureDay.minusDays(row.getLong("daysAgo"))
            val feeling = when (row.getString("after")) {
                "tooHard" -> WorkoutFeeling.TOO_HARD
                "manageable" -> WorkoutFeeling.MANAGEABLE
                "easy" -> WorkoutFeeling.EASY
                else -> error("Invalid fixture feeling")
            }
            WorkoutReflection("session-$index", day.toEpochDay(), day.toString(), "Strength", "hash", null, feeling,
                routine = ids(row.getJSONArray("ids")), dismissed = case.optBoolean("dismissed"))
        }
        val offer = latestHardReflection(history, routine, fixtureDay, !case.optBoolean("paused"),
            case.optBoolean("adjusted"), case.optBoolean("activeDraft"))
        check((offer != null) == case.getBoolean("offer")) { case.getString("name") }
    }

    val context = test.targetContext
    val accounts = context.getSharedPreferences("account", 0)
    val journal = context.getSharedPreferences("workout_reflections", 0)
    withTestPreferences(accounts, journal) {
        journal.edit().clear().commit()
        val server = "http://127.0.0.1:9"
        accounts.edit().clear().putLong("user_id", 710L).putString("server", server).putString("token", "test").commit()
        val owner = requireNotNull(context.todayAccount())
        val day = LocalDate.now()
        val yesterday = day.minusDays(1)
        val source = WorkoutReflection("session-hard", yesterday.toEpochDay(), yesterday.toString(), "Strength",
            "hash", null, WorkoutFeeling.TOO_HARD, routine)
        val items = routine.map { JSONObject().put("exercise_id", it) }
        fun seed(row: WorkoutReflection) {
            journal.edit().putString("710:$server", JSONArray().put(row.toJson()).toString()).commit()
        }
        seed(source.copy(routine = emptyList()))
        check(!context.workoutLearningEnabled())
        context.setWorkoutLearning(owner, true)
        check(context.workoutSuggestion(items, day) == null)
        seed(source)
        check(context.workoutSuggestion(items, day) == source)
        context.resolveWorkoutSuggestion(owner, source, day, 42, "lighter")
        check(context.workoutSuggestion(items, day) == null)
        check(context.lighterWorkoutSource(day, 42) == source.clientId)
        check(context.lighterWorkoutSource(day, 43) == null)
        val draft = WorkoutDraft("draft", "2026-12-10T12:00:00Z", day.toString(), "Practice", null, 42, "",
            mutableListOf(), lighterSource = source.clientId)
        val restored = WorkoutDraft.fromJson(draft.toJson())
        check(restored.currentLighterSource(context) == source.clientId)
        val outcome = source.copy(clientId = "outcome", day = day.toString(), after = WorkoutFeeling.MANAGEABLE,
            lighterSource = source.clientId)
        val saved = JSONArray(context.workoutReflections().map { it.toJson() }).put(outcome.toJson())
        journal.edit().putString("710:$server", saved.toString()).commit()
        context.clearWorkoutChoice(owner, day.minusDays(1))
        check(context.lighterWorkoutSource(day, 42) == source.clientId)
        accounts.edit().putLong("user_id", 711L).commit()
        context.clearWorkoutChoice(requireNotNull(context.todayAccount()), day)
        accounts.edit().putLong("user_id", 710L).commit()
        check(restored.currentLighterSource(context) == source.clientId)
        context.clearWorkoutChoice(owner, day)
        check(context.lighterWorkoutSource(day, 42) == null && restored.currentLighterSource(context) == null)
        check(context.workoutReflections().single { it.clientId == source.clientId }.dismissed)
        check(context.workoutReflections().single { it.clientId == outcome.clientId }.lighterSource == null)
        seed(source)
        context.resolveWorkoutSuggestion(owner, source, day, 42, null)
        check(context.workoutSuggestion(items, day) == null)
        accounts.edit().putLong("user_id", 711L).commit()
        check(!context.workoutLearningEnabled() && context.workoutReflections().isEmpty())
    }
}
