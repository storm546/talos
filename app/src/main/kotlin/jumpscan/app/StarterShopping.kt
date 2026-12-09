package jumpscan.app

import android.app.Dialog
import android.content.Context
import android.content.SharedPreferences
import android.content.res.ColorStateList
import android.text.InputFilter
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout
import android.widget.TextView

private const val SHOPPING_ITEMS = "shopping_items"
private const val SHOPPING_CHECKED = "shopping_checked"
private const val SHOPPING_IMPORT_DECIDED = "shopping_import_decided"
private const val ITEM_LIMIT = 60
private const val NAME_LIMIT = 80
private val whitespace = Regex("\\s+")

private fun shoppingName(value: String) = value.trim().replace(whitespace, " ")
private fun Iterable<String>.containsShoppingName(name: String) = any { shoppingName(it).equals(name, ignoreCase = true) }
private fun SharedPreferences.shoppingItems() = getStringSet(SHOPPING_ITEMS, emptySet()).orEmpty()

/** Call only after a successful explicit login. The selection, copy and decision are local to this phone. */
internal fun MainActivity.offerGuestShoppingImport(): Dialog? {
    val owner = todayAccount()?.takeIf { it.id > 0 } ?: return null
    val account = starterStore()
    if (account.getBoolean(SHOPPING_IMPORT_DECIDED, false)) return null
    val existing = account.shoppingItems()
    val room = ITEM_LIMIT - existing.size
    if (room <= 0) return null
    val options = buildList<String> {
        for (raw in guestStarterStore().shoppingItems().sortedWith(String.CASE_INSENSITIVE_ORDER)) {
            val name = shoppingName(raw)
            if (name.length in 1..NAME_LIMIT && !name.any(Char::isISOControl) &&
                !existing.containsShoppingName(name) && !containsShoppingName(name)) add(name)
        }
    }
    if (options.isEmpty()) return null

    fun current() = todayAccount() == owner && !account.getBoolean(SHOPPING_IMPORT_DECIDED, false)
    val selected = linkedSetOf<String>()
    var status: TextView? = null
    var copy: Button? = null
    fun updateRoom() {
        val available = (ITEM_LIMIT - account.shoppingItems().size).coerceAtLeast(0)
        status?.apply {
            text = if (options.size > available) resources.getQuantityString(R.plurals.shopping_import_room,
                available, available) else ""
            visibility = if (text.isEmpty()) View.GONE else View.VISIBLE
        }
        copy?.isEnabled = selected.isNotEmpty() && selected.size <= available
    }
    return bottomSheet(getString(R.string.shopping_import_title), footer = { dialog, actions ->
        copy = button(getString(R.string.shopping_import_copy), primary = true, parent = actions) {
            if (!current()) { dialog.dismiss(); return@button }
            if (selected.isEmpty()) return@button
            val saved = account.shoppingItems()
            val additions = selected.filterNot { saved.containsShoppingName(it) }
            if (saved.size + additions.size > ITEM_LIMIT) { updateRoom(); return@button }
            account.edit().putStringSet(SHOPPING_ITEMS, saved + additions)
                .putBoolean(SHOPPING_IMPORT_DECIDED, true).apply()
            dialog.dismiss()
            snack(getString(R.string.shopping_import_done))
        }.apply { tag = "shopping-import-copy" }
        button(getString(R.string.shopping_import_skip), parent = actions, look = ActionTone.TEXT) {
            if (current()) account.edit().putBoolean(SHOPPING_IMPORT_DECIDED, true).apply()
            dialog.dismiss()
        }.tag = "shopping-import-skip"
        updateRoom()
    }) { _, panel ->
        text(getString(R.string.shopping_import_local), 16, parent = panel)
        val choices = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; tag = "shopping-import-options" }
        panel.addView(choices)
        for (name in options) {
            choices.addView(CheckBox(this).apply {
                text = name
                textSize = 16f
                minHeight = dp(48)
                setTextColor(getColor(R.color.ink))
                buttonTintList = ColorStateList.valueOf(getColor(R.color.accent))
                instrumentType()
                setOnCheckedChangeListener { _, marked ->
                    if (marked) selected.add(name) else selected.remove(name)
                    updateRoom()
                }
            })
        }
        status = text("", 14, parent = panel).apply {
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
    }
}

