package jumpscan.app

import android.content.Context
import android.content.SharedPreferences
import java.security.MessageDigest

internal data class StarterProfile(
    val movementPlan: Boolean,
    val foodPlan: Boolean,
    val ageBand: String,
    val enabled: Boolean,
)

private fun Context.starterGuest() =
    getSharedPreferences("account", Context.MODE_PRIVATE).getString("token", "").isNullOrEmpty()

internal fun Context.guestStarterStore(): SharedPreferences = getSharedPreferences("starter-guest", Context.MODE_PRIVATE)

internal fun Context.starterStore(): SharedPreferences = scopedProfileStore("starter")

internal fun Context.scopedProfileStore(namespace: String): SharedPreferences {
    val account = todayAccount()
    val key = when {
        account != null && account.id > 0 -> "${account.server}\n${account.id}"
        starterGuest() -> return getSharedPreferences("$namespace-guest", Context.MODE_PRIVATE)
        // Old sign-ins without an identity must never share answers with a guest or another account.
        else -> "unverified\n" + getSharedPreferences("account", Context.MODE_PRIVATE).getString("token", "")
    }
    // Same server and athlete scope as bodyScope(), available to activity and application contexts.
    val scope = MessageDigest.getInstance("SHA-256").digest(key.toByteArray())
        .joinToString("") { "%02x".format(it) }.take(32)
    return getSharedPreferences("$namespace-$scope", Context.MODE_PRIVATE)
}

private fun Context.clubMinor(): Boolean = todayAccount()?.id?.let { it > 0 } == true &&
    getSharedPreferences("account", Context.MODE_PRIVATE).getBoolean("starter_club_minor", false)

internal fun Context.starterProfile(): StarterProfile {
    val store = starterStore()
    val age = store.getString("age", null)
    return StarterProfile(
        movementPlan = store.getBoolean("movement_plan", false),
        foodPlan = store.getBoolean("food_plan", false),
        ageBand = when {
            clubMinor() -> "minor"
            age == "minor" || age == "adult" || age == "older" -> age
            else -> "unspecified"
        },
        enabled = store.getBoolean("enabled", false),
    )
}

internal fun Context.setupDone(): Boolean = starterStore().getBoolean("done", false) ||
    starterGuest() && getSharedPreferences("getting_started", Context.MODE_PRIVATE).getBoolean("done", false)

internal fun Context.clearStarterData() {
    PhoneWalkSession.cancel(this, starterStore())
    starterStore().edit().clear().apply()
    if (starterGuest()) getSharedPreferences("getting_started", Context.MODE_PRIVATE).edit().remove("done").apply()
}

internal fun Context.starterScopeNotice(): Int = when {
    starterGuest() -> R.string.starter_guest_notice
    clubMinor() -> R.string.starter_club_minor_notice
    else -> R.string.starter_account_notice
}
