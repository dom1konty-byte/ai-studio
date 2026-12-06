package com.aistudio.pleer

import android.content.Context
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Лог сбоев в filesDir/crash.log. Пишет и нативные, и Dart-ошибки. */
object CrashLog {
    private const val NAME = "crash.log"
    private const val MAX_BYTES = 200_000L
    private val lock = Any()

    fun install(context: Context) {
        val app = context.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val sw = StringWriter()
                error.printStackTrace(PrintWriter(sw))
                append(app, "NATIVE (поток ${thread.name})", sw.toString())
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
    }

    private fun file(context: Context) = File(context.filesDir, NAME)

    fun append(context: Context, source: String, text: String) {
        synchronized(lock) {
            val f = file(context)
            if (f.exists() && f.length() > MAX_BYTES) f.delete()
            val time = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
            val device = "Android ${android.os.Build.VERSION.RELEASE} (SDK ${android.os.Build.VERSION.SDK_INT}), ${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}"
            f.appendText("[$time] $source | $device\n$text\n\n")
        }
    }

    fun read(context: Context): String = synchronized(lock) {
        val f = file(context)
        if (f.exists()) f.readText() else ""
    }

    fun clear(context: Context) {
        synchronized(lock) { file(context).delete() }
    }
}
