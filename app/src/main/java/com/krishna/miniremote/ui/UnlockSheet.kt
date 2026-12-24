package com.krishna.miniremote.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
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
import androidx.compose.ui.graphics.Color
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
 * The three unlocks, each with what it adds and its price from Google Play, opened from Settings
 * or from a locked option ([want]: then the tier that has it is chosen). Closes itself once the
 * thing that was tapped is unlocked.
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
    val all = u.level >= Tier.FULL.level
    SetSheet(if (all) "Everything is unlocked" else "Unlock more", if (all) "Thank you for supporting Mini Remote." else "Pay once and keep it. No subscription.", onClose) {
        Column(Modifier.selectableGroup().padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Tier.entries.forEach { t -> TierCard(u, t, accent, selected = !all && t == pick) { pick = t } }
        }
        val msg = u.note ?: if (u.pending) "A payment is still going through. It unlocks when Google Play confirms it." else null
        msg?.let {
            Text(it, color = T.Ink, fontSize = 14.sp, lineHeight = 19.sp, textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(top = 14.dp).semantics { liveRegion = LiveRegionMode.Polite })
        }
        if (!all) {
            val price = u.price(pick)
            Btn(if (u.busy) "One moment…" else if (price != null) "Unlock ${pick.label} for $price" else "Unlock ${pick.label}", enabled = !u.busy) {
                ctx.activity()?.let { u.buy(it, pick) }
            }
        }
        Text("Restore purchases", color = T.Dim, fontSize = 14.sp, fontWeight = FontWeight.Medium, textAlign = TextAlign.Center,
            modifier = Modifier.align(Alignment.CenterHorizontally).padding(top = 6.dp).clip(CircleShape)
                .clickable(enabled = !u.busy, role = Role.Button) { u.restore() }.heightIn(min = 48.dp).padding(horizontal = 18.dp, vertical = 14.dp))
    }
}

@Composable
private fun TierCard(u: Unlocks, t: Tier, accent: Color, selected: Boolean, onPick: () -> Unit) {
    val owned = u.level >= t.level
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(M.Container)
            .then(if (selected) Modifier.border(2.dp, accent, shape) else Modifier)
            .selectable(selected, enabled = !owned && !u.busy, role = Role.RadioButton, onClick = onPick)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).padding(end = 12.dp)) {
            Text(t.label, color = T.Ink, fontSize = 17.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold)
            val before = Tier.entries.getOrNull(t.ordinal - 1)
            Text((if (before != null) "Everything in ${before.label}, with " else "") + t.adds.mapIndexed { i, x -> if (i == 0 && before == null) x.what else x.what.replaceFirstChar { it.lowercase() } }.joinToString(", "),
                color = T.Dim, fontSize = 13.sp, lineHeight = 18.sp, modifier = Modifier.padding(top = 3.dp))
        }
        if (owned) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            LineIcon(Ico.CHECK, accent, 18.dp)
            Text("Yours", color = T.Ink, fontSize = 14.sp, fontWeight = FontWeight.Medium)
        } else Text(u.price(t) ?: "", color = T.Ink, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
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
