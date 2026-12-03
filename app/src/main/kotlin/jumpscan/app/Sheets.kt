package jumpscan.app

import android.app.Dialog
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.view.Gravity
import android.view.Window
import android.view.WindowManager
import android.widget.CheckBox
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView

internal fun MainActivity.bottomSheet(title: String,
                                     footer: ((Dialog, LinearLayout) -> Unit)? = null,
                                     content: (Dialog, LinearLayout) -> Unit): Dialog {
    val dialog = Dialog(this).apply { requestWindowFeature(Window.FEATURE_NO_TITLE) }
    val sheet = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = shape(getColor(R.color.surface), 14, getColor(R.color.line))
        clipToOutline = true
    }
    val header = row(sheet, center = true).apply { setPadding(dp(20), dp(10), dp(10), dp(10)) }
    text(title, 24, getColor(R.color.ink), header).apply {
        instrumentType(display = true)
        layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
        if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
    }
    button("×", parent = header, look = ActionTone.TEXT) { dialog.dismiss() }.apply {
        contentDescription = getString(android.R.string.cancel)
        textSize = 25f
        setTextColor(getColor(R.color.muted))
        setPadding(0, 0, 0, 0)
        layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
    }
    divider(sheet, inset = false)

    val panel = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(20), dp(10), dp(20), dp(16))
    }
    sheet.addView(ScrollView(this).apply {
        clipToPadding = false
        addView(panel, FrameLayout.LayoutParams(-1, -2))
    }, LinearLayout.LayoutParams(-1, -2, 1f))
    content(dialog, panel)
    if (footer != null) {
        divider(sheet, inset = false)
        val actions = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), 0, dp(20), dp(12))
        }
        sheet.addView(actions, LinearLayout.LayoutParams(-1, -2))
        footer(dialog, actions)
    }

    if (android.os.Build.VERSION.SDK_INT >= 28) sheet.accessibilityPaneTitle = title
    dialog.setContentView(sheet)
    dialog.setCanceledOnTouchOutside(true)
    dialog.window?.apply {
        setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        setGravity(Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL)
        setDimAmount(.58f)
        setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
            WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
    }
    dialog.show()
    val available = window.decorView.width.takeIf { it > 0 } ?: resources.displayMetrics.widthPixels
    dialog.window?.setLayout(minOf(available - dp(16), dp(560)), -2)
    return dialog
}

internal fun MainActivity.confirmSheet(title: Int, message: Int, action: () -> Unit) {
    bottomSheet(getString(title), footer = { dialog, actions ->
        button(getString(title), parent = actions) { dialog.dismiss(); action() }
            .setTextColor(getColor(R.color.error))
        button(getString(R.string.cancel), parent = actions, look = ActionTone.TEXT) { dialog.dismiss() }
    }) { _, panel -> text(getString(message), 16, parent = panel) }
}

internal fun MainActivity.choiceSheet(title: Int, choices: List<String>, selected: Int = -1, pick: (Int) -> Unit) {
    bottomSheet(getString(title)) { dialog, panel ->
        choices.forEachIndexed { index, label ->
            if (index > 0) divider(panel, inset = false)
            settingRow(if (index == selected) "check" else "index", label, null, panel) {
                dialog.dismiss()
                pick(index)
            }.isSelected = index == selected
        }
    }
}

internal fun MainActivity.checklistSheet(title: Int, choices: List<String>, checked: BooleanArray,
                                        save: Int, applySelection: () -> Unit): Dialog =
    bottomSheet(getString(title), footer = { dialog, actions ->
        button(getString(save), primary = true, parent = actions) { dialog.dismiss(); applySelection() }
    }) { _, panel ->
        choices.forEachIndexed { index, label ->
            if (index > 0) divider(panel, inset = false)
            panel.addView(CheckBox(this).apply {
                text = label
                instrumentType()
                textSize = 16f
                setTextColor(getColor(R.color.ink))
                buttonTintList = ColorStateList.valueOf(getColor(R.color.accent))
                minHeight = dp(48)
                setPaddingRelative(dp(8), dp(8), dp(8), dp(8))
                isChecked = checked[index]
                setOnCheckedChangeListener { _, value -> checked[index] = value }
            }, LinearLayout.LayoutParams(-1, -2))
        }
    }
