package com.krishna.miniremote.ui

import androidx.compose.animation.togetherWith
import androidx.compose.foundation.basicMarquee
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.graphics.graphicsLayer
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.rememberCoroutineScope
import com.krishna.miniremote.Link
import kotlinx.coroutines.launch
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Spacer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.krishna.miniremote.RemoteKey
import com.krishna.miniremote.RemoteVM
import kotlin.random.Random

/** The four places in the floating pill at the bottom. */
/** The app's two pages. Settings live in a sheet, behind the gear in the TV sheet. */
enum class Tab(val label: String, val ico: Ico) {
    HOME("Remote", Ico.HOME), CHANNELS("Apps and channels", Ico.GRID)
}

/** Height of the floating tab pill; screens leave this much room (plus a gap) at the bottom. */
val NAV_H = 34.dp

/** Raised capsule the tab pill and the control switcher sit on. */
val NAV_FACE = Face(listOf(Color(0xFF303033), Color(0xFF1E1E21)), listOf(
    Sh(0f, 0f, Color.Black.copy(.6f), spread = 1f), Sh(10f, 24f, Color.Black.copy(.55f)),
    Sh(1f, 0f, T.Ink.copy(.10f), inset = true), Sh(-2f, 3f, Color.Black.copy(.3f), inset = true)))

private fun grain(): ImageBitmap {
    val n = 96
    val px = IntArray(n * n)
    val r = Random(7)
    for (i in px.indices) px[i] = (r.nextInt(0, 22) shl 24) or 0xFFFFFF
    return android.graphics.Bitmap.createBitmap(px, n, n, android.graphics.Bitmap.Config.ARGB_8888).asImageBitmap()
}

/** The icon the dial's well shows above a key's name. */
fun keyIcon(k: RemoteKey, muted: Boolean, playing: Boolean = false): Ico? = when (k) {
    RemoteKey.UP -> Ico.UP; RemoteKey.DOWN -> Ico.DOWN; RemoteKey.LEFT -> Ico.LEFT; RemoteKey.RIGHT -> Ico.RIGHT
    RemoteKey.BACK -> Ico.BACK; RemoteKey.HOME -> Ico.HOME; RemoteKey.PLAY_PAUSE -> if (playing) Ico.PLAY_ONLY else Ico.PAUSE; RemoteKey.POWER -> Ico.POWER
    RemoteKey.VOL_UP -> Ico.PLUS; RemoteKey.VOL_DOWN -> Ico.MINUS; RemoteKey.VOICE -> Ico.MIC
    RemoteKey.MUTE -> if (muted) Ico.SPEAKER_MUTED else Ico.SPEAKER
    RemoteKey.REWIND -> Ico.SEEK_BACK; RemoteKey.FAST_FORWARD -> Ico.SEEK_FWD
    RemoteKey.CH_UP -> Ico.UP; RemoteKey.CH_DOWN -> Ico.DOWN
    RemoteKey.GUIDE -> Ico.GUIDE; RemoteKey.CH_LIST -> Ico.LIST; RemoteKey.INFO -> Ico.INFO
    RemoteKey.INPUT -> Ico.INPUT; RemoteKey.MENU -> Ico.DISPLAY; RemoteKey.AUDIO -> Ico.AUDIO
    else -> null
}

