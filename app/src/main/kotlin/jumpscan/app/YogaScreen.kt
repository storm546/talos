package jumpscan.app

import android.os.Bundle

internal enum class YogaOption(val tag: String, val title: Int, val setup: Int, val steps: List<Pair<Int, Int>>) {
    SEATED("yoga-seated", R.string.yoga_seated, R.string.yoga_seated_setup, listOf(
        R.string.yoga_settle to R.string.yoga_seated_settle,
        R.string.yoga_shoulders to R.string.yoga_seated_shoulders,
        R.string.yoga_rest to R.string.yoga_rest_instruction)),
    QUIET("yoga-quiet", R.string.yoga_quiet, R.string.yoga_quiet_setup, listOf(
        R.string.yoga_settle to R.string.yoga_quiet_settle,
        R.string.yoga_notice to R.string.yoga_quiet_notice,
        R.string.yoga_rest to R.string.yoga_rest_instruction)),
    STANDING("yoga-standing", R.string.yoga_standing, R.string.yoga_standing_setup, listOf(
        R.string.yoga_settle to R.string.yoga_standing_settle,
        R.string.yoga_knees to R.string.yoga_standing_knees,
        R.string.yoga_rest to R.string.yoga_standing_rest))
}

private data class YogaPosition(val option: YogaOption, val index: Int)

internal fun MainActivity.saveYogaPractice(state: Bundle) {
    val position = page.tag as? YogaPosition ?: return
    state.putString("yoga_option", position.option.tag)
    state.putInt("yoga_step", position.index)
}

internal fun MainActivity.restoreYogaPractice(state: Bundle?) {
    val option = YogaOption.entries.firstOrNull { it.tag == state?.getString("yoga_option") }
    val index = state?.getInt("yoga_step", -1) ?: -1
    if (option == null || index !in option.steps.indices || (option == YogaOption.STANDING && index != 0)) {
        return yogaHome()
    }
    yogaPractice(option, index)
}

internal fun MainActivity.yogaHome() {
    layout(getString(R.string.yoga_title), "yoga")
    text(getString(R.string.yoga_intro), 16)
    YogaOption.entries.forEach { option ->
        val panel = card()
        section(option.title, panel)
        text(getString(option.setup), 15, parent = panel)
        button(getString(R.string.yoga_begin, getString(option.title)), primary = option == YogaOption.SEATED, parent = panel) {
            yogaPractice(option, 0)
        }.apply { isAllCaps = false; tag = option.tag }
    }
    text(getString(R.string.yoga_privacy), 14)
}

internal fun MainActivity.yogaPractice(option: YogaOption, index: Int = 0) {
    layout(getString(option.title), "yoga_practice")
    val panel = card().apply { tag = "yoga-step" }
    val step = option.steps.getOrNull(index)
    if (step == null) {
        section(R.string.yoga_finished, panel)
        button(getString(R.string.yoga_choices), primary = true, parent = panel) { yogaHome() }.tag = "yoga-return"
        return
    }
    page.tag = YogaPosition(option, index)
    if (option == YogaOption.STANDING) {
        text(getString(R.string.yoga_standing_preview), 16, parent = panel)
        for ((title, instruction) in option.steps) {
            section(title, panel)
            text(getString(instruction), 16, parent = panel)
        }
        button(getString(R.string.yoga_finish), primary = true, parent = panel) {
            yogaPractice(option, option.steps.size)
        }.tag = "yoga-next"
        button(getString(R.string.yoga_end), look = ActionTone.TEXT) { yogaHome() }.tag = "yoga-end"
        return
    }

    text(getString(R.string.sw_step, index + 1, option.steps.size), 14, parent = panel)
    section(step.first, panel)
    text(getString(step.second), 17, parent = panel)
    val next = if (index == option.steps.lastIndex) R.string.yoga_finish else R.string.yoga_next
    button(getString(next), primary = true, parent = panel) { yogaPractice(option, index + 1) }.tag = "yoga-next"
    button(getString(R.string.sw_skip), parent = panel) { yogaPractice(option, index + 1) }.tag = "yoga-skip"
    if (index > 0) button(getString(R.string.yoga_previous), look = ActionTone.TEXT) {
        yogaPractice(option, index - 1)
    }.tag = "yoga-previous"
    button(getString(R.string.yoga_end), look = ActionTone.TEXT) { yogaHome() }.tag = "yoga-end"
}
