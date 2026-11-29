package com.krishna.miniremote.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.ui.graphics.toArgb
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * How an app's real icon sits on a quick access tile, drawn at the tile's exact pixel size so
 * it's never stretched or cropped (the same rules as the iOS app):
 * - plain edges (Netflix, YouTube, Prime): the icon at about three quarters of the tile's short
 *   side on a gradient of its own corner colours, its edges faded into it (no stretched strips);
 * - busy or very rounded artwork (SonyLIV, Disney+): the whole art at 90% of a round tile,
 *   faded into a gradient of its own corner colours, so nothing is cut off;
 * - a glyph on nothing (see-through): null, and the caller shows it as a plate on the tile colour.
 * On a dark theme a black icon background is lifted to the key grey so it doesn't melt away.
 */
object LogoFit {
    private class Stats(val opaque: Boolean, val busy: Boolean, val sides: Boolean, val lum: Double)

    private fun stats(b: Bitmap): Stats? = runCatching {
        val w = 64; val h = 64
        val s = Bitmap.createScaledBitmap(b, w, h, true)
        fun lum(c: Int) = (0.299 * android.graphics.Color.red(c) + 0.587 * android.graphics.Color.green(c) + 0.114 * android.graphics.Color.blue(c)) / 255.0
        fun alpha(c: Int) = android.graphics.Color.alpha(c) / 255.0
        val i = 3
        val corners = listOf(s.getPixel(i, i), s.getPixel(w - 1 - i, i), s.getPixel(i, h - 1 - i), s.getPixel(w - 1 - i, h - 1 - i))
        val opaque = corners.all { alpha(it) > 0.8 }
        val l = ArrayList<Double>()
        for (t in 0..15) {
            val x = i + (w - 2 * i - 1) * t / 15; val y = i + (h - 2 * i - 1) * t / 15
            listOf(s.getPixel(x, i), s.getPixel(x, h - 1 - i), s.getPixel(i, y), s.getPixel(w - 1 - i, y)).forEach { l += lum(it) }
        }
        val m = l.average()
        val sd = sqrt(l.map { (it - m) * (it - m) }.average())
        // The middle of each side: solid even when the corners are rounded off.
        val sides = listOf(s.getPixel(w / 2, i), s.getPixel(w / 2, h - 1 - i), s.getPixel(i, h / 2), s.getPixel(w - 1 - i, h / 2)).all { alpha(it) > 0.8 }
        if (s !== b) s.recycle()
        Stats(opaque, sd > 0.16, sides, m)
    }.getOrNull()

    private fun crop(b: Bitmap, x: Int, y: Int, w: Int, h: Int): Bitmap? =
        if (w <= 0 || h <= 0 || x < 0 || y < 0 || x + w > b.width || y + h > b.height) null else runCatching { Bitmap.createBitmap(b, x, y, w, h) }.getOrNull()

    /** A [pw] × [ph] canvas; with [lift], key grey underneath and drawing in Lighten mode, so black becomes grey. */
    private fun canvas(pw: Int, ph: Int, lift: Boolean): Pair<Bitmap, Paint> {
        val out = Bitmap.createBitmap(pw, ph, Bitmap.Config.ARGB_8888)
        val p = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        if (lift) {
            Canvas(out).drawColor(Look.p.high.toArgb())
            p.xfermode = PorterDuffXfermode(PorterDuff.Mode.LIGHTEN)
        }
        return out to p
    }

    /** The icon fitted to a [pw] × [ph] px tile, or null to show it as a plate. */
    fun render(img: Bitmap, pw: Int, ph: Int): Bitmap? = runCatching {
        if (pw <= 0 || ph <= 0) return null
        var src = img
        val orig = stats(img) ?: return null
        var st = orig
        var trimmed = false
        // Store artwork often comes already rounded (see-through corners, solid sides): trim to
        // just inside the rounding so its own background can carry on.
        if (!st.opaque && st.sides) {
            val inset = (min(src.width, src.height) * 0.14f).roundToInt()
            crop(src, inset, inset, src.width - 2 * inset, src.height - 2 * inset)?.let { inner ->
                val s2 = stats(inner)
                if (s2 != null && s2.opaque) { src = inner; st = s2; trimmed = true }
            }
        }
        val lift = !Look.p.light && st.lum < 0.14
        if (!st.opaque && !orig.sides) return null
        if (!st.opaque || st.busy) return ambient(img, pw, ph, lift)

        // Trim the soft, anti-aliased outer pixels.
        val t = (min(src.width, src.height) * 0.06f).roundToInt()
        val core = crop(src, t, t, src.width - 2 * t, src.height - 2 * t) ?: return null
        val sw = core.width; val sh = core.height
        if (sw <= 6 || sh <= 6) return null
        val (out, paint) = canvas(pw, ph, lift)
        val c = Canvas(out)
        // A trimmed icon has lost its outer margin: draw it a little smaller so the mark keeps its size.
        val k = min(pw, ph) * (if (trimmed) 0.58f else 0.74f) / max(sw, sh)
        val iw = (sw * k).roundToInt(); val ih = (sh * k).roundToInt()
        val x0 = (pw - iw) / 2; val y0 = (ph - ih) / 2
        // The tile is a gradient of the icon's own background (one flat colour for Netflix,
        // Spotify), and the icon fades into it at its edges: no strips, seams or corner patches.
        val spread = blurFill(c, core, pw, ph, paint)
        // One flat colour: a crisp edge, just enough fade to hide a seam. A gradient or a frame
        // (JioHotstar, ZEE5): a wide fade so no box shows.
        // Clipped to a rounded square (24% radius) first, so the art's own corners (ZEE5's corner
        // squares, specks on Netflix and Spotify) are cut away before the fade.
        masked(c, core, x0, y0, iw, ih, if (spread > 0.08) 0.24 else 0.06, paint, round = 0.24f)
        out
    }.getOrNull()

