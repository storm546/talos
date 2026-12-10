package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView

/** Measure the real Android shell at phone, split, and expanded widths without changing the test device. */
internal fun adaptiveLayoutChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    withTestPreferences(account) {
        account.edit().clear().commit()
        val host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        try {
            test.runOnMainSync {
                host.layout(host.getString(R.string.tab_food), "nutrition")
                val page = host.page
                val scroll = page.parent as ScrollView
                val shell = scroll.parent as LinearLayout
                val frame = shell.parent as FrameLayout
                val window = frame.parent as LinearLayout
                val bottom = checkNotNull(shell.findViewWithTag<View>("navigation-bottom"))
                val rail = checkNotNull(window.findViewWithTag<View>("navigation-rail"))
                val selected = "navigation-tab-${R.string.tab_food}"
                val input = host.field("Layout fixture", "unsaved draft")
                check(input.requestFocus())
                page.addView(View(host), LinearLayout.LayoutParams(-1, host.dp(1200)))
                val dock = View(host)
                shell.addView(dock, 1, LinearLayout.LayoutParams(-1, host.dp(48)))
                host.snack("Layout fixture status")
                val status = checkNotNull(shell.findViewWithTag<View>("message"))
                fun measure(widthDp: Int, heightDp: Int) {
                    val width = host.dp(widthDp)
                    val height = host.dp(heightDp)
                    window.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                        View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
                    window.layout(0, 0, width, height)
                }

                window.layoutDirection = View.LAYOUT_DIRECTION_LTR
                window.setPadding(host.dp(12), host.dp(10), host.dp(8), host.dp(20))
                measure(375, 800)
                check(bottom.visibility == View.VISIBLE && rail.visibility == View.GONE)
                check(shell.width == window.width - window.paddingLeft - window.paddingRight)
                check(bottom.findViewWithTag<Button>(selected).isSelected)
                val technique = "navigation-tab-${R.string.ui_technique}"
                check(bottom.findViewWithTag<View>(technique) == null && rail.findViewWithTag<View>(technique) == null)
                if (host.resources.configuration.fontScale >= 1.5f) {
                    val labels = listOf(R.string.ui_today, R.string.tab_training, R.string.tab_food, R.string.ui_profile)
                    labels.forEach { label ->
                        val tab = bottom.findViewWithTag<Button>("navigation-tab-$label")
                        check(tab.lineCount == 1) { "Wrapped navigation label: ${tab.text}" }
                    }
                }
                check(dock.top >= scroll.bottom && status.top >= scroll.bottom && bottom.top >= dock.bottom)
                scroll.scrollTo(0, host.dp(100))
                check(scroll.scrollY > 0)

                measure(1080, 900)
                check(bottom.visibility == View.GONE && rail.visibility == View.VISIBLE)
                check(rail.left == window.paddingLeft && rail.findViewWithTag<Button>(selected).isSelected)
                check(shell.width == host.dp(720) && shell.left == (frame.width - shell.width) / 2)
                check(dock.width == shell.width && status.width < shell.width && dock.top >= scroll.bottom)
                check(host.page === page && page.parent === scroll && scroll.parent === shell)
                check(input.text.toString() == "unsaved draft" && input.isFocused && scroll.scrollY > 0)

                window.layoutDirection = View.LAYOUT_DIRECTION_RTL
                measure(1080, 900)
                check(rail.right == window.width - window.paddingRight && frame.right == rail.left)

                measure(860, 430)
                check(bottom.visibility == View.VISIBLE && rail.visibility == View.GONE)
                check(shell.width == host.dp(720))

                measure(500, 900)
                check(bottom.visibility == View.VISIBLE && rail.visibility == View.GONE)
                check(shell.width == window.width - window.paddingLeft - window.paddingRight)
                check(host.page === page && input.text.toString() == "unsaved draft")

                account.edit().putString("token", "navigation-fixture").commit()
                host.layout(host.getString(R.string.ui_technique), "form")
                for (location in listOf("navigation-bottom", "navigation-rail")) {
                    val navigation = host.window.decorView.findViewWithTag<View>(location)
                    check(navigation.findViewWithTag<Button>(technique).isSelected)
                    check(navigation.findViewWithTag<Button>("navigation-tab-${R.string.ui_profile}") != null)
                }
            }
        } finally { test.runOnMainSync { host.finish() } }
    }
}
