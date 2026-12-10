package jumpscan.app

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager

class PhoneWalkService : Service(), SensorEventListener, SharedPreferences.OnSharedPreferenceChangeListener {
    companion object {
        internal const val START = "jumpscan.phonewalk.START"
        internal const val FINISH = "jumpscan.phonewalk.FINISH"
        private const val CHANNEL = "phone_walk"
        private const val NOTIFICATION = 48
    }

    private val sensors by lazy { getSystemService(SensorManager::class.java) }
    private val account by lazy { getSharedPreferences("account", Context.MODE_PRIVATE) }
    private var recording: PhoneWalkSession? = null
    private var detectorLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val walk = PhoneWalkSession.current
        val id = intent?.getStringExtra("walk")
        if (intent?.action == START && id != null) {
            if (walk != null && (walk.id != id || recording === walk)) return START_NOT_STICKY
            // Cancel may arrive before Android delivers START. Fulfil the foreground-service contract
            // even then, and leave immediately without registering a sensor.
            val listening = try {
                promote(id)
                walk != null && walk.owner === starterStore() && canCountPhoneSteps() && listen(walk)
            } catch (_: SecurityException) {
                false
            } catch (_: IllegalStateException) {
                false
            }
            if (!listening) {
                walk?.let(PhoneWalkSession::fail)
                stopRecording()
            }
        } else if (walk == null) {
            stopSelf(startId)
        } else if (intent?.action == FINISH && walk.id == id) {
            if (walk.owner === starterStore()) walk.finish()
            PhoneWalkSession.release(walk)
            stopRecording()
        }
        return START_NOT_STICKY
    }

    private fun promote(id: String) {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, getString(R.string.phone_walk_title), NotificationManager.IMPORTANCE_LOW))
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("talos://tool/cardio"), this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val stop = Intent(this, PhoneWalkService::class.java).setAction(FINISH)
            .setData(Uri.parse("talos://phone-walk/" + id)).putExtra("walk", id)
        val notification = Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_conditioning)
            .setContentTitle(getString(R.string.phone_walk_recording)).setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE).setUsesChronometer(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE))
            .addAction(Notification.Action.Builder(null, getString(R.string.timer_stop),
                PendingIntent.getService(this, 0, stop, PendingIntent.FLAG_IMMUTABLE)).build())
        if (Build.VERSION.SDK_INT >= 31) notification.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        if (Build.VERSION.SDK_INT >= 34) startForeground(NOTIFICATION, notification.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH)
        else startForeground(NOTIFICATION, notification.build())
    }

    @SuppressLint("MissingPermission", "WakelockTimeout") // Held only for a user-started walk on detector-only hardware.
    private fun listen(walk: PhoneWalkSession): Boolean {
        val sensor = phoneStepSensor() ?: return false
        detach()
        recording = walk
        walk.stopSensor = ::stopRecording
        // Counters retain cumulative steps in hardware while the CPU sleeps. A non-wake detector emits individual events.
        if (sensor.type == Sensor.TYPE_STEP_DETECTOR && !sensor.isWakeUpSensor) {
            detectorLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Talos:PhoneWalkDetector").also { it.acquire() }
        }
        account.registerOnSharedPreferenceChangeListener(this)
        return sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL, 0)
    }

    override fun onSensorChanged(event: SensorEvent) {
        val walk = recording ?: return
        if (walk !== PhoneWalkSession.current || event.values.isEmpty()) return
        walk.steps.sample(event.timestamp, event.values[0], event.sensor.type == Sensor.TYPE_STEP_DETECTOR)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    override fun onSharedPreferenceChanged(sharedPreferences: SharedPreferences?, key: String?) {
        val walk = recording ?: return
        if (walk.owner !== starterStore()) PhoneWalkSession.cancel(walk.owner)
    }

    private fun detach() {
        sensors.unregisterListener(this)
        account.unregisterOnSharedPreferenceChangeListener(this)
        detectorLock?.let { if (it.isHeld) it.release() }
        detectorLock = null
        recording?.stopSensor = null
        recording = null
    }

    private fun stopRecording() {
        detach()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        recording?.let(PhoneWalkSession::release)
        detach()
        super.onDestroy()
    }
}
