package com.krishna.miniremote.ui

import androidx.compose.ui.draw.drawBehind
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.ui.draw.shadow
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.krishna.miniremote.Feel
import com.krishna.miniremote.Link
import com.krishna.miniremote.RemoteKey
import com.krishna.miniremote.RemoteVM
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

/** What fills the middle of Home. Dial or trackpad comes from Settings; numbers from the tray. */
enum class Deck(val label: String, val ico: Ico) {
    DIAL("Dial", Ico.DIAL), TRACKPAD("Trackpad", Ico.TRACKPAD), NUMPAD("Number pad", Ico.NUMPAD)
}

/** How long OK waits for a second tap (double tap = mute). */
private const val DOUBLE_TAP_MS = 260L

/**
 * Home, after the Apple TV Remote: mute, the TV picker (with what's on screen) and power on
 * top; one big touch surface (or the dial); four round keys below.
 *
 * One finger navigates; two fingers slide for volume (up / down) and channels (sideways).
 * OK: tap = OK, double tap = mute, hold = voice. Volume and channels depend on the layout chosen in Settings.
 */
@Composable
fun HomeScreen(
    vm: RemoteVM,
    accent: Color,
    deck: Deck,
    openDevices: () -> Unit,
    openKeys: () -> Unit,
    tray: Boolean,
    numpad: Boolean,
    onNumpad: () -> Unit,
    onTray: (open: Boolean) -> Unit,
    openMore: () -> Unit = {},
    openApps: (Boolean) -> Unit = {},
    keyPager: androidx.compose.foundation.pager.PagerState? = null,
) {
    val scope = rememberCoroutineScope()
    val pendingOk = remember { arrayOfNulls<Job>(1) }
    fun okTap() {
        val waiting = pendingOk[0]
        if (waiting?.isActive == true) {
            waiting.cancel(); pendingOk[0] = null
            vm.press(RemoteKey.MUTE)
        } else {
            pendingOk[0] = scope.launch { delay(DOUBLE_TAP_MS); pendingOk[0] = null; vm.press(RemoteKey.OK, quiet = true) }
        }
    }
    val onKey: (RemoteKey) -> Unit = { k -> if (k == RemoteKey.OK) okTap() else vm.press(k) }
    val onTick: (RemoteKey) -> Unit = { k -> vm.scrubTick(k) }
    // One surface does both: one finger navigates, two fingers change volume and channels.
    val onTwo: (RemoteKey) -> Unit = { k -> vm.scrubTick(k) }
    // Two-finger double tap: swap dial and trackpad (saved, like the setting).
    val lastTwoTap = remember { longArrayOf(0L) }
    val onTwoTap: () -> Unit = onTwoTap@{
        if (vm.settings.controlStyle == "touch") return@onTwoTap // its own layout: nothing to swap with
        if (!vm.unlocks.has(com.krishna.miniremote.Paid.TRACKPAD)) return@onTwoTap
        val now = android.os.SystemClock.uptimeMillis()
        if (now - lastTwoTap[0] < 450) {
            lastTwoTap[0] = 0L
            val next = if (vm.settings.controlStyle == "trackpad") "dial" else "trackpad"
            vm.update(vm.settings.copy(controlStyle = next))
            vm.feel.fire(Feel.DETENT) // just the switch: no message, no key sent
        } else lastTwoTap[0] = now
    }
    val setTray by rememberUpdatedState(onTray)
    val swipe = Modifier.pointerInput(Unit) {
        var total = 0f
        detectVerticalDragGestures(
            onDragStart = { total = 0f },
            onDragEnd = { if (abs(total) > 40.dp.toPx()) setTray(total < 0) },
        ) { change, dy -> change.consume(); total += dy }
    }
    // Ask the TV what's on screen while Home is open (Roku and LG answer).
    androidx.compose.runtime.DisposableEffect(vm.activeId, vm.link) {
        vm.followNowOn(vm.link == Link.READY)
        onDispose { vm.followNowOn(false) }
    }
    val offline = vm.active == null || vm.link == Link.ERROR
    var askPower by remember { mutableStateOf(Shot.take("power")) }
    // The TV is off (not connected, or in standby and says so): offer to turn it on.
    var askOn by remember { mutableStateOf(false) }
    if (askOn) vm.active?.let { tv ->
        ConfirmSheet(
            title = "Turn on ${shortName(tv.name, tv.brand.label)}?",
            text = "It can take a few seconds to wake up.",
            action = "Turn on", danger = false, ico = Ico.POWER,
            onConfirm = { vm.wake() }, onDismiss = { askOn = false },
        )
    }
    if (askPower) vm.active?.let { tv ->
        ConfirmSheet(
            title = "Turn off ${shortName(tv.name, tv.brand.label)}?",
            // Known to be on: say what happens. Can't tell (it may be in standby): hedge.
            text = if (vm.tvOn == true) "It goes to standby. Tap power again to turn it on."
                else "If the TV is already off, this turns it on.",
            action = "Turn off", danger = true, ico = Ico.POWER,
            onConfirm = { vm.press(RemoteKey.POWER) }, onDismiss = { askPower = false },
        )
    }

    val layout = HomeLayout.STRIP // Black is the only layout now
    val voice = { vm.feel.fire(Feel.HEAVY); vm.openAssistant(); Unit }
    val voiceEnd = { vm.voiceStop() }
    val offlineTitle = vm.active?.let { "Can't reach ${it.name}" } ?: "No TV connected"
    // A TV that can't be reached is tried again; with none chosen, the TV list opens.
    val offlineTap = { vm.feel.fire(Feel.PRESS); val d = vm.active; if (d != null && vm.link == Link.ERROR) vm.connect(d) else openDevices() }
    // The dial at a given size; [round] = sits inside the volume ring.
    val dialAt: @Composable (Dp, Boolean, String?) -> Unit = { s, round, center ->
        CompositionLocalProvider(LocalK provides s.value / 780f) {
            Clickpad(
                size = s, accent = accent, stepDp = vm.settings.scrubStepDp,
                toast = center,
                toastIcon = if (center != null) (if (vm.muted) Ico.SPEAKER_MUTED else Ico.SPEAKER) else null,
                onKey = onKey, onTick = onTick, onVoice = voice,
                offline = offline, offlineTitle = offlineTitle, onOffline = offlineTap,
                onTwoFinger = onTwo, onTwoFingerTap = onTwoTap, roundOnly = round, onVoiceEnd = voiceEnd,
            )
        }
    }
    val trackpadAt: @Composable (Dp, Dp) -> Unit = { s, hgt ->
        CompositionLocalProvider(LocalK provides s.value / 780f) {
            Trackpad(
                size = s, height = hgt, accent = accent, stepDp = vm.settings.scrubStepDp, offline = offline, offlineTitle = offlineTitle,
                onKey = onKey, onTick = onTick, onVoice = voice, onOffline = offlineTap,
                onTwoFinger = onTwo, onTwoFingerTap = onTwoTap, onVoiceEnd = voiceEnd,
            )
        }
    }
    // Dial, trackpad or number pad, as big as [m] allows.
    val padArea: @Composable (Deck, Modifier) -> Unit = { d, m ->
        BoxWithConstraints(m, contentAlignment = Alignment.Center) {
            val w = maxWidth
            val h = maxHeight
            AnimatedContent(d, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "deck") { dd ->
                when (dd) {
                    Deck.NUMPAD -> {
                        val s = minOf(w, h, 340.dp)
                        CompositionLocalProvider(LocalK provides s.value / 780f) { Numpad(vm, accent, Modifier.size(s)) }
                    }
                    Deck.DIAL -> dialAt(minOf(w - 8.dp, h, 340.dp), false, null)
                    Deck.TRACKPAD -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        // Same place and size as the dial.
                        val tw = minOf(w - 8.dp, h, 340.dp)
                        trackpadAt(tw, tw)
                    }
                }
            }
        }
    }
    // The dial inside the volume ring (the trackpad and number pad have no ring).
    val ringArea: @Composable (Modifier) -> Unit = { m ->
        if (deck == Deck.NUMPAD) padArea(deck, m)
        else BoxWithConstraints(m, contentAlignment = Alignment.Center) {
            val s = minOf(maxWidth - 8.dp - RING_BAND * 2, maxHeight - RING_BAND * 2, 300.dp)
            // The trackpad takes the dial's place, ring included: same centre, same size.
            val v = vm.tvVolume
            // The trackpad lines up with the two rows of keys under it (4 × 68 + 3 × 14).
            if (deck == Deck.TRACKPAD) { val tw = minOf(maxWidth - 8.dp, maxHeight, KEYROW_W); trackpadAt(tw, tw) } else
            RingDial(s, accent, level = v?.let { if (it.muted) 0f else it.level.toFloat() / it.max }, value = v?.let { if (it.muted) "Muted" else "${it.level}" }, ring = vm.link == Link.READY, onStep = { up -> vm.scrubTick(if (up) RemoteKey.VOL_UP else RemoteKey.VOL_DOWN) }) { turning -> dialAt(s, true, if (turning) v?.let { if (it.muted) "Muted" else "${it.level}" } ?: "Volume" else null) }
        }
    }
    val a11y = Modifier.semantics {
        customActions = listOf(
            CustomAccessibilityAction("Mute") { vm.press(RemoteKey.MUTE); true },
            CustomAccessibilityAction("Volume up") { vm.press(RemoteKey.VOL_UP); true },
            CustomAccessibilityAction("Volume down") { vm.press(RemoteKey.VOL_DOWN); true },
        )
    }
    val padOnly = if (deck == Deck.NUMPAD) (if (vm.settings.controlStyle != "dial") Deck.TRACKPAD else Deck.DIAL) else deck
    // Touch: one big surface over a short row of keys (Settings › Control).
    val touch = vm.settings.controlStyle == "touch" && deck != Deck.NUMPAD

    // Top: the TV pill on the left, power on the right.
    val topBar: @Composable () -> Unit = {
        // Lined up with the keys and the bottom line: the same side margins.
        Row(Modifier.width(KEYROW_W).padding(top = 32.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            TvPicker(vm, Modifier.weight(1f), openDevices)
            // Off (not reachable, or in standby and says so): ask to turn it on. On, or can't tell: ask to turn it off.
            val off = vm.active != null && (vm.link != Link.READY || vm.tvOn == false)
            KeyButton(accent, "Power", Modifier.size(52.dp).coach("power"), pressedScale = 1f,
                state = if (off) "TV off" else if (vm.tvOn == true) "TV on" else null,
                actionLabel = if (off) "Turn on" else "Turn off", onPress = {
                if (vm.active == null) openDevices() else vm.powerTap { off -> if (off) askOn = true else askPower = true }
            }) { c, _ ->
                LineIcon(Ico.POWER, c, 22.dp)
            }
        }
    }
    val cards = androidx.compose.foundation.pager.rememberPagerState { 3 }
    // The middle: the cards (Cards) or the dial in its ring (Black).
    val middle: @Composable (Modifier) -> Unit = { m ->
        // The Trackpad style's square pad with a row of five small circles right under it (Mute,
        // Input, All apps, Search, More), the two centred together in the middle.
        if (touch) BoxWithConstraints(m.padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
            val row = touchKeySize(KEYROW_W) + 30.dp
            // 20 dp smaller than the Trackpad style's pad, smaller still when space is short.
            val w = minOf(maxWidth - 8.dp, maxHeight - row, KEYROW_W - 20.dp)
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(30.dp)) {
                Box(Modifier.then(a11y).coach("dial")) { trackpadAt(w, w) }
                TouchQuickKeys(vm, accent, w, openKeys, openApps, openMore)
            }
        } else
        when (layout) {
            HomeLayout.CARDS -> Column(m, horizontalAlignment = Alignment.CenterHorizontally) {
                androidx.compose.foundation.pager.HorizontalPager(
                    cards, Modifier.weight(1f).fillMaxWidth().padding(top = 8.dp).then(a11y),
                    pageSpacing = 12.dp, beyondViewportPageCount = 1,
                ) { p ->
                    // Every card lines up with the row of keys below (same width), same height, 24dp inside.
                    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        val cw = CARD_W
                        val ch = minOf(maxHeight - 16.dp, 360.dp)
                        val card = Modifier.size(cw, ch).clip(RoundedCornerShape(28.dp)).background(M.Container).padding(24.dp)
                        when (p) {
                            // The trackpad fills its card exactly, like the other two cards.
                            0 -> if (padOnly == Deck.TRACKPAD) Box(Modifier.size(cw, ch)) { trackpadAt(cw, ch) } else padArea(padOnly, Modifier.width(cw).height(ch))
                            1 -> Box(card, contentAlignment = Alignment.Center) { VolChCard(vm, accent, openMore) }
                            else -> Box(card, contentAlignment = Alignment.Center) {
                                CompositionLocalProvider(LocalK provides (cw - 48.dp).value / 780f) { Numpad(vm, accent, Modifier.fillMaxSize()) }
                            }
                        }
                    }
                }
                CardDots(3, cards.currentPage) { scope.launch { cards.animateScrollToPage(it) } }
            }
            HomeLayout.STRIP -> ringArea(m.padding(vertical = 8.dp).then(a11y).coach("dial"))
        }
    }
    val keysBlock: @Composable () -> Unit = {
        if (touch) Box(Modifier.coach("keys")) { TouchKeys(vm, accent, KEYROW_W) } else
        when (layout) {
            HomeLayout.CARDS -> FourKeys(vm, accent, openKeys)
            HomeLayout.STRIP -> Box(Modifier.coach("keys")) { KeyRows(vm, accent, numpad, onNumpad, openKeys, openMore, openApps, keyPager) }
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        // While landscape is held back, only a window too short for the upright remote gets it
        // (a small tablet on its side, a split screen).
        if (maxWidth > maxHeight && (com.krishna.miniremote.Later.LANDSCAPE || maxHeight < 560.dp)) {
            // Landscape (phone on its side, tablets): the pad on the left, keys on the right.
            Row(Modifier.fillMaxSize().padding(horizontal = 16.dp).padding(bottom = NAV_H + 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                    topBar()
                    Spacer(Modifier.height(14.dp))
                    middle(Modifier.weight(1f).fillMaxWidth())
                }
                Box(Modifier.weight(1f).fillMaxHeight(), contentAlignment = Alignment.Center) { keysBlock() }
            }
        } else {
            // Portrait; on a tablet the remote keeps a phone's width, centred.
            Column(Modifier.fillMaxHeight().widthIn(max = 480.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Column(Modifier.weight(1f).padding(horizontal = 16.dp).padding(top = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    topBar()
                    Spacer(Modifier.height(14.dp))
                    middle(Modifier.weight(1f).fillMaxWidth())
                    // Touch keys sit where the Trackpad style's keys do.
                    Box(Modifier.padding(top = if (touch) 10.dp else if (layout == HomeLayout.CARDS) 8.dp else 10.dp, bottom = if (touch) 26.dp else if (layout == HomeLayout.STRIP) 26.dp else 0.dp)) { keysBlock() }
                }
                Spacer(Modifier.height(NAV_H + 28.dp))
            }
        }
    }
}

/** The TV picker: one slim line in a pill, as tall as the mute and power keys. Dot = link state. */
@Composable
private fun TvPicker(vm: RemoteVM, modifier: Modifier, openDevices: () -> Unit) {
    val d = vm.active
    val dot = when {
        d == null -> null
        vm.link == Link.READY -> Color(0xFF6DD58C)
        vm.btReady -> Color(0xFF64D2FF) // on Bluetooth
        vm.link == Link.CONNECTING -> Color(0xFFFDD663)
        else -> Color(0xFFF2B8B5)
    }
    Box(modifier.padding(end = 12.dp), contentAlignment = Alignment.CenterStart) {
        Row(
            // Same fill and depth as the round keys, so the top row matches the rest.
            Modifier.coach("tv").height(52.dp).widthIn(min = 150.dp, max = 236.dp)
                .then(if (Look.depth) Modifier.drawBehind { depthShape(M.High, size.height / 2f) } else Modifier.background(T.Key, CircleShape))
                .clip(CircleShape)
                .clickable(onClickLabel = "choose a TV", role = Role.Button, onClick = openDevices)
                .semantics(mergeDescendants = true) {
                    contentDescription = d?.let { "TV: ${it.name}" } ?: "Choose a TV"
                    if (d != null) stateDescription = linkWord(vm.link)
                }
                .padding(start = 18.dp, end = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            // The TV: its icon and name, with a small connection dot after the name.
            LineIcon(Ico.TV, T.Ink, 20.dp)
            Text(d?.let { shortName(it.name, it.brand.label) } ?: "Choose a TV", color = T.Ink, fontSize = 15.sp,
                lineHeight = 16.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false))
            dot?.let { Box(Modifier.offset(x = (-2).dp).size(6.dp).clip(CircleShape).background(it)) }
            LineIcon(Ico.DOWN, T.Dim, 15.dp, stroke = 2.2f, modifier = Modifier.padding(start = 2.dp))
        }
    }
}

/** A TV's name for the top bar: without its IP address, and at most 18 characters. */
fun shortName(name: String, fallback: String): String {
    val n = name.replace(Regex("\\(?\\b\\d{1,3}(\\.\\d{1,3}){3}\\b\\)?"), "").replace(Regex("\\s+"), " ").trim().ifEmpty { fallback }
    return if (n.length > 18) n.take(17).trimEnd() + "…" else n
}

/** What's on the TV, in one quiet line under the top bar; with a thin progress line when the TV says how far in it is (Roku). */
@Composable
/** What's on the TV, for the pill: "YouTube · 1:23 / 4:56", or null when nothing (or Home). */
internal fun nowLine(vm: RemoteVM): String? {
    if (vm.link != Link.READY) return null
    // Dish TV mode says so, which is also how you can tell it's on.
    if (vm.boxMode) return "Dish TV"
    val n = vm.nowOn ?: return null
    if ("launcher" in n.name.lowercase()) return null
    // The TV's own tuner or input viewer says nothing useful by name (and an HDMI box or the home
    // screen can report as it), so live TV gets no label; its keys still switch to channels.
    if (n.live && (n.name == "Live TV" || '.' in n.name)) return null
    val name = n.name.let { raw ->
        if ('.' in raw && ' ' !in raw) com.krishna.miniremote.Catalog.apps.firstOrNull { it.ids.values.contains(raw) }?.name
            ?: vm.tvApps.firstOrNull { it.id == raw }?.name
            ?: prettyPackage(raw)
        else raw
    }.takeIf { it.isNotBlank() && it != "Home" } ?: return null
    val pos = n.positionMs; val dur = n.durationMs
    fun t(ms: Long) = (ms / 1000).let { s -> if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60) }
    return if (pos != null && dur != null && dur > 0) "$name · ${t(pos)} / ${t(dur)}" else name
}

/** A readable name for an app the catalogue doesn't know: "com.example.tv.coolplayer" → "Coolplayer". */
internal fun prettyPackage(pkg: String): String {
    val skip = setOf("com", "org", "net", "in", "tv", "android", "app", "apps", "leanback", "atv", "androidtv", "google", "player", "main", "ui", "mobile", "release")
    val parts = pkg.split('.')
    val pick = parts.reversed().firstOrNull { it.lowercase() !in skip && it.length > 1 } ?: parts.last()
    return pick.replace('_', ' ').replace('-', ' ').replaceFirstChar { it.uppercase() }
}

@Suppress("unused")
@Composable
private fun NowPlaying(vm: RemoteVM) {
    val n = vm.nowOn
    val name = n?.name?.let { raw ->
        if ('.' in raw && ' ' !in raw) com.krishna.miniremote.Catalog.apps.firstOrNull { it.ids.values.contains(raw) }?.name
            ?: vm.tvApps.firstOrNull { it.id == raw }?.name
        else raw
    }?.takeIf { it.isNotBlank() && it != "Home" }
    // A little below the top bar; long names scroll within a fixed width, round and round.
    Box(Modifier.fillMaxWidth().padding(top = 10.dp).height(34.dp), contentAlignment = Alignment.Center) {
        if (name != null && vm.link == Link.READY) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                val pos = n?.positionMs; val dur = n?.durationMs
                fun t(ms: Long) = (ms / 1000).let { s -> if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60) }
                Text(if (pos != null && dur != null && dur > 0) "$name · ${t(pos)} / ${t(dur)}" else name,
                    color = T.Dim, fontSize = 13.sp, maxLines = 1, softWrap = false,
                    modifier = Modifier.widthIn(max = 220.dp).basicMarquee(iterations = Int.MAX_VALUE, initialDelayMillis = 1200, repeatDelayMillis = 1500)
                        .semantics { contentDescription = "On the TV: $name" })
                if (pos != null && dur != null && dur > 0) {
                    Box(Modifier.padding(top = 4.dp).width(140.dp).height(2.dp).clip(CircleShape).background(T.Ink.copy(0.15f))) {
                        Box(Modifier.fillMaxHeight().fillMaxWidth((pos.toFloat() / dur).coerceIn(0f, 1f)).background(T.Dim))
                    }
                }
            }
        }
    }
}
