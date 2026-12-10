package jumpscan.app

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.provider.MediaStore
import android.util.Base64
import android.view.Gravity
import android.widget.Button
import android.widget.CheckBox
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.content.FileProvider
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Executors

internal const val GYM_SCAN_REQUEST = 114
private const val CAMERA = 1
private const val GALLERY = 2
private const val CAMERA_PERMISSION = 3
private const val MAX_PHOTOS = 4
private const val MAX_SOURCE_BYTES = 24 * 1024 * 1024

private fun InputStream.boundedBytes(): ByteArray {
    val result = ByteArrayOutputStream()
    val buffer = ByteArray(8192)
    while (true) {
        val n = read(buffer)
        if (n < 0) return result.toByteArray()
        if (result.size() + n > MAX_SOURCE_BYTES) throw AppError(R.string.food_photo_unreadable)
        result.write(buffer, 0, n)
    }
}

/** Images are re-encoded in private cache before review. Only an explicit analysis tap sends them. */
class GymScanActivity : Activity() {
    private val worker = Executors.newSingleThreadExecutor()
    private lateinit var owner: String
    private lateinit var folder: File
    private lateinit var panel: LinearLayout
    private val photos = mutableListOf<String>()
    private val analyzed = mutableSetOf<String>()
    private val checked = mutableSetOf<String>()
    private val proposed = mutableSetOf<String>()
    private var busy = false
    private val labelsOnly get() = intent.getBooleanExtra("labels_only", false)
    private var message = 0

