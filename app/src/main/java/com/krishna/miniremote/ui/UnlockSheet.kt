package com.krishna.miniremote.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.krishna.miniremote.Paid
import com.krishna.miniremote.Tier
import com.krishna.miniremote.Unlocks

private tailrec fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}

/** A small lock with the tier that opens it ("Plus"), on options that aren't unlocked. */
@Composable
internal fun LockPill(x: Paid, accent: Color) {
    val tier = Tier.of(x.level)?.label ?: return
    Row(Modifier.clip(CircleShape).background(accent.copy(alpha = 0.16f)).padding(horizontal = 9.dp, vertical = 4.dp)
        .semantics(mergeDescendants = true) { contentDescription = "Locked. Included in $tier" },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        LineIcon(Ico.LOCK, T.Ink, 13.dp, stroke = 2.2f)
        Text(tier, color = T.Ink, fontSize = 12.sp, fontWeight = FontWeight.Medium)
    }
}

/**
 * The three unlocks with their prices from Google Play, opened from Settings or from a locked
 * option ([want]: then the tier that has it is chosen). Once something is bought it shows their
 * version, what's in it, and the way up. Closes itself once the thing that was tapped is unlocked.
 */
@Composable
internal fun UnlockSheet(u: Unlocks, accent: Color, want: Paid?, onClose: () -> Unit) {
    val ctx = LocalContext.current
    var pick by remember { mutableStateOf(Tier.of(want?.level ?: 0) ?: Tier.entries.firstOrNull { it.level > u.level } ?: Tier.FULL) }
    LaunchedEffect(Unit) { u.clearNote(); u.refresh() }
    LaunchedEffect(u.level) {
        if (want != null && u.has(want)) onClose()
        else if (pick.level <= u.level) Tier.entries.firstOrNull { it.level > u.level }?.let { pick = it }
    }
    val has = Tier.of(u.level)
    val more = Tier.entries.filter { it.level > u.level && it.level >= (want?.level ?: 0) }
    SetSheet(
        if (want != null) "Unlock ${want.what.substringBefore(" on ")}" else if (has == null) "Unlock more" else "Mini Remote ${has.label}",
        if (want != null || has == null) "Pay once and keep it. No subscription." else "This is your version. Thank you.",
        onClose, art = { UnlockArt(accent, owned = has != null) },
    ) {
        if (want == null && has != null) {
            SetCard {
                Column(Modifier.padding(horizontal = 20.dp, vertical = 18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    has.included.forEach {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            LineIcon(Ico.CHECK, accent, 18.dp)
                            Text(it.what, color = T.Ink, fontSize = 15.sp, lineHeight = 20.sp)
                        }
                    }
                }
            }
            if (more.isNotEmpty()) SetHead("Upgrade")
        }
        if (more.isNotEmpty()) Column(Modifier.selectableGroup().padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            more.forEach { t -> TierCard(u, t, accent, selected = t == pick) { pick = t } }
        }
        val msg = u.note ?: if (u.pending) "A payment is still going through. It unlocks when Google Play confirms it."
            else if (has != null && more.isNotEmpty()) "You pay only the difference." else null
        msg?.let {
            Text(it, color = SubInk, fontSize = 14.sp, lineHeight = 19.sp, textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(top = 14.dp).semantics { liveRegion = LiveRegionMode.Polite })
        }
        if (more.isNotEmpty()) {
            val price = u.price(pick)
            Btn(if (u.busy) "One moment…" else if (price != null) "Unlock ${pick.label} for $price" else "Unlock ${pick.label}", enabled = !u.busy) {
                ctx.activity()?.let { u.buy(it, pick) }
            }
            Text("Restore purchases", color = T.Dim, fontSize = 14.sp, fontWeight = FontWeight.Medium, textAlign = TextAlign.Center,
                modifier = Modifier.align(Alignment.CenterHorizontally).padding(top = 6.dp).clip(CircleShape)
                    .clickable(enabled = !u.busy, role = Role.Button) { u.restore() }.heightIn(min = 48.dp).padding(horizontal = 18.dp, vertical = 14.dp))
        }
    }
}

