package jumpscan.app

import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.LinearLayout
import android.widget.RadioButton

/**
 * A check-in scale with one checked choice and a clear action for optional answers. [words] has one label per score.
 * The longer effort scale shows numbers while its selection summary and accessibility labels give their meaning.
 */
internal class ScalePicker(val value: () -> Int?)

internal fun MainActivity.scalePicker(question: String, values: IntRange, words: List<String>, initial: Int?,
                                      small: Boolean = false, optional: Boolean = false,
                                      parent: LinearLayout = page): ScalePicker {
    text(question, 17, parent = parent).apply {
        instrumentType(display = true)
        setPadding(0, dp(18), 0, dp(8))
        if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
    }
    val selectedAnswer = if (small || optional) text("", 14, parent = parent).apply {
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        setPadding(0, 0, 0, dp(8))
    } else null

    val scale = resources.configuration
    val gap = 6
    val target = when {
        scale.fontScale > 1.3f -> if (small) 66 else 118
        else -> 48
    }
    val contentWidth = (scale.screenWidthDp - 36).coerceAtLeast(target)
    val columns = ((contentWidth + gap) / (target + gap)).coerceAtLeast(1)
    val rowCount = (values.count() + columns - 1) / columns
    val columnsPerRow = (values.count() + rowCount - 1) / rowCount
    var current = initial?.takeIf { it in values }
    val steps = values.chunked(columnsPerRow).flatMapIndexed { rowIndex, scores ->
        val line = row(parent).apply {
            if (rowIndex > 0) setPadding(0, dp(gap), 0, 0)
        }
        scores.mapIndexed { column, score ->
            val word = words[score - values.first]
            // Effort descriptions already include their score.
            val answer = if (small) word else "$score, $word"
            RadioButton(this).apply {
                segment()
                text = if (small) score.toString() else "$score\n$word"
                textSize = if (small) 16f else 13f
                setPadding(dp(4), dp(6), dp(4), dp(6))
                contentDescription = "$question: $answer"
                line.addView(this, LinearLayout.LayoutParams(0, -2, 1f).apply {
                    if (column > 0) marginStart = dp(gap)
                })
            }
        }
    }
    val clear = if (optional) button(getString(R.string.scale_clear_effort), parent = parent, look = ActionTone.TEXT) {} else null
    fun paint() {
        steps.forEachIndexed { index, step -> step.isChecked = values.first + index == current }
        selectedAnswer?.text = current?.let { words[it - values.first] }
            ?: if (optional) getString(R.string.scale_optional) else ""
        clear?.isEnabled = current != null
    }
    clear?.setOnClickListener {
        current = null
        paint()
    }
    steps.forEachIndexed { index, step ->
        step.setOnClickListener {
            val score = values.first + index
            current = if (optional && current == score) null else score
            paint()
            step.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CLOCK_TICK)
        }
    }
    paint()
    return ScalePicker { current }
}
