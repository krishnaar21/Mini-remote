package com.krishna.miniremote

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.LruCache
import com.caverock.androidsvg.SVG
import com.krishna.miniremote.net.bytesUpTo
import com.krishna.miniremote.net.textUpTo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * App logos from Simple Icons (simpleicons.org), an open-source (CC0) set of brand icons,
 * drawn with AndroidSVG in the tile's text colour. Brands it doesn't carry use the icon on their
 * own website, else initials. Each is fetched once over HTTPS and kept in the app's cache folder.
 *
 * Don't take icons from the app stores: Apple allows its App Store artwork only for promoting
 * App Store content, and Google's terms don't cover copying other apps' icons from Play listings.
 * Don't ship other companies' logos in the app either.
 * Off with Settings › App logos (then nothing is downloaded).
 */
object Logos {
    private const val HOST = "cdn.simpleicons.org"
    private val mem = LruCache<String, Bitmap>(48)
    private val misses = HashSet<String>()
    private val http by lazy {
        OkHttpClient.Builder().connectTimeout(6, TimeUnit.SECONDS).readTimeout(8, TimeUnit.SECONDS)
            .followRedirects(false).build()
    }

    /** For the app's own website: follows HTTPS redirects (sites often serve icons from a CDN), never to plain HTTP. */
    private val site by lazy {
        OkHttpClient.Builder().connectTimeout(6, TimeUnit.SECONDS).readTimeout(8, TimeUnit.SECONDS)
            .followRedirects(true).followSslRedirects(false).build()
    }

    private fun fetchPng(c: OkHttpClient, url: String): ByteArray? = runCatching {
        c.newCall(Request.Builder().url(url).header("User-Agent", "Mozilla/5.0 (Linux; Android) MiniRemote").build()).execute().use { r ->
            if (!r.isSuccessful || r.request.url.scheme != "https") null
            else r.bytesUpTo(400_000)?.takeIf { it.size >= 200 }
        }
    }.getOrNull()

    /** Decodes a picture from the network, unless it's absurdly large (a small file can unpack to gigabytes). */
    fun decodeImage(b: ByteArray): Bitmap? {
        val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeByteArray(b, 0, b.size, o)
        if (o.outWidth !in 1..2048 || o.outHeight !in 1..2048) return null
        return android.graphics.BitmapFactory.decodeByteArray(b, 0, b.size)
    }

    /** Simple Icons slug for an app name ("Prime Video" -> "primevideo"). */
    fun slugFor(name: String): String = name.lowercase().filter { it.isLetterOrDigit() }

    /** The logo as a [px]-square bitmap in colour [hex] (RRGGBB), or null if there isn't one. */
    suspend fun get(ctx: Context, slug: String, hex: String, px: Int): Bitmap? = withContext(Dispatchers.IO) {
        if (slug.isEmpty() || !slug.all { it.isLetterOrDigit() }) return@withContext null
        val key = "$slug-$hex-$px"
        mem.get(key)?.let { return@withContext it }
        if (slug in misses) return@withContext null
        val dir = File(ctx.cacheDir, "logos").apply { mkdirs() }
        val file = File(dir, "$slug.svg")
        val svgText = if (file.exists()) file.readText() else runCatching {
            // Fetched in white; the colour is applied when drawing.
            http.newCall(Request.Builder().url("https://$HOST/$slug/ffffff").build()).execute().use { r ->
                if (!r.isSuccessful) null else r.textUpTo(100_000)?.takeIf { it.length < 100_000 && it.contains("<svg") }
            }
        }.getOrNull()?.also { file.writeText(it) }
        if (svgText == null) { synchronized(misses) { misses += slug }; return@withContext null }
        runCatching {
            SVG.setInternalEntitiesEnabled(false) // no entity expansion: a hostile file could blow up memory
            val svg = SVG.getFromString(svgText.replace("#ffffff", "#$hex").replace("#FFFFFF", "#$hex").replace("fill=\"white\"", "fill=\"#$hex\""))
            svg.documentWidth = px.toFloat(); svg.documentHeight = px.toFloat()
            val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
            svg.renderToCanvas(Canvas(bmp))
            bmp
        }.getOrNull()?.also { mem.put(key, it) }
    }

    /**
     * The app's own icon (full colour) for apps Simple Icons doesn't carry: the home-screen icon
     * its official website offers browsers (apple-touch-icon, 180px). Only the website is
     * contacted, with no personal data. Cached like the logos.
     */
    suspend fun siteIcon(ctx: Context, domain: String, px: Int): Bitmap? = withContext(Dispatchers.IO) {
        if (domain.isEmpty() || !domain.all { it.isLetterOrDigit() || it == '.' || it == '-' }) return@withContext null
        val key = "site:$domain"
        mem.get(key)?.let { return@withContext it }
        if (key in misses) return@withContext null
        val dir = File(ctx.cacheDir, "logos").apply { mkdirs() }
        val file = File(dir, "site-$domain.png")
        fun decode(b: ByteArray?) = b?.let(::decodeImage)
        var bmp = if (file.exists()) decode(file.readBytes()) else null
        if (bmp == null) {
            val www = if (domain.count { it == '.' } == 1) "www.$domain" else domain
            val tries = listOf(
                "https://$www/apple-touch-icon.png",
                "https://$domain/apple-touch-icon.png",
                "https://$www/apple-touch-icon-precomposed.png",
            )
            for (url in tries) {
                val b = fetchPng(site, url) ?: continue
                val d = decode(b) ?: continue
                // Too small (or the generic globe) isn't a logo.
                if (d.width < 96) continue
                file.writeBytes(b); bmp = d; break
            }
        }
        if (bmp == null) { synchronized(misses) { misses += key }; return@withContext null }
        mem.put(key, bmp)
        bmp
    }

    /** Removes downloaded logos (with "Erase all data"). */
    fun clear(ctx: Context) { runCatching { File(ctx.cacheDir, "logos").deleteRecursively() }; mem.evictAll() }
}
