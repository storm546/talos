package jumpscan.app

import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.StateListDrawable
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.ScrollView

private const val CONTENT_MAX_DP = 720
private const val RAIL_WIDTH_DP = 112
private const val RAIL_WINDOW_WIDTH_DP = 840
private const val RAIL_WINDOW_HEIGHT_DP = 480

/** Cap the existing shell, including its fixed dock controls. The page stays a direct child of its ScrollView. */
internal fun MainActivity.adaptiveWindow(shell: LinearLayout, bottom: View?, rail: View?): LinearLayout {
    val centered = object : FrameLayout(this) {
        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            shell.layoutParams.width = minOf(dp(CONTENT_MAX_DP), MeasureSpec.getSize(widthMeasureSpec))
            super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        }
    }.apply {
        addView(shell, FrameLayout.LayoutParams(-1, -1, Gravity.TOP or Gravity.CENTER_HORIZONTAL))
    }
    val scrollRail = rail?.let { items ->
        ScrollView(this).apply {
            tag = "navigation-rail"
            isFillViewport = true
            visibility = View.GONE
            addView(items, FrameLayout.LayoutParams(-1, -2))
        }
    }
    return object : LinearLayout(this) {
        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val usableWidth = MeasureSpec.getSize(widthMeasureSpec) - paddingLeft - paddingRight
            val windowHeight = MeasureSpec.getSize(heightMeasureSpec)
            // The height uses the window, without subtracting keyboard insets a second time.
            val expanded = usableWidth >= dp(RAIL_WINDOW_WIDTH_DP) && windowHeight >= dp(RAIL_WINDOW_HEIGHT_DP)
            if (scrollRail != null && bottom != null && (scrollRail.visibility == View.VISIBLE) != expanded) {
                val oldNav = if (expanded) bottom else scrollRail
                val newNav = if (expanded) scrollRail else bottom
                val focusedTab = oldNav.findFocus()?.tag
                oldNav.visibility = View.GONE
                newNav.visibility = View.VISIBLE
                if (focusedTab != null) newNav.findViewWithTag<View>(focusedTab)?.post {
                    if (newNav.isShown) newNav.findViewWithTag<View>(focusedTab)?.requestFocus()
                }
            }
            super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        }
    }.apply {
        orientation = LinearLayout.HORIZONTAL
        setBackgroundColor(getColor(R.color.paper))
        if (scrollRail != null) {
            val railWidth = if (resources.configuration.fontScale >= 1.5f) 144 else RAIL_WIDTH_DP
            addView(scrollRail, LinearLayout.LayoutParams(dp(railWidth), -1))
        }
        addView(centered, LinearLayout.LayoutParams(0, -1, 1f))
        if (bottom != null) shell.addView(bottom, LinearLayout.LayoutParams(-1, -2))
    }
}

