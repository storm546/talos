package jumpscan.app

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.SystemClock
import android.provider.Settings
import android.widget.LinearLayout
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

internal const val PHONE_WALK_PERMISSION = 76

internal fun MainActivity.phoneWalkHome() {
    val store = starterStore()
    val walk = PhoneWalkSession.current?.takeIf { it.owner === store }
    layout(getString(R.string.phone_walk_title), "phone_walk")
    if (walk != null) {
        phoneWalkLive(walk)
        return
    }

    val last = PhoneWalkSummary.read(store, WALK_LAST)
    val review = PhoneWalkSummary.read(store, WALK_REVIEW)
    if (review != null) {
        val panel = card()
        text(getString(R.string.phone_walk_review), 19, parent = panel)
        phoneWalkSummary(review, panel)
        button(getString(if (last == null) R.string.phone_walk_save else R.string.phone_walk_replace),
            primary = true, parent = panel) {
            if (starterStore() === store && PhoneWalkSummary.read(store, WALK_REVIEW)?.id == review.id &&
                PhoneWalkSummary.read(store, WALK_LAST)?.id == last?.id) {
                store.edit().putString(WALK_LAST, review.encode()).remove(WALK_REVIEW).apply()
            }
            phoneWalkHome()
        }.tag = "phone-walk-save"
        button(getString(R.string.phone_walk_discard), parent = panel, look = ActionTone.TEXT) {
            if (starterStore() === store && PhoneWalkSummary.read(store, WALK_REVIEW)?.id == review.id)
                store.edit().remove(WALK_REVIEW).apply()
            phoneWalkHome()
        }.tag = "phone-walk-discard"
    } else {
        text(getString(R.string.phone_walk_intro), 16)
        if (store.contains(WALK_ACTIVE)) notice(getString(R.string.phone_walk_interrupted)).apply { tag = "phone-walk-interrupted" }
        if (store.getBoolean(WALK_FAILURE, false)) notice(getString(R.string.phone_walk_failed))
        when {
            !phoneStepHardwareAvailable() -> {
                text(getString(R.string.phone_walk_no_sensor), 16).tag = "phone-walk-unavailable"
                button(getString(R.string.ui_today)) { home() }
            }
            !canCountPhoneSteps() -> phoneWalkPermission(store)
            else -> button(getString(R.string.phone_walk_start), primary = true) {
                if (starterStore() === store && canCountPhoneSteps()) PhoneWalkSession.start(this, store)
                phoneWalkHome()
            }.tag = "phone-walk-start"
        }
    }

    if (last != null) {
        val panel = card()
        text(getString(R.string.phone_walk_last), 19, parent = panel).tag = "phone-walk-last"
        phoneWalkSummary(last, panel)
        if (canMarkWalk(store, last)) button(getString(R.string.phone_walk_mark), parent = panel) {
            if (starterStore() === store && canMarkWalk(store, last)) {
                store.setEverydayChoice(last.date, EverydayChoice(EverydayAction.WALK, true))
                snack(getString(R.string.everyday_done))
            }
            phoneWalkHome()
        }.tag = "phone-walk-mark"
    }
}

internal fun MainActivity.phoneWalkPermission(store: SharedPreferences) {
    val permissionDenied = getSharedPreferences("permissions", android.content.Context.MODE_PRIVATE)
        .getBoolean("phone_walk_denied", false)
    text(getString(if (permissionDenied) R.string.phone_walk_denied else R.string.phone_walk_permission),
        15).tag = "phone-walk-permission-info"
    if (permissionDenied && !shouldShowRequestPermissionRationale(Manifest.permission.ACTIVITY_RECOGNITION)) {
        button(getString(R.string.phone_walk_settings)) {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
        }.tag = "phone-walk-settings"
    } else button(getString(R.string.phone_walk_allow), primary = true) {
        if (starterStore() === store)
            requestPermissions(arrayOf(Manifest.permission.ACTIVITY_RECOGNITION), PHONE_WALK_PERMISSION)
    }.tag = "phone-walk-allow"
    if (permissionDenied) button(getString(R.string.ui_today), look = ActionTone.TEXT) { home() }
}

private fun canMarkWalk(store: SharedPreferences, last: PhoneWalkSummary) = last.date == LocalDate.now() &&
    store.everydayChoice(last.date) == EverydayChoice(EverydayAction.WALK, false) &&
    PhoneWalkSummary.read(store, WALK_LAST)?.id == last.id

private fun MainActivity.phoneWalkSummary(summary: PhoneWalkSummary, panel: LinearLayout) {
    val date = summary.date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale))
    text(getString(R.string.phone_walk_when, date, clock(summary.seconds * 1000)), 15, parent = panel)
    text(summary.steps?.let { getString(R.string.phone_walk_count, it) } ?: getString(R.string.phone_walk_no_count),
        18, parent = panel)
    if (summary.partial) text(getString(R.string.phone_walk_partial), 14, parent = panel)
}

private fun MainActivity.phoneWalkLive(walk: PhoneWalkSession) {
    val panel = card(hero = true)
    text(getString(R.string.phone_walk_recording), 18, getColor(R.color.on_hero), panel)
    val count = text("", 28, getColor(R.color.signal), panel).apply { tag = "phone-walk-live-count" }
    val time = text("", 20, getColor(R.color.on_hero), panel)
    val hint = text(getString(R.string.phone_walk_live_hint), 14)
    ticker(time) {
        if (PhoneWalkSession.current !== walk) return@ticker phoneWalkHome()
        val steps = walk.steps.count
        count.text = steps?.let { getString(R.string.phone_walk_count, it) } ?: getString(R.string.phone_walk_waiting)
        time.text = clock(SystemClock.elapsedRealtime() - walk.startMs, roundUp = false)
        if (walk.steps.partial) hint.setText(R.string.phone_walk_partial)
    }
    button(getString(R.string.phone_walk_finish), primary = true) {
        if (PhoneWalkSession.current === walk && starterStore() === walk.owner)
            startService(Intent(this, PhoneWalkService::class.java).setAction(PhoneWalkService.FINISH).putExtra("walk", walk.id))
    }.tag = "phone-walk-finish"
    button(getString(R.string.phone_walk_cancel), look = ActionTone.TEXT) {
        if (starterStore() === walk.owner) PhoneWalkSession.cancel(walk.owner)
        phoneWalkHome()
    }.tag = "phone-walk-cancel"
    if (!getSystemService(NotificationManager::class.java).areNotificationsEnabled()) {
        button(getString(R.string.phone_walk_notifications), look = ActionTone.TEXT) {
            startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
        }
    }
}
