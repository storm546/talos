package jumpscan.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech

/**
 * Rest and interval timers (SPEC 9). A foreground service with a partial wake lock keeps counting, beeping and
 * vibrating with the screen off. Screens read [TimerState]; the service is the only writer.
 */
internal object TimerState {
    var kind = ""            // "rest", "interval" or "stopwatch"
    var labels: List<String> = emptyList()
    var details: List<String> = emptyList()
    var seconds: IntArray = IntArray(0)
    var work: BooleanArray = BooleanArray(0)
    var index = 0
    var completedWorkRounds = 0
    var phaseEnd = 0L        // elapsedRealtime of the end of the current phase
    var startedAt = 0L
    var finishedAt = 0L
    var running = false
    var paused = false
    var pausedAt = 0L

    private fun effectiveNow(now: Long) = if (paused) pausedAt else now
    fun remainingMs(now: Long = SystemClock.elapsedRealtime()) = (phaseEnd - effectiveNow(now)).coerceAtLeast(0)
    fun elapsedMs(now: Long = SystemClock.elapsedRealtime()) = (if (running) effectiveNow(now) else finishedAt) - startedAt

    /** Consume all elapsed deadlines. A skip cuts short only the phase that was current on entry. */
    fun advancePhases(now: Long, skip: Boolean = false) {
        if (!running || paused) return
        val initial = index
        while (index < seconds.size) {
            if (phaseEnd <= now) {
                if (work[index]) completedWorkRounds++
            } else if (skip && index == initial) {
                phaseEnd = now
            } else break
            index++
            if (index < seconds.size) phaseEnd += seconds[index] * 1000L
        }
    }
}

internal fun clock(ms: Long, roundUp: Boolean = true): String {
    val total = (ms.coerceAtLeast(0) + if (roundUp) 999 else 0) / 1000
    return if (total >= 3600) "%d:%02d:%02d".format(total / 3600, total / 60 % 60, total % 60) else "%d:%02d".format(total / 60, total % 60)
}

/** Spoken cues are on unless the user turned them off on the interval timer screen (SPEC 10.2). */
internal fun Context.voiceCues() = getSharedPreferences("timer", Context.MODE_PRIVATE).getBoolean("voice", true)

internal fun Context.startTimer(kind: String, labels: List<String>, details: List<String>, seconds: IntArray, work: BooleanArray) =
    startForegroundService(Intent(this, TimerService::class.java).setAction(TimerService.START).putExtra("kind", kind)
        .putExtra("labels", labels.toTypedArray()).putExtra("details", details.toTypedArray())
        .putExtra("seconds", seconds).putExtra("work", work))

internal fun Context.timerCommand(action: String, delta: Int = 0) {
    if (TimerState.running) startService(Intent(this, TimerService::class.java).setAction(action).putExtra("delta", delta))
}

class TimerService : Service() {
    companion object {
        const val START = "jumpscan.timer.START"
        const val ADJUST = "jumpscan.timer.ADJUST"
        const val SKIP = "jumpscan.timer.SKIP"
        const val PAUSE = "jumpscan.timer.PAUSE"
        const val RESUME = "jumpscan.timer.RESUME"
        const val STOP = "jumpscan.timer.STOP"
        private const val RUNNING_ID = 41
        private const val DONE_ID = 42
    }