internal fun MainActivity.navigation(destinations: List<UiTile>, selected: Int, previous: Int,
                                     rail: Boolean = false) = LinearLayout(this).also { bar ->
    bar.setBackgroundColor(getColor(R.color.surface))
    val stacked = !rail && resources.configuration.fontScale >= 1.5f && destinations.size > 3
    bar.orientation = if (rail || stacked) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL
    bar.setPadding(dp(6), dp(if (rail) 12 else 4), dp(6), dp(4))
    if (!rail) bar.tag = "navigation-bottom"
    var tabs = bar
    destinations.forEachIndexed { index, target ->
        if (stacked && index % 3 == 0) {
            tabs = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
            bar.addView(tabs, LinearLayout.LayoutParams(-1, -2))
        }
        val active = index == selected
        val tint = getColor(if (active) R.color.accent else R.color.muted)
        val tab = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER }
        if (rail) {
            bar.addView(tab, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })
        } else tabs.addView(tab, LinearLayout.LayoutParams(0, -2, 1f))
        val mark = View(this).apply { background = shape(tint, 2); alpha = if (active) 1f else 0f }
        tab.addView(mark, LinearLayout.LayoutParams(dp(24), dp(3)))
        val control = styleButton(Button(this), false).apply {
            text = getString(target.label)
            textSize = 12f
            setTextColor(tint)
            val selection = if (active && rail) shape(getColor(R.color.tonal), 8) else null
            background = android.graphics.drawable.RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), selection, shape(Color.WHITE, 10))
            setPadding(dp(if (rail) 4 else 0), dp(5), dp(if (rail) 4 else 0), dp(4))
            setCompoundDrawablesRelativeWithIntrinsicBounds(null, lineIcon(target.icon, tint), null, null)
            isSelected = active
            tag = "navigation-tab-${target.label}"
            setOnClickListener { if (!active) target.action() }
        }
        tab.addView(control, LinearLayout.LayoutParams(-1, -2))
        if (!rail && !stacked && active && previous in destinations.indices && previous != index) mark.post {
            if (android.animation.ValueAnimator.areAnimatorsEnabled()) {
                mark.translationX = ((previous - index) * tab.width).toFloat()
                mark.animate().translationX(0f).setDuration(240).setInterpolator(settle).start()
            }
        }
        tab.clipChildren = false
    }
    bar.clipChildren = false
}

internal fun RadioButton.segment(inverse: Boolean = false) {
    // Picked segment: a flat yellow plate; the rest sit flush in the track (segments live inside a tinted track).
    val selected = context.getColor(R.color.signal)
    val rest = context.getColor(if (inverse) R.color.hero else R.color.hover)
    val density = resources.displayMetrics.density
    buttonDrawable = null
    background = StateListDrawable().apply {
        addState(intArrayOf(android.R.attr.state_checked), context.shape(selected, 3))
        addState(intArrayOf(android.R.attr.state_focused), context.shape(rest, 3, selected))
        addState(intArrayOf(), context.shape(rest, 3))
    }
    setTextColor(ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(
        context.getColor(R.color.on_action), context.getColor(if (inverse) R.color.on_hero else R.color.ink))))
    minHeight = (48 * density).toInt()
    minWidth = 0
    gravity = Gravity.CENTER
    instrumentType(display = true)
    pressFeedback()
}

internal fun MainActivity.appearanceSheet() {
    val settings = getSharedPreferences("instrument", android.content.Context.MODE_PRIVATE)
    val options = listOf("dark" to R.string.dark_mode, "light" to R.string.light_mode, "system" to R.string.system_mode)
    val selected = settings.getString("appearance", "dark")
    val colour = settings.getString("colour", "iron")
    val names = mapOf("iron" to R.string.colour_iron, "ember" to R.string.colour_ember, "ocean" to R.string.colour_ocean,
        "forest" to R.string.colour_forest, "lavender" to R.string.colour_lavender, "ruby" to R.string.colour_ruby)
    bottomSheet(getString(R.string.appearance)) { dialog, panel ->
        options.forEachIndexed { index, (key, label) ->
            if (index > 0) divider(panel, inset = false)
            settingRow(if (key == selected) "check" else "appearance", getString(label), null, panel) {
                dialog.dismiss()
                if (key != selected) { settings.edit().putString("appearance", key).apply(); recreate() }
            }.isSelected = key == selected
        }
        section(R.string.colour_theme, panel).setPadding(0, dp(18), 0, dp(6))
        COLOUR_THEMES.entries.forEachIndexed { index, (key, tones) ->
            if (index > 0) divider(panel, inset = false)
            val option = settingRow(if (key == colour) "check" else "appearance", getString(names.getValue(key)), null, panel) {
                dialog.dismiss()
                if (key != colour) { settings.edit().putString("colour", key).apply(); recreate() }
            }
            option.isSelected = key == colour
            if (key != colour) (option.getChildAt(0) as android.widget.ImageView).setImageDrawable(shape(tones.first, 4))
        }
    }
}
