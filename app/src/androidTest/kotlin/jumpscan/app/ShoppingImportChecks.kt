package jumpscan.app

import android.app.Dialog
import android.app.Instrumentation
import android.content.Intent
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout

/** Guest shopping is opt-in and device-local, even when two servers use the same athlete ID. */
internal fun shoppingImportChecks(test: Instrumentation) {
    val context = test.targetContext
    val credentials = context.getSharedPreferences("account", 0)
    val guest = context.guestStarterStore()
    val firstServer = "http://127.0.0.1:9"
    val otherServer = "http://127.0.0.1:10"
    val guestItems = setOf("Apples", " olive  oil ", "OLIVE OIL", "Yogurt")
    fun signIn(server: String) {
        credentials.edit().clear().putString("server", server).putString("token", "shopping-$server")
            .putLong("user_id", 721L).commit()
    }
    withTestPreferences(credentials, guest) {
        signIn(firstServer)
        val first = context.starterStore()
        signIn(otherServer)
        val other = context.starterStore()
        withTestPreferences(first, other) {
            signIn(firstServer)
            guest.edit().clear().putStringSet("shopping_items", guestItems).putStringSet("shopping_checked", setOf("Yogurt"))
                .putString("age", "older").putString("pinned_practice", "QUIET")
                .putStringSet("condition_topics", setOf("fixture")).commit()
            val initial = setOf("APPLES", "Rice") + (1..57).map { "Test product $it" }
            first.edit().clear().putStringSet("shopping_items", initial).putStringSet("shopping_checked", setOf("Rice")).commit()
            other.edit().clear().putStringSet("shopping_items", setOf("Tea")).commit()
            val host = test.startActivitySync(Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
            fun dialog() = checkNotNull(host.offerGuestShoppingImport())
            fun Dialog.action(tag: String) = checkNotNull(window?.decorView?.findViewWithTag<Button>(tag))
            fun Dialog.choices(): List<CheckBox> {
                val panel = checkNotNull(window?.decorView?.findViewWithTag<LinearLayout>("shopping-import-options"))
                return (0 until panel.childCount).map { panel.getChildAt(it) as CheckBox }
            }
            try {
                // Starting with persisted credentials is not a new sign-in.
                check(test.screenOf(host, "home") == "home")
                val title = host.getString(R.string.shopping_import_title)
                check(test.uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(title).orEmpty().isEmpty())
                test.runOnMainSync {
                    val dismissed = dialog()
                    dismissed.dismiss()
                    val stale = dialog()
                    val choices = stale.choices()
                    check(choices.map { it.text.toString().lowercase(java.util.Locale.ROOT) } == listOf("olive oil", "yogurt"))
                    check(choices.none { it.isChecked } && choices.all { it.minHeight >= host.dp(48) })
                    val staleCopy = stale.action("shopping-import-copy")
                    check(!staleCopy.isEnabled)
                    choices.first().performClick()
                    check(choices.first().isChecked && staleCopy.isEnabled)
                    signIn(otherServer)
                    check(staleCopy.performClick())
                    check(first.getStringSet("shopping_items", emptySet()) == initial)
                    check(other.getStringSet("shopping_items", emptySet()) == setOf("Tea"))

                    // Skip applies only to this server account.
                    check(dialog().action("shopping-import-skip").performClick())
                    check(host.offerGuestShoppingImport() == null)
                    signIn(firstServer)
                    val preview = dialog()
                    val copy = preview.action("shopping-import-copy")
                    val items = preview.choices()
                    items.first().performClick()
                    items.last().performClick()
                    check(items.all { it.isChecked })
                    check(!copy.isEnabled) { "Import should respect the shopping-list limit" }
                    items.first().performClick()
                    check(!items.first().isChecked && copy.isEnabled)
                    check(copy.performClick())
                    check(host.offerGuestShoppingImport() == null)
                    check(first.getStringSet("shopping_items", emptySet()) == initial + "Yogurt")
                    check(first.getStringSet("shopping_checked", emptySet()) == setOf("Rice"))
                    check(listOf("age", "pinned_practice", "condition_topics").none(first::contains))
                    check(guest.getStringSet("shopping_items", emptySet()) == guestItems)
                    check(guest.getStringSet("shopping_checked", emptySet()) == setOf("Yogurt"))
                }
            } finally { test.runOnMainSync { host.finish() } }
        }
    }
}
