package com.example.sendbeta.analysis

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import com.google.android.gms.tasks.Task
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.pose.PoseDetection
import com.google.mlkit.vision.pose.PoseLandmark
import com.google.mlkit.vision.pose.defaults.PoseDetectorOptions
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.Closeable
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.max
import kotlin.math.min

/** A point as a fraction of the video frame (0..1), so it lines up at any screen size. */
data class NormPoint(val x: Float, val y: Float) {
    fun serialize(): String = "$x,$y"

    companion object {
        fun parse(s: String?): NormPoint? = s?.split(",")?.takeIf { it.size == 2 }?.let {
            NormPoint(it[0].toFloat(), it[1].toFloat())
        }
    }
}

/** Body landmarks found in one video frame (keyed by ML Kit PoseLandmark type). */
data class PoseFrame(val timeMs: Long, val landmarks: Map<Int, NormPoint>) {
    /** Centre of the hips = the climber's centre of mass, used for the movement path. */
    fun hipCenter(): NormPoint? {
        val l = landmarks[PoseLandmark.LEFT_HIP] ?: return null
        val r = landmarks[PoseLandmark.RIGHT_HIP] ?: return null
        return NormPoint((l.x + r.x) / 2f, (l.y + r.y) / 2f)
    }

    /** Highest hand position in this frame (smaller y = higher up). */
    fun highestHandY(): Float? = listOfNotNull(
        landmarks[PoseLandmark.LEFT_WRIST]?.y, landmarks[PoseLandmark.RIGHT_WRIST]?.y
    ).minOrNull()
}

/**
 * Real pose analysis for a climbing video:
 * pulls frames from the video with MediaMetadataRetriever and runs Google ML Kit
 * Pose Detection (on-device, 33 body landmarks) on each one.
 */
class PoseAnalyzer(private val context: Context) : Closeable {

    /** Exact single frames (paused / scrubbed). */
    private val detector = PoseDetection.getClient(
        PoseDetectorOptions.Builder()
            .setDetectorMode(PoseDetectorOptions.SINGLE_IMAGE_MODE)
            .build()
    )

    /** Whole-clip pass: stream mode tracks the climber between frames (faster, less jitter). */
    private val streamDetector = PoseDetection.getClient(
        PoseDetectorOptions.Builder()
            .setDetectorMode(PoseDetectorOptions.STREAM_MODE)
            .build()
    )
    private var frameCount = 0
    private var retriever: MediaMetadataRetriever? = null
    private var rotation = 0
    private var expectPortrait = false
    private val lock = Mutex() // MediaMetadataRetriever is not thread-safe

