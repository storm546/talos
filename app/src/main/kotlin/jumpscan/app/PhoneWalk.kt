package jumpscan.app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorManager
import android.os.Build
import android.os.SystemClock
import org.json.JSONObject
import java.time.LocalDate
import java.util.UUID

/** Counter readings are cumulative since boot. Only consecutive readings during this walk give a delta. */
internal class PhoneWalkSteps(private val startNanos: Long) {
    var count: Long? = null
        private set
    var partial = false
        private set
    private var lastTime = Long.MIN_VALUE
    private var lastCounter: Long? = null

    fun sample(nanos: Long, value: Float, detector: Boolean) {
        if (nanos < startNanos || nanos <= lastTime || !value.isFinite()) return
        if (detector) {
            if (value != 1f) return
            count = (count ?: 0) + 1
        } else {
            if (value < 0 || value >= Int.MAX_VALUE.toFloat() || value != value.toInt().toFloat()) return
            val counter = value.toLong()
            val previous = lastCounter
            if (previous != null) {
                if (counter < previous) partial = true
                else count = (count ?: 0) + (counter - previous)
            }
            lastCounter = counter
        }
        lastTime = nanos
    }
}

internal fun Context.canCountPhoneSteps() = Build.VERSION.SDK_INT < 29 ||
    checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED

internal fun Context.phoneStepSensor(): Sensor? = getSystemService(SensorManager::class.java).let { manager ->
    manager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER, true) ?: manager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
    ?: manager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR, true) ?: manager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
}

// Some devices advertise the hardware feature but hide the sensor until activity permission is granted.
internal fun Context.phoneStepHardwareAvailable() = phoneStepSensor() != null || (!canCountPhoneSteps() &&
    (packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_STEP_COUNTER) ||
        packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_STEP_DETECTOR)))

internal const val WALK_ACTIVE = "phone_walk.active"
internal const val WALK_REVIEW = "phone_walk.review"
internal const val WALK_LAST = "phone_walk.last"
internal const val WALK_FAILURE = "phone_walk.failed"

/** Only the summary becomes persistent. Never store individual readings, routes or the phone's lifetime total. */
internal data class PhoneWalkSummary(val id: String, val date: LocalDate, val seconds: Long, val steps: Long?, val partial: Boolean) {
    fun encode(): String = JSONObject().put("id", id).put("date", date.toString()).put("seconds", seconds)
        .put("steps", steps ?: JSONObject.NULL).put("partial", partial).toString()

    companion object {
        fun read(store: SharedPreferences, key: String): PhoneWalkSummary? {
            val encoded = store.getString(key, null) ?: return null
            return runCatching {
                val json = JSONObject(encoded)
                PhoneWalkSummary(json.getString("id"), LocalDate.parse(json.getString("date")), json.getLong("seconds"),
                    if (json.isNull("steps")) null else json.getLong("steps"), json.getBoolean("partial"))
            }.getOrNull()
        }
    }
}

/** Service and activity callbacks run on the main thread in the same process. No session restarts after death. */
internal class PhoneWalkSession(val owner: SharedPreferences, val startNanos: Long = SystemClock.elapsedRealtimeNanos()) {
    val id: String = UUID.randomUUID().toString()
    val steps = PhoneWalkSteps(startNanos)
    val startMs get() = startNanos / 1_000_000

    fun finish(endMs: Long = SystemClock.elapsedRealtime(), date: LocalDate = LocalDate.now()) {
        if (owner.getString(WALK_ACTIVE, null) == id) {
            val summary = PhoneWalkSummary(id, date, ((endMs - startMs) / 1000).coerceAtLeast(0), steps.count, steps.partial)
            owner.edit().remove(WALK_ACTIVE).putString(WALK_REVIEW, summary.encode()).apply()
        }
    }

    companion object {
        var current: PhoneWalkSession? = null
            private set

        fun start(context: Context, owner: SharedPreferences): Boolean {
            if (current != null || context.starterStore() !== owner || owner.contains(WALK_REVIEW)) return false
            val walk = PhoneWalkSession(owner)
            current = walk
            owner.edit().putString(WALK_ACTIVE, walk.id).remove(WALK_FAILURE).apply()
            return try {
                context.startForegroundService(Intent(context, PhoneWalkService::class.java)
                    .setAction(PhoneWalkService.START).putExtra("walk", walk.id))
                true
            } catch (_: IllegalStateException) {
                fail(walk)
                false
            } catch (_: SecurityException) {
                fail(walk)
                false
            }
        }

        fun fail(walk: PhoneWalkSession) {
            if (walk.owner.getString(WALK_ACTIVE, null) == walk.id) {
                walk.owner.edit().remove(WALK_ACTIVE).putBoolean(WALK_FAILURE, true).apply()
            }
            release(walk)
        }

        fun release(walk: PhoneWalkSession) {
            if (current === walk) current = null
        }

        fun cancel(context: Context, owner: SharedPreferences) {
            val walk = current?.takeIf { it.owner === owner } ?: return
            walk.owner.edit().remove(WALK_ACTIVE).apply()
            release(walk)
            context.stopService(Intent(context, PhoneWalkService::class.java))
        }
    }
}
