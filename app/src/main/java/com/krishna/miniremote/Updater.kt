package com.krishna.miniremote

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import com.krishna.miniremote.net.textUpTo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * In-app updates from the repo's `latest-build` release. CI publishes `version.json`
 * ({versionCode, versionName, sha256}) next to MiniRemote.apk.
 *
 * Safety: HTTPS only, the APK must match the published SHA-256 and be this app signed with this
 * app's key ([verify]), and Android itself refuses
 * to install it over this app unless it carries the same signing key. The user always
 * confirms the install in Android's own dialog.
 */
object Updater {
    private const val BASE = "https://github.com/krishnaar21/mini-remote/releases/download/latest-build/"
    private const val MAX_APK = 60L * 1024 * 1024

    data class Info(val code: Long, val name: String, val sha256: String)

    private val http by lazy {
        OkHttpClient.Builder().connectTimeout(10, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS)
            .followSslRedirects(false) // never from HTTPS down to HTTP
            .build()
    }

    fun installedCode(ctx: Context): Long = runCatching {
        PackageInfoCompat.getLongVersionCode(ctx.packageManager.getPackageInfo(ctx.packageName, 0))
    }.getOrDefault(0L)

    /** The published build, or null if there's none or it isn't newer than this one. */
    suspend fun check(ctx: Context): Info? = withContext(Dispatchers.IO) {
        val req = Request.Builder().url(BASE + "version.json").header("Cache-Control", "no-cache").build()
        http.newCall(req).execute().use { r ->
            if (!r.isSuccessful) return@withContext null
            val body = r.textUpTo(4096) ?: return@withContext null
            val j = JSONObject(body)
            val info = Info(j.getLong("versionCode"), j.optString("versionName", ""), j.getString("sha256").lowercase())
            require(info.sha256.matches(Regex("[0-9a-f]{64}"))) { "Bad checksum in version.json" }
            info.takeIf { it.code > installedCode(ctx) }
        }
    }

    private fun dir(ctx: Context) = File(ctx.cacheDir, "updates").apply { mkdirs() }

    /** Downloads (or reuses) the APK for [info], checking its SHA-256. Reports progress 0..1. */
    suspend fun download(ctx: Context, info: Info, progress: (Float) -> Unit): File = withContext(Dispatchers.IO) {
        val out = File(dir(ctx), "MiniRemote-${info.code}.apk")
        if (out.exists() && sha256(out) == info.sha256) return@withContext out
        // Old downloads are useless once a newer one exists.
        dir(ctx).listFiles()?.forEach { it.delete() }
        val tmp = File(dir(ctx), "download.part")
        http.newCall(Request.Builder().url(BASE + "MiniRemote.apk").build()).execute().use { r ->
            if (!r.isSuccessful) error("Download failed (${r.code})")
            val body = r.body ?: error("Empty download")
            val total = body.contentLength().takeIf { it > 0 } ?: -1L
            if (total > MAX_APK) error("Download too large")
            val md = MessageDigest.getInstance("SHA-256")
            var got = 0L
            body.byteStream().use { inp ->
                tmp.outputStream().use { o ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = inp.read(buf); if (n < 0) break
                        got += n
                        if (got > MAX_APK) error("Download too large")
                        md.update(buf, 0, n); o.write(buf, 0, n)
                        if (total > 0) progress(got.toFloat() / total)
                    }
                }
            }
            val hex = md.digest().joinToString("") { "%02x".format(it) }
            if (hex != info.sha256) { tmp.delete(); error("Download didn't match its checksum") }
        }
        if (!tmp.renameTo(out)) error("Couldn't save the update")
        out
    }

    private fun sha256(f: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        f.inputStream().use { i -> val b = ByteArray(64 * 1024); while (true) { val n = i.read(b); if (n < 0) break; md.update(b, 0, n) } }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    /**
     * Refuses anything but a newer build of this very app, signed with its key, and deletes it. The
     * package name matters most: Android checks the key only when an APK updates an installed app,
     * so one with another name would install as a new app, whoever signed it.
     */
    fun verify(ctx: Context, apk: File, info: Info) {
        val a = ctx.packageManager.getPackageArchiveInfo(apk.path, 0)
        val ok = a != null && a.packageName == ctx.packageName &&
            PackageInfoCompat.getLongVersionCode(a) == info.code && info.code > installedCode(ctx) && sameSigner(ctx, apk)
        if (!ok) { apk.delete(); error("That update isn't a genuine Mini Remote build, so it was deleted") }
    }

    /**
     * Whether [apk] is signed with the same key as this installed app. Android refuses to install
     * an update signed differently. Unknown means yes: some Android versions can't read a file's
     * signer, and Android itself still checks it, since [verify] has matched the package name.
     */
    @Suppress("DEPRECATION")
    private fun sameSigner(ctx: Context, apk: File): Boolean = runCatching {
        val pm = ctx.packageManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = pm.getPackageArchiveInfo(apk.path, PackageManager.GET_SIGNING_CERTIFICATES)?.signingInfo
                ?: return@runCatching true
            val certs = if (info.hasMultipleSigners()) info.apkContentsSigners else info.signingCertificateHistory
            certs.isNullOrEmpty() || certs.any { pm.hasSigningCertificate(ctx.packageName, it.toByteArray(), PackageManager.CERT_INPUT_RAW_X509) }
        } else {
            val theirs = pm.getPackageArchiveInfo(apk.path, PackageManager.GET_SIGNATURES)?.signatures
                ?: return@runCatching true
            val mine = pm.getPackageInfo(ctx.packageName, PackageManager.GET_SIGNATURES).signatures.orEmpty()
            theirs.toSet() == mine.toSet()
        }
    }.getOrDefault(true)

    const val EXTRA_INSTALL = "com.krishna.miniremote.INSTALL_UPDATE"
    private const val CHANNEL = "updates"

    /** A notification for a new build: tap opens [tap]. Silent if notifications are off. */
    fun notify(ctx: Context, title: String, text: String, tap: Intent) {
        val nm = androidx.core.app.NotificationManagerCompat.from(ctx)
        if (!nm.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(android.app.NotificationChannel(CHANNEL, "App updates", android.app.NotificationManager.IMPORTANCE_DEFAULT))
        }
        val pi = android.app.PendingIntent.getActivity(ctx, 1, tap,
            android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT)
        val n = androidx.core.app.NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title).setContentText(text)
            .setContentIntent(pi).setAutoCancel(true)
            .build()
        runCatching { nm.notify(42, n) } // SecurityException if the permission was just revoked
    }

    /** Android 8+ asks once per app for "install unknown apps". */
    fun canInstall(ctx: Context) = Build.VERSION.SDK_INT < Build.VERSION_CODES.O || ctx.packageManager.canRequestPackageInstalls()

    fun openInstallPermission(ctx: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            ctx.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${ctx.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    /** Hands the APK to Android's installer, which shows its own confirm screen. */
    fun install(ctx: Context, apk: File) {
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.updates", apk)
        ctx.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
