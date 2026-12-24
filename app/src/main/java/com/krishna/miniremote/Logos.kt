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
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * App logos from Simple Icons (simpleicons.org), an open-source (CC0) set of brand icons,
 * drawn with AndroidSVG in the tile's text colour. Brands it doesn't carry use the icon on their
 * own website, else the app's name in plain text. Each is fetched once over HTTPS and kept in the app's cache folder.
 *
 * Don't take icons from the app stores: Apple allows its App Store artwork only for promoting
 * App Store content, and Google's terms don't cover copying other apps' icons from Play listings.
 * Two are shipped in the app because their sites offer none: JioHotstar and SonyLIV (Krishna's pick,
 * see bundledLogo). Don't add more: other companies' logos in the app are a store-review risk.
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
            fun take(url: String): Boolean {
                val b = fetchPng(site, url) ?: return false
                val d = decode(b) ?: return false
                // Too small (or the generic globe) isn't a logo.
                if (d.width < 96) return false
                file.writeBytes(b); bmp = d
                return true
            }
            // Not at the usual address: ask the home page where its icon is, as a browser does.
            if (tries.none(::take)) declaredIcons("https://$www/".toHttpUrl()).any(::take)
        }
        val found = bmp
        if (found == null) { synchronized(misses) { misses += key }; return@withContext null }
        mem.put(key, found)
        found
    }

    private fun declaredIcons(home: HttpUrl): List<String> = runCatching {
        site.newCall(Request.Builder().url(home).header("User-Agent", "Mozilla/5.0 (Linux; Android) MiniRemote").build()).execute().use { r ->
            if (!r.isSuccessful) emptyList() else iconLinks(r.textUpTo(300_000).orEmpty(), r.request.url)
        }
    }.getOrDefault(emptyList())

    private val linkTag = Regex("<link\\b[^>]*>", RegexOption.IGNORE_CASE)
    private fun attr(tag: String, name: String): String? =
        Regex("\\s$name\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", RegexOption.IGNORE_CASE).find(tag)
            ?.groupValues?.drop(1)?.firstOrNull { it.isNotEmpty() }

    /** The icons a page names for home screens (apple-touch-icon, or an icon of 96px and up), best first; HTTPS only. */
    internal fun iconLinks(html: String, page: HttpUrl): List<String> = linkTag.findAll(html).mapNotNull { m ->
        val rel = attr(m.value, "rel")?.lowercase()?.split(' ') ?: return@mapNotNull null
        val px = attr(m.value, "sizes")?.lowercase()?.substringBefore('x')?.toIntOrNull() ?: 0
        val touch = rel.any { it.startsWith("apple-touch-icon") }
        if (!touch && !("icon" in rel && px >= 96)) return@mapNotNull null
        val url = attr(m.value, "href")?.replace("&amp;", "&")?.let(page::resolve)?.takeIf { it.isHttps } ?: return@mapNotNull null
        Triple(url.toString(), touch, px)
    }.sortedWith(compareByDescending<Triple<String, Boolean, Int>> { it.second }.thenByDescending { it.third })
        .map { it.first }.distinct().take(3).toList()

    /**
     * An app's name on one or two short lines, for a tile without a logo ("Prime Video" -> Prime / Video,
     * "JioHotstar" -> Jio / Hotstar), or null if it's too long to read there.
     */
    fun nameLines(name: String): List<String>? {
        val words = name.trim().replace(Regex("(?<=\\p{Ll}{2})(?=\\p{Lu})"), " ").split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return null
        val lines = if (words.size == 1) words else (1 until words.size)
            .map { listOf(words.take(it).joinToString(" "), words.drop(it).joinToString(" ")) }.minBy { l -> l.maxOf { it.length } }
        return lines.takeIf { l -> l.all { it.length <= 10 } }
    }

    /** Removes downloaded logos (with "Erase all data"). */
    fun clear(ctx: Context) { runCatching { File(ctx.cacheDir, "logos").deleteRecursively() }; mem.evictAll() }
}
