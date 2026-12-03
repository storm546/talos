package jumpscan.app

import android.content.Context
import android.widget.LinearLayout

internal fun Context.setupDone(): Boolean =
    getSharedPreferences("getting_started", Context.MODE_PRIVATE).getBoolean("done", false)

internal fun MainActivity.setupCard(parent: LinearLayout) {
    val panel = card(parent)
    text(getString(R.string.setup_title), 17, parent = panel).instrumentType(display = true)
    val actions = row(panel, center = true)
    button(getString(R.string.setup_open), parent = actions, look = ActionTone.TONAL) { gettingStarted() }
        .layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    button(getString(R.string.setup_skip), parent = actions, look = ActionTone.TEXT) { finishSetup() }
        .layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginStart = dp(8) }
}

internal fun MainActivity.gettingStarted() {
    layout(getString(R.string.setup_title), "setup")
    text(getString(R.string.setup_intro), 15)
    val options = settingsGroup()
    settingRow("training", getString(R.string.setup_equipment), getString(R.string.ob_why_equipment), options) {
        editExerciseKit { gettingStarted() }
    }
    divider(options)
    settingRow("form", getString(R.string.setup_camera), getString(R.string.ob_why_camera), options) {
        filmingGuide { gettingStarted() }
    }
    divider(options)
    settingRow("checkin", getString(R.string.setup_health), getString(R.string.ob_why_health), options) {
        connectHealth { gettingStarted() }
    }
    button(getString(R.string.setup_done), primary = true) { finishSetup() }
}

private fun MainActivity.finishSetup() {
    getSharedPreferences("getting_started", Context.MODE_PRIVATE).edit().putBoolean("done", true).apply()
    home()
}