/** Remote, Apps and Settings as pages you swipe between, plus the shared sheets. */
@Composable
fun AppShell(vm: RemoteVM) {
    val accent = accentColor(vm.settings.accentHex)
    /** The apps screen, slid up over the remote (from All apps on Home's third page). */
    var apps by remember { mutableStateOf(false) }
    /** Opened from a "+" place: tapping an app adds it to quick access. */
    var picking by remember { mutableStateOf(false) }
    /** Home's pages of circles: their dots sit at the bottom of the screen. */
    val keyPager = rememberPagerState { if (vm.settings.appsIn == "more" || vm.boxMode) 2 else 4 }
    val scope = rememberCoroutineScope()
    var sheet by remember { mutableStateOf<Page?>(null) }
    var keys by remember { mutableStateOf(false) }
    var keysFromTv by remember { mutableStateOf(false) }
    var keysVoice by remember { mutableStateOf(false) }
    // Voice: ask for the microphone when it's needed, then start listening.
    val askMic = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) vm.openAssistant() else vm.say("Microphone is off for Mini Remote. Turn it on in Android Settings › Apps › Mini Remote › Permissions.")
    }
    LaunchedEffect(vm.micAsk) { if (vm.micAsk > 0) askMic.launch(android.Manifest.permission.RECORD_AUDIO) }
    // Bluetooth remote: permission, then make the phone visible so the TV can find "Mini Remote".
    val askBt = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions()) { r ->
        vm.btPermissionResult(r.values.all { it })
    }
    LaunchedEffect(vm.btAsk) {
        if (vm.btAsk > 0 && android.os.Build.VERSION.SDK_INT >= 31)
            askBt.launch(arrayOf(android.Manifest.permission.BLUETOOTH_CONNECT, android.Manifest.permission.BLUETOOTH_ADVERTISE))
    }
    val discover = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult()) { r ->
        if (r.resultCode == android.app.Activity.RESULT_CANCELED) { vm.btCancelPairing(); vm.say("The TV can't find the phone unless it's visible") }
    }
    LaunchedEffect(vm.btDiscover) {
        if (vm.btDiscover > 0) runCatching {
            discover.launch(android.content.Intent(android.bluetooth.BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                .putExtra(android.bluetooth.BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 180))
        }
    }
    // The TV didn't take the phone's voice: open Search in Voice mode (speech typed on the TV).
    LaunchedEffect(vm.voiceTyping) { if (vm.voiceTyping > 0) { keysVoice = true; keysFromTv = false; keys = true } }
    var more by remember { mutableStateOf(false) }
    // The TV focused a text box (login, search): open the typing sheet, without pressing Search again.
    LaunchedEffect(vm.keyboardAsk) { if (vm.keyboardAsk > 0 && !keys) { keysFromTv = true; keys = true } }
    // Take the tour (or Show the welcome again) in Settings: close the sheets so it starts at once,
    // on the first page of keys.
    var wasToured by remember { mutableStateOf(vm.settings.toured) }
    LaunchedEffect(vm.settings.toured) {
        if (wasToured && !vm.settings.toured) { sheet = null; more = false; keys = false; apps = false; keyPager.scrollToPage(0) }
        wasToured = vm.settings.toured
    }
    val style = vm.settings.controlStyle
    // Dial or trackpad is a setting; the tray's 123 key swaps in the number pad for a while.
    var numpad by remember { mutableStateOf(false) }
    val deck = if (numpad) Deck.NUMPAD else if (style != "dial") Deck.TRACKPAD else Deck.DIAL
    var tray by remember { mutableStateOf(false) }
    val onRemote = !apps
    // The tray tucks itself away a few seconds after the last command, and when you leave the page.
    LaunchedEffect(tray, vm.txCount) { if (tray) { kotlinx.coroutines.delay(7000); tray = false } }
    // Closing the tray puts the dial (or trackpad) back.
    LaunchedEffect(tray) { if (!tray) numpad = false }
    val layout = "strip"
    LaunchedEffect(layout) { numpad = false; tray = false }
    // The number pad belongs to live TV: put the dial back when an app takes over.
    val liveNow = vm.nowOn?.live == true || vm.boxMode
    LaunchedEffect(liveNow) { if (!liveNow) numpad = false }
    fun go(t: Tab) { apps = t == Tab.CHANNELS }
    // Once a TV finishes connecting, the TV sheet has done its job: close it.
    var connecting by remember { mutableStateOf(false) }
    LaunchedEffect(vm.link) {
        when (vm.link) {
            Link.CONNECTING -> connecting = true
            Link.READY -> if (connecting) { connecting = false; if (sheet != null) { kotlinx.coroutines.delay(900); sheet = null } }
            else -> connecting = false
        }
    }
    /** The sheet that sells the app during the trial, opened by the last-day reminder. */
    var unlock by remember { mutableStateOf(false) }
    LaunchedEffect(vm.unlockAsk) { if (vm.unlockAsk > 0) unlock = true }
    // CI screenshot runs: open the screen asked for (see Shot).
    LaunchedEffect(Unit) {
        val s = Shot.name ?: return@LaunchedEffect
        kotlinx.coroutines.delay(400)
        fun set(f: (com.krishna.miniremote.Settings) -> com.krishna.miniremote.Settings) = vm.update(f(vm.settings))
        when (s) {
            "more" -> more = true
            "moreapps" -> { set { it.copy(appsIn = "more") }; kotlinx.coroutines.delay(400); more = true }
            "depthmore" -> { set { it.copy(depth = true) }; kotlinx.coroutines.delay(400); more = true }
            "depth" -> set { it.copy(depth = true) }
            "flat" -> set { it.copy(depth = false) }
            "touch" -> set { it.copy(controlStyle = "touch") }
            "touchdepth" -> set { it.copy(controlStyle = "touch", depth = true) }
            "welcome" -> set { it.copy(onboarded = false) }
            "tour" -> set { it.copy(toured = false) }
            "page2" -> keyPager.scrollToPage(1)
            "page3" -> keyPager.scrollToPage(2)
            "light" -> set { it.copy(theme = "light") }
            "navy" -> set { it.copy(theme = "navy") }
            "apps" -> { picking = false; apps = true }
            "devices" -> sheet = Page.Devices
            "scan" -> sheet = Page.Scan
            "settings" -> sheet = Page.Settings
            "settingsheet" -> { Shot.openSetting = "look"; sheet = Page.Settings }
            "settingsheet2" -> { Shot.openSetting = "apps"; sheet = Page.Settings }
            "gestures" -> sheet = Page.Gestures
            "trial" -> vm.license.preview(com.krishna.miniremote.License.Access.NEW)
            "trialended" -> vm.license.preview(com.krishna.miniremote.License.Access.ENDED, 0)
            "unlock" -> { vm.license.preview(com.krishna.miniremote.License.Access.TRIAL); unlock = true }
            "trialrow" -> { vm.license.preview(com.krishna.miniremote.License.Access.TRIAL); sheet = Page.Settings }
            "log" -> { vm.startLog(); Shot.openSetting = "log"; sheet = Page.Settings }
            "keys" -> keys = true
            else -> return@LaunchedEffect // "sleep" and "power" are opened by the screens that own them
        }
        Shot.name = null
    }
    // The trial ended (or hasn't begun): close everything and let go of the TV. Unlocked: connect.
    val usable = vm.license.usable
    LaunchedEffect(usable) {
        if (usable) { vm.autoConnect(); vm.btResume(); vm.remindTrial() }
        else { sheet = null; more = false; keys = false; apps = false; vm.lock() }
    }
    val tilt = rememberTilt(false) // the flat Material faces have no sheen to tilt
    BackHandler(enabled = !onRemote) { go(Tab.HOME) }

    CompositionLocalProvider(LocalTilt provides tilt) {
        BoxWithConstraints(Modifier.fillMaxSize().background(T.Screen)) {
            val k = (maxWidth.value - 32f).coerceAtMost(420f) / 920f
            // Home's circles follow the screen width.
            KeySize.forWidth(maxWidth).let { if (KeySize.key != it) KeySize.key = it }
            CompositionLocalProvider(LocalK provides k) {
                // Blurred and darkened while a sheet is open over it (see Backdrop).
                // Out of reach of screen readers while the trial screen covers it.
                val hidden = if (usable) Modifier else Modifier.clearAndSetSemantics { }
                Box(Modifier.fillMaxSize().then(hidden).underSheets().systemBarsPadding()) {
                    run {
                        run {
                            HomeScreen(
                                vm, accent, deck,
                                openDevices = { sheet = Page.Devices },
                                openKeys = { keys = true },
                                tray = tray, numpad = numpad, onNumpad = { numpad = !numpad },
                                onTray = { open -> if (open != tray) vm.feel.fire(com.krishna.miniremote.Feel.TICK); tray = open },
                                openMore = { more = true },
                                openApps = { pick -> picking = pick; apps = true },
                                keyPager = keyPager,
                            )
                        }
                    }
                    // Which page of circles: a pill for the one showing, dots for the others.
                    // The bottom line: what's playing (scrolling) on the left, or the name of the key
                    // just pressed for a moment; the page pills on the right.
                    if (!apps) Row(Modifier.align(Alignment.BottomCenter).padding(bottom = 6.dp).width(KEYROW_W),
                        verticalAlignment = Alignment.CenterVertically) {
                        val keyName = if (vm.toastKey != null) vm.toast else null
                        val line = keyName ?: nowLine(vm)
                        Box(Modifier.weight(1f).height(40.dp), contentAlignment = Alignment.CenterStart) {
                            androidx.compose.animation.AnimatedContent(line, label = "bottomLine",
                                transitionSpec = { androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(160)) togetherWith androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(160)) }) { t ->
                                if (t != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    val ico = if (t == keyName) vm.toastKey?.let { keyIcon(it, vm.muted, vm.playing) } else Ico.PLAY_ONLY
                                    ico?.let { LineIcon(it, if (t == keyName) T.Ink else T.Dim, 14.dp) }
                                    Text(t, color = if (t == keyName) T.Ink else T.Dim, fontSize = 13.sp, maxLines = 1, softWrap = false,
                                        modifier = Modifier.basicMarquee(iterations = Int.MAX_VALUE, initialDelayMillis = 1200, repeatDelayMillis = 1500)
                                            .semantics { liveRegion = androidx.compose.ui.semantics.LiveRegionMode.Polite })
                                }
                            }
                        }
                        // Touch has no pages of circles (its More key sits in the top bar).
                        if (style != "touch") PagePills(keyPager.pageCount, keyPager.currentPage, accent, listOf("Main keys", "More keys", "Apps", "More apps"), Modifier.coach("pills")) { i ->
                            vm.feel.fire(com.krishna.miniremote.Feel.TICK); scope.launch { keyPager.animateScrollToPage(i) }
                        }
                    }
                    androidx.compose.animation.AnimatedVisibility(
                        apps,
                        enter = androidx.compose.animation.slideInVertically(androidx.compose.animation.core.tween(320)) { it },
                        exit = androidx.compose.animation.slideOutVertically(androidx.compose.animation.core.tween(260)) { it },
                    ) {
                        // Pull down from the top bar to close: the screen follows your finger, and
                        // goes back up if you let go early.
                        var pull by remember { mutableStateOf(0f) }
                        val shown by androidx.compose.animation.core.animateFloatAsState(pull, label = "pull")
                        val close = with(androidx.compose.ui.platform.LocalDensity.current) { 120.dp.toPx() }
                        // Pulling down anywhere once the list is at its top drags the screen too.
                        val pullDown = remember {
                            object : androidx.compose.ui.input.nestedscroll.NestedScrollConnection {
                                override fun onPreScroll(available: androidx.compose.ui.geometry.Offset, source: androidx.compose.ui.input.nestedscroll.NestedScrollSource): androidx.compose.ui.geometry.Offset {
                                    // Pulled down and now pushing up: shrink the pull first.
                                    if (pull > 0f && available.y < 0f) { val used = maxOf(available.y, -pull); pull += used; return androidx.compose.ui.geometry.Offset(0f, used) }
                                    return androidx.compose.ui.geometry.Offset.Zero
                                }
                                override fun onPostScroll(consumed: androidx.compose.ui.geometry.Offset, available: androidx.compose.ui.geometry.Offset, source: androidx.compose.ui.input.nestedscroll.NestedScrollSource): androidx.compose.ui.geometry.Offset {
                                    if (available.y > 0f && source == androidx.compose.ui.input.nestedscroll.NestedScrollSource.UserInput) { pull += available.y; return androidx.compose.ui.geometry.Offset(0f, available.y) }
                                    return androidx.compose.ui.geometry.Offset.Zero
                                }
                                override suspend fun onPreFling(available: androidx.compose.ui.unit.Velocity): androidx.compose.ui.unit.Velocity {
                                    if (pull <= 0f) return androidx.compose.ui.unit.Velocity.Zero
                                    if (pull > close || available.y > 2500f) apps = false
                                    pull = 0f
                                    return available
                                }
                            }
                        }
                        Column(Modifier.fillMaxSize().graphicsLayer { translationY = shown }.background(T.Bg)
                            .nestedScroll(pullDown)) {
                            Box(Modifier.fillMaxWidth().height(52.dp)
                                .pointerInput(Unit) {
                                    detectVerticalDragGestures(
                                        onDragEnd = { if (pull > close) apps = false; pull = 0f },
                                        onDragCancel = { pull = 0f },
                                    ) { c, dy -> c.consume(); pull = (pull + dy).coerceAtLeast(0f) }
                                }
                                .clickable(onClickLabel = "back to the remote") { apps = false }, contentAlignment = Alignment.Center) {
                                Box(Modifier.size(width = 36.dp, height = 4.dp).clip(CircleShape).background(T.Ink.copy(alpha = 0.25f)))
                            }
                            Box(Modifier.weight(1f)) { ChannelsScreen(vm, accent, openDevices = { sheet = Page.Devices }, picking = picking, onFull = { apps = false; vm.say("Quick access is full") }) }
                        }
                    }
                    // The dial shows messages in its well; everywhere else they float near the bottom.
                    // Only quick key feedback sits in the dial; messages and errors go to the toast.
                    // Key names show on the bottom line (on the remote), not as a toast.
                    val inWell = onRemote && vm.toastKey != null
                    // Bottom centre on every screen.
                    ToastChip(if (inWell) null else vm.toast, action = vm.toastAction, accent = accent,
                        modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 56.dp, start = 24.dp, end = 24.dp))
                    when (val u = vm.update) {
                        is RemoteVM.Update.Downloading, is RemoteVM.Update.Ready ->
                            Box(Modifier.align(Alignment.TopCenter).padding(top = 4.dp).height(32.dp)) {
                                UpdatePill(u, accent, onInstall = { vm.installUpdate() }, onDismiss = { vm.dismissUpdate() })
                            }
                        else -> if (com.krishna.miniremote.Trace.recording) Box(Modifier.align(Alignment.TopCenter).padding(top = 4.dp).height(32.dp)) {
                            LogPill(onStop = { vm.stopLogAndShare() })
                        }
                    }
                }
            }
        }
        // First run: the welcome pages, then the guided tour; then choose a TV if there's none.
        val s0 = vm.settings
        if (!s0.onboarded) Onboarding(accent) { vm.update(vm.settings.copy(onboarded = true)) }
        else if (!usable) TrialScreen(vm.license, accent)
        else if (!s0.toured && onRemote && sheet == null && !more && !keys) {
            // A pretend TV for the tour, so the remote shows as it does when connected
            // (volume ring, what's playing); it's gone again as soon as the tour ends.
            androidx.compose.runtime.DisposableEffect(Unit) { vm.startDemo(); onDispose { vm.endDemo() } }
            CoachTour(accent, style) {
                vm.update(vm.settings.copy(toured = true))
                vm.endDemo()
                if (vm.active == null) sheet = Page.Devices
            }
        }
        sheet?.let { start -> RemoteSheet(vm, accent, start) { sheet = null } }
        if (keys) KeyboardSheet(vm, accent, openSearch = !keysFromTv, startVoice = keysVoice) { keys = false; keysFromTv = false; keysVoice = false }
        if (vm.assistant) AssistantSheet(vm, accent)
        if (unlock && usable) UnlockSheet(vm.license, accent) { unlock = false }
        if (more) MoreSheet(vm, accent, openApps = { pick -> picking = pick; apps = true }) { more = false }
        if (sheet == null) vm.pairPrompt?.let { PairCodeDialog(vm, it, accent) }
    }
}

