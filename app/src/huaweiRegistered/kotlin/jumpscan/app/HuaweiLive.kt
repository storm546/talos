package jumpscan.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.widget.LinearLayout
import com.huawei.hms.hihealth.HuaweiHiHealth
import com.huawei.hms.hihealth.data.DataType
import com.huawei.hms.hihealth.data.Field
import com.huawei.hms.hihealth.data.Scopes
import java.time.LocalDate

/** Start official Huawei Health Kit authorization for daily steps only. */
internal fun MainActivity.huaweiLiveControls(panel: LinearLayout, scope: String, close: () -> Unit) {
    if (huaweiLiveLinked(scope)) {
        button(getString(R.string.hs_huawei_live_read), parent = panel) {
            if (huaweiLiveLinked(scope)) { close(); huaweiReadSheet(scope) }
        }
        button(getString(R.string.hs_huawei_live_stop), parent = panel, look = ActionTone.TEXT) {
            if (huaweiLiveLinked(scope)) {
                getSharedPreferences("health", Context.MODE_PRIVATE).edit().remove(HUAWEI_LIVE_OWNER).apply()
                close()
            }
        }
    } else button(getString(R.string.hs_huawei_live_link), parent = panel) {
        if (scope != healthSourceScope()) return@button
        close()
        bottomSheet(getString(R.string.hs_huawei_live_link)) { dialog, body ->
            text(getString(R.string.hs_huawei_live_note), 15, parent = body)
            button(getString(R.string.hc_link_confirm), primary = true, parent = body) {
                dialog.dismiss()
                if (scope != healthSourceScope()) return@button
                huaweiLiveRequestOwner = scope
                try {
                    val intent = HuaweiHiHealth.getSettingController(this)
                        .requestAuthorizationIntent(arrayOf(Scopes.HEALTHKIT_STEP_READ), true)
                    startActivityForResult(intent, HUAWEI_LIVE_REQUEST)
                } catch (_: Exception) {
                    huaweiLiveRequestOwner = null
                    snack(getString(R.string.hs_huawei_live_error))
                }
            }
        }
    }
}

internal fun MainActivity.huaweiAuthorizationResult(resultCode: Int, data: Intent?) {
    val scope = huaweiLiveRequestOwner
    huaweiLiveRequestOwner = null
    if (scope == null || scope != healthSourceScope()) return
    val granted = resultCode == Activity.RESULT_OK && data != null && runCatching {
        HuaweiHiHealth.getSettingController(this).parseHealthKitAuthResultFromIntent(data)?.isSuccess == true
    }.getOrDefault(false)
    if (bindHuaweiAuthorization(scope, granted)) huaweiReadSheet(scope)
    else snack(getString(R.string.hs_huawei_live_denied))
}

private fun MainActivity.huaweiReadSheet(scope: String) {
    bottomSheet(getString(R.string.hs_huawei_live_read)) { _, body -> huaweiTodaySteps(body, scope) }
}

/** Huawei returns a daily aggregate. Missing or ambiguous fields are never converted to zero. */
internal fun MainActivity.huaweiTodaySteps(panel: LinearLayout, scope: String) {
    if (!huaweiLiveLinked(scope)) return
    val day = LocalDate.now()
    val value = text(getString(R.string.feature_loading), 14, parent = panel)
    fun present(message: String) {
        if (huaweiLiveLinked(scope) && LocalDate.now() == day && value.isAttachedToWindow) value.text = message
    }
    value.post {
        if (!huaweiLiveLinked(scope) || !value.isAttachedToWindow) return@post
        try {
            HuaweiHiHealth.getDataController(this).readTodaySummation(DataType.DT_CONTINUOUS_STEPS_DELTA)
                .addOnSuccessListener(this) { result ->
                    val point = result?.samplePoints?.singleOrNull()
                    val field = point?.dataType?.fields?.firstOrNull { it == Field.FIELD_STEPS_DELTA || it == Field.FIELD_STEPS }
                    val reading = field?.let { point.getFieldValue(it) }?.takeIf { it.isSet }?.asIntValue()?.takeIf { it >= 0 }
                    present(if (reading == null) getString(R.string.hs_huawei_live_empty)
                        else getString(R.string.hs_source_steps, reading, "Huawei Health"))
                }
                .addOnFailureListener(this) { present(getString(R.string.hs_huawei_live_error)) }
        } catch (_: Exception) { present(getString(R.string.hs_huawei_live_error)) }
    }
}
