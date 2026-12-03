package jumpscan.app

import android.text.InputFilter
import android.text.InputType
import android.view.View
import android.widget.Button
import android.widget.ScrollView
import org.json.JSONObject
import java.text.NumberFormat

internal class AssistantChat {
    var conversationId: String? = null
    val turns = mutableListOf<Pair<String, String>>()
    var proposal: JSONObject? = null
}

internal fun MainActivity.assistantScreen(message: String? = null, draft: String = "") {
    val chat = assistantChat
    layout(getString(R.string.assistant_title), "assistant")
    text(getString(R.string.assistant_intro), 17)
    val api = featureApi()
    val quota = text("", 13).apply {
        visibility = View.GONE
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    fun refreshQuota() = workInline({ runCatching { api.obj("/api/assistant/usage", readTimeoutMs = 5_000) }.getOrNull() }, refresh@{ usage ->
        if (usage == null) return@refresh
        val remaining = usage.getInt("remaining")
        val minutes = (usage.optInt("next_slot_seconds") + 59) / 60
        quota.text = if (remaining == 0) getString(R.string.ai_quota_reset, minutes)
            else getString(R.string.ai_quota_remaining, remaining, usage.getInt("limit"))
        quota.setTextColor(getColor(if (remaining <= 3) R.color.warning else R.color.muted))
        quota.visibility = View.VISIBLE
    }, {})
    refreshQuota()
    if (chat.turns.isEmpty()) notice(getString(R.string.ui_assistant_empty))
    var lastAnswer: View? = null
    for ((question, answer) in chat.turns) {
        val prompt = card()
        text(getString(R.string.assistant_you), 14, green, prompt)
        text(question, parent = prompt)
        lastAnswer = card().apply {
            text(getString(R.string.assistant_title), 14, green, this)
            val reply = plainReply(answer)
            text(reply, parent = this)
            button(getString(R.string.assistant_copy), parent = this, look = ActionTone.TEXT) {
                val clipboard = getSystemService(android.content.Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                clipboard.setPrimaryClip(android.content.ClipData.newPlainText("Talos reply", reply))
                if (android.os.Build.VERSION.SDK_INT <= 32) snack(getString(R.string.assistant_copied))
            }
        }
    }
    if (message != null) notice(message, caution = true)
    chat.proposal?.let { proposal ->
        text(getString(R.string.assistant_proposal), 18, green)
        // The server summary carries consequential details (audience, cancellation, notes) the app cannot rebuild.
        val reviewed = proposal.getJSONArray("actions").objects().map { action ->
            val summary = (action.opt("human_summary") as? String)?.takeIf { it.isNotBlank() }
                ?: runCatching { describeAction(action) }.getOrNull()
            text(summary ?: getString(R.string.assistant_unknown_action), parent = card())
            summary != null
        }
        if (reviewed.isNotEmpty() && reviewed.all { it }) {
            button(getString(R.string.assistant_confirm), primary = true) {
                val body = JSONObject().put("proposal_id", proposal.getString("proposal_id"))
                work(getString(R.string.feature_saving), {
                    try { api.post("/api/assistant/confirm", body).getInt("applied") }
                    catch (error: ApiError) {
                        if (error.status in listOf(404, 409)) -1 else throw error
                    }
                }, { applied ->
                    chat.proposal = null
                    assistantScreen(if (applied < 0) getString(R.string.assistant_expired)
                        else getString(R.string.assistant_applied, applied))
                }, { assistantScreen(it) })
            }
        }
        button(getString(R.string.assistant_discard)) { chat.proposal = null; assistantScreen() }
    }
    if (chat.proposal == null) {
        if (chat.turns.isEmpty() && draft.isBlank()) {
            for (suggestion in listOf(R.string.assistant_prompt_plan, R.string.assistant_prompt_today, R.string.assistant_prompt_readiness)) {
                button(getString(suggestion), look = ActionTone.TONAL) { assistantScreen(draft = getString(suggestion)) }
            }
        }
        val pending = card().apply { visibility = View.GONE }
        val prompt = text("", parent = pending)
        val thinking = text(getString(R.string.assistant_sending), 14, parent = pending).apply {
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val input = field(getString(R.string.assistant_message), draft).apply {
            setSingleLine(false)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            minLines = 2
            maxLines = 5
            filters = arrayOf(InputFilter.LengthFilter(4000))
        }
        lateinit var send: Button
        send = button(getString(R.string.assistant_send), primary = true) {
            val question = input.value()
            if (question.isEmpty()) {
                input.error = getString(R.string.assistant_required)
                return@button
            }
            val body = JSONObject().put("message", question)
            chat.conversationId?.let { body.put("conversation_id", it) }
            send.isEnabled = false
            prompt.text = question
            thinking.setText(R.string.assistant_sending)
            thinking.setTextColor(getColor(R.color.muted))
            pending.visibility = View.VISIBLE
            thinking.post { thinking.requestRectangleOnScreen(android.graphics.Rect(0, 0, thinking.width, thinking.height)) }
            workInline({
                try { api.post("/api/assistant", body) }
                catch (error: ApiError) {
                    if (error.status == 503) throw AppError(R.string.assistant_unavailable)
                    if (error.status == 429) throw AppError(
                        if (error.detail?.contains("today") == true) R.string.assistant_daily_limit else R.string.assistant_too_fast)
                    throw error
                }
            }, { response ->
                val answer = response.getString("reply")
                chat.conversationId = response.getString("conversation_id")
                chat.proposal = response.optJSONObject("proposal")
                chat.turns.add(question to answer)
                if (chat.turns.size > 20) chat.turns.removeAt(0)
                assistantScreen(draft = input.value().takeUnless { it == question }.orEmpty())
            }, { error ->
                send.isEnabled = true
                thinking.text = error
                thinking.setTextColor(getColor(R.color.warning))
                refreshQuota()
            })
        }
    }
    if (chat.turns.isNotEmpty()) (page.parent as? ScrollView)?.let { scroll ->
        scroll.post {
            val last = if (chat.proposal == null) lastAnswer
                else (0 until page.childCount).map { page.getChildAt(it) }.filterIsInstance<android.widget.TextView>()
                    .lastOrNull { it.text == getString(R.string.assistant_proposal) }
            last?.let { scroll.scrollTo(0, it.top - dp(80)) }
        }
    }
}

private fun MainActivity.describeAction(action: JSONObject): String? {
    val args = action.getJSONObject("args")
    fun day() = localDate(args.getString("day"), locale)
    val format = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 20 }
    fun value(key: String) = if (args.isNull(key)) getString(R.string.not_available) else format.format(args.getDouble(key))
    val load = value("load_kg").let { if (args.isNull("load_kg")) it else getString(R.string.feature_kg, it) }
    return when (action.getString("tool")) {
        "log_food" -> getString(R.string.assistant_food_action, args.getLong("food_id"), value("grams"), mealName(args.getString("meal")), day())
        "log_weight" -> getString(R.string.assistant_weight_action, value("kg"), day())
        "log_set" -> getString(R.string.assistant_set_action, args.getInt("set_no"), args.getLong("exercise_id"), args.getInt("reps"),
            day(), load, value("rpe")) + if (args.isNull("plan_id")) "" else " " + getString(R.string.assistant_plan_ref, args.getLong("plan_id"))
        "save_checkin" -> getString(R.string.assistant_checkin_action, day(), args.getInt("sleep"), args.getInt("fatigue"),
            args.getInt("soreness"), args.getInt("stress"), args.getInt("mood"), value("training_minutes"), value("rpe"))
        "set_nutrition_target" -> getString(R.string.assistant_target_action, args.getLong("athlete_id"), value("kcal"),
            value("protein_g"), value("carbs_g"), value("fat_g"))
        "set_nutrition_program" -> getString(R.string.assistant_program_action, args.getLong("athlete_id"),
            goalName(args.getString("goal")), value("rate_kg_week"), value("protein_g"), value("fat_g"))
        else -> null
    }
}

/** Models sometimes answer in Markdown even when asked not to; the phone shows plain text. */
internal fun plainReply(text: String) = text.replace("**", "")
    .replace(Regex("(?m)^[ \\t]*(?:#{1,6}|[-+*]|\\d+[.)])[ \\t]+"), "")
    .replace(Regex("(?m)^[ \\t]*\\|? *:?-{3,}:?(?: *\\| *:?-{3,}:?)* *\\|?[ \\t]*$\\n?"), "")
    .lineSequence().joinToString("\n") { line ->
        if ('|' in line) line.trim().trim('|').split('|').joinToString(" · ") { it.trim() } else line
    }.trim()
