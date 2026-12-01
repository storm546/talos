package jumpscan.app

import android.animation.ArgbEvaluator
import android.animation.ValueAnimator
import android.os.Build
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView

/**
 * A tap scale for the check-in: each step says what it means, the picked step fills and pops with a haptic tick,
 * and the caption beside the question names the choice. [words] has one entry per value in [values]; [small] steps
 * show only their number (for the 0–10 effort scale) and the caption carries the word. [optional] lets a second tap
 * clear the choice. [value] reads the current choice, null when nothing is picked.
 */
internal class ScalePicker(val value: () -> Int?)

internal fun MainActivity.scalePicker(question: String, values: IntRange, words: List<String>, initial: Int?,
                                      small: Boolean = false, optional: Boolean = false,
                                      parent: LinearLayout = page): ScalePicker {
    val head = row(parent, center = true).apply { setPadding(0, dp(18), 0, dp(8)) }
    text(question, 16, parent = head).layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    val caption = text("", 14, getColor(R.color.muted), head).apply {
        instrumentType(display = true)
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    val strip = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
    parent.addView(strip, LinearLayout.LayoutParams(-1, -2))
    val rest = getColor(R.color.hover); val picked = getColor(R.color.signal)
    val ink = getColor(R.color.ink); val onPicked = getColor(R.color.on_action); val muted = getColor(R.color.muted)
    var current = initial?.takeIf { it in values }
    val steps = values.mapIndexed { index, score ->
        LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            minimumHeight = dp(if (small) 48 else 64)
            setPadding(0, dp(6), 0, dp(6))
            background = shape(rest, 10)
            isClickable = true; isFocusable = true
            contentDescription = "$question: $score, ${words[index]}"
            addView(TextView(context).apply {
                text = score.toString(); textSize = if (small) 16f else 20f; gravity = Gravity.CENTER
                instrumentType(display = true, numeric = true)
            })
            if (!small) addView(TextView(context).apply {
                text = words[index]; textSize = 11f; gravity = Gravity.CENTER; maxLines = 2
                setPadding(dp(2), dp(2), dp(2), 0)
            })
            pressFeedback()
            strip.addView(this, LinearLayout.LayoutParams(0, -2, 1f).apply { if (index > 0) marginStart = dp(if (small) 3 else 6) })
        }
    }
    fun paint(animate: Boolean) {
        steps.forEachIndexed { index, step ->
            val on = values.first + index == current
            val from = (step.background as? android.graphics.drawable.GradientDrawable)?.color?.defaultColor ?: rest
            val to = if (on) picked else rest
            if (animate && from != to && ValueAnimator.areAnimatorsEnabled()) ValueAnimator.ofObject(ArgbEvaluator(), from, to).apply {
                duration = 180; interpolator = settle
                addUpdateListener { step.background = shape(it.animatedValue as Int, 10) }
            }.start() else step.background = shape(to, 10)
            for (i in 0 until step.childCount) (step.getChildAt(i) as TextView).setTextColor(when {
                on -> onPicked; i == 0 -> ink; else -> muted })
            step.isSelected = on
        }
        val chosen = current
        caption.text = if (chosen == null) "" else words[chosen - values.first]
        caption.setTextColor(if (chosen == null) muted else ink)
    }
    steps.forEachIndexed { index, step ->
        step.setOnClickListener {
            val score = values.first + index
            current = if (optional && current == score) null else score
            paint(animate = true)
            if (current != null) { step.bump(); caption.bump() }
            step.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CLOCK_TICK)
        }
    }
    paint(animate = false)
    return ScalePicker { current }
}
