package com.aistudio.pleer

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Size
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** Канал `wolna/media`: сканер MediaStore, обложки и лог сбоев. */
class MediaStoreChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val executor = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "wolna/media").setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scan" -> background(result) { scan() }
            "artwork" -> {
                val albumId = (call.argument<Number>("albumId"))?.toLong()
                val size = call.argument<Number>("size")?.toInt() ?: 300
                if (albumId == null) {
                    result.success(null)
                } else {
                    background(result) { artwork(albumId, size) }
                }
            }
            "crashLog" -> background(result) { CrashLog.read(context) }
            "appendCrashLog" -> {
                val source = call.argument<String>("source") ?: "DART"
                val text = call.argument<String>("text") ?: ""
                background(result) { CrashLog.append(context, source, text); null }
            }
            "clearCrashLog" -> background(result) { CrashLog.clear(context); null }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        try {
            executor.execute {
                try {
                    val value = work()
                    main.post { result.success(value) }
                } catch (e: Throwable) {
                    main.post { result.error("MEDIA_ERROR", e.toString(), null) }
                }
            }
        } catch (e: Throwable) {
            result.error("MEDIA_ERROR", e.toString(), null)
        }
    }

    private fun scan(): List<Map<String, Any?>> {
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.MIME_TYPE,
        )
        val out = ArrayList<Map<String, Any?>>()
        val cursor = context.contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            projection,
            "${MediaStore.Audio.Media.IS_MUSIC} != 0",
            null,
            "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC",
        ) ?: return out
        cursor.use { c ->
            val iId = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val iTitle = c.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val iArtist = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val iAlbum = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val iAlbumId = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
            val iDuration = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val iData = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            val iMime = c.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
            while (c.moveToNext()) {
                out.add(
                    mapOf(
                        "id" to c.getLong(iId),
                        "title" to c.getString(iTitle),
                        "artist" to c.getString(iArtist),
                        "album" to c.getString(iAlbum),
                        "albumId" to if (c.isNull(iAlbumId)) null else c.getLong(iAlbumId),
                        "duration" to c.getLong(iDuration),
                        "data" to c.getString(iData),
                        "mime" to c.getString(iMime),
                    ),
                )
            }
        }
        return out
    }

    private fun artwork(albumId: Long, size: Int): ByteArray? {
        return try {
            val bitmap: Bitmap? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val uri = ContentUris.withAppendedId(MediaStore.Audio.Albums.EXTERNAL_CONTENT_URI, albumId)
                context.contentResolver.loadThumbnail(uri, Size(size, size), null)
            } else {
                val uri = Uri.parse("content://media/external/audio/albumart/$albumId")
                context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it) }
            }
            if (bitmap == null) return null
            val scaled = if (bitmap.width > size || bitmap.height > size) {
                val k = size.toFloat() / maxOf(bitmap.width, bitmap.height)
                Bitmap.createScaledBitmap(
                    bitmap,
                    maxOf(1, (bitmap.width * k).toInt()),
                    maxOf(1, (bitmap.height * k).toInt()),
                    true,
                )
            } else {
                bitmap
            }
            val stream = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 90, stream)
            stream.toByteArray()
        } catch (_: Throwable) {
            null
        }
    }
}
