package jumpscan.app

import jumpscan.core.KneeCheck
import android.app.Activity
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.widget.*
import org.json.JSONArray
import org.json.JSONObject
import jumpscan.core.toJson
import java.io.IOException
import java.util.Locale
import java.util.UUID
import java.time.LocalDate
import java.time.Instant
import java.util.concurrent.Executors
import java.util.concurrent.Future

private const val JUMP_CAPTURE = 10
private const val JUMP_PICKER = 11
private const val READINESS_CAPTURE = 14
private const val READINESS_PICKER = 15

class MainActivity : Activity() {
    override fun attachBaseContext(base: android.content.Context) = super.attachBaseContext(base.instrumentTheme())

    private val executor = Executors.newSingleThreadExecutor()
    private val clubExecutor = Executors.newSingleThreadExecutor()
    private val inlineExecutor = Executors.newFixedThreadPool(3)
    private var task: Future<*>? = null
    private var generation = 0
    private val prefs by lazy { getSharedPreferences("account", MODE_PRIVATE) }
    internal var gymScanSaved: (() -> Unit)? = null
    internal var pendingPhoto: PendingPhoto? = null
    internal var photoReviewDraft: PhotoReviewDraft? = null
    internal var cookState = CookState()
    private var analysis: Analysis? = null
    private data class FrameEdits(var index: Int, var takeoffMs: Long?, var landingMs: Long?,
        val suggested: Boolean = false)
    private var edits: FrameEdits? = null
    private var uploadedId: Long? = null
    private var queuedId: String? = null
    private var clientId: String? = null
    private var selectedSession: ClubSession? = null
    private var resultSession: ClubSession? = null
    private var queueSending = false
    private val pendingRoot by lazy { java.io.File(filesDir, "pending") }
    private fun pending() = PendingUploads(pendingRoot, base(), athleteId(), applicationContext::invalidateErasedToday)
    internal var formChoice = FormChoice("squat", null)
    internal var showExperimental = false
    internal var formFromWorkout = false
    internal var workoutFormTarget: WorkoutFormTarget? = null
    internal var pendingWorkoutFormTarget: WorkoutFormTarget? = null
    internal var lastForm: FormResult? = null
    internal var lastField: FieldRun? = null
    private var pendingTrial: PhoneTrial? = null
    private var guiding = false
    // Where the filming guide returns on back/cancel; set by each caller so back goes up to where it opened from.
    private var guideBack: () -> Unit = { gettingStarted() }
    internal var assistantChat = AssistantChat()
    private var test = "cmj"
    private var readinessRun = false // the current result is a morning readiness check (SPEC 9)
    private var pendingReadinessScope: String? = null
    private var nudges: NudgeStream? = null
    internal var huaweiLiveRequestOwner: String? = null
    internal var huaweiImportOwner: String? = null
    internal var healthResult: ((Set<String>) -> Unit)? = null
    internal var healthSteps: Long? = null
    internal var resumed = false
        private set
    private val dateChanged = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: Intent) {
            if (screen == "home") home() else refreshReadinessAfterDateChange()
        }
    }
    internal lateinit var page: LinearLayout
        private set
    internal var diaryDay = todayLocal()
    private var shoppingOrigin: DiaryLocation? = null
    internal var shoppingReturnDay: String?
        get() = shoppingOrigin?.takeIf { it.scope != null && it.scope == diaryScope() }?.day
        set(day) { shoppingOrigin = day?.let { DiaryLocation(it, diaryScope()) } }

    internal fun diaryScope() = when {
        token().isEmpty() -> "guest"
        athleteId() > 0L -> bodyScope()
        else -> null
    }
    private var previousTab: String? = null
    private var guestTechniqueOrigin: String? = null
    private var screen = "login"
    private var progress: Dial? = null
    private var progressText: TextView? = null
    internal val green by lazy { getColor(R.color.accent) }
    private val ink by lazy { getColor(R.color.ink) }
    private val muted by lazy { getColor(R.color.muted) }
    private val warning by lazy { getColor(R.color.warning) }
    internal var gymData: GymData? = null
    private val labels = linkedMapOf(
        "fps" to R.string.fps,
        "flight_time_ms" to R.string.flight_time_ms,
        "jump_height_cm" to R.string.jump_height_cm,
        "knee_flexion_contact_l" to R.string.knee_flexion_contact_l,
        "knee_flexion_contact_r" to R.string.knee_flexion_contact_r,
        "knee_flexion_peak_l" to R.string.knee_flexion_peak_l,
        "knee_flexion_peak_r" to R.string.knee_flexion_peak_r,
        "fppa_peak_l" to R.string.fppa_peak_l,
        "fppa_peak_r" to R.string.fppa_peak_r,
        "knee_ankle_ratio" to R.string.knee_ankle_ratio,
        "flexion_asymmetry_pct" to R.string.flexion_asymmetry_pct,
        "quality" to R.string.quality
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        previousTab = savedInstanceState?.getString("previous_tab")
        guestTechniqueOrigin = savedInstanceState?.getString("guest_technique_origin")
        val restoredDay = savedInstanceState?.getString("diary_scope")
            ?.takeIf { it == diaryScope() }?.let { savedInstanceState.getString("diary_day") }
        if (savedInstanceState?.getString("screen") == "starter_shopping") shoppingReturnDay = restoredDay
        WorkoutDraft.bindLegacy(this)
        test = prefs.getString("jump_test", "cmj") ?: "cmj"
        formChoice = FormChoice(prefs.getString("exercise", "squat") ?: "squat", prefs.getString("exercise_side", null))
        val retained = lastNonConfigurationInstance as? RetainedResult
        if (retained != null) { analysis = retained.analysis; uploadedId = retained.uploadedId; test = retained.test; queuedId = retained.queuedId; edits = retained.edits; clientId = retained.clientId; selectedSession = retained.selectedSession; resultSession = retained.resultSession }
        readinessRun = retained?.readinessRun == true
        huaweiLiveRequestOwner = savedInstanceState?.getString("huawei_live_owner")?.takeIf { it == healthSourceScope() }
        huaweiImportOwner = savedInstanceState?.getString("huawei_import_owner")?.takeIf { it == healthSourceScope() }
        pendingReadinessScope = savedInstanceState?.getString("readiness_capture_scope")?.takeIf { it == diaryScope() }
        lastForm = retained?.form
        assistantChat = retained?.chat ?: AssistantChat()
        savedInstanceState?.getString("form_exercise")?.let { formChoice = FormChoice(it, savedInstanceState.getString("form_side")) }
        pendingPhoto = PendingPhoto.restore(savedInstanceState)
        formFromWorkout = savedInstanceState?.getBoolean("form_from_workout") == true
        workoutFormTarget = WorkoutFormTarget.restore(savedInstanceState?.getBundle("workout_form_target"))
            ?.takeIf { it.scope == diaryScope() }
        pendingWorkoutFormTarget = WorkoutFormTarget.restore(savedInstanceState?.getBundle("pending_workout_form_target"))
        savedInstanceState?.getInt("phone_trial")?.takeIf { it in 1..23 }?.let {
            pendingTrial = PhoneTrial(it, savedInstanceState.getInt("phone_fps").takeIf { fps -> fps > 0 })
        }
        if (savedInstanceState?.getString("screen") == "diagnostics" || pendingTrial != null) diagnostics()
        else if (savedInstanceState?.getString("screen") == "profile") profile()
        else if (lastForm != null && retained?.screen == "form_result") formResult(lastForm!!.metrics, lastForm)
        else if (analysis != null && retained?.screen in listOf("frames", "result")) { if (edits != null) frameEditor() else result() }
        else if (pendingReadinessScope != null) readinessCheck()
        else if (intent.data?.scheme == "talos") home() else if (!openVideo(intent)) {
            restoreSection(savedInstanceState, restoredDay)
        }
        sendPending(automatic = true)
        scheduleReminder(this)
        openNotification(intent)
        openDeepLink(intent)
        openSharedText(intent)
    }

    private var starterAgeRequest: TodayAccount? = null
    private var starterAgeCheckedAt = 0L

    internal fun refreshStarterClubAge() {
        val account = todayAccount()?.takeIf { it.id > 0 } ?: return
        val now = android.os.SystemClock.elapsedRealtime()
        if (starterAgeRequest == account && now - starterAgeCheckedAt < 300_000) return
        starterAgeRequest = account
        starterAgeCheckedAt = now
        clubExecutor.submit {
            val minor = try {
                JSONObject(api(account.server, "/api/me?include_age_band=true", token = account.token))
                    .opt("under_18") as? Boolean
            } catch (_: java.io.IOException) { null } catch (_: org.json.JSONException) { null }
            runOnUiThread {
                if (minor == null || isDestroyed || account != todayAccount()) return@runOnUiThread
                val changed = prefs.getBoolean("starter_club_minor", false) != minor
                prefs.edit().putBoolean("starter_club_minor", minor).apply()
                if (changed) when (screen) {
                    "starter_food" -> starterFood()
                    "starter_workout" -> starterWorkout()
                    "setup" -> page.findViewWithTag<TextView>("starter-scope")?.setText(starterScopeNotice())
                }
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == PHONE_WALK_PERMISSION) {
            getSharedPreferences("permissions", MODE_PRIVATE).edit().putBoolean("phone_walk_denied", !canCountPhoneSteps()).apply()
            if (screen == "phone_walk") phoneWalkHome()
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        if (screen == "phone_walk") phoneWalkHome()
        if (screen in setOf("setup", "starter_food", "starter_workout")) refreshStarterClubAge()
        registerReceiver(dateChanged, android.content.IntentFilter(Intent.ACTION_DATE_CHANGED).apply {
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        })
        if (!refreshTodayAfterDateChange() && !refreshReadinessAfterDateChange())
            page.findViewWithTag<LinearLayout>("today-cards")?.let { healthToday(it) }
        openNudgeStream()
    }

    internal fun refreshReadinessAfterDateChange(): Boolean {
        if (screen != "readiness" || page.tag == todayLocal()) return false
        readinessCheck()
        return true
    }

    private fun openNudgeStream() {
        val owner = todayAccount()?.takeIf { resumed && it.id > 0 } ?: return
        if (nudges == null) nudges = NudgeStream(applicationContext, owner) { type ->
            runOnUiThread { if (!isDestroyed && owner == todayAccount() && screen == "home" && type in TODAY_EVENTS) refreshToday() }
        }
    }

    override fun onPause() {
        resumed = false
        unregisterReceiver(dateChanged)
        page.findViewWithTag<LinearLayout>("today-cards")?.let { clearHealthToday(it) }
        nudges?.close(); nudges = null
        super.onPause()
    }

    private fun openNotification(intent: Intent) {
        if (intent.getStringExtra("open") == "checkin") {
            intent.removeExtra("open")
            val owner = todayAccount()?.takeIf { it.id > 0 } ?: return
            if (intent.getStringExtra(REMINDER_OWNER) == owner.reminderScope) checkin()
        }
        else if (intent.getStringExtra("open") == "today") { intent.removeExtra("open"); home() }
        else if (intent.getStringExtra("open") == "guest_practice") {
            intent.removeExtra("open")
            openGuestPractice()
        }
    }

    /** talos://tool/<key> from launcher shortcuts and links: the tool with that key, or Today for an unknown key. */
    private fun openDeepLink(intent: Intent): Boolean {
        val link = intent.data?.takeIf { it.scheme == "talos" && it.host == "tool" } ?: return false
        intent.data = null
        guestTechniqueOrigin = null
        openTool(link.pathSegments.firstOrNull().orEmpty())
        return true
    }

    internal fun startReadinessJump() {
        selectedSession = null
        recordJump(whenReady = true, readiness = true)
    }

    private data class RetainedResult(val analysis: Analysis?, val uploadedId: Long?, val test: String, val queuedId: String?, val edits: FrameEdits?, val clientId: String?, val selectedSession: ClubSession?, val resultSession: ClubSession?, val form: FormResult?, val chat: AssistantChat, val screen: String, val readinessRun: Boolean)

    @Deprecated("Uses the platform non-configuration state API")
    override fun onRetainNonConfigurationInstance(): Any = RetainedResult(analysis, uploadedId, test, queuedId, edits, clientId,
        selectedSession, resultSession, lastForm, assistantChat, screen, readinessRun)

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        huaweiLiveRequestOwner?.let { outState.putString("huawei_live_owner", it) }
        huaweiImportOwner?.let { outState.putString("huawei_import_owner", it) }
        outState.putString("form_exercise", formChoice.exercise)
        outState.putString("form_side", formChoice.side)
        outState.putBoolean("form_from_workout", formFromWorkout)
        outState.putBundle("workout_form_target", workoutFormTarget?.bundle())
        outState.putBundle("pending_workout_form_target", pendingWorkoutFormTarget?.bundle())
        pendingReadinessScope?.let { outState.putString("readiness_capture_scope", it) }
        saveYogaPractice(outState)
        if (screen == "workout") WorkoutDraft.load(this)?.let { draft ->
            outState.putString("workout_draft_id", draft.clientId)
            outState.putInt("workout_scroll", (page.parent as ScrollView).scrollY)
        }
        val diary = if (screen == "starter_shopping") shoppingOrigin else page.tag as? DiaryLocation
        val foodReview = photoReviewDraft?.takeIf {
            it.location.scope == diaryScope() && (screen == "food_photo_review" || (screen == "busy" && it.sending))
        }
        foodReview?.let {
            outState.putBundle("food_review_draft", it.bundle(if (it.sending) it.scrollY else (page.parent as ScrollView).scrollY))
        }
        outState.putString("screen", when {
            foodReview != null -> "food_photo_review"
            screen == "busy" && diary != null -> "nutrition"
            else -> screen
        })
        outState.putString("previous_tab", previousTab)
        outState.putString("guest_technique_origin", guestTechniqueOrigin)
        diary?.takeIf { it.scope != null }?.let {
            outState.putString("diary_day", it.day)
            outState.putString("diary_scope", it.scope)
        }
        (page.tag as? WeekLocation)?.let {
            outState.putString("week_monday", it.monday.toString())
            outState.putString("week_scope", it.scope)
        }
        pendingPhoto?.save(outState)
        pendingTrial?.let {
            outState.putInt("phone_trial", it.number)
            outState.putInt("phone_fps", it.targetFps ?: 0)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        pendingReadinessScope = null
        setIntent(intent)
        if (!openSharedText(intent) && !openDeepLink(intent)) openVideo(intent)
        openNotification(intent)
    }

    /** Text shared from another app becomes a draft in the assistant; nothing is sent until the user taps Send. */
    private fun openSharedText(intent: Intent): Boolean {
        if (intent.action != Intent.ACTION_SEND || intent.type?.startsWith("text/") != true) return false
        val shared = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim()?.take(4000).orEmpty()
        intent.action = null
        if (token().isEmpty()) login(getString(R.string.share_signed_out))
        else assistantScreen(getString(R.string.share_draft_note), draft = shared)
        return true
    }

    @Suppress("DEPRECATION")
    private fun openVideo(intent: Intent): Boolean {
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> if (Build.VERSION.SDK_INT >= 33)
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else intent.getParcelableExtra(Intent.EXTRA_STREAM)
            else -> null
        } ?: return false
        if (uri.scheme !in listOf("content", "file")) {
            jumpHome(getString(R.string.local_video))
        } else startAnalysis(uri, if (BuildConfig.DEBUG) intent.getStringExtra("analysis_mode").orEmpty() else "full")
        return true
    }

    internal fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
    internal fun token() = prefs.getString("token", "").orEmpty()
    internal fun base() = prefs.getString("server", if (BuildConfig.DEBUG) "http://10.0.2.2:8000"
        else "https://talos.stormlabs.cloud").orEmpty()
    internal fun athleteId() = prefs.getLong("user_id", 0)

    private fun wordmark(parent: LinearLayout) = parent.addView(ImageView(this).apply {
        setImageResource(R.drawable.flight_wordmark); contentDescription = getString(R.string.brand)
    }, LinearLayout.LayoutParams(dp(91), dp(26)))

    internal fun stage(height: Int) = LinearLayout.LayoutParams(-1, dp(height)).apply { marginStart = -dp(18); marginEnd = -dp(18) }

    internal fun guestTechniqueLink() {
        if (token().isNotEmpty()) return
        button(getString(R.string.ui_technique), look = ActionTone.TEXT) {
            guestTechniqueOrigin = screen
            formHome()
        }.tag = "guest-technique"
    }

    internal fun layout(title: String, name: String, headline: Boolean = true, menu: ((View) -> Unit)? = null) {
        if (name != "food_photo_review" && !(screen == "food_photo_review" && name == "busy" && photoReviewDraft?.sending == true))
            photoReviewDraft = null
        screen = name
        progress = null
        progressText = null
        val scroll = ScrollView(this).apply {
            isFillViewport = true
            setBackgroundColor(getColor(R.color.paper))
        }
        page = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(14), dp(18), dp(28))
        }
        scroll.addView(page)
        // Target 35 draws edge-to-edge. Keep controls outside system bars and the keyboard.
        val shell = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(getColor(R.color.paper))
            addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        }
        val tabs = buildMap {
            put("home", UiTile(R.string.ui_today, "home") { home() })
            put("gym", UiTile(R.string.tab_training, "training") {
                if (starterProfile().enabled && hasStarterGuidance(movement = true)) starterWorkout() else openTool("workout")
            })
            put("nutrition", UiTile(R.string.tab_food, "food") {
                if (starterProfile().enabled && hasStarterGuidance(movement = false)) starterFood() else openTool("nutrition")
            })
            if (token().isNotEmpty()) put("form", UiTile(R.string.ui_technique, "form") { formHome() })
            put("profile", UiTile(R.string.ui_profile, "profile") { profile() })
        }
        val selected = tabs.keys.indexOf(name)
        val previous = tabs.keys.indexOf(previousTab)
        val items = tabs.values.toList()
        val bottom = if (selected >= 0) navigation(items, selected, previous) else null
        val rail = if (selected >= 0) navigation(items, selected, previous, rail = true) else null
        if (selected >= 0) {
            previousTab = name
            guestTechniqueOrigin = null
        }
        val window = adaptiveWindow(shell, bottom, rail)
        window.setOnApplyWindowInsetsListener { view, insets ->
            if (Build.VERSION.SDK_INT >= 30) {
                val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.ime())
                view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            } else {
                @Suppress("DEPRECATION")
                view.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop,
                    insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
            }
            insets
        }
        setContentView(window)
        page.arrive()
        window.requestApplyInsets()
        val tab = selected >= 0
        val backable = !tab && name !in listOf("login", "busy", "frames")
        // Conventional app bar: back arrow and a one-line title on nested screens; tabs get a one-line title.
        // Only Today (its own greeting) and the pre-sign-in screens keep the wordmark.
        var titleParent = page
        if (backable) {
            titleParent = row(center = true).apply { setPadding(0, 0, 0, dp(4)) }
            titleParent.addView(android.widget.ImageView(this).apply {
                setImageDrawable(lineIcon("back", ink))
                scaleType = android.widget.ImageView.ScaleType.CENTER
                setPadding(dp(12), dp(12), dp(12), dp(12))
                contentDescription = getString(R.string.nav_back)
                isClickable = true
                isFocusable = true
                background = android.graphics.drawable.RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)),
                    null, shape(Color.TRANSPARENT, 0))
                setOnClickListener { onBackPressed() }
            }, LinearLayout.LayoutParams(dp(48), dp(48)).apply { marginStart = -dp(12); marginEnd = dp(4) })
        } else if (!tab || name == "home") {
            titleParent = row(center = true)
            wordmark(titleParent)
            titleParent.addView(View(this), LinearLayout.LayoutParams(0, 0, 1f))
        }
        if (menu != null) titleParent.addView(ImageView(this).apply {
            setImageDrawable(lineIcon("overflow", ink))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = getString(R.string.more_options)
            isClickable = true
            isFocusable = true
            background = android.graphics.drawable.RippleDrawable(ColorStateList.valueOf(getColor(R.color.hover)), null, null)
            setOnClickListener { menu(it) }
        }, LinearLayout.LayoutParams(dp(48), dp(48)).apply { marginEnd = -dp(12) })
        if (!backable) titleParent = page
        if (headline) TextView(this).apply {
            text = title
            typeSize(if (backable) 21 else 28)
            instrumentType(display = true)
            isAllCaps = true
            setTextColor(ink)
            maxLines = if (backable && resources.configuration.fontScale > 1.3f) 3 else 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            if (!backable) setPadding(0, dp(if (tab) 4 else 9), 0, dp(6))
            if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
            titleParent.addView(this, LinearLayout.LayoutParams(if (backable) 0 else -1, -2, if (backable) 1f else 0f))
        }
    }

    internal fun text(value: String, size: Int = 16, color: Int = if (size <= 14) muted else ink, parent: LinearLayout = page): TextView = TextView(this).apply {
        text = value
        typeSize(size)
        instrumentType(display = size >= 17)
        setTextColor(color)
        setPadding(0, dp(5), 0, dp(5))
        parent.addView(this, LinearLayout.LayoutParams(-1, -2))
    }

    internal fun button(label: String, primary: Boolean = false, parent: LinearLayout = page, look: ActionTone? = null,
                       action: () -> Unit): Button = Button(this).apply {
        text = label
        isAllCaps = false
        minHeight = dp(48)
        minimumWidth = 0
        setPadding(dp(12), dp(10), dp(12), dp(10))
        val tone = look ?: when {
            primary -> ActionTone.PRIMARY
            label == getString(R.string.home) || label == getString(R.string.cancel) || label == getString(R.string.ui_server_settings) -> ActionTone.TEXT
            label == getString(R.string.continue_offline) -> ActionTone.TONAL
            else -> ActionTone.SECONDARY
        }
        styleButton(this, primary, tone)
        setOnClickListener { action() }
        parent.addView(this, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(10) })
    }

    internal fun field(label: String, value: String = "", type: Int = InputType.TYPE_CLASS_TEXT,
                       parent: LinearLayout = page): EditText {
        val caption = text(label, 14, parent = parent).apply { setPadding(0, dp(14), 0, dp(6)) }
        return EditText(this).apply {
            id = View.generateViewId()
            caption.labelFor = id
            setSingleLine(true)
            inputType = type // after setSingleLine, which would otherwise drop password masking
            setText(value)
            instrumentType()
            setTextColor(ink)
            setHintTextColor(muted)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            backgroundTintList = null
            background = GradientDrawable().apply {
                setColor(getColor(R.color.surface))
                cornerRadius = dp(4).toFloat()
                setStroke(dp(2), ColorStateList(arrayOf(intArrayOf(android.R.attr.state_focused), intArrayOf()),
                    intArrayOf(green, getColor(R.color.line))))
            }
            minHeight = dp(48)
            parent.addView(this, LinearLayout.LayoutParams(-1, -2))
        }
    }

    internal fun login(message: String? = null, showServer: Boolean = false, server: String = base()) {
        layout(getString(R.string.sign_in), "login")
        page.addView(FlightView(this, null), stage(230))
        text(getString(R.string.login_intro), 17)
        if (message != null) notice(message, caution = true)
        val email = field(getString(R.string.email), type = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        val password = field(getString(R.string.password), type = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        password.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        lateinit var connection: LinearLayout
        lateinit var url: EditText
        button(getString(R.string.sign_in), primary = true) {
            val address = try { serverUrl(url.text.toString()) } catch (e: IOException) {
                connection.visibility = View.VISIBLE
                url.error = errorMessage(e)
                url.requestFocus()
                return@button
            }
            val emailValue = email.text.toString().trim()
            val passwordValue = password.text.toString()
            if (emailValue.isBlank() || passwordValue.isBlank()) {
                val field = if (emailValue.isBlank()) email else password
                field.error = getString(if (emailValue.isBlank()) R.string.need_email else R.string.need_password)
                field.requestFocus()
                return@button
            }
            password.text.clear()
            work(getString(R.string.signing_in), {
                val response = JSONObject(api(address, "/api/auth/login", "POST", body =
                    JSONObject().put("email", emailValue).put("password", passwordValue)))
                val newToken = response.getString("token")
                val user = response.getJSONObject("user")
                if (user.getString("role") != "athlete") {
                    runCatching { api(address, "/api/auth/logout", "POST", newToken) }
                    throw AppError(R.string.athlete_account)
                }
                Triple(newToken, user.getString("name"), user.getLong("id"))
            }, { (newToken, name, id) ->
                gymData = null
                val prior = prefs.getLong("user_id", 0)
                if (prior != id || base() != address) {
                    prefs.edit().remove("starter_club_minor").apply()
                    releaseCardio()
                    clearFlightMemory()
                    clearAccountScreenState()
                    selectedSession = null
                    resultSession = null
                    if (prior != 0L) lastForm = null
                    assistantChat = AssistantChat()
                    if (prior != 0L) {
                        analysis = null; edits = null; uploadedId = null; queuedId = null; clientId = null
                        readinessRun = false
                    }
                }
                prefs.edit().putString("server", address).putString("token", newToken)
                    .putString("name", name).putString("email", emailValue).putLong("user_id", id)
                    .remove("offline_mode").apply()
                nudges?.close(); nudges = null
                clearCheckinNotifications(this)
                openNudgeStream()
                TodayWidget.refresh(this)
                if (analysis != null) result() else home()
                offerGuestShoppingImport()
                sendPending(automatic = true)
            }, { login(it, showServer = connection.visibility == View.VISIBLE, server = address) })
        }
        button(getString(R.string.continue_offline)) {
            prefs.edit().putBoolean("offline_mode", true).apply()
            if (analysis != null) result() else home()
        }
        button(getString(R.string.ui_server_settings)) {
            connection.visibility = if (connection.visibility == View.VISIBLE) View.GONE else View.VISIBLE
            if (connection.visibility == View.VISIBLE) connection.post {
                connection.requestRectangleOnScreen(android.graphics.Rect(0, 0, connection.width, connection.height))
            }
        }.apply {
            textSize = 14f
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
        }
        connection = card().apply { visibility = if (showServer) View.VISIBLE else View.GONE }
        url = field(getString(R.string.server_url), server, InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI, connection)
    }

    /** The jump test, one tap from its Today card and the tools hub (SPEC 10.2). */
    internal fun jumpHome(message: String? = null) {
        layout(getString(R.string.tool_jump), "jump", headline = false)
        val signedIn = token().isNotEmpty()
        text(getString(R.string.tool_jump), 30).apply {
            instrumentType(display = true)
            setPadding(0, dp(10), 0, 0)
            if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        }
        if (message != null) notice(message, caution = true)
        page.addView(FlightView(this, FlightStrip.read(prefs.getString("flight_strip", null))), stage(340))
        selectedSession?.let { text(getString(R.string.chosen_session, sessionLabel(it)), 14, green) }
        val types = RadioGroup(this).apply {
            orientation = RadioGroup.HORIZONTAL
            background = shape(getColor(R.color.hover), 4, getColor(R.color.edge))
            setPadding(dp(3), dp(3), dp(3), dp(3))
        }
        listOf(Triple("cmj", R.string.ui_cmj_short, R.string.cmj),
            Triple("drop_jump", R.string.ui_drop_short, R.string.drop_jump)).forEach { (value, label, fullLabel) ->
            types.addView(RadioButton(this).apply {
                id = View.generateViewId()
                text = getString(label)
                contentDescription = getString(fullLabel)
                textSize = 14f
                minHeight = dp(48)
                isChecked = test == value
                isEnabled = selectedSession == null
                segment()
                setOnClickListener { test = value; prefs.edit().putString("jump_test", value).apply() }
            }, RadioGroup.LayoutParams(0, -2, 1f))
        }
        page.addView(types, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        button(getString(R.string.ready_record), primary = true) { recordJump(whenReady = true) }.apply { minHeight = dp(56); textSize = 17f }
        text(getString(R.string.ready_explainer), 13).setPadding(dp(2), dp(8), dp(2), 0)
        button(getString(R.string.pick_video)) { filmingGuide(back = { jumpHome() }) { pickJumpVideo() } }
        if (analysis != null) button(getString(R.string.last_result), look = ActionTone.TEXT) { result() }
        if (signedIn) toolRow(UiTile(R.string.history, "history") { history() }, UiTile(R.string.ui_club, "club") { clubHome() })
        if (signedIn) pendingControls()
        if (!signedIn) text(getString(R.string.coach_note), 13).setPadding(0, dp(18), 0, 0)
    }

    internal fun profile() {
        layout(getString(R.string.ui_profile), "profile")
        // One compact account row (DESIGN.md), not a centred card with a big avatar.
        val head = row(center = true).apply { setPadding(0, dp(8), 0, dp(4)) }
        iconTile("profile", head).layoutParams = LinearLayout.LayoutParams(dp(48), dp(48)).apply { marginEnd = dp(14) }
        val account = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        head.addView(account, LinearLayout.LayoutParams(0, -2, 1f))
        fun line(value: String, size: Int) = text(value, size, parent = account).apply {
            setPadding(0, 0, 0, 0); if (size > 14) instrumentType(display = true)
        }
        if (token().isEmpty()) {
            line(getString(R.string.not_signed_in), 18)
            line(getString(R.string.login_intro), 13)
            button(getString(R.string.sign_in), primary = true, parent = account) { login() }
        } else {
            line(prefs.getString("name", "").orEmpty(), 18)
            prefs.getString("email", null)?.let { line(it, 13).setPadding(0, 0, 0, 0) }
        }
        healthProfile()
        if (token().isNotEmpty()) {
            toolList(R.string.section_you, Tools.you)
            if (todayAccount()?.id?.let { it > 0 } == true) {
                settingRow("training", getString(R.string.reflection_history), getString(R.string.reflection_private),
                    settingsGroup()) { workoutReflectionHistory() }
            }
            toolList(R.string.tools_club, Tools.club)
        }
        val settings = getSharedPreferences("instrument", android.content.Context.MODE_PRIVATE)
        val options = listOf("dark" to R.string.dark_mode, "light" to R.string.light_mode, "system" to R.string.system_mode)
        eyebrow(getString(R.string.profile_advanced)).setPadding(0, dp(22), 0, 0)
        val group = settingsGroup()
        settingRow("form", getString(R.string.setup_title), "", group) { gettingStarted() }
        divider(group)
        settingRow("appearance", getString(R.string.appearance),
            getString(options.first { it.first == settings.getString("appearance", "dark") }.second), group) {
            appearanceSheet()
        }
        if (token().isNotEmpty()) {
            divider(group)
            settingRow("server", getString(R.string.server_url), base(), group) { profileServer() }
                .tag = "profile-current-server"
        }
        divider(group)
        settingRow("diagnostics", getString(R.string.diagnostics), diagnosticsProgress(), group) { diagnostics() }
        if (token().isNotEmpty()) settingsGroup().let { out ->
            (out.layoutParams as LinearLayout.LayoutParams).topMargin = dp(16)
            settingRow("signout", getString(R.string.sign_out), null, out, subtle = true) { leaveProfile(showServer = false) }
        }
        if (token().isNotEmpty()) pendingControls()
    }

    private fun profileServer() {
        val owner = todayAccount() ?: return
        bottomSheet(getString(R.string.server_url), footer = { dialog, actions ->
            button(getString(R.string.profile_switch_server), parent = actions, look = ActionTone.TONAL) {
                dialog.dismiss()
                if (owner == todayAccount()) confirmSheet(R.string.profile_switch_server, R.string.profile_switch_confirm) {
                    if (owner == todayAccount()) leaveProfile(showServer = true)
                }
            }
        }) { _, panel ->
            text(owner.server, 16, parent = panel).setTextIsSelectable(true)
        }
    }

    private fun diagnosticsProgress(): String? {
        val rows = DiagnosticLog(this).read()
        val jumps = rows.filter { it.completedJump() }.map { it.getInt("trial") }.toSet()
        val sets = rows.filter { it.completedSquat() && it.has("human_reps") }.map { it.getInt("trial") }.toSet()
        val done = (jumps + sets).size
        return if (done > 0) "$done/23" else null
    }

    private fun leaveProfile(showServer: Boolean) {
        val savedToken = token()
        val savedBase = base()
        work(getString(R.string.signing_out), { runCatching { api(savedBase, "/api/auth/logout", "POST", savedToken) } }, {
            signOutLocal(); login(showServer = showServer)
        }, {
            signOutLocal(); login(showServer = showServer)
        })
    }

    private fun releaseCardio() {
        PhoneWalkSession.cancel(starterStore())
        if (CardioState.running) {
            CardioState.stop(this)
            stopService(Intent(this, CardioService::class.java))
        }
        CardioState.release()
        lastField = null
    }

    private fun signOutLocal() {
        releaseCardio()
        clearFlightMemory(); showExperimental = false
        gymData = null
        prefs.edit().remove("token").remove("name").remove("email").remove("user_id").remove("starter_club_minor").apply()
        nudges?.close(); nudges = null
        clearCheckinNotifications(this)
        clearAccountScreenState()
        TodayWidget.refresh(this)
        selectedSession = null
        resultSession = null
        analysis = null
        readinessRun = false
        edits = null
        uploadedId = null
        queuedId = null
        clientId = null
        lastForm = null
        assistantChat = AssistantChat()
    }

    private fun sessionLabel(session: ClubSession): String = buildString {
        append(session.title)
        append("\n" + localDateTime(session.startsAt, resources.configuration.locales[0]))
        if (session.place.isNotBlank()) append(" · " + session.place)
        append("\n" + getString(if (session.test == "cmj") R.string.cmj else R.string.drop_jump))
        if (session.jumpCount > 0) append(" · " + getString(R.string.session_attempt, session.jumpCount + 1, session.trials))
        if (session.cancelled) append(" · " + getString(R.string.session_cancelled))
    }

    internal fun clubHome() {
        layout(getString(R.string.ui_club), "club")
        val host = page
        val day = todayLocal()
        var checkin: TextView? = null
        var feedback: TextView? = null
        if (token().isNotEmpty()) {
            val statusGroup = settingsGroup()
            checkin = statusRow("checkin", getString(R.string.checkin_title), statusGroup) { checkin() }
            divider(statusGroup)
            feedback = statusRow("assistant", getString(R.string.feedback_title), statusGroup) { feedback() }
        }
        val sessions = card()
        section(R.string.sessions_title, sessions)
        val status = text(getString(if (token().isEmpty()) R.string.club_sign_in else R.string.club_loading), 14, parent = sessions)
        val placeholders = if (token().isNotEmpty()) skeleton(sessions) else null
        selectedSession?.let { text(getString(R.string.chosen_session, sessionLabel(it)), 14, parent = sessions) }
        if (selectedSession != null) button(getString(R.string.session_clear), parent = sessions) {
            selectedSession = null; clubHome()
        }
        if (token().isEmpty()) return
        val savedToken = token(); val savedBase = base(); val owner = prefs.getLong("user_id", 0)
        fun current() = !isDestroyed && page === host && token() == savedToken && base() == savedBase
        clubExecutor.submit {
            try {
                val rows = parseSessions(api(savedBase, "/api/sessions?from=${Instant.now()}&limit=5", token = savedToken))
                runOnUiThread {
                    if (current()) {
                        placeholders?.let { sessions.removeView(it) }
                        status.text = if (rows.isEmpty()) getString(R.string.sessions_empty) else ""
                        selectedSession?.let { chosen ->
                            rows.firstOrNull { it.id == chosen.id }?.let { fresh ->
                                if (fresh.cancelled) { selectedSession = null; jumpHome(); return@runOnUiThread }
                                selectedSession = fresh
                            } ?: run { selectedSession = null; jumpHome(); return@runOnUiThread }
                        }
                        rows.forEach { session ->
                            button(sessionLabel(session), parent = sessions, look = ActionTone.TONAL) {
                                selectedSession = session; test = session.test; jumpHome()
                            }.apply {
                                isEnabled = !session.cancelled
                                gravity = Gravity.START or Gravity.CENTER_VERTICAL
                                setPadding(dp(16), dp(12), dp(16), dp(12))
                                compoundDrawablePadding = dp(12)
                                setCompoundDrawablesRelativeWithIntrinsicBounds(lineIcon("club", green), null, null, null)
                            }
                        }
                    }
                }
            } catch (_: Exception) { runOnUiThread { if (current()) { placeholders?.let { sessions.removeView(it) }; status.text = getString(R.string.sessions_offline) } } }
        }
        clubExecutor.submit {
            val queued = synchronized(uploadLock) { runCatching { pending().checkin(day) }.getOrNull() }
            val done = if (queued != null) true else runCatching {
                JSONArray(api(savedBase, "/api/checkins?athlete_id=$owner&from=$day&to=$day", token = savedToken)).length() > 0
            }.getOrNull()
            runOnUiThread { if (current()) {
                checkin?.text = getString(when {
                    queued != null -> R.string.checkin_pending
                    done == true -> R.string.checkin_done
                    done == false -> R.string.checkin_not_done
                    else -> R.string.checkin_unknown
                })
                checkin?.visibility = View.VISIBLE
            } }
            val unread = runCatching { JSONObject(api(savedBase, "/api/me/unread", token = savedToken)).getInt("comments") }.getOrNull()
            runOnUiThread { if (current()) {
                feedback?.text = if (unread == null) getString(R.string.feedback_unknown)
                    else getString(R.string.feedback_unread, unread)
                feedback?.visibility = View.VISIBLE
            } }
        }
    }

    /** [addMinutes] adds a finished timer to today's training minutes (SPEC 9); the athlete still saves. */
    internal fun checkin(addMinutes: Int = 0, fromSleep: Boolean = false) {
        val day = todayLocal()
        val savedToken = token(); val savedBase = base(); val owner = prefs.getLong("user_id", 0)
        work(getString(R.string.checkin_title), {
            synchronized(uploadLock) { pending().checkin(day) } ?: try {
                val rows = JSONArray(api(savedBase, "/api/checkins?athlete_id=$owner&from=$day&to=$day", token = savedToken))
                if (rows.length() == 0) null else rows.getJSONObject(0)
            } catch (e: IOException) { if (e is ApiError) throw e else null }
        }, { saved -> checkinForm(day, if (addMinutes <= 0) saved else JSONObject(saved?.toString() ?: "{}").put("training_minutes",
            (saved?.optInt("training_minutes", 0) ?: 0) + addMinutes), fromSleep = fromSleep) }, {
            if (fromSleep) sleepDetail(it) else home(it)
        })
    }

    private fun checkinForm(day: String, saved: JSONObject?, message: String? = null, fromSleep: Boolean = false) {
        layout(getString(R.string.checkin_title), if (fromSleep) "sleep_checkin" else "checkin")
        text(getString(R.string.checkin_day, localDate(day, resources.configuration.locales[0])), 14)
        text(getString(R.string.checkin_scale), 14)
        if (message != null) notice(message, caution = true)
        val keys = listOf("sleep", "fatigue", "soreness", "stress", "mood")
        val groups = listOf(R.string.checkin_sleep to R.array.checkin_sleep_words, R.string.checkin_fatigue to R.array.checkin_fatigue_words,
            R.string.checkin_soreness to R.array.checkin_soreness_words, R.string.checkin_stress to R.array.checkin_stress_words,
            R.string.checkin_mood to R.array.checkin_mood_words).mapIndexed { index, (label, words) ->
            scalePicker(getString(label), 1..5, resources.getStringArray(words).toList(), saved?.optInt(keys[index], 0))
        }
        fun optional(key: String) = if (saved == null || saved.isNull(key)) "" else saved.getString(key)
        section(R.string.checkin_training).setPadding(0, dp(22), 0, 0)
        val minutes = field(getString(R.string.checkin_minutes), optional("training_minutes"), InputType.TYPE_CLASS_NUMBER)
        val effort = scalePicker(getString(R.string.checkin_rpe), 0..10, resources.getStringArray(R.array.effort_words).toList(),
            optional("rpe").toIntOrNull(), small = true, optional = true)
        text(getString(R.string.checkin_optional), 14).setPadding(0, dp(8), 0, 0)
        section(R.string.rd_morning).setPadding(0, dp(18), 0, 0)
        val healthSlot = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; page.addView(this) }
        val restingHr = field(getString(R.string.rd_resting_hr_field), optional("resting_hr"), InputType.TYPE_CLASS_NUMBER)
        val hrv = decimalField(R.string.rd_hrv_field, optional("hrv_rmssd"))
        val clock = InputType.TYPE_CLASS_DATETIME or InputType.TYPE_DATETIME_VARIATION_TIME
        val sleepTimes = row(page)
        val bedtime = field(getString(R.string.rd_bedtime_field), optional("bedtime"), clock, LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; sleepTimes.addView(this, LinearLayout.LayoutParams(0, -2, 1f).apply { marginEnd = dp(8) }) })
        val wakeTime = field(getString(R.string.rd_wake_field), optional("wake_time"), clock, LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; sleepTimes.addView(this, LinearLayout.LayoutParams(0, -2, 1f)) })
        healthCheckinButton(healthSlot, restingHr, hrv, bedtime, wakeTime)
        val validation = text("", 14, getColor(R.color.error)).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        fun showValidation(message: String) {
            validation.text = message
            validation.visibility = View.VISIBLE
        }
        text(getString(R.string.checkin_audience), 14)
        button(getString(R.string.checkin_save), primary = true) {
            if (groups.any { it.value() == null }) {
                showValidation(getString(R.string.checkin_choose_scores))
                return@button
            }
            val body = try { checkinBody(
                groups.map { it.value()!! },
                minutes.text.toString(), effort.value()?.toString() ?: "", restingHr.text.toString(), hrv.text.toString(),
                bedtime.text.toString(), wakeTime.text.toString()) } catch (e: AppError) {
                showValidation(errorMessage(e)); return@button
            }
            val queue = pending(); val savedToken = token(); val savedBase = base()
            val checkinOwner = todayAccount()
            val checkinSavedAt = java.time.LocalDateTime.now()
            work(getString(R.string.checkin_saving), {
                synchronized(uploadLock) {
                    if (Thread.currentThread().isInterrupted) throw InterruptedException()
                    try { queue.enqueueCheckin(day, body) }
                    catch (_: Exception) { throw AppError(R.string.pending_save_failed) }
                    queue.sendCheckin(day) { date, value ->
                        // Verify the success body, or a captive portal 200 would drop the queued check-in.
                        require(JSONObject(api(savedBase, "/api/me/checkins/$date", "PUT", savedToken, value)).getString("day") == date)
                    }
                }
            }, {
                checkinOwner?.let { recordReminderHour(it, day, checkinSavedAt) }
                if (fromSleep) sleepDetail() else home()
                snack(getString(R.string.checkin_saved))
            }, { checkinForm(day, body, getString(R.string.checkin_queued) + "\n" + it, fromSleep = fromSleep) })
        }
        reminderControl()
    }

    internal fun feedback(offset: Int = 0) {
        val savedToken = token(); val savedBase = base(); val owner = prefs.getLong("user_id", 0)
        work(getString(R.string.feedback_title), {
            parseComments(api(savedBase, "/api/comments?athlete_id=$owner&limit=50&offset=$offset", token = savedToken))
        }, { rows ->
            feedbackForm(rows, offset)
            // Mark read only after the page is actually shown; the newest page clears the badge.
            if (offset == 0) clubExecutor.submit {
                runCatching { api(savedBase, "/api/me/read", "POST", savedToken) }
            }
        }, { home(it) })
    }

    private fun feedbackForm(rows: List<ClubComment>, offset: Int, draft: String = "", message: String? = null) {
        layout(getString(R.string.feedback_title), "feedback")
        if (message != null) text(message, 15, getColor(R.color.error))
        if (rows.isEmpty()) text(getString(R.string.feedback_empty))
        val reply = field(getString(R.string.feedback_reply), draft).apply {
            setSingleLine(false); minLines = 2; maxLines = 8
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
            filters = arrayOf(android.text.InputFilter.LengthFilter(1000))
        }
        button(getString(R.string.feedback_send), primary = true) {
            val body = reply.text.toString().trim()
            if (body.isEmpty()) { reply.error = getString(R.string.feedback_required); return@button }
            val savedToken = token(); val savedBase = base(); val owner = prefs.getLong("user_id", 0)
            work(getString(R.string.feedback_sending), {
                api(savedBase, "/api/comments", "POST", savedToken, JSONObject().put("athlete_id", owner).put("body", body))
            }, { feedback() }, { feedbackForm(rows, offset, body, it) })
        }
        for (comment in rows) {
            text(getString(R.string.feedback_author, comment.authorName, getString(when (comment.authorRole) {
                "coach" -> R.string.role_coach
                "admin" -> R.string.role_admin
                else -> R.string.role_athlete
            })), 18, green)
            text(localDateTime(comment.createdAt, resources.configuration.locales[0]), 14)
            comment.jumpId?.let { text(getString(R.string.feedback_jump, it), 14) }
            comment.sessionId?.let { text(getString(R.string.feedback_session, it), 14) }
            text(comment.body)
        }
        if (rows.size == 50) button(getString(R.string.feedback_older)) { feedback(offset + 50) }
        if (offset > 0) button(getString(R.string.feedback_newest)) { feedback() }
    }

    private fun recordJump(whenReady: Boolean = false, readiness: Boolean = false) {
        pendingReadinessScope = if (readiness) diaryScope() ?: return login() else null
        val intent = Intent(this, JumpCaptureActivity::class.java)
            .putExtra("test", if (readiness) "readiness" else test).putExtra("when_ready", whenReady)
        launchVideo(intent, if (readiness) READINESS_CAPTURE else JUMP_CAPTURE)
    }

    private fun pickJumpVideo(readiness: Boolean = false) {
        if (!readiness) pendingReadinessScope = null
        val pick = if (Build.VERSION.SDK_INT >= 33) Intent(MediaStore.ACTION_PICK_IMAGES)
            else Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
        launchVideo(pick.setType("video/*"), if (readiness) READINESS_PICKER else JUMP_PICKER)
    }

    internal fun filmingGuide(back: () -> Unit = { gettingStarted() }, continueAction: () -> Unit) {
        guideBack = back
        layout(getString(R.string.filming_guide), "guide")
        text(getString(R.string.form_modes_guide), 16)
        page.addView(ImageView(this).apply {
            setImageResource(R.drawable.filming_guide)
            contentDescription = getString(R.string.guide_diagram)
            adjustViewBounds = true
        }, LinearLayout.LayoutParams(-1, dp(140)))
        for (line in listOf(R.string.guide_phone, R.string.guide_body, R.string.guide_face,
                R.string.guide_fps, R.string.guide_slow_motion, R.string.guide_still, R.string.guide_light)) {
            text(getString(line)).setPadding(0, dp(8), 0, dp(8))
        }
        text(getString(R.string.no_video_upload), 14)
        button(getString(android.R.string.ok), primary = true, action = continueAction)
    }

    @Suppress("DEPRECATION")
    internal fun launchVideo(intent: Intent, request: Int) {
        try { startActivityForResult(intent, request) }
        catch (_: Exception) {
            if (request == READINESS_CAPTURE || request == READINESS_PICKER) pendingReadinessScope = null
            val error = getString(R.string.no_video_app)
            if (request == 30) { pendingTrial = null; diagnostics(error) }
            else if (request in 12..13) formHome(error) else if (request == 40) snack(getString(R.string.scan_camera_failed)) else if (request in FOOD_REQUESTS) { pendingPhoto = null; snack(getString(R.string.food_no_app)) } else jumpHome(error)
        }
    }

    internal fun pickPhoneTrial(trial: PhoneTrial) {
        pendingTrial = trial
        val pick = if (Build.VERSION.SDK_INT >= 33) Intent(MediaStore.ACTION_PICK_IMAGES)
            else Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
        launchVideo(pick.setType("video/*"), 30)
    }

    @Deprecated("Uses the platform activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 40) return barcodeResult(resultCode, data?.getStringExtra("code"))
        if (requestCode == GYM_SCAN_REQUEST) {
            val callback = gymScanSaved
            gymScanSaved = null
            if (resultCode == RESULT_OK && data?.getStringExtra("owner") == equipmentOwner()) {
                if (callback != null) callback() else showExerciseCatalogue()
            }
            return
        }
        if (requestCode in FOOD_REQUESTS) return foodPhotoResult(requestCode, resultCode, data?.data)
        if (requestCode == HUAWEI_LIVE_REQUEST) return huaweiAuthorizationResult(resultCode, data)
        if (requestCode == HUAWEI_IMPORT_REQUEST) return handleHuaweiFile(resultCode, data?.data)
        if (requestCode == HEALTH_REQUEST) return healthPermissionResult(resultCode, data)
        if (requestCode == FIELD_TOOL_REQUEST) return if (resultCode == RESULT_OK) cameraToolResult(data) else Unit
        val readiness = requestCode == READINESS_CAPTURE || requestCode == READINESS_PICKER
        if (readiness && (pendingReadinessScope == null || pendingReadinessScope != diaryScope())) {
            pendingReadinessScope = null
            return
        }
        val capture = requestCode == JUMP_CAPTURE || requestCode == READINESS_CAPTURE
        if (capture && resultCode == RESULT_FIRST_USER) return pickJumpVideo(readiness)
        if (readiness) pendingReadinessScope = null
        if (capture && resultCode == RESULT_OK) {
            val name = data?.getStringExtra("clip")?.takeIf { it.matches(Regex("jump-[0-9]+\\.mp4")) }
            val fps = data?.getIntExtra("fps", 0)
            val file = name?.let { java.io.File(cacheDir, "jump-capture/$it") }
            if (file?.isFile == true && fps in listOf(60, 120, 240)) {
                val observedStart = data.getStringExtra("observed_start")?.let {
                    runCatching { java.time.ZonedDateTime.parse(it) }.getOrNull()
                }
                startAnalysis(Uri.fromFile(file), captureFps = fps, readiness = readiness, recordingStart = observedStart)
            } else jumpHome(getString(R.string.no_video_returned))
        }
        if ((requestCode == JUMP_PICKER || requestCode == READINESS_PICKER) && resultCode == RESULT_OK) {
            val uri = data?.data
            if (uri != null) startAnalysis(uri, readiness = readiness) else jumpHome(getString(R.string.no_video_returned))
        }
        if (requestCode == 30) {
            val trial = pendingTrial
            pendingTrial = null
            val uri = data?.data
            if (trial == null || resultCode != RESULT_OK) diagnostics()
            else if (uri == null) diagnostics(getString(R.string.no_video_returned))
            else if (trial.number <= 20) startAnalysis(uri, trial = trial)
            else startRecordedForm(uri, FormChoice("squat", null), trial)
        } else if (requestCode in 12..13) {
            val uri = data?.data
            val origin = pendingWorkoutFormTarget
            pendingWorkoutFormTarget = null
            if (origin != null && origin.scope != diaryScope()) return
            if (resultCode != RESULT_OK) leaveFormExercise()
            else if (uri == null) leaveFormExercise(getString(R.string.no_video_returned))
            else startRecordedForm(uri, formChoice, origin = origin)
        }
    }

    private fun startRecordedForm(uri: Uri, choice: FormChoice, trial: PhoneTrial? = null, origin: WorkoutFormTarget? = null) {
        val expectedGeneration = generation + 1
        val scan = LiveFormPreview(this)
        work(getString(R.string.analysing), { analyzeFormVideo(this, uri, choice, trial, scanFeed(scan, expectedGeneration)) { value ->
            runOnUiThread {
                if (!isDestroyed && generation == expectedGeneration) {
                    progress?.show(value)
                    progressText?.text = getString(R.string.progress, value)
                }
            }
        } }, { metrics ->
            val result = if (origin == null) FormResult(JSONObject(metrics.toJson())) else
                workoutFormResult(JSONObject(metrics.copy(mode = "reps", source = "video").toJson()), origin) ?: return@work
            lastForm = result
            if (trial != null) diagnostics() else formResult(result.metrics, result)
        }, { if (trial != null) diagnostics(it) else leaveFormExercise(it) }, phoneTest = trial != null, scan = scan)
    }

    private fun scanFeed(view: LiveFormPreview, ticket: Int): (android.graphics.Bitmap, jumpscan.core.Frame, Float) -> Unit = { image, frame, fraction ->
        runOnUiThread { if (generation == ticket && !isDestroyed && view.isAttachedToWindow) {
            view.scanFraction = fraction; view.jointColor = getColor(R.color.signal); view.show(image, frame, false)
        } else image.recycle() }
    }

    private fun startAnalysis(uri: Uri, mode: String = "full", trial: PhoneTrial? = null, captureFps: Int? = null,
                              readiness: Boolean = false, recordingStart: java.time.ZonedDateTime? = null) {
        analysis = null
        edits = null
        uploadedId = null
        queuedId = null
        clientId = null
        resultSession = if (trial == null) selectedSession else null
        val expectedGeneration = generation + 1
        readinessRun = trial == null && readiness
        val jumpTest = if (trial == null && !readinessRun) test else "cmj"
        val scan = LiveFormPreview(this)
        work(getString(R.string.analysing), { analyzeVideo(this, uri, jumpTest, mode, trial, captureFps, scanFeed(scan, expectedGeneration)) { value ->
            runOnUiThread {
                if (screen == "busy" && !isDestroyed && generation == expectedGeneration) {
                    progress?.show(value)
                    progressText?.text = getString(R.string.progress, value)
                }
            }
        } }, { analysis = it.copy(recordingStart = recordingStart); if (trial == null) {
            rememberFlight(it)
            if (it.launchImage != null && it.contactFound && android.animation.ValueAnimator.areAnimatorsEnabled()) {
                val at = page.indexOfChild(scan); page.removeView(scan)
                edgePair(it, page, 330)?.let { strip -> page.removeView(strip); page.addView(strip, at.coerceAtLeast(0)) }
                page.postDelayed({ if (generation == expectedGeneration && screen == "busy" && !isDestroyed) result() }, 750)
            } else result()
        } else diagnostics() }, { if (trial == null) jumpHome(it) else diagnostics(it) }, phoneTest = trial != null, scan = scan)
        text(getString(R.string.first_ten), 14)
    }

    private fun expireSession() {
        prefs.edit().remove("token").apply()
        nudges?.close(); nudges = null
        clearCheckinNotifications(this)
        clearAccountScreenState()
        TodayWidget.refresh(this)
    }

    private fun clearAccountScreenState() {
        if (TimerState.running && TimerState.kind == "rest") timerCommand(TimerService.STOP)
        clearWorkoutForm()
        pendingReadinessScope = null
        healthSteps = null
        healthResult = null
        pendingPhoto = null
        photoReviewDraft = null
        cookState = CookState()
        clearTodayCache()
    }

    private fun clearFlightMemory() {
        prefs.edit().remove("flight_strip").remove("flight_cmj").remove("flight_drop_jump").remove("knee_marks").remove("current_knee_marks").apply()
    }

    private fun localHeights(test: String): List<Double> = prefs.getString("flight_$test", "").orEmpty().split(',').mapNotNull { it.toDoubleOrNull() }

    /** Locally kept knee marks of recent jumps, newest first. */
    private fun kneeMarks(): List<String> = prefs.getString("current_knee_marks", "").orEmpty().split(',').filter { it.isNotEmpty() }.reversed()

    private fun kneeCheck(marks: List<String>) = KneeCheck.suggestCheckup(marks.map { mark ->
        KneeCheck.Mark(mark.substringBefore('|').toDoubleOrNull(), mark.substringAfter('|').split(';').filter { it.isNotEmpty() }) })

    private fun rememberFlight(run: Analysis, replace: Boolean = false) {
        FlightStrip.from(run)?.let {
            val heights = localHeights(run.metrics.test)
            prefs.edit().putString("flight_strip", it.encode()).putString("flight_${run.metrics.test}",
                ((if (replace && heights.isNotEmpty()) heights.dropLast(1) else heights) + it.heightCm).takeLast(7).joinToString(","))
                .remove("knee_marks").putString("current_knee_marks", ((if (replace) kneeMarks().drop(1) else kneeMarks()).reversed() +
                    "${run.metrics.kneeAnkleRatio ?: ""}|${run.metrics.warnings.joinToString(";")}").takeLast(KneeCheck.JUMPS * 3).joinToString(",")).apply()
        }
    }

    private fun edgePair(run: Analysis, parent: LinearLayout, tall: Int = 94): LinearLayout? {
        val launch = run.launchImage ?: return null
        val strip = row(parent)
        listOf(Triple(launch, R.string.flight_takeoff, run.landing.takeoffMs), Triple(run.preview, R.string.landing_frame, run.landing.contactMs)).forEachIndexed { index, (image, name, time) ->
            val cell = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }; strip.addView(cell, LinearLayout.LayoutParams(0, -2, 1f))
            cell.addView(ImageView(this).apply { setImageBitmap(image); scaleType = ImageView.ScaleType.FIT_CENTER }, LinearLayout.LayoutParams(-1, dp(tall)))
            text(getString(name), 13, getColor(R.color.ink), cell).setPadding(0, dp(8), 0, 0)
            text(time.toString() + " " + getString(R.string.ui_ms), 13, parent = cell).apply { instrumentType(numeric = true); setPadding(0, 0, 0, 0) }; cell.arrive(index*75L)
            if (tall > 94 && android.animation.ValueAnimator.areAnimatorsEnabled()) cell.apply { scaleX = 1.06f; scaleY = 1.06f; animate().scaleX(1f).scaleY(1f).setStartDelay(index * 120L).setDuration(260).setInterpolator(settle).start() }
        }
        return strip
    }

    private fun result(message: String? = null) {
        val current = analysis ?: return jumpHome()
        layout(getString(R.string.result), "result", headline = false)
        text(getString(R.string.result), 13).apply { setPadding(0, dp(12), 0, 0); if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true }
        val metrics = JSONObject(current.metrics.toJson())
        val hasFlight = hasFlight(metrics)
        val kind = getString(if (readinessRun) R.string.rd_test else testLabel(current.metrics.test))
        val side = "single_leg_view" in current.metrics.warnings
        val band = 9.81 / 4 * metrics.optDouble("flight_time_ms", 0.0) / 1000 * (if (side) .0879 else .0321) * 100
        val stage = if (!hasFlight) null else FlightStrip.from(current)?.let {
            FlightView(this, it, localHeights(current.metrics.test).dropLast(1), band.takeIf { b -> b.isFinite() && b > 0 }, kind)
                .also { view -> page.addView(view, stage(380)) }
        }
        if (!hasFlight) {
            notice(getString(R.string.no_flight_help), caution = true)
            if (uploadedId == null && queuedId == null) {
                button(getString(R.string.check_frames), primary = true) { editFrames(current) }
            }
            button(getString(R.string.film_again)) {
                if (!readinessRun) test = current.metrics.test
                selectedSession = resultSession
                recordJump(whenReady = true, readiness = readinessRun)
            }
        }
        if (stage == null) text(kind, 14)
        if (hasFlight && readinessRun) {
            val observation = current.observation
            text(if (observation == null) getString(R.string.rd_capture_unknown) else getString(R.string.rd_capture_observed,
                localDate(observation.toLocalDate().toString(), locale)), 14)
        }
        if (current.contactFound) edgePair(current, page, 150)
        if (hasFlight) {
            jumpHighlights(metrics, uploadedId, clientId, localHeights(current.metrics.test).dropLast(1), stage)
            if (kneeCheck(kneeMarks())) notice(getString(R.string.knee_checkup), caution = true)
            metricWarnings(metrics)
            if (uploadedId == null && queuedId == null) button(getString(R.string.check_frames)) { editFrames(current) }
        }
        if (message != null) notice(message, caution = true)
        resultSession?.let { text(getString(R.string.chosen_session, sessionLabel(it)), 16, green) }
        if (current.truncated) text(getString(R.string.truncated), 14)
        if (hasFlight) text(edgeTimes(current.landing.takeoffMs, current.landing.contactMs), 16)
        if ("low_visibility" in current.metrics.warnings) text(getString(R.string.visibility_help), 16)
        // After upload (or once queued) the result is read-only: editing frames would create a second jump.
        text(getString(when {
            !hasFlight -> R.string.preview_check
            current.contactFound -> R.string.landing_frame
            else -> R.string.peak_frame
        }), 18)
        page.addView(ImageView(this).apply {
            setImageBitmap(current.preview)
            adjustViewBounds = true
            maxHeight = dp(330)
            scaleType = ImageView.ScaleType.FIT_CENTER
            contentDescription = getString(R.string.skeleton_description)
        }, LinearLayout.LayoutParams(-1, -2))
        val legend = LinearLayout(this)
        for ((label, color) in listOf(R.string.left_blue to LEFT_COLOR, R.string.right_orange to RIGHT_COLOR)) {
            legend.addView(TextView(this).apply {
                text = getString(label); textSize = 14f
                setTextColor(ink)
                setCompoundDrawablesRelativeWithIntrinsicBounds(lineIcon("index", color), null, null, null)
                setPadding(0, dp(8), dp(16), dp(8))
            })
        }
        page.addView(legend)
        if (current.previewUnclear) text(getString(R.string.preview_unclear), 14, warning)
        if (hasFlight && uploadedId == null && queuedId == null) button(if (token().isEmpty()) getString(R.string.sign_in_upload) else getString(R.string.upload), primary = true) {
            if (token().isEmpty()) login() else {
                val savedToken = token()
                val savedBase = base()
                val queue = pending()
                val sessionId = resultSession?.id
                val readiness = readinessRun
                val uuid = clientId ?: UUID.randomUUID().toString().also { clientId = it }
                work(getString(R.string.uploading), {
                    synchronized(uploadLock) {
                        if (Thread.currentThread().isInterrupted) throw InterruptedException()
                        val name = try { queue.enqueue(current.metrics, uuid, sessionId, readiness,
                            if (readiness) JumpObservation(current.observation) else null) }
                            catch (_: Exception) { throw AppError(R.string.pending_save_failed) }
                        queuedId = name // Shown as "saved" even if the send below fails.
                        queue.sendJump(name) { body ->
                            JSONObject(api(savedBase, "/api/jumps", "POST", savedToken, body)).getLong("id")
                        }
                    }
                }, { id ->
                    if (id != null) {
                        uploadedId = id.takeIf { it > 0 }
                        queuedId = null
                    }
                    result(if (id == ENTRY_ERASED) getString(R.string.pending_entry_erased) else null)
                },
                    { result(it) })
            }
        }
        if (uploadedId != null) text(getString(R.string.uploaded, uploadedId), 16, green)
        if (queuedId != null) text(getString(R.string.saved_pending), 16, green)
        if (uploadedId != null || queuedId != null) text(getString(R.string.uploaded_readonly), 14)
        if (readinessRun && (uploadedId != null || queuedId != null)) button(getString(R.string.rd_back_check), primary = true) { readinessCheck() }
        if (hasFlight) {
            metricRows(metrics)
            text(getString(R.string.depth_note), 14)
        }
        pendingControls()
        if (token().isNotEmpty()) button(getString(R.string.history)) { history() }
        text(getString(R.string.no_video_upload), 13)
    }

    private fun editFrames(current: Analysis) {
        val suggestion = current.landing.learnedSuggestion?.takeIf { "no_flight_detected" in current.metrics.warnings }
        val takeoff = suggestion?.takeoffMs ?: current.landing.takeoffMs
        val landing = suggestion?.landingMs ?: current.landing.contactMs
        val start = takeoff ?: peakFlexionFrame(current.frames).tMs
        edits = FrameEdits(current.timesUs.indexOfFirst { it / 1000 == start }.coerceAtLeast(0),
            takeoff, landing, suggested = suggestion != null)
        frameEditor()
    }

    private fun edgeTimes(takeoff: Long?, landing: Long?): String {
        fun time(value: Long?) = value?.let { getString(R.string.frame_time, it) } ?: getString(R.string.not_available)
        return getString(R.string.edge_times, time(takeoff), time(landing))
    }

    private fun frameEditor(message: String? = null) {
        val current = analysis ?: return jumpHome()
        val selection = edits ?: return result()
        layout(getString(R.string.check_frames), "frames")
        text(getString(R.string.frame_instructions), 14)
        if (selection.suggested) text(getString(R.string.suggested_edges), 14)
        if (message != null) text(message, 15, getColor(R.color.error)).apply {
            post { announceForAccessibility(message) }
        }
        // The scrubber: the measured flight arc with take-off and landing markers, the peak fallback,
        // a needle showing the current frame and the skeleton drawn under it.
        val total = current.frames.size
        fun arcHeight(tMs: Long): Float {
            val takeoff = current.landing.takeoffMs ?: return 0f
            val landing = current.landing.contactMs ?: return 0f
            val height = current.metrics.jumpHeightCm ?: return 0f
            if (landing <= takeoff || tMs !in takeoff..landing) return 0f
            val fraction = (tMs - takeoff).toFloat() / (landing - takeoff)
            return (height * 4f * fraction * (1f - fraction)).toFloat()
        }
        val arc: List<Float> = current.frames.map { arcHeight(it.tMs) }
        val peakIndex = if (selection.takeoffMs == null)
            current.timesUs.indexOfFirst { it / 1000 == peakFlexionFrame(current.frames).tMs }.takeIf { it >= 0 } else -1
        val takeoffIndex = selection.takeoffMs?.let { t -> current.timesUs.indexOfFirst { it / 1000 == t }.takeIf { it >= 0 } }
        val landingIndex = selection.landingMs?.let { t -> current.timesUs.indexOfFirst { it / 1000 == t }.takeIf { it >= 0 } }
        val scrubber = FrameEditorView(this).also { view ->
            view.frames = arc
            view.peak = peakIndex ?: -1
            view.takeoff = takeoffIndex ?: -1
            view.landing = landingIndex ?: -1
            view.index = selection.index.coerceIn(0, total - 1)
            view.contentDescription = getString(R.string.frame_instructions)
        }
        val skeletonPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { strokeCap = android.graphics.Paint.Cap.ROUND }
        scrubber.landmark = { canvas, x, ground, ceiling, density ->
            val frame = current.frames.getOrNull(selection.index.coerceIn(0, total - 1))
            if (frame != null) {
                val scale = minOf(170 * density, (ground - ceiling) - 18 * density).coerceAtLeast(40 * density)
                fun px(i: Int) = x + (frame.landmarks[i].x - 0.5f) * scale
                fun py(i: Int) = ground - 18 * density - frame.landmarks[i].y * scale
                drawSkeleton(canvas, frame, ::px, ::py, skeletonPaint, density)
            }
        }
        page.addView(scrubber, LinearLayout.LayoutParams(-1, dp(150)))
        val image = ImageView(this).apply {
            adjustViewBounds = true
            scaleType = ImageView.ScaleType.FIT_CENTER
            contentDescription = getString(R.string.skeleton_description)
        }
        page.addView(image, LinearLayout.LayoutParams(-1, dp(210)))
        val timestamp = text("", 18).apply { instrumentType(numeric = true) }
        timestamp.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        val loading = text("", 14)
        val steps = LinearLayout(this)
        page.addView(steps)
        val stepButtons = mutableListOf<Pair<Int, Button>>()
        val edges = text(edgeTimes(selection.takeoffMs, selection.landingMs), 16).apply { instrumentType(numeric = true) }
        val flight = text("", 16)
        flight.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        lateinit var apply: Button
        fun updateEdges() {
            edges.text = edgeTimes(selection.takeoffMs, selection.landingMs)
            val duration = selection.landingMs?.let { end -> selection.takeoffMs?.let { end - it } }
            val valid = duration != null && duration in 1..1000
            flight.text = if (valid) getString(R.string.manual_flight, duration,
                9.81 * duration!!.toDouble() * duration / 1_000_000 / 8 * 100) else getString(R.string.edge_error)
            apply.isEnabled = valid
        }
        val takeoff = button(getString(R.string.set_takeoff)) {
            selection.takeoffMs = current.timesUs[selection.index] / 1000
            scrubber.takeoff = selection.index
            scrubber.peak = -1
            updateEdges()
        }
        val landing = button(getString(R.string.set_landing)) {
            selection.landingMs = current.timesUs[selection.index] / 1000
            scrubber.landing = selection.index
            updateEdges()
        }
        apply = button(getString(R.string.apply_frames), primary = true) {
            work(getString(R.string.applying_frames), {
                try { applyEdges(this, current, selection.takeoffMs!!, selection.landingMs!!) }
                catch (_: IllegalArgumentException) { throw AppError(R.string.manual_analysis_error) }
            }, {
                analysis = it
                rememberFlight(it, replace = current.metrics.jumpHeightCm != null)
                edits = null
                uploadedId = null
                queuedId = null
                clientId = null
                result()
            }, { frameEditor(it) })
        }
        button(getString(R.string.cancel)) { cancelWork(); edits = null; result() }
        lateinit var showFrame: () -> Unit
        showFrame = {
            task?.cancel(true)
            val expected = ++generation
            val index = selection.index
            takeoff.isEnabled = false
            landing.isEnabled = false
            image.setImageDrawable(null)
            timestamp.text = getString(R.string.frame_time, current.timesUs[index] / 1000)
            loading.text = getString(R.string.loading_frame)
            stepButtons.forEach { (step, button) -> button.isEnabled = index + step in current.timesUs.indices }
            task = executor.submit {
                try {
                    val bitmap = framePreview(this, current, index)
                    runOnUiThread {
                        if (!isDestroyed && screen == "frames" && generation == expected) {
                            image.setImageBitmap(bitmap)
                            takeoff.isEnabled = true
                            landing.isEnabled = true
                            loading.text = ""
                        } else bitmap.recycle()
                    }
                } catch (e: Exception) {
                    runOnUiThread { if (!isDestroyed && screen == "frames" && generation == expected)
                        loading.text = errorMessage(e) }
                }
            }
        }
        scrubber.onScrub = { value -> selection.index = value.coerceIn(0, total - 1); showFrame() }
        for (step in listOf(-5, -1, 1, 5)) {
            val control = button(if (step > 0) "+$step" else step.toString(), parent = steps) {
                selection.index += step
                scrubber.index = selection.index
                showFrame()
            }.apply {
                contentDescription = getString(if (step > 0) R.string.frames_forward else R.string.frames_back, kotlin.math.abs(step))
                layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply {
                    topMargin = dp(10)
                    if (step != -5) marginStart = dp(8)
                }
            }
            stepButtons += step to control
        }
        updateEdges()
        showFrame()
    }

    internal fun pendingControls() {
        val count = if (token().isNotEmpty()) pending().count() else
            pendingRoot.walkTopDown().count { it.isFile && it.name.endsWith(".json") }
        if (count > 0) text(getString(R.string.pending_count, count), 14).setPadding(0, dp(18), 0, dp(8))
        if (token().isNotEmpty()) {
            val rejected = pending().rejectedCount()
            if (rejected > 0) text(getString(R.string.pending_rejected, rejected), 14, warning)
        }
        if (count > 0) {
            if (token().isEmpty()) text(getString(R.string.pending_sign_in), 14)
            else button(getString(if (queueSending) R.string.sending_pending else R.string.send_pending)) {
                sendPending(automatic = false)
            }.isEnabled = !queueSending
        }
    }

    /** [more] is queued right after [body] and sent in order (a workout, then its sets). */
    internal fun saveFeature(kind: FeatureWrite, body: JSONObject, day: String = "",
        clientId: String = UUID.randomUUID().toString(), more: List<Pair<FeatureWrite, JSONObject>> = emptyList(),
        done: (Int?, String) -> Unit) {
        if (token().isEmpty()) return login()
        val queue = pending()
        val savedBase = base()
        val savedToken = token()
        work(getString(R.string.feature_saving), {
            synchronized(uploadLock) {
                if (Thread.currentThread().isInterrupted) throw InterruptedException()
                val names = listOf(queue.enqueueFeature(kind, day, body, clientId)) +
                    more.map { (extra, values) ->
                        queue.enqueueFeature(extra, day, values, values.optString("client_id").ifEmpty { UUID.randomUUID().toString() })
                    }
                val sent = linkedMapOf<String, Long>()
                try { flush(queue, sent, savedBase, savedToken) }
                catch (error: ApiError) { if (error.status == 401) throw error }
                catch (error: IOException) { if (error is AppError) throw error }
                val status = when {
                    names.any { sent[it] == ENTRY_ERASED } -> R.string.pending_entry_erased
                    sent[names.first()] == NOTHING_COPIED -> R.string.nutr_nothing_to_copy
                    names.all { sent.containsKey(it) } -> R.string.feature_saved
                    names.any(queue::featureFileRejected) -> R.string.feature_rejected
                    names.any { queue.featurePending(it) } -> R.string.saved_pending
                    else -> R.string.feature_rejected
                }
                status to sent
            }
        }, { (status, sent) ->
            applyUploadReceipts(sent)
            done(status, getString(status))
        }, { done(null, it) })
    }

    private fun flush(queue: PendingUploads, sent: MutableMap<String, Long>, address: String, auth: String) {
        queue.send(sent, put = { day, body ->
            require(JSONObject(api(address, "/api/me/checkins/$day", "PUT", auth, body)).getString("day") == day)
        }, featureSend = { kind, path, body ->
            val text = api(address, path, kind.method, auth, body)
            // A copy answers with its rows rather than one id.
            if (kind.method == "POST") (org.json.JSONTokener(text).nextValue() as? JSONObject)?.optLong("id") ?: 0L else {
                require(JSONObject(text).getString("day") == path.split('/').last { it != "complete" })
                0L
            }
        }) { metrics -> JSONObject(api(address, "/api/jumps", "POST", auth, metrics)).getLong("id") }
    }

    private fun applyUploadReceipts(sent: Map<String, Long>) {
        if (ENTRY_ERASED in sent.values && screen == "home") home()
        queuedId?.let { name -> sent[name]?.let { uploadedId = it.takeIf { id -> id > 0 }; queuedId = null } }
        lastField?.let { run ->
            val receipt = sent.entries.firstOrNull { it.key.endsWith("-${run.clientId}.json") }?.value
            if (receipt != null) run.status = if (receipt == ENTRY_ERASED) R.string.pending_entry_erased else R.string.feature_saved
            else if (run.status == R.string.saved_pending && pending().featureRejected(run.clientId)) run.status = R.string.feature_rejected
        }
        lastForm?.let { form ->
            val receipt = sent.entries.firstOrNull { it.key.endsWith("-${form.clientId}.json") }?.value
            if (receipt != null) form.status = if (receipt == ENTRY_ERASED) R.string.pending_entry_erased else R.string.feature_saved
            else if (form.status == R.string.saved_pending && pending().featureRejected(form.clientId))
                form.status = R.string.feature_rejected
        }
    }

    private fun sendPending(automatic: Boolean) {
        if (queueSending || token().isEmpty() || pending().count() == 0) return
        val savedToken = token()
        val savedBase = base()
        val savedOwner = prefs.getLong("user_id", 0)
        val queue = pending()
        queueSending = true
        if (screen == "result") result() else if (screen == "home") refreshToday() else if (screen == "jump") jumpHome() else if (screen == "profile") profile()
        else if (screen == "form_result") lastForm?.let { formResult(it.metrics, it) }
        else if (screen == "field_result") lastField?.let { fieldResult(it) }
        executor.submit {
            var error: Exception? = null
            val sent = linkedMapOf<String, Long>()
            try {
                synchronized(uploadLock) {
                    flush(queue, sent, savedBase, savedToken)
                }
            } catch (e: Exception) { error = e }
            runOnUiThread {
                queueSending = false
                if (!isDestroyed && token() == savedToken && base() == savedBase && prefs.getLong("user_id", 0) == savedOwner) {
                    applyUploadReceipts(sent)
                    if (error is ApiError && (error as ApiError).status == 401) {
                        expireSession()
                        if (screen != "busy") login(getString(R.string.session_expired))
                    } else {
                        if (screen == "result") result() else if (screen == "home") refreshToday() else if (screen == "jump") jumpHome() else if (screen == "profile") profile()
                        else if (screen == "form_result") lastForm?.let { formResult(it.metrics, it) }
                        else if (screen == "field_result") lastField?.let { fieldResult(it) }
                        if (error != null && error !is InterruptedException) {
                            snack(errorMessage(error!!))
                        } else if (ENTRY_ERASED in sent.values) snack(getString(R.string.pending_entry_erased))
                        else if (!automatic) snack(getString(R.string.pending_sent))
                    }
                }
            }
        }
    }

    private fun hasFlight(json: JSONObject) = json.optDouble("flight_time_ms", 0.0) > 0 &&
        json.optJSONArray("warnings")?.let { warnings ->
            (0 until warnings.length()).none { warnings.optString(it) == "no_flight_detected" }
        } != false

    private fun jumpHighlights(json: JSONObject, beforeId: Long? = null, excludeClient: String? = null, previous: List<Double> = emptyList(), stage: FlightView? = null) {
        val highlights = listOf(
            JumpHighlight("jump_height_cm", R.string.ui_height, R.string.jump_height_meaning, getString(R.string.ui_cm)),
            JumpHighlight("flight_time_ms", R.string.ui_flight, R.string.jump_flight_meaning, getString(R.string.ui_ms)),
            JumpHighlight("knee_flexion_peak_l", R.string.ui_flex_left, R.string.jump_flex_meaning, "°"),
            JumpHighlight("knee_flexion_peak_r", R.string.ui_flex_right, R.string.jump_flex_meaning, "°"),
            JumpHighlight("flexion_asymmetry_pct", R.string.ui_asymmetry, R.string.jump_asymmetry_meaning, "%")
        ).filterNot { json.isNull(it.key) }
        val auth = token()
        val host = page
        val address = base()
        val warnings = json.optJSONArray("warnings")
        val side = warnings != null && (0 until warnings.length()).any { warnings.optString(it) == "single_leg_view" }
        val errorMs = if (side) 87.9 else 32.1
        val durationMs = json.optDouble("flight_time_ms")
        val textLocale = resources.configuration.locales[0]
        val ruler: ((Double?) -> Unit)? = stage?.let { it::baseline } ?: if (json.isNull("jump_height_cm")) null
            else HeightRule(this, json, previous).also { host.addView(it, LinearLayout.LayoutParams(-1, dp(138))) }::baseline
        if (listOf("knee_flexion_contact_l", "knee_flexion_contact_r").any { json.optDouble(it) >= 30 }) {
            notice(getString(R.string.jump_bent_landing), caution = true)
        }
        section(R.string.jump_comparison, host)
        text(getString(if (auth.isEmpty()) R.string.jump_baseline_sign_in else R.string.jump_baseline_info), 14, parent = host)
        val readout = settingsGroup(host)
        for ((index, metric) in highlights.filterNot { it.key == "jump_height_cm" }.withIndex()) {
            if (index > 0) divider(readout, inset = false)
            val panel = readoutRow(getString(metric.label), number(json, metric.key), metric.unit, readout)
            val band = when (metric.key) {
                "flight_time_ms" -> errorMs
                "jump_height_cm" -> 9.81 / 4 * (durationMs / 1000) * (errorMs / 1000) * 100
                else -> null
            }
            if (band != null && band.isFinite()) {
                text(getString(R.string.jump_error_band, String.format(textLocale, "%.1f", band), metric.unit), 14, parent = panel)
            }
            text(getString(metric.meaning), 14, parent = panel)
        }
        text(getString(if (side) R.string.jump_error_side else R.string.jump_error_front), 14, parent = host)
        if (auth.isEmpty()) return
        val panel = card()
        section(R.string.jump_vs_baseline, panel)
        val status = text(getString(R.string.jump_baseline_loading), 14, parent = panel)
        val rows = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        panel.addView(rows)
        val retry = button(getString(R.string.retry), parent = panel) { }.apply {
            styleButton(this, false, ActionTone.TONAL)
            textSize = 14f
            visibility = View.GONE
        }
        val path = buildString {
            append("/api/jumps/baseline?test=").append(if (json.optString("test") == "cmj") "cmj" else "drop_jump")
            beforeId?.let { append("&before_id=").append(it) }
            excludeClient?.let { append("&exclude_client_id=").append(Uri.encode(it)) }
        }
        fun loadBaseline() {
            status.visibility = View.VISIBLE
            status.text = getString(R.string.jump_baseline_loading)
            rows.removeAllViews()
            retry.visibility = View.GONE
            clubExecutor.submit {
                val baseline = runCatching { JSONObject(api(address, path, token = auth)) }.getOrNull()
                runOnUiThread {
                    if (host !== page || auth != token() || address != base()) return@runOnUiThread
                    if (baseline == null) {
                        status.text = getString(R.string.jump_baseline_unavailable)
                        retry.visibility = View.VISIBLE
                    } else {
                        status.visibility = View.GONE
                        ruler?.invoke(baseline.optDouble("jump_height_cm"))
                        for (metric in highlights) {
                            val caption = when {
                                baseline.isNull(metric.key) -> getString(R.string.jump_baseline_pending)
                                else -> {
                                    val change = json.getDouble(metric.key) - baseline.getDouble(metric.key)
                                    val value = metricNumber(kotlin.math.abs(change), metric.key, locale)
                                    val unit = if (metric.unit == "%") getString(R.string.jump_percentage_points) else metric.unit
                                    when {
                                        value == metricNumber(0.0, metric.key, locale) -> getString(R.string.jump_baseline_equal)
                                        change > 0 -> getString(R.string.jump_baseline_higher, value, unit)
                                        else -> getString(R.string.jump_baseline_lower, value, unit)
                                    }
                                }
                            }
                            text(getString(R.string.feature_value, getString(metric.label), caption), 14, parent = rows)
                                .setPadding(0, dp(2), 0, dp(2))
                        }
                    }
                }
            }
        }
        retry.setOnClickListener { loadBaseline() }
        loadBaseline()
    }

    private data class JumpHighlight(val key: String, val label: Int, val meaning: Int, val unit: String)

    private fun metricRows(json: JSONObject) {
        val groups = listOf(
            Triple(R.string.group_jump, R.string.explain_jump, listOf("flight_time_ms", "jump_height_cm", "fps")),
            Triple(R.string.group_knees, R.string.explain_knees, listOf("knee_flexion_contact_l", "knee_flexion_contact_r", "knee_flexion_peak_l", "knee_flexion_peak_r", "fppa_peak_l", "fppa_peak_r")),
            Triple(R.string.group_sides, R.string.explain_sides, listOf("knee_ankle_ratio", "flexion_asymmetry_pct", "quality"))
        )
        for ((heading, explanation, keys) in groups) {
            val panel = card()
            section(heading, panel)
            text(getString(explanation), 14, parent = panel)
            for (key in keys) {
            val label = labels.getValue(key)
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, dp(7), 0, dp(7))
            }
            val caption = TextView(this).apply { text = getString(label); textSize = 14f; setTextColor(ink) }
            row.addView(caption, LinearLayout.LayoutParams(0, -2, 1f))
            row.addView(TextView(this).apply {
                text = number(json, key)
                textSize = 16f
                setTextColor(ink)
                gravity = Gravity.END
                setPadding(dp(12), 0, 0, 0)
            })
            panel.addView(row, LinearLayout.LayoutParams(-1, -2))
        }
        }
    }

    private fun metricWarnings(json: JSONObject) {
        val warnings = json.optJSONArray("warnings") ?: JSONArray()
        if (warnings.length() == 0) return
        val lines = (0 until warnings.length()).map { index -> when (warnings.getString(index)) {
            "low_fps" -> getString(R.string.low_fps)
            "uncertain_timing" -> getString(R.string.uncertain_timing)
            "single_leg_view" -> getString(R.string.single_leg_view)
            "manual_edges" -> getString(R.string.manual_edges)
            "low_visibility" -> getString(R.string.low_visibility)
            "no_flight_detected" -> getString(R.string.no_flight_detected)
            else -> getString(R.string.unknown_warning)
        } }
        notice(getString(R.string.ui_reviews) + "\n" + lines.joinToString("\n"), caution = true)
    }

    internal fun number(json: JSONObject, key: String): String = if (json.isNull(key)) getString(R.string.not_available)
        else metricNumber(json.getDouble(key), key, resources.configuration.locales[0])

    internal fun history() {
        if (token().isEmpty()) return login()
        val savedToken = token()
        val savedBase = base()
        work(getString(R.string.loading_history), { JSONArray(api(savedBase, "/api/jumps", token = savedToken)) }, { rows ->
            layout(getString(R.string.ui_jump_history), "history")
            text(getString(R.string.history_summary, rows.length()), 14)
            fun captureDate(item: JSONObject): String? = when (item.optString("observation_source")) {
                "camera" -> item.optString("observed_local_day").takeIf { it.isNotBlank() }?.let {
                    runCatching { getString(R.string.rd_capture_observed, localDate(it, locale)) }.getOrNull()
                }
                "unknown" -> getString(R.string.rd_history_date_unknown)
                else -> null
            }
            if (KneeCheck.suggestCheckup(rows.objects().map { item -> (item.optJSONObject("metrics") ?: item).let { m ->
                    KneeCheck.Mark(m.optDouble("knee_ankle_ratio").takeIf { !m.isNull("knee_ankle_ratio") && it.isFinite() },
                        m.optJSONArray("warnings")?.let { w -> List(w.length()) { w.getString(it) } }.orEmpty()) } }))
                notice(getString(R.string.knee_checkup), caution = true)
            if (rows.length() == 0) {
                notice(getString(R.string.empty_history))
                button(getString(R.string.record), primary = true) { recordJump(whenReady = true) }
            }
            val pastByTest = mutableMapOf<String, MutableList<Double>>()
            val priorHeights = Array(rows.length()) { emptyList<Double>() }
            val startingHeights = arrayOfNulls<Double>(rows.length())
            for (index in rows.length()-1 downTo 0) {
                val item = rows.getJSONObject(index); val metrics = item.optJSONObject("metrics") ?: item
                val heights = pastByTest.getOrPut(metrics.getString("test")) { mutableListOf() }
                priorHeights[index] = heights.takeLast(6)
                if (rows.length() < 100 && heights.size >= 3) startingHeights[index] = heights.take(3).sorted()[1]
                if (hasFlight(metrics)) metrics.optDouble("jump_height_cm").takeIf { it.isFinite() }?.let(heights::add)
            }
            rows.objects().firstOrNull()?.let { newest -> (newest.optJSONObject("metrics") ?: newest).getString("test") }?.let { kind ->
                heightTrace(rows.objects().mapNotNull { item ->
                    val metrics = item.optJSONObject("metrics") ?: item
                    val height = metrics.optDouble("jump_height_cm")
                    if (metrics.getString("test") != kind || !hasFlight(metrics) || !height.isFinite()) return@mapNotNull null
                    runCatching { java.time.OffsetDateTime.parse(item.getString("created_at")).toInstant() to height }.getOrNull()
                }, getString(testLabel(kind)), startingHeights[0]?.takeIf { (rows.getJSONObject(0).optJSONObject("metrics") ?: rows.getJSONObject(0)).getString("test") == kind })
            }
            button(getString(R.string.ui_form_history), look = ActionTone.TEXT) { techniqueHistory() }.apply { gravity = Gravity.START or Gravity.CENTER_VERTICAL }
            for (i in 0 until rows.length()) {
                val item = rows.getJSONObject(i)
                // The API returns metadata and metric fields in the same object.
                val metrics = item.optJSONObject("metrics") ?: item
                if (i == 0) divider(page, inset = false)
                val panel = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(0, dp(14), 0, dp(14)) }; page.addView(panel)
                val hasFlight = hasFlight(metrics)
                val receipt = localDateTime(item.getString("created_at"), locale)
                val capture = captureDate(item)
                val whenSaved = if (capture == null) receipt else getString(R.string.rd_history_synced, receipt)
                text(getString(R.string.history_item, item.getLong("id"), whenSaved) + "  ·  " +
                    getString(testLabel(metrics.getString("test"))), 13, parent = panel)
                capture?.let { text(it, 14, parent = panel) }
                if (!hasFlight) text(getString(R.string.no_flight_detected), 16, parent = panel)
                else if (!metrics.isNull("jump_height_cm")) {
                    panel.addView(HeightRule(this, metrics, priorHeights[i]).apply { baseline(startingHeights[i]) }, LinearLayout.LayoutParams(-1, dp(138)))
                }
                divider(page, inset = false)
                panel.isFocusable = true; panel.pressFeedback()
                panel.setOnClickListener {
                    layout(getString(R.string.jump_title, item.getLong("id")), "history_detail")
                    capture?.let {
                        text(it, 15)
                        text(whenSaved, 13)
                    }
                    if (hasFlight) {
                        jumpHighlights(metrics, item.getLong("id"), previous = priorHeights[i])
                        metricWarnings(metrics)
                        metricRows(metrics)
                    } else {
                        notice(getString(R.string.no_flight_detected), caution = true)
                        button(getString(R.string.film_again)) {
                            val replayTest = metrics.getString("test")
                            if (replayTest != "readiness") test = replayTest
                            selectedSession = null
                            recordJump(whenReady = true, readiness = replayTest == "readiness")
                        }
                    }
                }
            }
        }, { home(it) })
    }

    private fun uiAccount() = TodayAccount(athleteId(), base(), token())

    internal fun <T> work(title: String, action: () -> T, success: (T) -> Unit, failure: (String) -> Unit,
                          phoneTest: Boolean = false, scan: LiveFormPreview? = null, requireSamePage: Boolean = false) {
        task?.cancel(true)
        val currentGeneration = ++generation
        val owner = uiAccount()
        layout(title, "busy")
        val host = page
        fun current() = !isDestroyed && currentGeneration == generation && uiAccount() == owner &&
            (!requireSamePage || page === host)
        guiding = phoneTest
        val stage = if (scan != null) page else card()
        if (scan != null) stage.addView(scan, stage(430))
        else progress = Dial(this).also { stage.addView(it, LinearLayout.LayoutParams(-1, dp(136))) }
        progressText = text(getString(R.string.please_wait), 14, parent = stage).apply { gravity = Gravity.CENTER }
        button(getString(R.string.cancel)) { leaveWork() }
        task = executor.submit {
            try {
                val value = action()
                runOnUiThread { if (current()) {
                    try { success(value) } catch (_: Exception) { failure(getString(R.string.unexpected_response)) }
                } }
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            } catch (e: Exception) {
                runOnUiThread { if (current()) {
                    workFailure(e, failure)
                } }
            }
        }
    }

    internal fun <T> workInline(action: () -> T, success: (T) -> Unit, failure: (String) -> Unit) {
        val host = page
        val owner = uiAccount()
        inlineExecutor.submit {
            val result = runCatching(action)
            runOnUiThread {
                if (isDestroyed || page !== host || uiAccount() != owner) return@runOnUiThread
                result.fold({ value ->
                    try { success(value) } catch (_: Exception) { failure(getString(R.string.unexpected_response)) }
                }, { error -> if (error is Exception) workFailure(error, failure) else throw error })
            }
        }
    }

    private fun workFailure(error: Exception, failure: (String) -> Unit) {
        if (error is ApiError && error.status == 401 && token().isNotEmpty()) {
            expireSession()
            login(getString(R.string.session_expired))
        } else failure(errorMessage(error))
    }

    // Most 403 details are English developer text; only the under-18 cloud-model refusal gets its own message.
    private fun errorMessage(e: Exception): String = getString(when {
        e is ApiError && e.status == 403 && e.detail?.contains("under 18") == true -> R.string.minor_cloud_blocked
        else -> when (e) {
        is AppError -> e.resource
        is ApiError -> when (e.status) {
            401 -> R.string.unauthorized
            403 -> R.string.forbidden
            429 -> R.string.rate_limit
            else -> R.string.server_failed
        }
        is java.net.SocketTimeoutException -> R.string.timeout
        is IOException -> R.string.unreachable
        is SecurityException -> R.string.video_permission
        else -> R.string.action_failed
        }
    })

    private fun cancelWork() { generation++; task?.cancel(true) }

    private fun leaveWork() {
        cancelWork()
        when {
            photoReviewDraft?.sending == true -> retryInterruptedFoodReview()
            guiding -> diagnostics()
            else -> home()
        }
    }

    /** After the activity is rebuilt from scratch (process death, a theme or language change), return to the
     *  bottom-nav tab the athlete was on instead of always dropping to Today. The result, frames, form-result,
     *  diagnostics and profile screens are restored earlier. Each restored screen reloads its own data. */
    private fun restoreSection(savedState: Bundle?, diaryDate: String?) = when (savedState?.getString("screen")) {
        "week" -> {
            val monday = savedState.getString("week_monday")?.let { runCatching { LocalDate.parse(it) }.getOrNull() }
            val owner = todayAccount()?.takeIf { it.id > 0 }
            if (owner != null && monday != null && owner.bodyScope() == savedState.getString("week_scope")) weekScreen(monday)
            else home()
        }
        "starter_workout" -> starterWorkout()
        "starter_food" -> starterFood()
        "starter_shopping" -> starterShopping()
        "interval_timer" -> intervalTimer()
        "calculators" -> calculators()
        "cardio" -> cardioHome()
        "phone_walk" -> phoneWalkHome()
        "yoga" -> yogaHome()
        "yoga_practice" -> restoreYogaPractice(savedState)
        "sleep", "sleep_checkin" -> sleepDetail()
        "setup" -> gettingStarted()
        "login" -> login()
        "form" -> formHome()
        "food_photo_review" -> restoreFoodReview(savedState)
        "nutrition", "food_photo_receipt" ->
            if (diaryDate != null && token().isNotEmpty()) nutritionHome(diaryDate) else openTool("nutrition")
        "gym" -> openTool("workout")
        "workout" -> if (token().isNotEmpty() &&
            WorkoutDraft.load(this)?.clientId?.let { it == savedState.getString("workout_draft_id") } == true)
            workoutActive(savedState.getInt("workout_scroll")) else home()
        else -> home()
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        when (screen) {
            "home" -> super.onBackPressed()
            "busy" -> leaveWork()
            "diagnostics" -> profile()
            "setup" -> if (setupDone()) profile() else home()
            "guide" -> guideBack()
            "frames" -> { cancelWork(); edits = null; result() }
            "login" -> when {
                analysis != null -> result()
                token().isEmpty() && previousTab == "nutrition" -> guestFood()
                token().isEmpty() && previousTab == "gym" -> guestTraining()
                else -> home()
            }
            "starter_food" -> if (token().isEmpty() && previousTab == "nutrition") guestFood() else home()
            "starter_workout" -> if (token().isEmpty() && previousTab == "gym") guestTraining() else home()
            "starter_shopping" -> shoppingReturnDay?.let { day ->
                if (token().isEmpty()) guestFood() else nutritionHome(day)
            } ?: starterFood()
            "checkin", "feedback", "body", "assistant" -> profile()
            "sleep_checkin" -> sleepDetail()
            "history_detail" -> history()
            "form" -> when (guestTechniqueOrigin) {
                "gym" -> guestTraining()
                "starter_workout" -> starterWorkout()
                else -> home()
            }
            "technique_history" -> formHome()
            "technique_detail" -> techniqueHistory()
            "form_video", "form_detail", "form_result" -> leaveFormExercise()
            "nutrition", "gym" -> home()
            "yoga_practice" -> yogaHome()
            "yoga" -> if (previousTab == "gym") openTool("workout") else home()
            "jump", "history", "field_rom", "field_balance", "field_speed" -> formHome()
            "field_result" -> if (token().isEmpty() && lastField?.body?.optString("kind") == "cardio") cardioHome() else formHome()
            "workout_pick" -> workoutActive()
            "exercise_library" -> workoutStart()
            "technique_library" -> formHome()
            "workout" -> workoutHome()
            "phone_walk" -> if (PhoneWalkSession.current?.owner === starterStore()) home() else cardioHome()
            "calculators", "interval_timer", "cardio" -> when {
                token().isNotEmpty() -> workoutStart()
                previousTab == "gym" -> guestTraining()
                else -> home()
            }
            "workout_summary", "records", "training", "sessions",
            "programs" -> workoutStart()
            "leaderboard", "club" -> profile()
            "food_log" -> if (editingFoodLog) nutritionHome(diaryDay) else foods()
            "food_photo_review", "food_photo_receipt" -> leaveFoodReview()
            "recipe_edit" -> recipes()
            "goal_form" -> insights()
            "food_search", "quick_add", "food_form", "barcode_manual", "recipes", "ai_entry", "insights" -> nutritionBack()
            else -> home()
        }
    }

    override fun onDestroy() {
        cancelWork()
        executor.shutdownNow()
        clubExecutor.shutdownNow()
        inlineExecutor.shutdownNow()
        super.onDestroy()
    }
}

/** Dashboard DIGITS precision, without a rounded negative zero. */
internal fun metricNumber(value: Double, key: String, locale: Locale): String {
    val digits = when (key) {
        "flight_time_ms", "fps", "kcal", "calories", "value_kcal", "training_minutes", "descent_time_ms", "ascent_time_ms",
        "median_descent_time_ms", "median_ascent_time_ms" -> 0
        "knee_ankle_ratio", "quality" -> 2
        else -> 1
    }
    val format = "%.${digits}f"
    val result = String.format(locale, format, value)
    return if (result == String.format(locale, format, -0.0)) String.format(locale, format, 0.0) else result
}

internal fun testLabel(test: String) = when (test) {
    "cmj" -> R.string.cmj
    "readiness" -> R.string.rd_test
    else -> R.string.drop_jump
}
