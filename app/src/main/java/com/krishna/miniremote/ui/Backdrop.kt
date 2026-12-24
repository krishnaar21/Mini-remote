package com.krishna.miniremote.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetState
import androidx.compose.material3.SheetValue
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.coerceAtLeast

/**
 * What's behind an open sheet: a light dim, no blur, so the page you came from stays clearly
 * visible (like the design's scrim). Blur was dropped to match iOS: the remote is dark keys on
 * black, and any blur strong enough to notice smeared it into a black page.
 */
object Backdrop {
    /** The sheets showing, bottom to top. */
    internal val open = mutableStateListOf<Any>()

    /**
     * The dark layer over what's behind a sheet. iOS adds its 8% on top of the system's own sheet
     * dim; Android has no dim of its own, so this is the two together: the page stays readable
     * but clearly steps back, and the sheet's edge stands out.
     */
    fun scrim(): Color = Color.Black.copy(alpha = if (Look.p.light) 0.22f else 0.38f)
}

/**
 * The space under a sheet's last item, on top of the navigation bar's own: every sheet uses this
 * one. With the bar it adds up to about the side margin (24), so the foot looks like the sides
 * instead of a second empty band above the bar.
 */
@Composable
internal fun sheetFoot(): Dp =
    (24.dp - WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()).coerceAtLeast(8.dp)

/** Kept so call sites read the same; the backdrop is now only the sheet's scrim, nothing is drawn here. */
@Suppress("UNUSED_PARAMETER")
fun Modifier.underSheets(token: Any? = null): Modifier = this

/**
 * Every sheet in the app: the sheet colour, a short grabber, and the backdrop scrim.
 * Same shape as Material's ModalBottomSheet so call sites read the same; [scrimColor] and
 * [dragHandle] are fixed here so every sheet matches.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AppSheet(
    onDismissRequest: () -> Unit,
    sheetState: SheetState,
    containerColor: Color = SheetBg,
    contentColor: Color = T.Ink,
    shape: Shape = SheetShape,
    @Suppress("UNUSED_PARAMETER") scrimColor: Color = Color.Unspecified,
    @Suppress("UNUSED_PARAMETER") dragHandle: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val token = remember { Any() }
    // Counted as open from the moment it starts to show until it starts to hide.
    val showing = sheetState.targetValue != SheetValue.Hidden
    DisposableEffect(showing) {
        if (showing) Backdrop.open.add(token)
        onDispose { Backdrop.open.remove(token) }
    }
    ModalBottomSheet(
        onDismissRequest = onDismissRequest, sheetState = sheetState, containerColor = containerColor, contentColor = contentColor,
        shape = shape, scrimColor = Backdrop.scrim(), dragHandle = { Grab() },
    ) {
        Column(Modifier.underSheets(token), content = content)
    }
}
