package jumpscan.core

class PoseFieldProgress(
    val guide: String,
    val countdown: Int = 0,
    val elapsedMs: Long = 0,
    val leftDeg: Double? = null,
    val rightDeg: Double? = null,
    val resultJson: String? = null,
)

/**
 * Camera-session state for the pose-based field tests. Analysis uses the same
 * joint, still-window and stance rules as the Android field tools.
 */
class PoseFieldCapture(
    private val aspect: Float,
    jointKey: String?,
) {
    private val joint = jointKey?.let(RangeOfMotion.Joint::of)
    private val view = joint?.view ?: JumpAnalyzer.View.FRONT
    private val calibration = ArrayDeque<Frame>(10)
    private val frames = ArrayDeque<Frame>()
    private var readySince: Long? = null
    private var active = false
    private var firstHold: RangeOfMotion.Result? = null
    private var latestTimestamp: Long? = null
    private var result: String? = null
    private val balance = if (joint == null) Balance.Tracker(aspect) else null

    fun feed(frame: Frame): PoseFieldProgress {
        result?.let { return PoseFieldProgress("done", resultJson = it) }
        val previous = latestTimestamp
        if (previous != null && frame.tMs <= previous) return PoseFieldProgress("framing")
        if (previous != null && frame.tMs - previous > 300) {
            calibration.clear()
            readySince = null
            frames.clear()
        }
        latestTimestamp = frame.tMs
        if (calibration.size == 10) calibration.removeFirst()
        calibration.addLast(frame)
        val currentView = if (calibration.size == 10) FormStream.cameraView(calibration.toList(), aspect)
            else JumpAnalyzer.View.AUTO

        if (!active) {
            if (currentView != view) {
                readySince = null
                return guidance(currentView)
            }
            val ready = readySince ?: frame.tMs.also { readySince = it }
            val secondsLeft = 3 - ((frame.tMs - ready) / 1_000).toInt()
            if (secondsLeft > 0) return PoseFieldProgress("countdown", countdown = secondsLeft)
            active = true
        }
        return if (joint == null) balanceFrame(frame) else romFrame(frame, currentView, joint)
    }

    fun stop(): PoseFieldProgress {
        if (result == null && active) {
            val result = if (joint == null) balance?.stop()?.let(::balanceJson) else romResult(joint)
            if (result != null) return complete(result)
        }
        return result?.let { PoseFieldProgress("done", resultJson = it) } ?: PoseFieldProgress("no_result")
    }

    private fun guidance(current: JumpAnalyzer.View): PoseFieldProgress = when {
        current == JumpAnalyzer.View.AUTO -> PoseFieldProgress("framing")
        view == JumpAnalyzer.View.SIDE -> PoseFieldProgress("turn_side")
        else -> PoseFieldProgress("face_camera")
    }

    private fun balanceFrame(frame: Frame): PoseFieldProgress {
        val tracker = checkNotNull(balance)
        tracker.feed(frame)?.let { return complete(balanceJson(it)) }
        val start = tracker.startMs ?: return PoseFieldProgress("lift_foot")
        return PoseFieldProgress("balance", elapsedMs = frame.tMs - start)
    }

    private fun romFrame(frame: Frame, current: JumpAnalyzer.View, joint: RangeOfMotion.Joint): PoseFieldProgress {
        if (current != view) {
            frames.clear()
            return guidance(current)
        }
        // Keep only the live hold window. A confirmed first side is retained separately.
        frames.addLast(frame)
        while (frames.size > 1 && frame.tMs - frames.first().tMs > 1_500) frames.removeFirst()
        val snapshot = frames.toList()
        val sides = RangeOfMotion.measuredSides(snapshot, joint, current)
        val first = firstHold
        if (first != null && sides.size == 1 && (if (sides[0] == 0) first.leftDeg else first.rightDeg) != null) {
            frames.clear()
            return PoseFieldProgress("other_side", leftDeg = first.leftDeg, rightDeg = first.rightDeg)
        }
        val live = sides.associateWith { RangeOfMotion.angle(frame, aspect, joint, it) }
        val still = sides.all { side ->
            val samples = snapshot.mapNotNull { item ->
                RangeOfMotion.angle(item, aspect, joint, side)?.let { item.tMs to it }
            }
            RangeOfMotion.stillNow(samples) && samples.last().second >= 20
        }
        if (!still) return PoseFieldProgress("hold", leftDeg = live[0] ?: first?.leftDeg, rightDeg = live[1] ?: first?.rightDeg)
        val hold = RangeOfMotion.analyze(snapshot, aspect, joint)
        if (hold.leftDeg == null && hold.rightDeg == null) return PoseFieldProgress("hold", leftDeg = live[0], rightDeg = live[1])

        if (view == JumpAnalyzer.View.SIDE && first == null) {
            firstHold = hold
            frames.clear()
            calibration.clear()
            return PoseFieldProgress("other_side", leftDeg = hold.leftDeg, rightDeg = hold.rightDeg)
        }
        return complete((if (first == null) hold else RangeOfMotion.merge(first, hold)).toJson())
    }

    private fun romResult(joint: RangeOfMotion.Joint): String? {
        val partial = if (frames.size >= 5) RangeOfMotion.analyze(frames.toList(), aspect, joint) else null
        val merged = listOfNotNull(firstHold, partial).filter { it.leftDeg != null || it.rightDeg != null }
            .reduceOrNull(RangeOfMotion::merge)
        return merged?.toJson()
    }

    private fun balanceJson(result: Balance.Result): String {
        val numbers = listOf(
            "sway_velocity_pct" to result.swayVelocityPct,
            "noise_floor_pct" to result.noiseFloorPct,
        ).joinToString("") { (key, value) -> ",\"$key\":${value ?: "null"}" }
        return result.toJson().dropLast(1) + numbers + "}"
    }

    private fun complete(json: String): PoseFieldProgress {
        result = json
        return PoseFieldProgress("done", resultJson = json)
    }
}
