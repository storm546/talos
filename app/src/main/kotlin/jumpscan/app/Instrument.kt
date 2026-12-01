package jumpscan.app

import android.content.Context
import android.content.res.Configuration
import android.graphics.drawable.GradientDrawable
import android.widget.TextView

/** Colour themes: (bright accent for dark mode and filled buttons, deep accent for light mode); iron is colors.xml. */
internal val COLOUR_THEMES = linkedMapOf(
    "iron" to (0xFFFFD400.toInt() to 0xFF7A5A00.toInt()),
    "ember" to (0xFFFF965B.toInt() to 0xFF9F4114.toInt()),
    "ocean" to (0xFF5EB8FF.toInt() to 0xFF1F5FA8.toInt()),
    "forest" to (0xFF7FD88F.toInt() to 0xFF2E6B3A.toInt()),
    "lavender" to (0xFFB9A6F0.toInt() to 0xFF5B44A8.toInt()),
    "ruby" to (0xFFFF7A8A.toInt() to 0xFFA3263A.toInt()),
)

internal fun Context.instrumentTheme(): Context {
    val settings = getSharedPreferences("instrument", Context.MODE_PRIVATE)
    val choice = settings.getString("appearance", "dark")
    val moded = if (choice == "system") this else createConfigurationContext(Configuration(resources.configuration).apply {
        uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
            if (choice == "light") Configuration.UI_MODE_NIGHT_NO else Configuration.UI_MODE_NIGHT_YES
    })
    val (bright, deep) = COLOUR_THEMES[settings.getString("colour", "iron")]?.takeIf { settings.getString("colour", "iron") != "iron" }
        ?: return moded
    val night = moded.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    val accent = if (night) bright else deep
    val tones = mapOf(
        R.color.accent to accent, R.color.signal to bright,
        R.color.accent_pressed to (accent and 0xFFFFFF or 0x33000000),
        R.color.tonal to blend(accent, moded.getColor(R.color.paper), if (night) .78f else .82f),
    )
    // Every screen reads colours through Resources.getColor, so swapping these four recolours the whole app.
    @Suppress("DEPRECATION")
    val toned = object : android.content.res.Resources(moded.resources.assets, moded.resources.displayMetrics, moded.resources.configuration) {
        override fun getColor(id: Int, theme: Theme?) = tones[id] ?: super.getColor(id, theme)
        @Deprecated("Deprecated in Java") override fun getColor(id: Int) = tones[id] ?: super.getColor(id)
    }
    return object : android.content.ContextWrapper(moded) { override fun getResources() = toned }
}

private fun blend(color: Int, toward: Int, amount: Float): Int {
    fun ch(shift: Int) = ((color shr shift and 255) * (1 - amount) + (toward shr shift and 255) * amount).toInt() shl shift
    return (0xFF shl 24) or ch(16) or ch(8) or ch(0)
}

internal fun TextView.instrumentType(display: Boolean = false, numeric: Boolean = false) {
    // Graphite & Iron: condensed bold for display and controls, Fira Sans for sentences (both carry Cyrillic),
    // bold mono for large readouts. Small inline numbers stay in Fira with tabular figures.
    val readout = numeric && textSize >= 24 * resources.displayMetrics.scaledDensity
    typeface = resources.getFont(when {
        readout -> R.font.jetbrainsmono_bold
        display -> R.font.firasans_xcond_bold
        else -> R.font.firasans_regular
    })
    if (numeric) fontFeatureSettings = "tnum"
    if (display) letterSpacing = .01f
    breakStrategy = android.text.Layout.BREAK_STRATEGY_HIGH_QUALITY
}

internal fun Context.raisedSurface(hero: Boolean = false) = GradientDrawable(
    GradientDrawable.Orientation.TOP_BOTTOM,
    intArrayOf(getColor(if (hero) R.color.hero_top else R.color.surface_top), getColor(if (hero) R.color.hero else R.color.surface))
).apply { cornerRadius = resources.getDimension(R.dimen.radius_panel) }

internal fun TextView.typeSize(size: Int) {
    val role = when (size) {
        11, 12 -> R.dimen.type_label
        13, 14 -> R.dimen.type_caption
        16, 17 -> R.dimen.type_body
        28, 29 -> R.dimen.type_title
        40 -> R.dimen.type_display
        else -> { textSize = size.toFloat(); return }
    }
    setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, resources.getDimension(role))
}
