package com.example.sendbeta.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.os.Build
import android.util.LruCache
import android.view.View
import android.widget.ImageView
import androidx.lifecycle.LifecycleCoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream

/**
 * Preview images for saved attempt videos (the attempt log cards and rows).
 *
 * A frame is pulled from the video once, then kept in memory and as a small JPEG in the
 * cache folder, so lists show it instantly next time. Attempts without a video keep their
 * placeholder.
 */
object VideoThumbnails {

    private const val MAX_SIZE = 360       // px on the long side: plenty for a card thumbnail
    private const val FRAME_AT_US = 1_000_000L // 1 s in: past any black first frame

    private val memory = object : LruCache<String, Bitmap>(8 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

    /**
     * Shows the video's preview in [target] (and makes it visible) when there is one.
     * The view is tagged with the path, so a recycled view never shows another attempt's frame.
     */
    fun load(context: Context, scope: LifecycleCoroutineScope, videoPath: String?, target: ImageView) {
        target.tag = videoPath
        val file = videoPath?.let { File(it) }?.takeIf { it.exists() }
        if (file == null) {
            target.setImageDrawable(null)
            target.visibility = View.GONE
            return
        }
        val key = "${file.absolutePath}:${file.lastModified()}"
        memory.get(key)?.let { show(target, it); return }

        val appContext = context.applicationContext
        scope.launch {
            val bitmap = withContext(Dispatchers.IO) { fromDisk(appContext, key) ?: extract(appContext, file, key) }
            if (bitmap != null && target.tag == videoPath) show(target, bitmap)
        }
    }

    private fun show(target: ImageView, bitmap: Bitmap) {
        target.setImageBitmap(bitmap)
        target.visibility = View.VISIBLE
    }

    private fun cacheFile(context: Context, key: String) =
        File(File(context.cacheDir, "thumbs").apply { mkdirs() }, "${key.hashCode().toUInt()}.jpg")

    private fun fromDisk(context: Context, key: String): Bitmap? {
        val f = cacheFile(context, key)
        if (!f.exists()) return null
        return BitmapFactory.decodeFile(f.absolutePath)?.also { memory.put(key, it) }
    }

    private fun extract(context: Context, video: File, key: String): Bitmap? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(video.absolutePath)
            val durationUs = (retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L) * 1000
            val atUs = if (durationUs in 1 until FRAME_AT_US * 2) durationUs / 2 else FRAME_AT_US
            val raw = if (Build.VERSION.SDK_INT >= 27) {
                retriever.getScaledFrameAtTime(atUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, MAX_SIZE, MAX_SIZE)
            } else {
                retriever.getFrameAtTime(atUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            } ?: return null
            val bitmap = upright(raw, retriever)
            memory.put(key, bitmap)
            try {
                FileOutputStream(cacheFile(context, key)).use { bitmap.compress(Bitmap.CompressFormat.JPEG, 85, it) }
            } catch (_: Exception) { /* memory cache still works */ }
            bitmap
        } catch (_: Exception) {
            null
        } finally {
            try { retriever.release() } catch (_: Exception) {}
        }
    }

    /** Scales down and applies the video's rotation if the decoder didn't (same rule as PoseAnalyzer). */
    private fun upright(src: Bitmap, retriever: MediaMetadataRetriever): Bitmap {
        val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
        val w = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
        val h = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
        val expectPortrait = if (rotation == 90 || rotation == 270) w > h else h > w
        val scale = minOf(1f, MAX_SIZE.toFloat() / maxOf(src.width, src.height))
        val matrix = Matrix().apply {
            postScale(scale, scale)
            if (rotation != 0 && (src.height > src.width) != expectPortrait) postRotate(rotation.toFloat())
        }
        if (matrix.isIdentity) return src
        val out = Bitmap.createBitmap(src, 0, 0, src.width, src.height, matrix, true)
        if (out !== src) src.recycle()
        return out
    }
}
