package jumpscan.core

/**
 * Swift entry points for the Android analysis pipeline. Pass poses in MediaPipe order and
 * the oriented frame's width / height. Keep image and world landmarks separate.
 */
object MovementAnalysis {
    @Throws(IllegalArgumentException::class)
    fun cameraView(name: String): JumpAnalyzer.View = JumpAnalyzer.View.valueOf(name.uppercase())

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun jump(frames: List<Frame>, test: String, aspect: Float, view: JumpAnalyzer.View): JumpAnalyzer.Analysis =
        JumpAnalyzer.analyzeWithLanding(frames, test, aspect, view)

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun reviewJump(frames: List<Frame>, test: String, aspect: Float, view: JumpAnalyzer.View,
        takeoffMs: Long, landingMs: Long): JumpAnalyzer.Analysis =
        JumpAnalyzer.analyzeWithLanding(frames, test, aspect, view, takeoffMs, landingMs)

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun jumpJson(analysis: JumpAnalyzer.Analysis): String = analysis.metrics.toJson()

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun form(frames: List<Frame>, exercise: String, side: String?, aspect: Float, view: JumpAnalyzer.View): FormMetrics =
        FormAnalyzer.analyze(frames, exercise, side, aspect, view)

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun formJson(metrics: FormMetrics): String = metrics.toJson()

    fun formIsInFrame(frame: Frame): Boolean = formInFrame(frame)

    fun formViewName(frames: List<Frame>, aspect: Float): String = FormStream.cameraView(frames, aspect).name.lowercase()

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun startForm(exercise: String, side: String?, aspect: Float): FormStream = FormStream(exercise, side, aspect)

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun trackForm(stream: FormStream, frame: Frame): FormProgress {
        stream.feed(frame)
        return stream.progress
    }

    @Throws(IllegalArgumentException::class, IllegalStateException::class)
    fun finishForm(stream: FormStream): String {
        val metrics = stream.finish()
        val exercise = FormExercises[metrics.exercise]
        val reps = if (exercise.signal.legacy) metrics.repetitions.map { rep ->
            if (rep.status == "unclear") rep else rep.copy(checks = mapOf("knee_flexion_peak" to rep.depth,
                "knee_alignment" to listOfNotNull(rep.fppaL, rep.fppaR).maxOrNull()))
        } else metrics.repetitions
        return metrics.copy(repetitions = reps, mode = exercise.mode, source = "live").toJson()
    }
}