internal fun MainActivity.shoppingListButton(fromFoodDay: String? = null) {
    button(getString(R.string.shopping_title), look = ActionTone.TONAL) {
        shoppingReturnDay = fromFoodDay
        starterShopping()
    }.tag = "starter-shopping-open"
}

internal fun MainActivity.starterShopping() {
    layout(getString(R.string.shopping_title), "starter_shopping")
    val store = starterStore()
    val guest = getSharedPreferences("account", Context.MODE_PRIVATE).getString("token", "").isNullOrEmpty()
    text(getString(if (guest) R.string.shopping_guest else R.string.shopping_local), 14).tag = "starter-shopping-scope"
    val input = field(getString(R.string.shopping_item)).apply {
        tag = "starter-shopping-input"
        filters = arrayOf(InputFilter.LengthFilter(NAME_LIMIT))
        imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
    }
    fun items(key: String) = store.getStringSet(key, emptySet()).orEmpty()
    fun currentScope(): Boolean {
        if (starterStore() == store) return true
        starterShopping()
        return false
    }

    val add = button(getString(R.string.shopping_add), primary = true) {}.apply { tag = "starter-shopping-add" }
    val list = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        tag = "starter-shopping-list"
        page.addView(this)
    }
    val remove = button(getString(R.string.shopping_remove), look = ActionTone.TEXT) {}.apply {
        tag = "starter-shopping-remove-checked"
    }

    fun render() {
        val names = items(SHOPPING_ITEMS)
        val checked = items(SHOPPING_CHECKED)
        remove.isEnabled = checked.any { it in names }
        list.removeAllViews()
        if (names.isEmpty()) text(getString(R.string.shopping_empty), 15, parent = list)
        for (name in names.sortedWith(String.CASE_INSENSITIVE_ORDER)) {
            list.addView(CheckBox(this).apply {
                text = name
                isChecked = name in checked
                minHeight = dp(48)
                setTextColor(getColor(R.color.ink))
                buttonTintList = ColorStateList.valueOf(getColor(R.color.accent))
                instrumentType()
                setOnCheckedChangeListener { _, marked ->
                    if (currentScope() && name in items(SHOPPING_ITEMS)) {
                        val current = items(SHOPPING_CHECKED)
                        val updated = if (marked) current + name else current - name
                        store.edit().putStringSet(SHOPPING_CHECKED, updated).apply()
                        remove.isEnabled = updated.isNotEmpty()
                    }
                }
            })
        }
    }

    fun addItem() {
        if (!currentScope()) return
        val name = shoppingName(input.text.toString())
        val names = items(SHOPPING_ITEMS)
        val error = when {
            name.isEmpty() || name.any(Char::isISOControl) -> getString(R.string.shopping_enter)
            names.containsShoppingName(name) -> getString(R.string.shopping_duplicate)
            names.size >= ITEM_LIMIT -> getString(R.string.shopping_full, ITEM_LIMIT)
            else -> null
        }
        if (error != null) {
            input.error = error
            return
        }
        store.edit().putStringSet(SHOPPING_ITEMS, names + name).apply()
        input.text.clear()
        render()
    }

    add.setOnClickListener { addItem() }
    input.setOnEditorActionListener { _, action, key ->
        val enter = action == EditorInfo.IME_ACTION_DONE ||
            (key?.keyCode == KeyEvent.KEYCODE_ENTER && key.action == KeyEvent.ACTION_DOWN)
        if (enter) addItem()
        enter
    }
    remove.setOnClickListener {
        if (currentScope()) {
            store.edit().putStringSet(SHOPPING_ITEMS, items(SHOPPING_ITEMS) - items(SHOPPING_CHECKED))
                .remove(SHOPPING_CHECKED).apply()
            render()
        }
    }
    render()
}