    private val handler = Handler(Looper.getMainLooper())
    private var tone: ToneGenerator? = null
    private var wake: PowerManager.WakeLock? = null
    private var lastBeep = -1L
    private var voice: TextToSpeech? = null
    private var voiceReady = false
    private val tick = object : Runnable {
        override fun run() {
            step()
            if (TimerState.running) handler.postDelayed(this, 200)
        }
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val state = TimerState
        val now = SystemClock.elapsedRealtime()
        when (intent?.action) {
            ADJUST, PAUSE, STOP -> step(now, signal = false)
        }
        when (intent?.action) {
            START -> {
                handler.removeCallbacks(tick)
                state.kind = intent.getStringExtra("kind").orEmpty()
                state.labels = intent.getStringArrayExtra("labels")?.toList().orEmpty()
                state.details = intent.getStringArrayExtra("details")?.toList().orEmpty()
                state.seconds = intent.getIntArrayExtra("seconds") ?: IntArray(0)
                state.work = intent.getBooleanArrayExtra("work") ?: BooleanArray(state.seconds.size)
                state.index = 0
                state.completedWorkRounds = 0
                state.finishedAt = 0L
                state.startedAt = now
                state.phaseEnd = state.startedAt + (state.seconds.firstOrNull() ?: 0) * 1000L
                state.running = true
                state.paused = false
                state.pausedAt = 0L
                lastBeep = -1
                getSystemService(NotificationManager::class.java).cancel(DONE_ID)
                // Bounded: the plan plus a minute, or four hours for a stopwatch.
                val limit = if (state.seconds.isEmpty()) 4 * 3600_000L else state.seconds.sum() * 1000L + 60_000L
                wake?.takeIf { it.isHeld }?.release()
                wake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "jumpscan:timer")
                    .apply { setReferenceCounted(false); acquire(limit) }
                if (tone == null) tone = runCatching { ToneGenerator(AudioManager.STREAM_MUSIC, 90) }.getOrNull()
                if (voice == null && voiceCues()) voice = TextToSpeech(this) { status ->
                    voiceReady = status == TextToSpeech.SUCCESS &&
                        (voice?.setLanguage(resources.configuration.locales[0]) ?: TextToSpeech.LANG_NOT_SUPPORTED) >= TextToSpeech.LANG_AVAILABLE
                    if (voiceReady) cue(0)
                }
                val notification = running()
                if (Build.VERSION.SDK_INT >= 34) startForeground(RUNNING_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
                else startForeground(RUNNING_ID, notification)
                handler.post(tick)
            }
            ADJUST -> if (state.running) {
                // While paused the clock is frozen at pausedAt, so adjust against that, not the real time.
                val phaseNow = if (state.paused) state.pausedAt else now
                state.phaseEnd = maxOf(phaseNow + 1000, state.phaseEnd + intent.getIntExtra("delta", 0) * 1000L)
                notifyRunning()
            }
            SKIP -> step(now, skip = true)
            PAUSE -> if (state.running && !state.paused) {
                state.paused = true
                state.pausedAt = now
                handler.removeCallbacks(tick)
                notifyRunning()
            }
            RESUME -> if (state.running && state.paused) {
                val gap = now - state.pausedAt
                state.phaseEnd += gap
                state.startedAt += gap
                state.paused = false
                lastBeep = -1
                // The wake lock from START may have timed out during a long pause; renew it for what is left.
                val left = if (state.seconds.isEmpty()) 4 * 3600_000L else state.remainingMs() + state.seconds.drop(state.index + 1).sum() * 1000L + 60_000L
                wake?.acquire(left)
                handler.removeCallbacks(tick)
                handler.post(tick)
                notifyRunning()
            }
            STOP -> if (state.running) finish(alert = false, at = if (state.paused) state.pausedAt else now) else stopSelf()
            else -> if (!state.running) stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun step(now: Long = SystemClock.elapsedRealtime(), skip: Boolean = false, signal: Boolean = true) {
        val state = TimerState
        if (!state.running || state.paused || state.seconds.isEmpty()) return
        val previous = state.index
        state.advancePhases(now, skip)
        if (state.index == state.seconds.size) return finish(alert = signal, at = state.phaseEnd)
        if (previous != state.index) {
            lastBeep = -1
            if (signal) {
                tone?.startTone(if (state.work[state.index]) ToneGenerator.TONE_PROP_BEEP2 else ToneGenerator.TONE_PROP_ACK, 400)
                buzz(longArrayOf(0, 250))
                cue(state.index)
                notifyRunning()
            }
            return
        }
        val second = (state.phaseEnd - now + 999) / 1000
        if (signal && second != lastBeep && (second in 1..3 || second == 10L && state.seconds[state.index] >= 20)) {
            lastBeep = second
            if (second == 10L) say(getString(R.string.voice_ten_seconds)) else tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 120)
        }
    }

    private fun finish(alert: Boolean, at: Long) {
        val state = TimerState
        handler.removeCallbacks(tick)
        state.finishedAt = at
        state.running = false
        state.paused = false
        if (alert) {
            say(getString(if (state.kind == "rest") R.string.voice_rest_over else R.string.timer_done))
            tone?.startTone(ToneGenerator.TONE_CDMA_ALERT_CALL_GUARD, 900)
            buzz(longArrayOf(0, 400, 200, 400))
            channels()
            getSystemService(NotificationManager::class.java).notify(DONE_ID, Notification.Builder(this, "timer_done")
                .setSmallIcon(R.drawable.ic_timer).setContentTitle(getString(
                    if (state.kind == "rest") R.string.rest_done else R.string.timer_done))
                .setContentIntent(openApp()).setAutoCancel(true).setCategory(Notification.CATEGORY_ALARM).build())
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        wake?.takeIf { it.isHeld }?.release()
        // Let the final tone finish before the generator is released.
        handler.postDelayed({ if (!TimerState.running) { tone?.release(); tone = null; stopSelf() } }, 2500)
    }

    /** "Round 3 of 8" when a work phase starts, the phase name otherwise; rest timers only speak their end. */
    private fun cue(index: Int) {
        val state = TimerState
        if (state.kind != "interval" || index >= state.labels.size) return
        say(if (state.work.getOrElse(index) { false }) state.details[index] else state.labels[index])
    }

    private fun say(words: String) {
        if (voiceReady && voiceCues()) voice?.speak(words, TextToSpeech.QUEUE_FLUSH, null, "timer")
    }

    private fun buzz(pattern: LongArray) {
        val vibrator = if (Build.VERSION.SDK_INT >= 31) getSystemService(VibratorManager::class.java).defaultVibrator
            else @Suppress("DEPRECATION") getSystemService(Vibrator::class.java)
        vibrator?.vibrate(VibrationEffect.createWaveform(pattern, -1))
    }

    private fun channels() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("timer", getString(R.string.timer_channel), NotificationManager.IMPORTANCE_LOW))
        manager.createNotificationChannel(NotificationChannel("timer_done", getString(R.string.timer_done_channel),
            NotificationManager.IMPORTANCE_HIGH).apply { setSound(null, null); enableVibration(true) })
    }