    override fun attachBaseContext(base: Context) = super.attachBaseContext(base.instrumentTheme())

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        owner = intent.getStringExtra("owner").orEmpty()
        if (!isOwner()) { finish(); return }
        val parent = File(cacheDir, "food-photo/gym").apply { mkdirs() }
        val session = state?.getString("session")?.let { runCatching { UUID.fromString(it) }.getOrNull() }
        if (session == null) parent.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86400000 }
            ?.forEach { it.deleteRecursively() }
        folder = File(parent, (session ?: UUID.randomUUID()).toString()).apply { mkdirs() }
        state?.getStringArrayList("photos")?.filter { File(folder, it).isFile }?.let(photos::addAll)
        state?.getStringArrayList("done")?.filter { it in photos }?.let(analyzed::addAll)
        checked += state?.getStringArrayList("checked") ?: exerciseKit().orEmpty().toList()
        proposed += state?.getStringArrayList("proposed").orEmpty()
        val language = intent.getStringExtra("language") ?: Locale.getDefault().language
        val config = Configuration(resources.configuration).apply { setLocale(Locale.forLanguageTag(language)) }
        val ui = createConfigurationContext(config)
        panel = LinearLayout(ui).apply {
            orientation = LinearLayout.VERTICAL
            val pad = (18 * resources.displayMetrics.density).toInt()
            setPadding(pad, pad, pad, pad)
        }
        setContentView(ScrollView(this).apply { addView(panel) })
        render()
    }

    private fun isOwner() = owner == equipmentOwner() && (labelsOnly || todayAccount()?.id?.let { it > 0 } == true)

    override fun onResume() {
        super.onResume()
        if (::owner.isInitialized && !isOwner()) finish()
    }

    override fun onSaveInstanceState(out: Bundle) {
        super.onSaveInstanceState(out)
        if (!::folder.isInitialized) return
        out.putString("session", folder.name)
        out.putStringArrayList("photos", ArrayList(photos))
        out.putStringArrayList("done", ArrayList(analyzed))
        out.putStringArrayList("checked", ArrayList(checked))
        out.putStringArrayList("proposed", ArrayList(proposed))
    }

    override fun onDestroy() {
        worker.shutdownNow()
        if (isFinishing && ::folder.isInitialized) folder.deleteRecursively()
        super.onDestroy()
    }

    private fun line(text: String, size: Float = 16f) {
        panel.addView(TextView(panel.context).apply { this.text = text; textSize = size })
    }

    private fun button(label: Int, action: () -> Unit) {
        panel.addView(Button(panel.context).apply {
            setText(label)
            isAllCaps = false
            isEnabled = !busy
            setOnClickListener { if (isOwner()) action() else finish() }
        })
    }

    private fun render() {
        val ui = panel.context
        panel.removeAllViews()
        line(ui.getString(if (labelsOnly) R.string.gym_scan_labels else R.string.gym_scan_title), 24f)
        line(ui.getString(if (labelsOnly) R.string.gym_scan_labels_note else R.string.gym_scan_note))
        photos.forEachIndexed { index, name ->
            val row = LinearLayout(ui).apply { gravity = Gravity.CENTER_VERTICAL }
            val thumb = ImageView(ui).apply {
                setImageBitmap(BitmapFactory.decodeFile(File(folder, name).path,
                    BitmapFactory.Options().apply { inSampleSize = 8 }))
                contentDescription = ui.getString(R.string.gym_scan_photo, index + 1)
            }
            val px = (80 * resources.displayMetrics.density).toInt()
            row.addView(thumb, px, px)
            if (name !in analyzed) {
                row.addView(Button(ui).apply {
                    text = ui.getString(R.string.gym_scan_remove, index + 1)
                    isEnabled = !busy
                    setOnClickListener { photos.remove(name); File(folder, name).delete(); render() }
                })
            } else row.addView(TextView(ui).apply { setText(R.string.gym_scan_read) })
            panel.addView(row)
        }
        if (photos.size < MAX_PHOTOS) {
            button(R.string.food_photo_camera) {
                if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) camera()
                else requestPermissions(arrayOf(Manifest.permission.CAMERA), CAMERA_PERMISSION)
            }
            button(R.string.food_photo_gallery) {
                val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE)
                    .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                runCatching { startActivityForResult(pick, GALLERY) }.onFailure { notice(R.string.food_no_app) }
            }
        }
        if (photos.any { it !in analyzed }) button(if (labelsOnly) R.string.gym_scan_read_labels else R.string.gym_scan_analyze) { analyze() }
        if (busy) line(ui.getString(R.string.gym_scan_working))
        if (message != 0) line(ui.getString(message))
        if (analyzed.isNotEmpty() || message == R.string.gym_scan_failed) {
            if (analyzed.isNotEmpty()) line(ui.getString(if (proposed.isEmpty()) R.string.gym_scan_empty else R.string.gym_scan_review), 18f)
            kitKeys.sortedByDescending { it in proposed }.forEach { key ->
                val label = ui.resources.getIdentifier("cat_equipment_$key", "string", packageName)
                panel.addView(CheckBox(ui).apply {
                    text = if (label != 0) ui.getString(label) else key
                    isChecked = key in checked
                    isEnabled = !busy
                    setOnCheckedChangeListener { _, selected -> if (selected) checked.add(key) else checked.remove(key) }
                })
            }
            button(R.string.guide_save_kit) {
                if (saveExerciseKit(owner, checked)) setResult(RESULT_OK, Intent().putExtra("owner", owner))
                finish()
            }
        }
        button(android.R.string.cancel) { finish() }
    }

    private fun notice(id: Int) { message = id; render() }

    private fun camera() {
        val raw = File(folder, "capture.jpg")
        raw.delete()
        val uri = FileProvider.getUriForFile(this, "$packageName.diagnostic-files", raw)
        val take = Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        take.clipData = ClipData.newRawUri("gym", uri)
        runCatching { startActivityForResult(take, CAMERA) }.onFailure { notice(R.string.food_no_app) }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != CAMERA_PERMISSION || !isOwner()) return
        if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) camera() else notice(R.string.food_camera_needed)
    }

    override fun onActivityResult(code: Int, result: Int, data: Intent?) {
        super.onActivityResult(code, result, data)
        if (result != RESULT_OK || !isOwner() || code !in listOf(CAMERA, GALLERY)) return
        val raw = File(folder, "capture.jpg")
        val sources = if (code == CAMERA) listOf(Uri.fromFile(raw)) else buildList {
            data?.data?.let(::add)
            data?.clipData?.let { clip -> for (i in 0 until clip.itemCount) add(clip.getItemAt(i).uri) }
        }.distinct().filter { it.scheme == "content" }
        val remaining = MAX_PHOTOS - photos.size
        busy = true
        message = 0
        render()
        worker.execute {
            val names = mutableListOf<String>()
            var problem = if (sources.size > remaining) R.string.gym_scan_max else 0
            for (uri in sources.take(remaining)) {
                if (Thread.currentThread().isInterrupted) break
                try {
                    val bytes = (if (code == CAMERA) raw.inputStream() else contentResolver.openInputStream(uri))
                        ?.use { foodJpeg(it.boundedBytes()) } ?: throw AppError(R.string.food_photo_unreadable)
                    val target = File(folder, UUID.randomUUID().toString() + ".jpg")
                    target.writeBytes(bytes)
                    names += target.name
                } catch (_: Exception) { problem = R.string.food_photo_unreadable }
            }
            if (code == CAMERA) raw.delete()
            runOnUiThread {
                if (!isDestroyed && !isFinishing && isOwner()) {
                    photos += names
                    busy = false
                    notice(problem)
                } else names.forEach { File(folder, it).delete() }
            }
        }
    }

    private fun analyze() {
        val account = todayAccount()
        if (!labelsOnly && account == null) return
        val todo = photos.filterNot { it in analyzed }
        busy = true
        message = 0
        render()
        worker.execute {
            val found = linkedMapOf<String, Set<String>>()
            val recognizer = if (labelsOnly) TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) else null
            try {
                for (name in todo) {
                    if (Thread.currentThread().isInterrupted || !isOwner() || (!labelsOnly && todayAccount() != account)) break
                    val file = File(folder, name)
                    found[name] = if (recognizer != null) {
                        val image = InputImage.fromFilePath(applicationContext, Uri.fromFile(file))
                        gymLabels(Tasks.await(recognizer.process(image), 30, java.util.concurrent.TimeUnit.SECONDS).text)
                    } else {
                        val signedIn = requireNotNull(account)
                        val request = JSONObject().put("image_jpeg_base64", Base64.encodeToString(file.readBytes(), Base64.NO_WRAP))
                        val reply = JSONObject(api(signedIn.server, "/api/me/equipment/photo", "POST", signedIn.token, request, 120_000))
                        val keys = reply.getJSONArray("equipment")
                        (0 until keys.length()).map { keys.getString(it) }.filter { it in kitKeys }.toSet()
                    }
                }
            } catch (_: Exception) {
                // Earlier photos remain reviewable. The user can retry or choose equipment manually.
            } finally { recognizer?.close() }
            runOnUiThread {
                if (isDestroyed || isFinishing || !isOwner()) return@runOnUiThread
                for ((name, keys) in found) {
                    analyzed += name
                    checked += keys - proposed
                    proposed += keys
                }
                busy = false
                notice(if (found.size != todo.size) R.string.gym_scan_failed else 0)
            }
        }
    }
}
