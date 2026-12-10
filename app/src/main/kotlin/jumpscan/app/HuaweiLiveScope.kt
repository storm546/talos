package jumpscan.app

import android.content.Context

internal const val HUAWEI_LIVE_REQUEST = 84
internal const val HUAWEI_LIVE_OWNER = "huawei.healthkit.owner"

internal fun Context.huaweiLiveLinked(scope: String?): Boolean = scope != null && scope == healthSourceScope() &&
    getSharedPreferences("health", Context.MODE_PRIVATE).getString(HUAWEI_LIVE_OWNER, null) == scope

/** A cancelled, unsuccessful or late vendor response may never bind a Talos profile. */
internal fun Context.bindHuaweiAuthorization(requested: String?, granted: Boolean): Boolean {
    if (!granted || requested == null || requested != healthSourceScope()) return false
    getSharedPreferences("health", Context.MODE_PRIVATE).edit().putString(HUAWEI_LIVE_OWNER, requested).apply()
    return true
}
