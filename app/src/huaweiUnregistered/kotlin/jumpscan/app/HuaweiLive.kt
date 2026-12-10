package jumpscan.app

import android.content.Intent
import android.widget.LinearLayout

// The ordinary distribution offers the local Huawei export importer. The live connector is compiled only with a registered app ID.
@Suppress("UNUSED_PARAMETER")
internal fun MainActivity.huaweiLiveControls(panel: LinearLayout, scope: String, close: () -> Unit) = Unit
@Suppress("UNUSED_PARAMETER")
internal fun MainActivity.huaweiTodaySteps(panel: LinearLayout, scope: String) = Unit
@Suppress("UNUSED_PARAMETER")
internal fun MainActivity.huaweiAuthorizationResult(resultCode: Int, data: Intent?) { huaweiLiveRequestOwner = null }
