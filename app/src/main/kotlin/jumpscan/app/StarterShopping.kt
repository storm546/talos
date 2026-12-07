package jumpscan.app

import android.content.Context
import android.content.res.ColorStateList
import android.text.InputFilter
import android.view.KeyEvent
import android.view.inputmethod.EditorInfo
import android.widget.CheckBox
import android.widget.LinearLayout

private const val SHOPPING_ITEMS = "shopping_items"
private const val SHOPPING_CHECKED = "shopping_checked"
private const val ITEM_LIMIT = 60
private const val NAME_LIMIT = 80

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
        val name = input.text.toString().trim().replace(Regex("\\s+"), " ")
        val names = items(SHOPPING_ITEMS)
        val error = when {
            name.isEmpty() || name.any(Char::isISOControl) -> getString(R.string.shopping_enter)
            names.any { it.equals(name, ignoreCase = true) } -> getString(R.string.shopping_duplicate)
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