/** "Vol · Ch" pill: tap (or swipe up) for the volume and channel tray; tap again or swipe down to hide. */
@Composable
fun TrayPill(open: Boolean, accent: Color, onToggle: (Boolean) -> Unit) {
    Row(
        Modifier.height(40.dp).clip(CircleShape).background(if (open) accent.copy(alpha = 0.22f) else M.High)
            .clickable(onClickLabel = if (open) "hide volume and channels" else "show volume and channels", role = Role.Button) { onToggle(!open) }
            .pointerInput(Unit) {
                var total = 0f
                detectVerticalDragGestures(onDragStart = { total = 0f }, onDragEnd = {
                    if (total < -16.dp.toPx()) onToggle(true) else if (total > 16.dp.toPx()) onToggle(false)
                }) { c, dy -> c.consume(); total += dy }
            }
            .semantics { contentDescription = "Volume and channels" }
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        LineIcon(Ico.SPEAKER, if (open) accent else T.Ink, 18.dp)
        Text("Vol · Ch", color = if (open) accent else T.Ink, fontSize = 13.sp, fontWeight = FontWeight.Medium)
        LineIcon(if (open) Ico.DOWN else Ico.UP, T.Dim, 14.dp, stroke = 2.2f)
    }
}

/** Page dots: a pill in the accent colour for the page showing, dots for the others; tap to go. */
@Composable
fun PagePills(n: Int, page: Int, accent: Color, names: List<String>, modifier: Modifier = Modifier, onPick: (Int) -> Unit) {
    // One tap target for the whole group: each tap goes to the next page, and round again.
    Row(
        modifier.height(40.dp).clip(CircleShape)
            .clickable(onClickLabel = "next page") { if (n > 0) onPick((page + 1) % n) }
            .semantics { contentDescription = "Page ${page + 1} of $n: ${names.getOrElse(page) { "" }}" }
            .padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        repeat(n) { i ->
            val sel = i == page
            val w by androidx.compose.animation.core.animateDpAsState(if (sel) 18.dp else 6.dp, label = "pill")
            Box(Modifier.size(w, 6.dp).clip(CircleShape).background(if (sel) accent else T.DotOff))
        }
    }
}