    /**
     * Busy or very rounded artwork (SonyLIV, Disney+): the art drawn whole as a square a little
     * inside the tile (so its words stay clear of a circle's edge), fading into a gradient of its
     * own background that fills the tile. Nothing is clipped or stretched.
     */
    private fun ambient(icon: Bitmap, pw: Int, ph: Int, lift: Boolean): Bitmap? {
        // Just inside the rounding of an iOS-style icon (radius about 22%): corners come out opaque.
        val t = (min(icon.width, icon.height) * 0.08f).roundToInt()
        val src = crop(icon, t, t, icon.width - 2 * t, icon.height - 2 * t) ?: return null
        val (out, paint) = canvas(pw, ph, lift)
        val c = Canvas(out)
        blurFill(c, src, pw, ph, paint)
        val round = kotlin.math.abs(pw - ph) < 2
        val side = (min(pw, ph) * (if (round) 0.9f else 1f)).roundToInt()
        masked(c, src, (pw - side) / 2, (ph - side) / 2, side, side, 0.22, paint)
        return out
    }

    /**
     * Fills the whole [pw] × [ph] tile with a gradient between [src]'s four corner colours (a little
     * inside, past any rounding), blended pixel by pixel so it never shows blocks. Only corners are
     * read, so a mark near the edge (Spotify's green circle) never tints it. Returns how far apart
     * the corner colours are: 0 for one flat colour, about 1 for black against white.
     */
    private fun blurFill(c: Canvas, src: Bitmap, pw: Int, ph: Int, paint: Paint): Double {
        val w = src.width; val h = src.height; val i = max(1, min(w, h) / 25)
        val tl = src.getPixel(i, i); val tr = src.getPixel(w - 1 - i, i)
        val bl = src.getPixel(i, h - 1 - i); val br = src.getPixel(w - 1 - i, h - 1 - i)
        val cs = intArrayOf(tl, tr, bl, br)
        val px = IntArray(pw * ph)
        fun ch(v: Int, sh: Int) = ((v shr sh) and 0xFF).toDouble()
        for (y in 0 until ph) {
            val fy = if (ph > 1) y.toDouble() / (ph - 1) else 0.0
            for (x in 0 until pw) {
                val fx = if (pw > 1) x.toDouble() / (pw - 1) else 0.0
                var v = 0
                for (sh in intArrayOf(24, 16, 8, 0)) {
                    val top = ch(tl, sh) + (ch(tr, sh) - ch(tl, sh)) * fx
                    val bot = ch(bl, sh) + (ch(br, sh) - ch(bl, sh)) * fx
                    v = v or ((top + (bot - top) * fy).roundToInt().coerceIn(0, 255) shl sh)
                }
                px[y * pw + x] = v
            }
        }
        val soft = Bitmap.createBitmap(px, pw, ph, Bitmap.Config.ARGB_8888)
        c.drawBitmap(soft, 0f, 0f, paint)
        soft.recycle()
        var spread = 0.0
        for (a in 0 until 4) for (b in a + 1 until 4) for (sh in intArrayOf(16, 8, 0))
            spread = max(spread, kotlin.math.abs(ch(cs[a], sh) - ch(cs[b], sh)) / 255.0)
        return spread
    }

    /** Draws [src] into the box at ([x0], [y0]), [w] × [h] px, faded to clear over the outer [edge] of each side. */
    private fun masked(c: Canvas, src: Bitmap, x0: Int, y0: Int, w: Int, h: Int, edge: Double, paint: Paint, round: Float = 0f) {
        if (w <= 0 || h <= 0) return
        val layer = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val lc = Canvas(layer)
        val art = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        if (round > 0f) {
            val r = min(w, h) * round
            lc.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), r, r, Paint(Paint.ANTI_ALIAS_FLAG))
            art.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        }
        lc.drawBitmap(src, null, Rect(0, 0, w, h), art)
        lc.drawBitmap(softMask(edge, w, h), 0f, 0f, Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) })
        c.drawBitmap(layer, x0.toFloat(), y0.toFloat(), paint)
        layer.recycle()
    }

    /**
     * An alpha mask at the exact pixel size it's drawn at (a scaled mask shows steps): solid in
     * the middle, fading to clear (smoothstep) over the outer [edge] of each side.
     */
    private fun softMask(edge: Double, w: Int, h: Int): Bitmap {
        val px = IntArray(w * h)
        for (y in 0 until h) {
            val fy = (y + 0.5) / h
            for (x in 0 until w) {
                val fx = (x + 0.5) / w
                val d = minOf(fx, 1 - fx, fy, 1 - fy)
                val t = (d / edge).coerceIn(0.0, 1.0)
                px[y * w + x] = ((t * t * (3 - 2 * t)) * 255).roundToInt() shl 24
            }
        }
        return Bitmap.createBitmap(px, w, h, Bitmap.Config.ARGB_8888)
    }
}
