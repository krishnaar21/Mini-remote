package com.krishna.miniremote.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.krishna.miniremote.License
import com.krishna.miniremote.Trial

/*
 * The free trial and the purchase (Play Store build only). The price always comes from Google Play
 * in the buyer's own currency; until it's known the texts say $2 or the local price.
 */

private tailrec fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}

/**
 * Covers the remote when it can't be used: before the trial, saying what happens and what it costs
 * before anything starts, and after it, with the way to unlock.
 */
@Composable
fun TrialScreen(lic: License, accent: Color) {
    val fresh = lic.access == License.Access.NEW
    Box(Modifier.fillMaxSize().background(T.Screen).pointerInput(Unit) { detectTapGestures { } }.systemBarsPadding(), contentAlignment = Alignment.TopCenter) {
        Column(Modifier.fillMaxSize().widthIn(max = 480.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 24.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Rings(if (fresh) Ico.TV else Ico.SHIELD, accent)
                Text(if (fresh) "Try it free for 3 days" else "Your free trial has ended", color = T.Ink, fontSize = 24.sp, lineHeight = 30.sp,
                    fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 24.dp).semantics { heading() })
                Text(if (fresh) "Then buy it once and it's yours. No subscription." else "Unlock Mini Remote to keep using it. Your TVs and settings are still here.",
                    color = T.Dim, fontSize = 15.sp, lineHeight = 22.sp, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 10.dp, bottom = 14.dp).widthIn(max = 340.dp))
                Terms(lic, fresh)
            }
            Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(bottom = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Note(lic)
                if (fresh) Btn("Start 3-day free trial", enabled = !lic.busy) { lic.startTrial() }
                BuyButton(lic, kind = if (fresh) 1 else 0)
                RestoreLink(lic)
            }
        }
    }
}

/** During the trial, from Settings or the last-day reminder. Closes itself once bought. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UnlockSheet(lic: License, accent: Color, onClose: () -> Unit) {
    LaunchedEffect(lic.access) { if (lic.access != License.Access.TRIAL) onClose() }
    LaunchedEffect(Unit) { lic.clearNote() }
    AppSheet(onDismissRequest = onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.navigationBarsPadding().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp).padding(bottom = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            SheetTitle("Unlock Mini Remote", "Free trial: ${Trial.label(lic.left).lowercase()}", Modifier.padding(top = 12.dp))
            Terms(lic, fresh = false)
            Note(lic)
            BuyButton(lic, kind = 0)
            RestoreLink(lic)
        }
    }
}

/** An icon in two soft rings of the accent colour, as on the sheets that ask a question. */
@Composable
private fun Rings(ico: Ico, accent: Color) {
    Box(Modifier.size(132.dp).background(accent.copy(alpha = 0.08f), CircleShape), contentAlignment = Alignment.Center) {
        Box(Modifier.size(96.dp).background(accent.copy(alpha = 0.14f), CircleShape), contentAlignment = Alignment.Center) { LineIcon(ico, T.Ink, 42.dp) }
    }
}

@Composable
private fun Terms(lic: License, fresh: Boolean) = SetCard {
    if (fresh) {
        Term(Ico.CHECK, "Today", "Every feature. No payment details needed.")
        SetLine()
        Term(Ico.SHIELD, "After 3 days", "The remote locks until you buy it. Nothing is charged by itself.")
        SetLine()
    }
    Term(Ico.STAR, if (lic.price != null) "${lic.price}, once" else "$2 once, or your local price", "One payment, not a subscription.")
    if (!fresh) {
        SetLine()
        Term(Ico.CHECK, "Yours on every Android phone", "With the same Google account.")
    }
}

@Composable
private fun Term(ico: Ico, title: String, sub: String) {
    Row(Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(horizontal = 16.dp, vertical = 13.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
        IconTile(ico, SetTint.grey)
        Column(Modifier.weight(1f).padding(start = 14.dp)) {
            Text(title, color = T.Ink, fontSize = 16.sp, lineHeight = 20.sp)
            Text(sub, color = T.Dim, fontSize = 13.sp, lineHeight = 17.sp, modifier = Modifier.padding(top = 2.dp))
        }
    }
}

/** What the store said, or that a slow payment is on its way. */
@Composable
private fun Note(lic: License) {
    val text = lic.note ?: if (lic.pending) "Your payment is still going through. Mini Remote unlocks when Google Play confirms it." else return
    Text(text, color = T.Ink, fontSize = 14.sp, lineHeight = 19.sp, textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().padding(top = 12.dp).semantics { liveRegion = LiveRegionMode.Polite })
}

@Composable
private fun BuyButton(lic: License, kind: Int) {
    val ctx = LocalContext.current
    val label = when { lic.busy -> "One moment…"; lic.price != null -> "Buy for ${lic.price}"; else -> "Buy Mini Remote" }
    Btn(label, kind = kind, enabled = !lic.busy && !lic.pending) { ctx.activity()?.let(lic::buy) }
}

@Composable
private fun RestoreLink(lic: License) {
    Text("Restore purchase", color = T.Dim, fontSize = 14.sp, fontWeight = FontWeight.Medium,
        modifier = Modifier.padding(top = 8.dp).clip(CircleShape).clickable(enabled = !lic.busy, role = Role.Button) { lic.restore() }
            .heightIn(min = 48.dp).padding(horizontal = 18.dp, vertical = 14.dp))
}