/** Two page dots; tap one, or swipe across them, to change page. */
@Composable
fun PageDots(page: Int, accent: Color, modifier: Modifier = Modifier, onSwipe: (Int) -> Unit, onPick: (Tab) -> Unit) {
    Row(
        modifier.height(40.dp).pointerInput(Unit) {
            var total = 0f
            detectHorizontalDragGestures(onDragStart = { total = 0f }, onDragEnd = {
                if (total < -16.dp.toPx()) onSwipe(1) else if (total > 16.dp.toPx()) onSwipe(-1)
            }) { c, dx -> c.consume(); total += dx }
        }.selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(0.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Tab.entries.forEach { t ->
            val sel = t.ordinal == page
            Box(
                Modifier.height(24.dp).clip(CircleShape).selectable(sel, role = Role.Tab) { onPick(t) }
                    .semantics { contentDescription = t.label }.padding(horizontal = 3.dp),
                contentAlignment = Alignment.Center,
            ) {
                Box(Modifier.size(if (sel) 18.dp else 6.dp, 6.dp).clip(CircleShape).background(if (sel) accent else T.DotOff))
            }
        }
    }
}

/** First letters of the profile name ("K" or "KA"), or a person icon when there's no name. */
fun initials(name: String): String =
    name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.take(2).joinToString("") { it.first().uppercase() }

@Composable
fun Avatar(initial: String, accent: Color, size: Dp, dim: Boolean = false) {
    val fs = with(LocalDensity.current) { (size * 0.42f).toSp() }
    Box(
        Modifier.size(size).clip(CircleShape).background(
            Brush.linearGradient(listOf(mix(accent, 0.75f, Color.White), mix(accent, 0.7f, Color.Black)), Offset.Zero, Offset.Infinite),
            alpha = if (dim) 0.65f else 1f,
        ),
        contentAlignment = Alignment.Center,
    ) {
        if (initial.isEmpty()) LineIcon(Ico.USER, Color.White, size * 0.6f)
        else Text(initial, color = Color.White, fontSize = fs, fontWeight = FontWeight.SemiBold)
    }
}

/** Big page title for the full-screen tabs, with room for round buttons on the right. */
@Composable
fun PageTitle(title: String, trailing: @Composable RowScope.() -> Unit = {}) {
    Row(
        Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(title, color = T.Ink, fontSize = 30.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.5).sp,
            modifier = Modifier.weight(1f).semantics { heading() })
        trailing()
    }
}

