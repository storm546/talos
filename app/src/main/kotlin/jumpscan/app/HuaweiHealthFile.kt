package jumpscan.app

import android.util.JsonReader
import android.util.JsonToken
import org.json.JSONObject
import java.io.FilterInputStream
import java.io.InputStream
import java.time.Instant
import java.util.TreeMap

/** Only the workout summary is retained. The export can also contain GPS tracks and heart samples. */
internal data class HuaweiSession(val start: Instant, val durationMs: Long, val sport: Int) {
    val minutes: Int get() = (durationMs / 60_000).toInt()
    fun json() = JSONObject().put("startTime", start.toEpochMilli()).put("totalTime", durationMs).put("sportType", sport)

    companion object {
        fun from(start: Long?, duration: Long?, sport: Int?, now: Instant): HuaweiSession? {
            if (start == null || start < 946684800000L || start > now.toEpochMilli() ||
                duration == null || duration !in 60_000L..36_000_000L || duration > now.toEpochMilli() - start ||
                sport == null || sport < 0) return null
            return HuaweiSession(Instant.ofEpochMilli(start), duration, sport)
        }
    }
}

private const val EXPORT_MAX_BYTES = 64L * 1024 * 1024
internal const val HUAWEI_PREVIEW_LIMIT = 100

/** Huawei's exported motion path detail JSON, including the older grouped format and summaryData variant. */
internal fun readHuaweiSessions(input: InputStream, now: Instant = Instant.now()): List<HuaweiSession> {
    val limited = object : FilterInputStream(input) {
        var count = 0L
        override fun read(): Int = super.read().also { if (it >= 0) { count++; require(count <= EXPORT_MAX_BYTES) } }
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int =
            super.read(buffer, offset, length).also { if (it > 0) { count += it; require(count <= EXPORT_MAX_BYTES) } }
    }
    val sessions = TreeMap<Instant, HuaweiSession>()
    JsonReader(limited.reader(Charsets.UTF_8)).use { reader ->
        fun readObject(grouped: Boolean) {
            var start: Long? = null
            var duration: Long? = null
            var sport: Int? = null
            var summary: JSONObject? = null
            fun number(): Long? = if (reader.peek() == JsonToken.NUMBER || reader.peek() == JsonToken.STRING)
                reader.nextString().toLongOrNull() else { reader.skipValue(); null }
            reader.beginObject()
            while (reader.hasNext()) when (reader.nextName()) {
                "motionPathData" -> if (!grouped && reader.peek() == JsonToken.BEGIN_ARRAY) {
                    reader.beginArray()
                    while (reader.hasNext()) if (reader.peek() == JsonToken.BEGIN_OBJECT) readObject(true) else reader.skipValue()
                    reader.endArray()
                } else reader.skipValue()
                "startTime" -> start = number()
                "totalTime" -> duration = number()
                "sportType" -> sport = number()?.takeIf { it in 0..Int.MAX_VALUE.toLong() }?.toInt()
                "summaryData" -> if (reader.peek() == JsonToken.STRING) {
                    val raw = reader.nextString()
                    if (raw.length <= 1_000_000) summary = runCatching { JSONObject(raw) }.getOrNull()
                } else reader.skipValue()
                else -> reader.skipValue()
            }
            reader.endObject()
            val nested = summary
            val row = HuaweiSession.from(start ?: nested?.optString("startTime")?.toLongOrNull(),
                duration ?: nested?.optString("totalTime")?.toLongOrNull(),
                sport ?: nested?.optString("sportType")?.toIntOrNull(), now) ?: return
            sessions.putIfAbsent(row.start, row)
            if (sessions.size > HUAWEI_PREVIEW_LIMIT) sessions.pollFirstEntry()
        }
        reader.beginArray()
        while (reader.hasNext()) if (reader.peek() == JsonToken.BEGIN_OBJECT) readObject(false) else reader.skipValue()
        reader.endArray()
        require(reader.peek() == JsonToken.END_DOCUMENT)
    }
    return sessions.descendingMap().values.toList()
}
