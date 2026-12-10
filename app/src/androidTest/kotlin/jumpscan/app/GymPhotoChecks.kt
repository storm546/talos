package jumpscan.app

import android.app.Activity
import android.app.Instrumentation
import android.content.ClipData
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.CheckBox
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/** Real photo picker callback, JPEG encoding, HTTP and editable review. Fake only the vision provider's answers. */
internal fun gymPhotoReviewCheck(test: Instrumentation) {
    reviewPictures(test, labelsOnly = false)
    reviewPictures(test, labelsOnly = true)
}

private fun reviewPictures(test: Instrumentation, labelsOnly: Boolean) {
    val context = test.targetContext
    val accounts = context.getSharedPreferences("account", 0)
    val gym = context.getSharedPreferences("exercise_equipment", 0)
    withTestPreferences(accounts, gym) {
        ServerSocket(0, 4, InetAddress.getByName("127.0.0.1")).use { server ->
            accounts.edit().clear().putLong("user_id", 710L).putString("server", "http://127.0.0.1:${server.localPort}")
                .putString("token", "equipment-fixture").commit()
            if (labelsOnly) accounts.edit().clear().commit()
            gym.edit().clear().commit()
            val owner = context.equipmentOwner()
            check(context.saveExerciseKit(owner, setOf("pullup_bar")))
            val calls = AtomicInteger()
            val responder = thread(isDaemon = true) {
                try {
                    repeat(if (labelsOnly) 0 else 2) { index ->
                        server.accept().use { socket ->
                            socket.soTimeout = 10000
                            val reader = socket.getInputStream().bufferedReader()
                            check(reader.readLine().startsWith("POST /api/me/equipment/photo "))
                            var length = 0
                            var header = reader.readLine()
                            while (!header.isNullOrEmpty()) {
                                if (header.startsWith("Content-Length:", true)) length = header.substringAfter(':').trim().toInt()
                                header = reader.readLine()
                            }
                            check(length in 1..1000000)
                            val payload = CharArray(length)
                            var read = 0
                            while (read < length) {
                                val n = reader.read(payload, read, length - read)
                                check(n > 0)
                                read += n
                            }
                            val jpeg = JSONObject(String(payload)).getString("image_jpeg_base64")
                            check(jpeg.startsWith("/9j/"))
                            calls.incrementAndGet()
                            val reply = if (index == 0) """{"equipment":["bench","dumbbell"]}""" else """{"equipment":["bench"]}"""
                            socket.getOutputStream().write(("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n" +
                                "Content-Length: ${reply.length}\r\nConnection: close\r\n\r\n" + reply).toByteArray())
                        }
                    }
                } catch (_: java.net.SocketException) { /* Test teardown closed the loopback server. */ }
            }
            val directory = File(context.cacheDir, "food-photo/replay-" + UUID.randomUUID()).apply { mkdirs() }
            val pictures = (1..2).map { index ->
                val f = File(directory, "$index.jpg")
                val bmp = Bitmap.createBitmap(800, 360, Bitmap.Config.ARGB_8888)
                bmp.eraseColor(android.graphics.Color.WHITE)
                val ink = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = android.graphics.Color.BLACK
                    textSize = 72f
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                }
                android.graphics.Canvas(bmp).drawText(if (index == 1) "TREADMILL" else "OPEN TODAY", 60f, 210f, ink)
                f.outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it) }
                bmp.recycle()
                FileProvider.getUriForFile(context, "${context.packageName}.diagnostic-files", f)
            }
            val clip = ClipData.newRawUri("gym", pictures[0]).apply { addItem(ClipData.Item(pictures[1])) }
            val result = Instrumentation.ActivityResult(Activity.RESULT_OK, Intent().apply { clipData = clip })
            val filter = IntentFilter(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                addDataType("image/*")
            }
            val monitor = test.addMonitor(filter, result, true)
            val activity = test.startActivitySync(Intent(context, GymScanActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK).putExtra("owner", owner).putExtra("language", "en").putExtra("labels_only", labelsOnly)) as GymScanActivity
            fun descendants(v: View): List<View> = listOf(v) + if (v is ViewGroup)
                (0 until v.childCount).flatMap { descendants(v.getChildAt(it)) } else emptyList()
            fun runOnButton(label: Int, click: Boolean = true) {
                val deadline = SystemClock.uptimeMillis() + 12000
                do {
                    var found = false
                    test.runOnMainSync {
                        val target = descendants(activity.window.decorView).filterIsInstance<Button>()
                            .firstOrNull { it.isEnabled && it.text == it.context.getString(label) }
                        found = target != null
                        if (click) target?.performClick()
                    }
                    if (found) return
                    SystemClock.sleep(60)
                } while (SystemClock.uptimeMillis() < deadline)
                error("Gym scan did not offer control $label")
            }
            try {
                runOnButton(R.string.food_photo_gallery)
                val analyze = if (labelsOnly) R.string.gym_scan_read_labels else R.string.gym_scan_analyze
                runOnButton(analyze, click = false)
                check(calls.get() == 0 && context.exerciseKit() == setOf("pullup_bar"))
                runOnButton(analyze)
                runOnButton(R.string.guide_save_kit, click = false)
                check(calls.get() == (if (labelsOnly) 0 else 2) && context.exerciseKit() == setOf("pullup_bar"))
                test.runOnMainSync {
                    val boxes = descendants(activity.window.decorView).filterIsInstance<CheckBox>()
                    if (labelsOnly) {
                        val treadmill = boxes.single { it.text == it.context.getString(R.string.cat_equipment_treadmill) }
                        check(treadmill.isChecked && boxes.count { it.isChecked } == 2)
                    } else {
                        val bench = boxes.single { it.text == it.context.getString(R.string.cat_equipment_bench) }
                        check(bench.isChecked)
                        bench.performClick()
                    }
                }
                runOnButton(R.string.guide_save_kit)
                check(context.exerciseKit() == setOf(if (labelsOnly) "treadmill" else "dumbbell", "pullup_bar"))
                accounts.edit().putLong("user_id", 711L).putString("server", "http://127.0.0.1:${server.localPort}")
                    .putString("token", "equipment-fixture").commit()
                check(context.exerciseKit() == null && !context.saveExerciseKit(owner, setOf("rack")))
            } finally {
                test.removeMonitor(monitor)
                test.runOnMainSync { activity.finish() }
                directory.deleteRecursively()
                responder.join(150)
            }
        }
    }
}