/** Round soft-touch icon button for page headers. */
@Composable
fun RoundIcon(ico: Ico, label: String, onClick: () -> Unit) = CircleIcon(ico, label, onClick)

/** Short message that floats above the tab pill. */
@Composable
fun ToastChip(text: String?, modifier: Modifier = Modifier, action: RemoteVM.ToastAction? = null, accent: Color = T.Ink) {
    // Keep the last text (and button) while it fades out (no state write during composition).
    val last = remember { arrayOf<Pair<String, RemoteVM.ToastAction?>>("" to null) }
    if (text != null) last[0] = text to action
    AnimatedVisibility(text != null, modifier, enter = fadeIn() + slideInVertically { it / 2 }, exit = fadeOut()) {
        val (t, act) = last[0]
        Row(
            Modifier.widthIn(max = 360.dp).softFace(CARD, dpUnits = true)
                .padding(start = 20.dp, end = if (act == null) 20.dp else 10.dp, top = if (act == null) 15.dp else 10.dp, bottom = if (act == null) 15.dp else 10.dp)
                .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(t, color = T.Ink, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                textAlign = if (act == null) androidx.compose.ui.text.style.TextAlign.Center else androidx.compose.ui.text.style.TextAlign.Start,
                modifier = Modifier.weight(1f, fill = false))
            if (act != null) {
                Text(act.label, color = accent, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clip(CircleShape).background(M.High).clickable(role = Role.Button) { act.run() }
                        .heightIn(min = 34.dp).padding(horizontal = 14.dp, vertical = 8.dp))
            }
        }
    }
}

