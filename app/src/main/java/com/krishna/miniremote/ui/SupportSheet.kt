package com.krishna.miniremote.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.krishna.miniremote.Support

private tailrec fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}

/** Settings › Support Mini Remote: three amounts in the buyer's own currency, each opening Google Play's payment sheet. */
@Composable
internal fun SupportSheet(support: Support, accent: Color, shot: Boolean = false, onClose: () -> Unit) {
    val ctx = LocalContext.current
    LaunchedEffect(Unit) { if (!shot) { support.opened(); support.refresh() } }
    if (support.thanks) SetSheet("Thank you!", "Your support helps keep Mini Remote free, with no ads.", onClose) {
        Box(Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 10.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(112.dp).background(accent.copy(alpha = 0.08f), CircleShape), contentAlignment = Alignment.Center) {
                Box(Modifier.size(80.dp).background(accent.copy(alpha = 0.16f), CircleShape), contentAlignment = Alignment.Center) { LineIcon(Ico.HEART, accent, 36.dp, stroke = 2.2f) }
            }
        }
        Btn("Done", onClick = onClose)
    } else SetSheet("Support Mini Remote", "The app is free, with no ads. If you like it, you can chip in.", onClose) {
        Row(Modifier.fillMaxWidth().padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            support.tips.forEach { t ->
                Box(
                    Modifier.weight(1f).heightIn(min = 84.dp).clip(RoundedCornerShape(22.dp)).background(M.Container)
                        .clickable(enabled = support.busy == null, onClickLabel = "give this amount", role = Role.Button) { ctx.activity()?.let { support.give(it, t) } }
                        .padding(horizontal = 6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    if (support.busy == t.id) CircularProgressIndicator(color = accent, trackColor = M.High, strokeWidth = 2.5.dp, modifier = Modifier.size(24.dp))
                    // Some currencies write long prices ("Rp 79.000,00"), so the size steps down.
                    else Text(t.price, color = T.Ink, fontSize = if (t.price.length > 9) 14.sp else if (t.price.length > 6) 17.sp else 20.sp,
                        fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        support.note?.let {
            Text(it, color = T.Ink, fontSize = 14.sp, lineHeight = 19.sp, modifier = Modifier.padding(top = 14.dp, start = 4.dp, end = 4.dp).semantics { liveRegion = LiveRegionMode.Polite })
        }
        Text("A one-time payment through Google Play. It doesn't unlock anything: everything is already yours.",
            color = SubInk, fontSize = 13.sp, lineHeight = 17.sp, modifier = Modifier.padding(top = 14.dp, start = 4.dp, end = 4.dp))
    }
}
