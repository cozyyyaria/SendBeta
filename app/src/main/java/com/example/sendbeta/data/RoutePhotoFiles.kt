package com.example.sendbeta.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.util.LruCache
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.max

/**
 * Route reference photos on disk.
 *
 * Saving: camera and gallery images are decoded, turned upright (phone cameras store the
 * rotation in EXIF instead of rotating the pixels), scaled to at most [MAX_SIDE] px and written
 * as a JPEG in app storage. Because every saved photo is already upright, marker positions
 * (fractions of the image) always line up, wherever the photo is shown.
 *
 * Loading: decodes at about the size it's shown, with a small memory cache.
 */
object RoutePhotoFiles {

    const val MAX_SIDE = 2048

    private val cache = object : LruCache<String, Bitmap>(16 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

    suspend fun saveUpright(context: Context, uri: Uri): String? = withContext(Dispatchers.IO) {
        try {
            val resolver = context.contentResolver
            // 1. Size only, to pick a sample size that keeps memory low
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return@withContext null
            val sample = sampleSize(max(bounds.outWidth, bounds.outHeight), MAX_SIDE)

            // 2. Decode + orientation from EXIF
            val decoded = resolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            } ?: return@withContext null
            val rotation = resolver.openInputStream(uri)?.use { exifRotation(ExifInterface(it)) } ?: 0

            val scale = minOf(1f, MAX_SIDE.toFloat() / max(decoded.width, decoded.height))
            val matrix = Matrix().apply { postScale(scale, scale); if (rotation != 0) postRotate(rotation.toFloat()) }
            val upright = if (matrix.isIdentity) decoded
            else Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)

            // 3. Write
            val dir = File(context.filesDir, "route_photos").apply { mkdirs() }
            val file = File(dir, "route_${System.currentTimeMillis()}.jpg")
            file.outputStream().use { upright.compress(Bitmap.CompressFormat.JPEG, 90, it) }
            if (upright !== decoded) decoded.recycle()
            upright.recycle()
            file.absolutePath
        } catch (e: Exception) {
            null
        }
    }

    /** Photo at [path], decoded to roughly [maxSide] px on its long side. */
    suspend fun load(path: String?, maxSide: Int): Bitmap? {
        val file = path?.let { File(it) }?.takeIf { it.exists() } ?: return null
        val key = "${file.absolutePath}:${file.lastModified()}:$maxSide"
        cache.get(key)?.let { return it }
        return withContext(Dispatchers.IO) {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sampleSize(max(bounds.outWidth, bounds.outHeight), maxSide)
            }
            BitmapFactory.decodeFile(file.absolutePath, opts)?.also { cache.put(key, it) }
        }
    }

    private fun sampleSize(longSide: Int, target: Int): Int {
        var s = 1
        while (longSide / (s * 2) >= target) s *= 2
        return s
    }

    private fun exifRotation(exif: ExifInterface): Int =
        when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90
            ExifInterface.ORIENTATION_ROTATE_180 -> 180
            ExifInterface.ORIENTATION_ROTATE_270 -> 270
            else -> 0
        }
}