/** "Update 0.2.N ready · Install" (or download progress), with a close button. */
@Composable
private fun UpdatePill(u: RemoteVM.Update, accent: Color, onInstall: () -> Unit, onDismiss: () -> Unit) {
    val ready = u as? RemoteVM.Update.Ready
    val text = when (u) {
        is RemoteVM.Update.Ready -> "Update ${u.info.name} ready · Install"
        is RemoteVM.Update.Downloading -> "Downloading update ${(u.progress * 100).toInt()}%"
        else -> ""
    }
    Row(
        Modifier.fillMaxHeight().clip(CircleShape).background(Color(0xFF2A2A2B))
            .then(if (ready != null) Modifier.clickable(onClickLabel = "install update", onClick = onInstall) else Modifier)
            .padding(start = 14.dp, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.size(7.dp).background(accent, CircleShape))
        Text(text, color = T.Ink, fontSize = 13.sp, fontWeight = FontWeight.Medium, maxLines = 1,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
        if (ready != null) Box(
            Modifier.size(28.dp).clip(CircleShape)
                .clickable(onClickLabel = "dismiss", onClick = onDismiss).semantics { contentDescription = "Dismiss update" },
            contentAlignment = Alignment.Center,
        ) { LineIcon(Ico.CLOSE, T.Dim, 14.dp) } else Box(Modifier.size(10.dp))
    }
}

/** At the top while a troubleshooting log records: tap to stop it and share the file. */
@Composable
private fun LogPill(onStop: () -> Unit) {
    Row(
        Modifier.fillMaxHeight().clip(CircleShape).background(Color(0xFF2A2A2B))
            .clickable(onClickLabel = "stop recording and share the log", onClick = onStop)
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        RecDot()
        Text("Recording log · Stop", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Medium, maxLines = 1)
    }
}