    private fun openApp() = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    private fun running(): Notification {
        channels()
        val state = TimerState
        val stopwatch = state.seconds.isEmpty()
        val wall = System.currentTimeMillis()
        val builder = Notification.Builder(this, "timer").setSmallIcon(R.drawable.ic_timer).setOngoing(true).setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_STOPWATCH).setContentIntent(openApp())
        if (state.paused) {
            builder.setContentTitle(getString(R.string.timer_paused))
                .setContentText(if (stopwatch) getString(R.string.timer_elapsed, clock(state.elapsedMs(), roundUp = false))
                    else getString(R.string.timer_paused_remaining, clock(state.remainingMs())))
        } else {
            builder.setContentTitle(state.labels.getOrNull(state.index) ?: getString(R.string.timer_title))
                .setContentText(state.details.getOrNull(state.index).orEmpty())
                .setUsesChronometer(true).setChronometerCountDown(!stopwatch)
                .setWhen(if (stopwatch) wall - state.elapsedMs() else wall + state.remainingMs())
        }
        if (state.kind != "rest") builder.addAction(Notification.Action.Builder(null, getString(if (state.paused) R.string.timer_resume else R.string.timer_pause),
                PendingIntent.getService(this, 2, Intent(this, TimerService::class.java)
                    .setAction(if (state.paused) RESUME else PAUSE), PendingIntent.FLAG_IMMUTABLE)).build())
        return builder.addAction(Notification.Action.Builder(null, getString(R.string.timer_stop), PendingIntent.getService(this, 1,
                Intent(this, TimerService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE)).build())
            .build()
    }

    private fun notifyRunning() = getSystemService(NotificationManager::class.java).notify(RUNNING_ID, running())

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        wake?.takeIf { it.isHeld }?.release()
        tone?.release()
        voice?.shutdown()
        super.onDestroy()
    }
}
