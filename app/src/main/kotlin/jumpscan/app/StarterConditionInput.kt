package jumpscan.app

import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.text.InputFilter
import android.text.InputType
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import org.json.JSONObject

internal data class StarterConditionDraft(
    val note: String?,
    val topics: Set<String>,
    val expanded: Boolean = false,
)

internal fun MainActivity.starterConditionInput(
    store: SharedPreferences, draft: StarterConditionDraft?, age: RadioGroup, minorChoice: RadioButton,
): () -> StarterConditionDraft {
    val host = page
    val owner = todayAccount()?.takeIf { it.id > 0 }
    val initialNote = if (owner == null) null else draft?.note ?: store.getString("condition_note", "").orEmpty()
    val initialTopics = draft?.topics ?: store.getStringSet("condition_topics", emptySet()).orEmpty()
    val content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    val toggle = button(getString(R.string.condition_open), look = ActionTone.TONAL) {
        content.visibility = if (content.visibility == View.VISIBLE) View.GONE else View.VISIBLE
    }
    toggle.tag = "starter-condition-open"
    host.addView(content)
    content.visibility = if (draft?.expanded == true) View.VISIBLE else View.GONE
    text(getString(if (owner == null) R.string.condition_guest else R.string.condition_local), 14, parent = content)

    val note = if (initialNote == null) null else field(getString(R.string.condition_note_label), parent = content).apply {
        tag = "starter-condition-note"
        setSingleLine(false)
        minLines = 2
        maxLines = 5
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        imeOptions = imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        if (Build.VERSION.SDK_INT >= 29) importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO
        isSaveEnabled = false
        filters = arrayOf(InputFilter.LengthFilter(300))
        setText(initialNote)
    }

    text(getString(R.string.condition_topic_help), 14, parent = content)
    val filter = field(getString(R.string.condition_filter), parent = content).apply {
        tag = "starter-condition-filter"
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_FILTER or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        isSaveEnabled = false
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        if (Build.VERSION.SDK_INT >= 29) importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO
        imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
    }
    fun boxes(parent: LinearLayout, ids: Collection<String>, selected: Set<String>, prefix: String) =
        ids.associateWith { id ->
            CheckBox(this).also {
                styleStarterChoice(it, conditionTopics.getValue(id), prefix + id)
                it.isChecked = id in selected
                parent.addView(it, LinearLayout.LayoutParams(-1, -2))
            }
        }
    val manual = boxes(content, conditionTopics.keys, initialTopics, "starter-condition-topic-")
    val noResults = text(getString(R.string.condition_no_results), 14, parent = content).apply {
        tag = "starter-condition-no-results"
        visibility = View.GONE
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    val clearFilter = button(getString(R.string.condition_filter_clear), parent = content, look = ActionTone.TEXT) {
        filter.text.clear()
        filter.requestFocus()
    }.apply { tag = "starter-condition-filter-clear"; visibility = View.GONE }
    filter.onChange {
        val query = filter.value()
        for (box in manual.values) {
            box.visibility = if (box.text.contains(query, ignoreCase = true)) View.VISIBLE else View.GONE
        }
        noResults.visibility = if (manual.values.none { it.visibility == View.VISIBLE }) View.VISIBLE else View.GONE
        clearFilter.visibility = if (query.isEmpty()) View.GONE else View.VISIBLE
    }

    if (owner != null && note != null) {
        val status = text("", 14, parent = content).apply {
            tag = "starter-condition-status"
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val suggestions = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        var revision = 0
        var waiting = false
        fun minor() = minorChoice.isChecked || starterProfile().ageBand == "minor"
        fun current() = !isFinishing && !isDestroyed && page === host && todayAccount() == owner
        lateinit var match: Button
        match = button(getString(R.string.condition_match), parent = content) {
            if (!current() || minor() || note.value().isEmpty()) return@button
            val version = revision
            val sent = note.text.toString()
            fun valid() = current() && revision == version && note.text.toString() == sent && !minor()
            bottomSheet(getString(R.string.condition_consent_title), footer = { dialog, actions ->
                button(getString(R.string.condition_send), parent = actions) send@{
                    dialog.dismiss()
                    if (!valid() || waiting) return@send
                    waiting = true
                    match.isEnabled = false
                    suggestions.removeAllViews()
                    status.setText(R.string.condition_wait)
                    val api = FeatureApi(owner.server, owner.token)
                    later(status, {
                        val result = api.post("/api/me/starter/condition-match",
                            JSONObject().put("text", sent).put("consent", true)).getJSONArray("matches")
                        List(result.length()) { result.opt(it) as? String }.filterNotNull()
                            .filter { it in conditionTopics }.distinct()
                    }) { matches ->
                        if (!valid()) return@later
                        waiting = false
                        match.isEnabled = true
                        status.setText(when {
                            matches == null -> R.string.condition_unavailable
                            matches.isEmpty() -> R.string.condition_none
                            else -> R.string.condition_review
                        })
                        if (!matches.isNullOrEmpty()) {
                            val picks = boxes(suggestions, matches, emptySet(), "starter-condition-suggestion-")
                            val apply = button(getString(R.string.condition_apply), parent = suggestions) {
                                if (valid()) {
                                    for ((id, box) in picks) if (box.isChecked) manual.getValue(id).isChecked = true
                                    suggestions.removeAllViews()
                                    status.setText(R.string.condition_added)
                                }
                            }.apply { tag = "starter-condition-apply"; isEnabled = false }
                            for (box in picks.values) box.setOnCheckedChangeListener { _, _ ->
                                apply.isEnabled = picks.values.any { it.isChecked }
                            }
                        }
                    }
                }.tag = "starter-condition-send"
                button(getString(R.string.cancel), parent = actions, look = ActionTone.TEXT) { dialog.dismiss() }
            }) { _, panel -> text(getString(R.string.condition_disclosure), 16, parent = panel) }
        }.apply { tag = "starter-condition-match" }
        content.addView(suggestions)
        fun update() {
            revision++
            waiting = false
            suggestions.removeAllViews()
            val limited = minor()
            match.isEnabled = current() && !limited && note.value().isNotEmpty()
            status.text = if (limited) getString(R.string.condition_minor) else ""
        }
        note.onChange {
            // The context changed. Choosing topics again prevents stale adaptations from following a revised note.
            for (box in manual.values) box.isChecked = false
            update()
        }
        age.setOnCheckedChangeListener { _, _ -> update() }
        val accountPrefs = getSharedPreferences("account", Context.MODE_PRIVATE)
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
            if (key == "starter_club_minor" || key == "token" || key == "user_id" || key == "server") update()
        }
        accountPrefs.registerOnSharedPreferenceChangeListener(listener)
        host.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(view: View) = Unit
            override fun onViewDetachedFromWindow(view: View) {
                accountPrefs.unregisterOnSharedPreferenceChangeListener(listener)
                view.removeOnAttachStateChangeListener(this)
            }
        })
        update()
    }
    button(getString(if (note == null) R.string.condition_clear_topics else R.string.condition_clear), parent = content, look = ActionTone.TEXT) {
        note?.text?.clear()
        for (box in manual.values) box.isChecked = false
    }.tag = "starter-condition-clear"
    return { StarterConditionDraft(note?.value(), manual.filterValues { it.isChecked }.keys.toSet(),
        content.visibility == View.VISIBLE) }
}
