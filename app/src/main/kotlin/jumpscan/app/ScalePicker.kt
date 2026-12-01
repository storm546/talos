package jumpscan.app

import android.os.Build
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView

/**
 * A tap scale for the check-in: each step says what it means, the picked step becomes a yellow plate and pops with a
 * haptic tick, and the tag beside the question names the choice. [words] has one entry per value in [values]; [small]
 * steps show only their number (the 0–10 effort scale) and the tag carries the word. [optional] lets a second tap
 * clear the choice. [value] reads the current choice, null when nothing is picked.
 */
internal class ScalePicker(val value: () -> Int?)

internal fun MainActivity.scalePicker(question: String, values: IntRange, words: List<String>, initial: Int?,
                                      small: Boolean = false, optional: Boolean = false,
                                      parent: LinearLayout = page): ScalePicker {
    val head = row(parent, center = true).apply { setPadding(0, dp(18), 0, dp(8)) }
    text(question, 17, parent = head).apply { instrumentType(display = true); isAllCaps = true }
        .layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    val tag = text("", 12, getColor(R.color.on_action), head).apply {
        instrumentType(display = true); isAllCaps = true
        setPadding(dp(6), dp(2), dp(6), dp(2))
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginStart = dp(8) }
    }
    val strip = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
    parent.addView(strip, LinearLayout.LayoutParams(-1, -2))
    val signal = getColor(R.color.signal); val surface = getColor(R.color.surface)
    val onSignal = getColor(R.color.on_action); val ink = getColor(R.color.ink); val muted = getColor(R.color.muted)
    val picked = ironStates(signal, signal, getColor(R.color.signal_shadow), 3)
    var current = initial?.takeIf { it in values }
    val steps = values.mapIndexed { index, score ->
        LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            minimumHeight = dp(if (small) 48 else 66)
            setPadding(0, dp(6), 0, dp(9))
            isClickable = true; isFocusable = true
            contentDescription = "$question: $score, ${words[index]}"
            addView(TextView(context).apply {
                text = score.toString(); textSize = if (small) 15f else 20f; gravity = Gravity.CENTER
                typeface = resources.getFont(R.font.jetbrainsmono_bold)
            })
            if (!small) addView(TextView(context).apply {
                text = words[index]; textSize = 10f; gravity = Gravity.CENTER; maxLines = 2; isAllCaps = true
                instrumentType(display = true)
                setPadding(dp(2), dp(3), dp(2), 0)
            })
            pressFeedback()
            strip.addView(this, LinearLayout.LayoutParams(0, -2, 1f).apply { if (index > 0) marginStart = dp(if (small) 3 else 6) })
        }
    }
    fun paint() {
        steps.forEachIndexed { index, step ->
            val on = values.first + index == current
            step.background = if (on) picked.constantState!!.newDrawable().mutate() else ironStates(surface, radius = 3)
            for (i in 0 until step.childCount) (step.getChildAt(i) as TextView).setTextColor(when {
                on -> onSignal; i == 0 -> ink; else -> muted })
            step.isSelected = on
        }
        val chosen = current
        tag.text = if (chosen == null) (if (optional) getString(R.string.scale_optional) else "") else words[chosen - values.first]
        tag.background = if (chosen == null) null else shape(signal, 2)
        tag.setTextColor(if (chosen == null) muted else onSignal)
    }
    steps.forEachIndexed { index, step ->
        step.setOnClickListener {
            val score = values.first + index
            current = if (optional && current == score) null else score
            paint()
            if (current != null) { step.bump(); tag.bump() }
            step.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CLOCK_TICK)
        }
    }
    paint()
    return ScalePicker { current }
}