    suspend fun open(uri: Uri) = withContext(Dispatchers.IO) {
        lock.withLock {
            retriever?.release()
            retriever = MediaMetadataRetriever().apply { setDataSource(context, uri) }.also { r ->
                rotation = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                val w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
                val h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
                // How the video looks on screen after applying its rotation
                expectPortrait = if (rotation == 90 || rotation == 270) w > h else h > w
                frameCount = if (Build.VERSION.SDK_INT >= 28)
                    r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT)?.toIntOrNull() ?: 0
                else 0
            }
        }
    }

    /** Detects the climber's pose in the exact frame at [timeMs]. Returns null if nobody is found. */
    suspend fun analyzeFrame(timeMs: Long): PoseFrame? {
        val bitmap = decodeAt(timeMs) ?: return null
        return detect(bitmap, timeMs, detector)
    }

    /**
     * Samples the whole clip (~10 frames per second, up to [MAX_SAMPLES]) to trace how the
     * climber moved. Decoding the next frame overlaps with pose detection on the current one,
     * and [onPartial] delivers results as they come in so the skeleton shows up right away.
     */
    suspend fun analyzeClip(
        durationMs: Long,
        onProgress: (Int) -> Unit,
        onPartial: (ClipAnalysis) -> Unit = {}
    ): ClipAnalysis = coroutineScope {
        val samples = (durationMs / SAMPLE_INTERVAL_MS).toInt().coerceIn(8, MAX_SAMPLES)
        val step = durationMs / samples
        val decoded = Channel<Pair<Long, Bitmap?>>(capacity = 3)

        // Producer: decode frames in order (sequential decoding when the device supports it)
        launch(Dispatchers.IO) {
            try {
                decodeSequential(samples, step, durationMs, decoded)
            } finally {
                decoded.close()
            }
        }

        val frames = mutableListOf<PoseFrame>()
        var done = 0
        var lastPartial = 0
        for ((timeMs, bitmap) in decoded) {
            bitmap?.let { detect(it, timeMs, streamDetector) }?.let { frames.add(it) }
            done++
            withContext(Dispatchers.Main) {
                onProgress((done * 100) / samples)
                if (frames.size - lastPartial >= 5) {
                    lastPartial = frames.size
                    onPartial(ClipAnalysis(done, frames.toList()))
                }
            }
        }
        ClipAnalysis(samples, frames)
    }

    /**
     * Feeds [samples] frames, [step] ms apart, into [out].
     * API 28+: decodes runs of consecutive frames with getFramesAtIndex (one decoder pass,
     * no seeking from the previous keyframe for every sample). Otherwise: one seek per sample.
     */
    private suspend fun decodeSequential(samples: Int, step: Long, durationMs: Long, out: Channel<Pair<Long, Bitmap?>>) {
        val total = frameCount
        if (Build.VERSION.SDK_INT >= 28 && total > 1 && durationMs > 0) {
            val framesPerSample = (total.toDouble() * step / durationMs).coerceAtLeast(1.0)
            var ok = true
            for (i in 0 until samples) {
                val index = (i * framesPerSample).toInt().coerceAtMost(total - 1)
                val bmp = if (!ok) null else lock.withLock {
                    try {
                        retriever?.getFrameAtIndex(index)
                    } catch (e: Exception) {
                        ok = false // some codecs don't support index access: fall back below
                        null
                    }
                }
                val frame = if (bmp != null) prepare(bmp) else if (!ok) decodeAt(i * step) else null
                out.send(i * step to frame)
            }
        } else {
            for (i in 0 until samples) out.send(i * step to decodeAt(i * step))
        }
    }

    /** Exact frame at [timeMs], already scaled and rotated for detection. */
    private suspend fun decodeAt(timeMs: Long): Bitmap? = withContext(Dispatchers.IO) {
        val raw = lock.withLock {
            val r = retriever ?: return@withContext null
            try {
                if (Build.VERSION.SDK_INT >= 27) {
                    // Decoder scales natively: much less memory to copy around
                    r.getScaledFrameAtTime(timeMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST, DETECT_SIZE, DETECT_SIZE)
                } else {
                    r.getFrameAtTime(timeMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST)
                }
            } catch (e: Exception) {
                null
            }
        } ?: return@withContext null
        prepare(raw)
    }

    private suspend fun detect(frame: Bitmap, timeMs: Long, client: com.google.mlkit.vision.pose.PoseDetector): PoseFrame? =
        withContext(Dispatchers.Default) {
            val pose = try {
                client.process(InputImage.fromBitmap(frame, 0)).await()
            } catch (e: Exception) {
                frame.recycle()
                return@withContext null
            }
            val landmarks = pose.allPoseLandmarks
                .filter { it.inFrameLikelihood > 0.5f }
                .associate { it.landmarkType to NormPoint(it.position.x / frame.width, it.position.y / frame.height) }
            frame.recycle()
            if (landmarks.size < 6) null else PoseFrame(timeMs, landmarks)
        }

    /** Scales the frame down (faster detection) and fixes its rotation if needed. */
    private fun prepare(src: Bitmap): Bitmap {
        val scale = min(1f, DETECT_SIZE.toFloat() / max(src.width, src.height))
        val matrix = Matrix().apply {
            postScale(scale, scale)
            val isPortrait = src.height > src.width
            if (rotation != 0 && isPortrait != expectPortrait) postRotate(rotation.toFloat())
        }
        if (matrix.isIdentity) return src
        val out = Bitmap.createBitmap(src, 0, 0, src.width, src.height, matrix, true)
        if (out !== src) src.recycle()
        return out
    }

    /** Releases the video and model once any frame being read has finished. */
    override fun close() {
        CoroutineScope(Dispatchers.IO).launch {
            lock.withLock {
                try { retriever?.release() } catch (_: Exception) {}
                retriever = null
            }
            detector.close()
            streamDetector.close()
        }
    }

    private companion object {
        const val SAMPLE_INTERVAL_MS = 100L // ~10 analysed frames per second of video
        const val MAX_SAMPLES = 150
        const val DETECT_SIZE = 480
    }
}