/** The tier's icon, name, one line and price, laid out like a settings row. */
@Composable
private fun TierCard(u: Unlocks, t: Tier, accent: Color, selected: Boolean, onPick: () -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().heightIn(min = 72.dp).clip(shape).background(M.Container)
            .then(if (selected) Modifier.border(2.dp, accent, shape) else Modifier)
            .selectable(selected, enabled = !u.busy, role = Role.RadioButton, onClick = onPick)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconTile(when (t) { Tier.STARTER -> Ico.TRACKPAD; Tier.PLUS -> Ico.PALETTE; Tier.FULL -> Ico.BACKUP }, SetTint.grey)
        Column(Modifier.weight(1f).padding(start = 14.dp, end = 10.dp)) {
            Text(t.label, color = T.Ink, fontSize = 17.sp, lineHeight = 21.sp)
            Text(t.brief(u.level), color = SubInk, fontSize = 13.sp, lineHeight = 17.sp, modifier = Modifier.padding(top = 2.dp))
        }
        Text(u.price(t) ?: "", color = T.Ink, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

private enum class Pad { DIAL, TRACKPAD, TOUCH }

/**
 * Three small remotes fanned out: the dial in Dark, the trackpad in Navy and Touch in Light, so it
 * shows what the unlocks change. [owned] adds a tick. The twin of the iPhone's UnlockArt.
 */
@Composable
private fun UnlockArt(accent: Color, owned: Boolean) = Canvas(Modifier.size(240.dp, 152.dp)) {
    val u = 1.dp.toPx()
    drawCircle(Brush.radialGradient(listOf(accent.copy(alpha = 0.16f), accent.copy(alpha = 0f)), center, 105 * u), 105 * u)
    remote(center + Offset(-50 * u, 8 * u), 112 * u, -12f, Palettes.NAVY, Pad.TRACKPAD, accent)
    remote(center + Offset(50 * u, 8 * u), 112 * u, 12f, Palettes.LIGHT, Pad.TOUCH, accent)
    remote(center, 136 * u, 0f, Palettes.DARK, Pad.DIAL, accent)
    if (owned) {
        val b = center + Offset(30 * u, 58 * u)
        drawCircle(SheetBg, 15 * u, b); drawCircle(T.Ink, 12 * u, b)
        val tick = Path().apply { moveTo(b.x - 5 * u, b.y + 0.5f * u); lineTo(b.x - 1.5f * u, b.y + 4 * u); lineTo(b.x + 5 * u, b.y - 3.5f * u) }
        drawPath(tick, SheetBg, style = Stroke(2.2f * u, cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

/** One remote, [h] tall, around its own middle [at]. */
private fun DrawScope.remote(at: Offset, h: Float, turn: Float, p: Palette, pad: Pad, accent: Color) = rotate(turn, at) {
    val w = h * 0.52f
    fun box(x: Float, y: Float, bw: Float, bh: Float, r: Float, c: Color) = drawRoundRect(c, at + Offset(x, y), Size(bw, bh), CornerRadius(r))
    box(-w / 2, -h / 2, w, h, w * 0.24f, p.bg)
    drawRoundRect(p.highest, at + Offset(-w / 2, -h / 2), Size(w, h), CornerRadius(w * 0.24f), style = Stroke(1.2.dp.toPx()))
    val mid = -h * 0.13f
    when (pad) {
        Pad.DIAL -> { drawCircle(p.high, w * 0.36f, at + Offset(0f, mid)); drawCircle(p.highest, w * 0.15f, at + Offset(0f, mid)) }
        Pad.TRACKPAD -> { box(-w * 0.36f, mid - w * 0.36f, w * 0.72f, w * 0.72f, w * 0.16f, p.high); drawCircle(p.highest, w * 0.07f, at + Offset(0f, mid)) }
        Pad.TOUCH -> box(-w * 0.36f, -h * 0.36f, w * 0.72f, h * 0.54f, w * 0.16f, p.high)
    }
    for (i in -1..1) drawCircle(p.high, w * 0.085f, at + Offset(i * w * 0.25f, h * 0.27f))
    box(-w * 0.16f, h * 0.38f, w * 0.32f, w * 0.055f, w * 0.03f, accent)
}

/** Where Google's app reviewer types the code from Play Console. */
@Composable
internal fun ReviewSheet(u: Unlocks, onClose: () -> Unit) {
    var code by remember { mutableStateOf("") }
    var wrong by remember { mutableStateOf(false) }
    val go = { if (u.review(code)) onClose() else wrong = true }
    SetSheet("Reviewer access", "For Google Play's app review. Opens everything until the app closes.", onClose) {
        Column(Modifier.imePadding().padding(top = 14.dp)) {
            Field("Code", code, { code = it.take(40); wrong = false }, isError = wrong,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { go() }))
            if (wrong) Text("That code doesn't match. Check it and try again.", color = T.Ink, fontSize = 14.sp,
                modifier = Modifier.padding(bottom = 10.dp).semantics { liveRegion = LiveRegionMode.Polite })
            Btn("Open everything", enabled = code.isNotBlank()) { go() }
        }
    }
}
