package com.krishna.miniremote

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Settings › Troubleshooting log: while it's on, what the app does (connects, keys sent, errors,
 * messages shown, crashes) is written to a text file on the phone. Stop gives the file to the
 * share sheet; nothing leaves the phone otherwise.
 *
 * Never written: text typed to the TV (only its length), pairing tokens, certificate pins or
 * MAC addresses. Lines are written off the main thread, one at a time, and the file stops
 * growing at [MAX_BYTES] so a forgotten recording can't fill the phone.
 */
object Trace {
    private const val MAX_BYTES = 2L * 1024 * 1024
    private const val PREFS = "trace"
    private val io = Executors.newSingleThreadExecutor { r -> Thread(r, "trace").apply { isDaemon = true } }
    private val stamp = SimpleDateFormat("HH:mm:ss.SSS", Locale.US)
    private var dir: File? = null
    private var full = false

    /** True while recording (Compose reads this, so the Settings row and the pill follow it). */
    var recording by mutableStateOf(false); private set
    /** When this recording began (ms), 0 when off. */
    var since by mutableLongStateOf(0L); private set
    /** Bytes written so far. */
    var size by mutableLongStateOf(0L); private set

    private val file get() = dir?.let { File(it, "current.txt") }

    /** Called as the app starts: picks up a recording left running (the app may have crashed). */
    fun init(ctx: Context) {
        if (dir != null) return
        dir = File(ctx.filesDir, "logs").apply { mkdirs() }
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (p.getBoolean("on", false) && file?.exists() == true) {
            recording = true
            since = p.getLong("since", System.currentTimeMillis())
            size = file?.length() ?: 0L
            full = size >= MAX_BYTES
            log("app", "Started again (recording continues) · ${appLine(ctx)}")
        }
        // A crash is the thing most worth having: write it before the app goes.
        val prev = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            if (recording) runCatching { writeNow("CRASH on ${t.name}\n" + e.stackTraceToString().take(8000)) }
            prev?.uncaughtException(t, e)
        }
    }

    fun start(ctx: Context, header: String) {
        init(ctx)
        val f = file ?: return
        runCatching { f.writeText("") }
        full = false; size = 0L
        since = System.currentTimeMillis()
        recording = true
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean("on", true).putLong("since", since).apply()
        log("app", "Recording started · ${appLine(ctx)}\n$header")
    }

    /**
     * Stops recording and writes the file to share: this recording plus the app's own system log.
     * Runs on the caller's thread (call it off the main thread). Null if there's nothing to share.
     */
    fun finish(ctx: Context): File? {
        val f = file ?: return null
        if (recording) log("app", "Recording stopped")
        recording = false
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean("on", false).apply()
        io.submit {}.get() // let queued lines land first
        if (!f.exists() || f.length() == 0L) return null
        val out = File(dir, "share").apply { deleteRecursively(); mkdirs() }
            .let { File(it, "MiniRemote-log-${SimpleDateFormat("yyyyMMdd-HHmm", Locale.US).format(Date(since.takeIf { s -> s > 0 } ?: System.currentTimeMillis()))}.txt") }
        return runCatching {
            out.bufferedWriter().use { w ->
                f.bufferedReader().use { it.copyTo(w) }
                systemLog()?.let { w.write("\n\n===== System log (this app only) =====\n"); w.write(it) }
            }
            since = 0L
            out
        }.getOrNull()
    }

    /** Throws away the recording. */
    fun discard(ctx: Context) {
        recording = false; since = 0L; size = 0L
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean("on", false).apply()
        io.submit { file?.delete(); dir?.let { File(it, "share").deleteRecursively() } }
    }

    /** One line: "12:03:04.512 [tag] text". Does nothing when not recording. */
    fun log(tag: String, text: String) {
        if (!recording) return
        val line = "${synchronized(stamp) { stamp.format(Date()) }} [$tag] $text"
        io.execute { runCatching { writeNow(line) } }
    }

    /** An error with its chain of causes and where in the app it came from. */
    fun error(tag: String, what: String, e: Throwable) {
        if (!recording) return
        log(tag, "$what: ${describe(e)}")
    }

    /** "SocketTimeoutException: connect timed out ← ConnectException: …" plus our own top frames. */
    fun describe(e: Throwable): String {
        val chain = generateSequence(e) { it.cause.takeIf { c -> c !== it } }.take(5)
            .joinToString(" ← ") { "${it.javaClass.simpleName}${it.message?.let { m -> ": " + m.take(300) } ?: ""}" }
        val ours = e.stackTrace.filter { it.className.startsWith("com.krishna") }.take(4)
            .joinToString(" · ") { "${it.fileName}:${it.lineNumber}" }
        return if (ours.isEmpty()) chain else "$chain  @ $ours"
    }

    private fun writeNow(line: String) {
        val f = file ?: return
        if (full) return
        val bytes = (line + "\n").toByteArray()
        if (f.length() + bytes.size > MAX_BYTES) {
            full = true
            f.appendText("… log is full (2 MB): stop and share it, then start again if you need more.\n")
        } else f.appendBytes(bytes)
        size = f.length()
    }

    private fun appLine(ctx: Context): String {
        val v = runCatching { ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName }.getOrNull() ?: "dev"
        return "Mini Remote $v · Android ${android.os.Build.VERSION.RELEASE} (API ${android.os.Build.VERSION.SDK_INT}) · " +
            "${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}"
    }

    /** This app's own lines from the phone's system log (an app may always read its own). */
    private fun systemLog(): String? = runCatching {
        val p = ProcessBuilder("logcat", "-d", "-v", "time", "-t", "1500", "--pid=${android.os.Process.myPid()}")
            .redirectErrorStream(true).start()
        val text = p.inputStream.bufferedReader().use { it.readText() }
        p.waitFor()
        text.takeLast(400_000).ifBlank { null }
    }.getOrNull()
}
