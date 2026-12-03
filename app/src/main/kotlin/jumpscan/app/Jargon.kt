package jumpscan.app

import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.RippleDrawable
import android.view.View
import android.widget.LinearLayout

/**
 * One-tap plain-language glossary. Mirrors [howMeasured] so the interaction feels the same: a
 * "What does this mean?" row expands in place and the explanation stays on the screen. The words
 * live in strings_onboarding.xml (Bulgarian and English), so any screen can reuse a term later.
 */
internal fun MainActivity.whatMeans(term: String, explanation: String, parent: LinearLayout = page) {
    val head = row(parent, center = true).apply {
        minimumHeight = dp(48)
        isClickable = true
        isFocusable = true
        foreground = RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), null, shape(Color.TRANSPARENT, 0))
    }
    val label = text(getString(R.string.what_means), 14, getColor(R.color.accent), head).apply {
        instrumentType(display = true)
        compoundDrawablePadding = dp(10)
        setCompoundDrawablesRelativeWithIntrinsicBounds(lineIcon("info", currentTextColor), null, null, null)
        layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    }
    val chevron = android.widget.ImageView(this).apply {
        setImageDrawable(lineIcon("chevron", getColor(R.color.muted)))
        rotation = 90f
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    head.addView(chevron, LinearLayout.LayoutParams(dp(18), dp(18)))
    val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; visibility = View.GONE }
    parent.addView(body, LinearLayout.LayoutParams(-1, -2))
    text(term, 15, getColor(R.color.ink), body).apply { instrumentType(display = true); setPadding(0, dp(8), 0, 0) }
    text(explanation, 13, getColor(R.color.muted), body).apply { setPadding(0, dp(2), 0, dp(4)) }
    fun state() {
        val open = body.visibility == View.VISIBLE
        chevron.animate().rotation(if (open) -90f else 90f).setDuration(180).start()
        if (android.os.Build.VERSION.SDK_INT >= 30)
            head.stateDescription = getString(if (open) R.string.expanded else R.string.collapsed)
    }
    head.contentDescription = label.text
    state()
    head.setOnClickListener {
        body.visibility = if (body.visibility == View.VISIBLE) View.GONE else View.VISIBLE
        state()
        body.arrive()
    }
}

/** A glossary row for a single term, using the paired term/explanation strings from the glossary. */
internal fun MainActivity.glossary(term: Int, explanation: Int, parent: LinearLayout = page) =
    whatMeans(getString(term), getString(explanation), parent)