/** Results of analysing a whole clip. */
data class ClipAnalysis(val sampledFrames: Int, val frames: List<PoseFrame>) {

    private companion object {
        /** Further apart than this = the climber was lost in between: don't blend across it. */
        const val MAX_BLEND_GAP_MS = 700L
    }

    /**
     * Frames with jitter removed: each landmark is averaged with the same landmark
     * in the previous and next frame (weights 1-2-1), so the skeleton doesn't shake.
     */
    private val smoothed: List<PoseFrame> by lazy {
        frames.mapIndexed { i, f ->
            val prev = frames.getOrNull(i - 1)
            val next = frames.getOrNull(i + 1)
            PoseFrame(f.timeMs, f.landmarks.mapValues { (type, p) ->
                var sx = p.x * 2; var sy = p.y * 2; var w = 2f
                prev?.landmarks?.get(type)?.let { sx += it.x; sy += it.y; w += 1f }
                next?.landmarks?.get(type)?.let { sx += it.x; sy += it.y; w += 1f }
                NormPoint(sx / w, sy / w)
            })
        }
    }

    val hipPath: List<NormPoint> get() = smoothed.mapNotNull { it.hipCenter() }

    /** Hip path points with their times, for drawing the trail up to the current moment. */
    val timedHipPath: List<Pair<Long, NormPoint>> get() = smoothed.mapNotNull { f -> f.hipCenter()?.let { f.timeMs to it } }

    /** Closest analysed frame to a playback position. */
    fun frameAt(timeMs: Long): PoseFrame? = smoothed.minByOrNull { kotlin.math.abs(it.timeMs - timeMs) }

    /**
     * Skeleton at any moment of the video: blends the two analysed frames around [timeMs]
     * so the skeleton glides with the climber instead of jumping between samples.
     */
    fun poseAt(timeMs: Long): Map<Int, NormPoint>? {
        if (smoothed.isEmpty()) return null
        // Binary search for the first analysed frame at or after timeMs
        var lo = 0; var hi = smoothed.size
        while (lo < hi) { val mid = (lo + hi) ushr 1; if (smoothed[mid].timeMs < timeMs) lo = mid + 1 else hi = mid }
        val after = lo
        if (after == 0) return smoothed[0].landmarks
        if (after == smoothed.size) return smoothed.last().landmarks
        val a = smoothed[after - 1]
        val b = smoothed[after]
        val span = (b.timeMs - a.timeMs).coerceAtLeast(1)
        if (span > MAX_BLEND_GAP_MS) return (if (timeMs - a.timeMs < b.timeMs - timeMs) a else b).landmarks
        val t = ((timeMs - a.timeMs).toFloat() / span).coerceIn(0f, 1f)
        // Union of both frames: a joint missing from one side is held instead of popping in/out
        val types = a.landmarks.keys + b.landmarks.keys
        return types.associateWith { type ->
            val pa = a.landmarks[type]; val pb = b.landmarks[type]
            when {
                pa != null && pb != null -> NormPoint(pa.x + (pb.x - pa.x) * t, pa.y + (pb.y - pa.y) * t)
                else -> pa ?: pb!!
            }
        }
    }

    fun summary(durationMs: Long): String {
        if (frames.isEmpty()) return "No climber detected. Try a clip where the whole body is visible."
        val coverage = frames.size * 100 / sampledFrames
        val path = hipPath
        val climbedPct = if (path.size >= 2) ((path.first().y - path.minOf { it.y }) * 100).toInt().coerceAtLeast(0) else 0
        val reachPct = frames.mapNotNull { it.highestHandY() }.minOrNull()?.let { ((1 - it) * 100).toInt() } ?: 0
        return "Pose detected in ${frames.size} of $sampledFrames frames ($coverage%) over ${durationMs / 1000}s.\n" +
            "Hips moved up $climbedPct% of the frame · highest reach at $reachPct% of the frame height."
    }
}

/** Await an ML Kit Task from a coroutine. */
private suspend fun <T> Task<T>.await(): T = suspendCancellableCoroutine { cont ->
    addOnSuccessListener { cont.resume(it) }
    addOnFailureListener { cont.resumeWithException(it) }
}
