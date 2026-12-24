package com.krishna.miniremote

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.krishna.miniremote.net.Discovery
import com.krishna.miniremote.net.HostValidator
import com.krishna.miniremote.net.RemoteAdapter
import com.krishna.miniremote.net.TvApp
import com.krishna.miniremote.net.NowOn
import com.krishna.miniremote.net.NotInstalled
import com.krishna.miniremote.net.LaunchFailed
import com.krishna.miniremote.net.Unsupported
import com.krishna.miniremote.net.UserFacing
import com.krishna.miniremote.net.adapterFor
import com.krishna.miniremote.net.isCertChanged
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.withContext

class RemoteVM(app: Application) : AndroidViewModel(app) {
    private val store = Store(app)
    val feel = FeelEngine(app)
    init { Trace.init(app) }
    /** What's been bought (Play build only; the GitHub build has everything open). */
    val unlocks = Unlocks(app, viewModelScope) { from, to -> unlocked(from, to) }

    /** Bought more: Quick access moves to the home page, since that's what it was for. Refunded: back to the free settings. */
    private fun unlocked(from: Int, to: Int) {
        val home = Paid.HOME_APPS.level
        update(if (home in (from + 1)..to) settings.copy(appsIn = "home") else settings)
        if (to > from) { feel.fire(Feel.SUCCESS); say("${Tier.of(to)?.label ?: "Everything"} unlocked. Thank you!") }
    }

    var settings by mutableStateOf(unlocks.allowed(store.loadSettings())); private set
    var devices by mutableStateOf(store.loadDevices()); private set
    var activeId by mutableStateOf(store.activeId()); private set
    var link by mutableStateOf(Link.IDLE); private set
    var toast by mutableStateOf<String?>(null); private set
    /** The key behind the current toast, so the well can show its icon above the name. */
    var toastKey by mutableStateOf<RemoteKey?>(null); private set
    /** A button on the toast (e.g. Re-pair), when there's one thing to do about the message. */
    var toastAction by mutableStateOf<ToastAction?>(null); private set

    /** A button on a toast: a short label and what it does. */
    class ToastAction(val label: String, val run: () -> Unit)
    var scanning by mutableStateOf(false); private set
    /** TVs found by the last scan that aren't saved yet. */
    var found by mutableStateOf<List<Device>>(emptyList()); private set
    /** Why the last connection attempt failed, worded for the user. */
    var lastError by mutableStateOf<String?>(null); private set
    /** Bumps every time a command goes out; the transmit light in the TV pill flashes on it. */
    private var txN by mutableIntStateOf(0)
    /** When this app last sent something to the TV (to tell its text boxes from the physical remote's). */
    private var lastTxAt = 0L
    var txCount: Int
        get() = txN
        private set(v) { txN = v; lastTxAt = System.currentTimeMillis() }
    /** Mute is a toggle on every TV we support, so we track it locally to colour the button. */
    var muted by mutableStateOf(false); private set
    /** Play / pause is a toggle too: tracked locally so the key shows one icon at a time. */
    var playing by mutableStateOf(false); private set
    /** The TV's own volume, when it tells us (Android TV, LG, most Samsung). Null = unknown. */
    var tvVolume by mutableStateOf<com.krishna.miniremote.net.TvVolume?>(null); private set
    /**
     * Whether the connected TV is on: true / false when it says so (LG, Android TV, Roku, newer
     * Samsung), null when it can't tell. Many TVs stay connected in standby, so the power key
     * reads this to turn the TV on instead of asking to turn it off.
     */
    var tvOn by mutableStateOf<Boolean?>(null); private set
    private var volJob: Job? = null
    /** Non-null while an Android / Google TV is showing a pairing code and we're waiting for it. */
    var pairPrompt by mutableStateOf<PairPrompt?>(null); private set
    private var codeAnswer: CompletableDeferred<String?>? = null

    val active: Device? get() = devices.firstOrNull { it.id == activeId }
    val localSeen: Boolean get() = store.localSeen()

    private var adapter: RemoteAdapter? = null
    private var connectJob: Job? = null
    private var toastJob: Job? = null
    private val queue = Channel<RemoteKey>(64, BufferOverflow.DROP_OLDEST)
    /** Live typing, in order: text to type, or "\b" for one backspace. */
    private val textOps = Channel<String>(Channel.UNLIMITED)
    private var typeWarned = false
    private var autoJob: Job? = null

    /** What the TV shows (Roku and LG can tell), and whether the dial is in Watch mode. */
    var nowOn by mutableStateOf<NowOn?>(null); private set
    /** The user's own choice; cleared whenever the TV moves between live TV and apps. */
    private var watchChoice by mutableStateOf<Boolean?>(null)
    val watching: Boolean get() = watchChoice ?: (nowOn?.live == true || boxMode)
    private var nowJob: Job? = null
    private var nowFor: String? = null

    fun setWatching(on: Boolean) { watchChoice = on; feel.fire(Feel.DETENT); say(if (on) "Watch: dial = volume & channels" else "Navigate: dial moves around") }

    /** Polls what's on screen every few seconds while Home is showing ([on]). Stops if the TV can't tell. */
    fun followNowOn(on: Boolean) {
        nowJob?.cancel(); nowJob = null
        if (!on) return
        nowJob = viewModelScope.launch {
            while (true) {
                val a = adapter
                if (a != null && link == Link.READY) {
                    try {
                        val n = a.nowOn()
                        if (n.live != nowOn?.live) watchChoice = null
                        nowOn = n
                    } catch (e: Unsupported) { nowOn = null; return@launch
                    } catch (e: CancellationException) { if (e !is TimeoutCancellationException) throw e
                    } catch (e: Exception) { /* try again next round */ }
                }
                delay(3500)
            }
        }
    }

    /* Channels tab state. Declared before init, which may connect (and reset tvApps). */
    var shortcuts by mutableStateOf(store.loadShortcuts()); private set
    /** Apps the connected TV reported, and which TV they belong to. */
    var tvApps by mutableStateOf<List<TvApp>>(emptyList()); private set
    var appsLoading by mutableStateOf(false); private set
    private var appsFor: String? = null

    /* ------------------------------------------------------------ updates */

    sealed interface Update {
        data object Idle : Update
        data object Checking : Update
        data object UpToDate : Update
        data class Downloading(val info: Updater.Info, val progress: Float) : Update
        data class Ready(val info: Updater.Info, val apk: java.io.File) : Update
        data class Failed(val message: String) : Update
    }
    var update by mutableStateOf<Update>(Update.Idle); private set
    private var updateJob: Job? = null

    /** Looks for a newer build and downloads it. [manual] = the user asked (so "up to date" is shown). */
    private var lastCheck = 0L
    /** Set when the "update ready" notification was tapped before the download finished. */
    private var installWhenReady = false

    /** Checks again when the app comes back, at most every 30 minutes (auto updates only). */
    fun maybeCheckForUpdate() {
        val u = update
        if (!settings.autoUpdate || u is Update.Ready || u is Update.Downloading) return
        if (System.currentTimeMillis() - lastCheck > 30 * 60_000L) checkForUpdate()
    }

    /** The update notification was tapped: install now, or as soon as the download is done. */
    fun installFromNotification() { if (update is Update.Ready) installUpdate() else { installWhenReady = true; checkForUpdate() } }

    fun checkForUpdate(manual: Boolean = false) {
        // The Play Store build never updates itself: Play does that.
        if (!BuildConfig.SELF_UPDATE || shot || updateJob?.isActive == true) return
        val ctx = getApplication<Application>()
        lastCheck = System.currentTimeMillis()
        updateJob = viewModelScope.launch {
            update = Update.Checking
            update = runCatching<Update> {
                val info = Updater.check(ctx) ?: return@runCatching Update.UpToDate
                update = Update.Downloading(info, 0f)
                var last = 0f
                val apk = Updater.download(ctx, info) { p ->
                    // Only repaint every 2% so the download doesn't flood the UI thread.
                    if (p - last >= 0.02f || p >= 1f) { last = p; update = Update.Downloading(info, p) }
                }
                withContext(kotlinx.coroutines.Dispatchers.IO) { Updater.verify(ctx, apk, info) }
                Updater.notify(ctx, "Update ${info.name} is ready", "Tap to install the new Mini Remote.",
                    android.content.Intent(ctx, MainActivity::class.java).putExtra(Updater.EXTRA_INSTALL, true)
                        .addFlags(android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP))
                Update.Ready(info, apk)
            }.getOrElse { e ->
                if (e is kotlinx.coroutines.CancellationException) throw e
                if (manual) Update.Failed(e.message ?: "Couldn't check for updates") else Update.Idle
            }
            if (!manual && (update == Update.UpToDate || update is Update.Failed)) update = Update.Idle
            if (installWhenReady && update is Update.Ready) { installWhenReady = false; installUpdate() }
        }
    }

    /** Starts Android's installer, or first sends the user to allow installs from this app. */
    fun installUpdate() {
        val r = update as? Update.Ready ?: return
        val ctx = getApplication<Application>()
        runCatching {
            if (!Updater.canInstall(ctx)) { Updater.openInstallPermission(ctx); say("Allow installs, then tap Install again") }
            else Updater.install(ctx, r.apk)
        }.onFailure { say("Couldn't open the installer") }
    }

    fun dismissUpdate() { if (update !is Update.Downloading) update = Update.Idle }

    /**
     * Help & feedback: an email to [SUPPORT_EMAIL] when one is set, otherwise a new issue on the
     * app's GitHub page, with the subject and a few details (app version, phone, TV type) filled in.
     */
    fun contact(kind: String) {
        val ctx = getApplication<Application>()
        val version = runCatching { ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName }.getOrNull() ?: "dev"
        val details = "\n\n---\nMini Remote $version · Android ${android.os.Build.VERSION.RELEASE} · ${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}" +
            (active?.let { " · TV: ${it.brand.label}" } ?: "")
        val body = when (kind) {
            "Bug report" -> "What happened:\n\nWhat you expected:\n\nSteps to see it again:\n"
            "Feature request" -> "What you'd like:\n\nWhy it would help:\n"
            else -> ""
        } + details
        val enc = { s: String -> java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20") }
        val uri = if (SUPPORT_EMAIL.isNotBlank()) "mailto:$SUPPORT_EMAIL?subject=${enc("Mini Remote: $kind")}&body=${enc(body)}"
            else "$SUPPORT_ISSUES?title=${enc("$kind: ")}&body=${enc(body)}"
        runCatching {
            ctx.startActivity(android.content.Intent(if (uri.startsWith("mailto:")) android.content.Intent.ACTION_SENDTO else android.content.Intent.ACTION_VIEW,
                android.net.Uri.parse(uri)).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
        }.onFailure { say("No email or browser app to send it with") }
    }

    /** Opens the full privacy policy in the browser. */
    fun openPrivacyPolicy() {
        runCatching {
            getApplication<Application>().startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(PRIVACY_URL))
                .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
        }.onFailure { say("No browser app to open it with") }
    }

    /** Settings › Troubleshooting log: starts a recording, headed by this phone's setup. */
    fun startLog() {
        val s = settings
        val tvs = devices.joinToString("\n") { d ->
            "  ${if (d.id == activeId) "*" else "-"} ${d.brand.label} \"${d.name}\"${d.tvName?.let { " (TV calls itself \"$it\")" } ?: ""} at ${d.host} · " +
                "paired: ${d.token != null || d.pin != null}, wake address saved: ${d.mac != null}, Bluetooth: ${d.bt != null}"
        }.ifEmpty { "  (none saved)" }
        Trace.start(getApplication(), "Phone Wi-Fi: ${Discovery.localPrefix() ?: "not on Wi-Fi"} · link: $link\n" +
            "Settings: control ${s.controlStyle}, theme ${s.theme}, auto keyboard ${s.autoKeyboard}, volume keys ${s.volumeKeys}, notification remote ${s.notifRemote}\n" +
            "TVs (* = current):\n$tvs")
        say("Recording. Do what went wrong, then stop it at the top of the screen.")
    }

    /** Stops the recording and opens the share sheet with the file. */
    fun stopLogAndShare() {
        val ctx = getApplication<Application>()
        viewModelScope.launch {
            val f = withContext(kotlinx.coroutines.Dispatchers.IO) { Trace.finish(ctx) } ?: return@launch say("The log is empty")
            runCatching {
                val uri = androidx.core.content.FileProvider.getUriForFile(ctx, "${ctx.packageName}.updates", f)
                val send = android.content.Intent(android.content.Intent.ACTION_SEND)
                    .setType("text/plain")
                    .putExtra(android.content.Intent.EXTRA_STREAM, uri)
                    .putExtra(android.content.Intent.EXTRA_SUBJECT, "Mini Remote troubleshooting log")
                    .putExtra(android.content.Intent.EXTRA_TEXT, "What went wrong:\n")
                    .apply { if (SUPPORT_EMAIL.isNotBlank()) putExtra(android.content.Intent.EXTRA_EMAIL, arrayOf(SUPPORT_EMAIL)) }
                    .apply { clipData = android.content.ClipData.newRawUri(f.name, uri) }
                    .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                ctx.startActivity(android.content.Intent.createChooser(send, "Send the log")
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION))
            }.onFailure { say("Couldn't open the share sheet") }
        }
    }

    fun discardLog() { Trace.discard(getApplication()); say("Log deleted") }

    init {
        if (settings.autoUpdate) checkForUpdate()
        applyFeel(settings)
        viewModelScope.launch {
            for (k in queue) {
                val a = adapter
                if (link != Link.READY || a == null) {
                    // No Wi-Fi link: a TV paired over Bluetooth still gets the key.
                    if (btReady && runCatching { bt?.send(k) == true }.getOrDefault(false)) { txCount++; Trace.log("key", "${k.name} over Bluetooth") }
                    else Trace.log("key", "${k.name} dropped: not connected (${link})")
                    continue
                }
                Trace.log("key", k.name)
                try { a.send(k); txCount++ } catch (e: TimeoutCancellationException) {
                    Trace.log("key", "${k.name}: no answer from the TV")
                    feel.fire(Feel.ERROR); say("The TV didn't answer")
                } catch (e: CancellationException) { throw e } catch (e: Exception) {
                    Trace.error("key", "${k.name} failed", e)
                    if (e is Unsupported || e is com.krishna.miniremote.net.Blocked) { feel.fire(Feel.ERROR); say(e.message ?: "Not supported") }
                    else active?.let { d ->
                        // The socket died under us: reconnect quietly, then send this key again.
                        adapter = null; redials = 0
                        connect(d, quiet = true)
                        val ok = withTimeoutOrNull(12_000) { while (link != Link.READY) delay(100); true }
                        val b = adapter
                        if (ok == true && b != null) runCatching { b.send(k); txCount++ }
                        else { feel.fire(Feel.ERROR); say("Lost connection") }
                    }
                }
            }
        }
        viewModelScope.launch {
            for (op in textOps) {
                val a = adapter
                if (link != Link.READY || a == null) { Trace.log("text", "dropped: not connected"); continue }
                try {
                    Trace.log("text", when { op.startsWith("\u0001") -> "set box (${op.length - 1} chars)"; op == "\b" -> "backspace"; op == "\u0002" -> "submit"; op.startsWith("\u0003") -> "clear box"; else -> "type ${op.length} chars" })
                    when {
                        op.startsWith("\u0001") -> a.setText(op.substring(1))
                        op == "\b" -> a.backspace()
                        op == "\u0002" -> a.submit()
                        op.startsWith("\u0003") -> a.clearBox(op.substring(1).toIntOrNull() ?: 0)
                        else -> a.typeText(op)
                    }
                    txCount++
                    typeWarned = false // the next failure gets its own message
                } catch (e: CancellationException) { throw e } catch (e: Exception) {
                    Trace.error("text", "Typing failed", e)
                    if (!typeWarned) { typeWarned = true; say(if (e is UserFacing) e.message ?: "Couldn't type" else "Couldn't type") }
                }
            }
        }
    }

    /** Runs the search: Roku searches for [text]; other TVs press Enter in their box (after the typing). */
    fun submitSearch(text: String) {
        if (active == null) { say("Choose a TV first"); return }
        if (active?.brand == Brand.ROKU) { search(text); return }
        textOps.trySend("\u0002")
    }

    /** Clears the TV's box: all of it, not only what was typed from here. */
    fun clearTvBox(typed: Int) {
        if (active == null) return
        textOps.trySend("\u0003$typed")
    }

    /** Mirrors an edit of the search box on the TV: deletes what changed, types what's new. */
    fun liveType(old: String, new: String) {
        userAt = System.currentTimeMillis(); menuUsed()
        if (active == null) { say("Choose a TV first"); return }
        // Android TV takes the whole box at once (any characters, no key-by-key typing).
        if (adapter?.replacesText == true) { textOps.trySend("\u0001" + new); return }
        var common = 0
        while (common < old.length && common < new.length && old[common] == new[common]) common++
        repeat(old.length - common) { textOps.trySend("\b") }
        if (new.length > common) textOps.trySend(new.substring(common))
    }

    /** Whether a saved TV has its pairing done, so connecting needs nothing from the user. */
    private fun paired(d: Device) = when (d.brand) {
        Brand.ROKU -> true
        Brand.SAMSUNG -> d.token != null || d.pin != null
        Brand.LG -> d.token != null
        Brand.ANDROID_TV -> d.pin != null
    }

    /** Quick check that the TV answers on its remote port (no pairing, nothing sent). */
    private suspend fun reachable(d: Device): Boolean = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
        if (!HostValidator.isPrivateIPv4(d.host)) return@withContext false
        // LG: paired over TLS uses 3001 only; otherwise either port (older webOS has only 3000).
        val ports = when (d.brand) { Brand.ROKU -> listOf(8060); Brand.SAMSUNG -> listOf(8002); Brand.LG -> if (d.pin != null) listOf(3001) else listOf(3001, 3000); Brand.ANDROID_TV -> listOf(6466) }
        ports.any { port -> runCatching { java.net.Socket().use { it.connect(java.net.InetSocketAddress(d.host, port), 800); true } }.getOrDefault(false) }
    }

    /**
     * Connects by itself to a paired TV that's on the same Wi-Fi: the last one used first, then
     * the others. Runs on launch and when the app comes back. Never starts a new pairing.
     */
    fun autoConnect() {
        if (link == Link.READY || link == Link.CONNECTING || autoJob?.isActive == true) return
        val list = (listOfNotNull(active) + devices.filter { it.id != activeId }).filter(::paired)
        if (list.isEmpty()) { active?.let { if (link == Link.IDLE) connect(it, quiet = false, byUser = false) }; return }
        autoJob = viewModelScope.launch {
            for (d in list) {
                if (reachable(d)) {
                    if (link == Link.READY || link == Link.CONNECTING) return@launch
                    if (d.id != activeId) { activeId = d.id; store.saveActive(d.id) }
                    connect(d, quiet = false, byUser = false)
                    return@launch
                }
            }
            // None answered: try the chosen one anyway (it may have moved), so its status shows. No toast.
            active?.let { if (link == Link.IDLE || link == Link.ERROR) connect(it, quiet = false, byUser = false) }
        }
    }

    fun press(key: RemoteKey, quiet: Boolean = false) {
        if (demo) { feel.fire(Feel.PRESS); if (key == RemoteKey.MUTE) muted = !muted; if (key == RemoteKey.PLAY_PAUSE) playing = !playing; nudgeVolume(key); if (!quiet) say(key.word, key); return }
        if (active == null) { feel.fire(Feel.ERROR); say("Choose a TV first"); return }
        if (link != Link.READY && !btReady) notices.keyPressed()
        if (link == Link.ERROR) active?.let { connect(it, quiet = false, byUser = false) }
        if (link != Link.READY) active?.bt?.let { a -> bt?.connect(a) }
        feel.fire(if (key == RemoteKey.POWER) Feel.HEAVY else Feel.PRESS)
        if (key == RemoteKey.MUTE) muted = !muted
        if (key == RemoteKey.PLAY_PAUSE) playing = !playing
        if (key == RemoteKey.VOL_UP) muted = false
        nudgeVolume(key)
        if (!quiet) say(if (key == RemoteKey.PLAY_PAUSE) (if (playing) "Play" else "Pause") else key.word, key)
        // Android TV players hold a rewind / fast-forward in a seek preview until it's confirmed
        // (they ignore Play / Pause meanwhile). Within 10 s of seeking, Play / Pause sends OK,
        // which confirms the new position and plays from it.
        userAt = System.currentTimeMillis()
        watchMenu(key)
        val now = System.currentTimeMillis()
        if (key == RemoteKey.REWIND || key == RemoteKey.FAST_FORWARD) seekAt = now
        if (key == RemoteKey.PLAY_PAUSE && active?.brand == Brand.ANDROID_TV && now - seekAt < 10_000) {
            seekAt = 0L; playing = true; queue.trySend(RemoteKey.OK); return
        }
        queue.trySend(key)
    }

    private var seekAt = 0L
    /** When the user last pressed, turned or typed anything here (not background traffic like volume checks). */
    @Volatile private var userAt = 0L

    /** Keys that open a menu or panel over what's on the TV (settings, quick settings, inputs…). */
    private val menuKeys = setOf(RemoteKey.SETTINGS, RemoteKey.INPUT, RemoteKey.MENU, RemoteKey.INFO, RemoteKey.GUIDE,
        RemoteKey.CH_LIST, RemoteKey.SUBTITLES, RemoteKey.AUDIO)
    /** Keys that leave a menu by themselves. */
    private val menuExits = setOf(RemoteKey.BACK, RemoteKey.HOME, RemoteKey.POWER)
    private val menuIdle = 10_000L
    /** A menu opened from here is up, and when it closes unless used again. */
    @Volatile private var menuUntil = 0L
    private var menuBehind: String? = null
    private var menuJob: Job? = null

    /**
     * Idle TV menus close themselves. Opening one (Settings, Input, Menu, Info, Guide, Channels,
     * Subtitles, Audio) starts a 10 s clock; anything you do here while it's up (a key, the dial
     * or trackpad, typing, voice) starts it again. When it runs out, Back is pressed once.
     * Back, Home or Power end it; so does the screen behind changing (an input or app was picked
     * and the menu went with it). One watcher checks four times a second, so it's on time.
     */
    private fun watchMenu(key: RemoteKey) {
        val now = System.currentTimeMillis()
        when {
            !settings.autoClose || key in menuExits -> { menuUntil = 0L; menuJob?.cancel(); menuJob = null }
            key in menuKeys -> {
                menuBehind = nowOn?.name
                menuUntil = now + menuIdle
                if (menuJob?.isActive != true) menuJob = viewModelScope.launch {
                    while (menuUntil != 0L) {
                        delay(250)
                        val behind = menuBehind
                        val shown = nowOn?.name
                        if (behind != null && shown != null && shown != behind) { menuUntil = 0L; break }
                        if (menuUntil != 0L && System.currentTimeMillis() >= menuUntil) {
                            menuUntil = 0L
                            if (link == Link.READY) { queue.trySend(RemoteKey.BACK); say("Closed the TV's menu (unused for 10 s)") }
                        }
                    }
                }
            }
            menuUntil != 0L -> menuUntil = now + menuIdle // used: keep it open
        }
    }

    /** Dial turns, trackpad moves and typing keep an open menu alive too. */
    private fun menuUsed() { if (menuUntil != 0L) menuUntil = System.currentTimeMillis() + menuIdle }

    fun scrubTick(key: RemoteKey) {
        userAt = System.currentTimeMillis(); menuUsed(); feel.fire(Feel.TICK); nudgeVolume(key); if (!demo) queue.trySend(key) }

    /** The guided tour's pretend TV: shows the remote as it is when connected; nothing is sent or saved. */
    var demo by mutableStateOf(false); private set

    fun startDemo() {
        if (demo) return
        autoJob?.cancel()
        disconnect()
        demo = true
        devices = listOf(Device("demo", "Demo TV", "192.168.1.20", Brand.ANDROID_TV))
        activeId = "demo"
        link = Link.READY
        tvOn = true
        tvVolume = com.krishna.miniremote.net.TvVolume(24, 100, false)
        nowOn = NowOn("Netflix", false, 1_204_000, 2_710_000)
    }

    /** A screenshot run (debug builds over adb only, see MainActivity): nothing is saved or sent. */
    var shot = false; private set

    /** Screenshot runs: two pretend TVs, apps, inputs and what's playing, as on the iOS run. */
    fun screenshotDemo(trackpad: Boolean, live: Boolean, store: Boolean = false, light: Boolean = false) {
        shot = true
        updateJob?.cancel(); update = Update.Idle
        startDemo()
        devices = listOf(
            Device("demo", "Living Room TV", "192.168.1.20", Brand.ANDROID_TV),
            Device("demo2", "Bedroom Roku", "192.168.1.31", Brand.ROKU),
        )
        settings = settings.copy(controlStyle = if (trackpad) "trackpad" else "dial", onboarded = true, toured = true, layout = "strip")
        nowOn = if (live) NowOn("Live TV", true) else NowOn("Netflix", false, 1_204_000, 2_710_000)
        inputs = listOf(
            com.krishna.miniremote.net.TvInput("h1", "HDMI 1 · PlayStation"),
            com.krishna.miniremote.net.TvInput("h2", "HDMI 2"),
            com.krishna.miniremote.net.TvInput("tv", "Antenna"),
        )
        shortcuts = listOf("netflix" to "Netflix", "youtube" to "YouTube", "prime" to "Prime Video", "hotstar" to "JioHotstar",
            "disney" to "Disney+", "sonyliv" to "SonyLIV", "zee5" to "ZEE5", "spotify" to "Spotify",
            "plex" to "Plex", "hulu" to "Hulu", "peacock" to "Peacock").map { (k, n) -> Shortcut("s-$k", ShortcutKind.APP, n, k, pinned = true) }
            // Among the first eight, so the page of apps shows the TV's own app list tile too.
            .toMutableList().apply { add(6, Shortcut("s-apps", ShortcutKind.APP, "Apps", "demo.apps", Brand.LG, pinned = true)) }
        tvApps = listOf(
            TvApp("com.netflix.ninja", "Netflix"), TvApp("com.google.android.youtube.tv", "YouTube"),
            TvApp("com.amazon.amazonvideo.livingroom", "Prime Video"), TvApp("com.disney.disneyplus", "Disney+"),
            TvApp("com.spotify.tv.android", "Spotify"), TvApp("com.plexapp.android", "Plex"),
        )
        if (store) storeDemo()
        if (light) settings = settings.copy(theme = "light")
    }

    /** Play Store screenshots: made-up apps, since Play doesn't allow other companies' logos there. */
    private fun storeDemo() {
        devices = listOf(
            Device("demo", "Living Room TV", "192.168.1.20", Brand.ANDROID_TV),
            Device("demo2", "Bedroom TV", "192.168.1.31", Brand.SAMSUNG),
            Device("demo3", "Kitchen TV", "192.168.1.32", Brand.ROKU),
            Device("demo4", "Study TV", "192.168.1.33", Brand.LG),
        )
        settings = settings.copy(logos = false)
        if (nowOn?.live != true) nowOn = NowOn("Movie night", false, 1_204_000, 2_710_000)
        inputs = listOf(
            com.krishna.miniremote.net.TvInput("h1", "HDMI 1 · Console"),
            com.krishna.miniremote.net.TvInput("h2", "HDMI 2"),
            com.krishna.miniremote.net.TvInput("tv", "Antenna"),
        )
        val names = listOf("Movies", "Series", "Music", "Sports", "News", "Kids", "Cooking", "Travel",
            "Photos", "Games", "Podcasts", "Fitness", "Weather", "Radio", "Nature", "Comedy")
        tvApps = names.map { TvApp("demo.${it.lowercase()}", it) }
        shortcuts = names.take(8).map { Shortcut("s-$it", ShortcutKind.APP, it, "demo.${it.lowercase()}", Brand.ANDROID_TV, pinned = true) }
    }

    /** Back to the real app: your saved TVs (none if you have none yet), connecting as usual. */
    fun endDemo() {
        if (!demo || shot) return
        demo = false
        link = Link.IDLE; tvVolume = null; nowOn = null; muted = false; playing = false
        devices = store.loadDevices(); activeId = store.activeId()
        autoConnect()
    }

    /** Moves the shown volume right away, then asks the TV for the real value a moment later. */
    private fun nudgeVolume(key: RemoteKey) {
        if (key != RemoteKey.VOL_UP && key != RemoteKey.VOL_DOWN && key != RemoteKey.MUTE) return
        tvVolume?.let { v ->
            tvVolume = when (key) {
                RemoteKey.VOL_UP -> v.copy(level = (v.level + 1).coerceAtMost(v.max), muted = false)
                RemoteKey.VOL_DOWN -> v.copy(level = (v.level - 1).coerceAtLeast(0))
                else -> v.copy(muted = !v.muted)
            }
        }
        refreshVolume(700)
    }

    private fun refreshVolume(after: Long) {
        volJob?.cancel()
        volJob = viewModelScope.launch {
            delay(after)
            val a = adapter ?: return@launch
            val v = try { a.readVolume() } catch (e: CancellationException) { throw e } catch (e: Exception) { null } ?: return@launch
            tvVolume = v; muted = v.muted
        }
    }

    fun say(t: String, key: RemoteKey? = null, action: ToastAction? = null) {
        if (key == null) Trace.log("toast", t)
        toast = t
        toastKey = key
        toastAction = action
        toastJob?.cancel()
        // Longer messages stay up longer so they can be read; one with a button stays a few seconds more.
        toastJob = viewModelScope.launch {
            delay(if (key != null) 1100L else (if (action != null) 6000L else 2200L) + 60L * t.length.coerceAtMost(90))
            toast = null; toastKey = null; toastAction = null
        }
    }

    private var redials = 0

    /** The link broke by itself: reconnect quietly (a few tries, waiting longer each time). */
    private fun dropped(d: Device, a: com.krishna.miniremote.net.RemoteAdapter) {
        viewModelScope.launch {
            if (adapter !== a || activeId != d.id) return@launch
            Trace.log("link", "Connection to ${d.brand.label} at ${d.host} dropped (redial ${redials + 1})")
            adapter = null
            if (redials >= 4) { link = Link.ERROR; say("Lost connection to ${d.name}"); return@launch }
            delay(listOf(300L, 1500L, 4000L, 8000L)[redials])
            redials++
            if (activeId == d.id && adapter == null) connect(d, quiet = true)
        }
    }

    /** Whether a failed connection gets a message (see [ConnectNotices]). */
    private val notices = ConnectNotices()

    fun connect(d: Device) = connect(d, quiet = false)

    /** What the connecting screen says while it works (e.g. looking for a TV that moved). */
    var connectNote by mutableStateOf<String?>(null); private set

    /** A failure that may mean the TV is now at another address (not a refusal or a changed TV). */
    private fun mayHaveMoved(e: Exception) = e !is UserFacing && !e.isCertChanged()

    /** Opens a link to [d] at its saved address, wired to the view model. */
    private suspend fun open(d: Device): com.krishna.miniremote.net.RemoteAdapter {
        val a = adapterFor(d,
            onToken = { tok -> updateDevice(d.id) { it.copy(token = tok) } },
            onPin = { pin -> updateDevice(d.id) { it.copy(pin = pin) } },
            askCode = { err -> askCode(d.name, err) },
        )
        tvVolume = null
        tvOn = null
        a.onVolume = { v -> viewModelScope.launch { tvVolume = v; muted = v.muted } }
        a.onPower = { on -> viewModelScope.launch { if (activeId == d.id) tvOn = on } }
        a.onDropped = { dropped(d, a) }
        // A text box got focus on the TV. If the phone is what's driving it (something sent
        // from here in the last 20 s), type from the phone; if the physical remote is,
        // leave the TV's own keyboard alone.
        a.onKeyboard = { viewModelScope.launch {
            if (settings.autoKeyboard && System.currentTimeMillis() - lastTxAt < 20_000) keyboardAsk++
        } }
        try { a.connect() } catch (e: Throwable) { runCatching { a.close() }; throw e }
        return a
    }

    /** Whether [found] looks like the saved TV [d] (same brand and the same, non-generic name). */
    private fun sameTv(d: Device, found: Device) = found.brand == d.brand && !Discovery.generic(found.name) &&
        (found.name.equals(d.name, ignoreCase = true) || found.name.equals(d.tvName ?: "", ignoreCase = true))

    /**
     * The TV didn't answer at its saved address. Home routers hand out new addresses, so look for
     * it on the Wi-Fi (like the Google TV app does) and, if it's there, connect at its new address
     * with the pairing kept: no code, no second entry in the list. A paired TV proves it's the same
     * one with its certificate; an unpaired one must have the same name.
     */
    private suspend fun relocate(d: Device): Pair<Device, com.krishna.miniremote.net.RemoteAdapter>? {
        if (Discovery.localPrefix() == null) return null
        connectNote = "Looking for ${d.name} on your Wi-Fi…"
        try {
            val taken = devices.filter { it.id != d.id }.map { it.host }.toSet()
            val near = runCatching { Discovery.scan() }.getOrDefault(emptyList())
                .filter { it.brand == d.brand && it.host != d.host && it.host !in taken }
            Trace.log("link", "Looking for ${d.name} on the Wi-Fi: ${near.size} ${d.brand.label} TV(s) at other addresses ${near.map { it.host }}")
            val named = near.filter { sameTv(d, it) }
            val others = if (d.pin != null) near.filter { !sameTv(d, it) } else emptyList()
            for (c in (named + others).take(3)) {
                val m = d.copy(host = c.host)
                connectNote = "Found ${d.name} at a new address. Connecting…"
                val a = try { open(m) } catch (e: CancellationException) {
                    if (e !is TimeoutCancellationException) throw e; continue
                } catch (e: Exception) { Trace.error("link", "Not it at ${c.host}", e); continue }
                Trace.log("link", "Found ${d.name} at its new address ${c.host}")
                updateDevice(d.id) { it.copy(host = c.host, tvName = it.tvName ?: c.name.takeUnless(Discovery::generic)) }
                return m to a
            }
            return null
        } finally { connectNote = null }
    }

    /**
     * [quiet]: a redial, tried a few times before giving up. [byUser]: someone asked for this TV and
     * is waiting for the answer; otherwise a failure only shows on the remote, not as a message.
     */
    private fun connect(d0: Device, quiet: Boolean, byUser: Boolean = !quiet) {
        // Always the saved copy: a reconnect must carry the pin and token saved since (or the TV asks to pair again).
        val d = devices.firstOrNull { it.id == d0.id } ?: d0
        if (d.id != appsFor) { tvApps = emptyList(); appsFor = null }
        if (d.id != nowFor) { nowOn = null; watchChoice = null; nowFor = d.id }
        connectJob?.cancel()
        adapter?.close(); adapter = null
        link = Link.CONNECTING
        lastError = null
        connectNote = null
        val started = System.currentTimeMillis()
        Trace.log("link", "Connecting to ${d.brand.label} \"${d.name}\" at ${d.host}${if (quiet) " (quietly)" else ""} · paired: ${d.token != null || d.pin != null}")
        connectJob = viewModelScope.launch {
            fun finish(a: com.krishna.miniremote.net.RemoteAdapter, d: Device) {
                Trace.log("link", "Connected to ${d.host} in ${System.currentTimeMillis() - started} ms")
                adapter = a
                refreshVolume(0)
                link = Link.READY
                notices.connected()
                viewModelScope.launch { runCatching { a.isOn() }.getOrNull()?.let { on -> if (adapter === a) tvOn = on } }
                fetchName(d) // a saved TV still called "Google TV" / "LG TV" gets its own name
                redials = 0
                // Remember the TV's network address so it can be woken later.
                if (d.mac == null) viewModelScope.launch { runCatching { a.macAddress() }.getOrNull()?.let { m -> updateDevice(d.id) { it.copy(mac = m) } } }
                if (!quiet) feel.fire(Feel.SUCCESS)
            }
            /** A quick refusal shouldn't flash: the connecting state stays up for a moment. */
            suspend fun settle() { val shown = System.currentTimeMillis() - started; if (shown < 900) delay(900 - shown) }
            fun failed(msg: String, needsUser: Boolean = false, action: ToastAction? = null) {
                lastError = msg
                if (action == null && waking(d)) return // Turn on has its own messages
                val show = notices.shouldShow(d.id, msg, byUser, needsUser, android.os.SystemClock.elapsedRealtime())
                if (show) { say(msg, action = action); feel.fire(Feel.ERROR) } else Trace.log("link", "Not shown: $msg")
            }
            try {
                finish(open(d), d)
            } catch (e: CancellationException) {
                // A timeout inside connect is a failure to show, not this job being cancelled.
                if (e !is TimeoutCancellationException) throw e
                Trace.log("link", "${d.host} didn't answer in time (${System.currentTimeMillis() - started} ms)")
                // A paired TV that doesn't answer in time may have moved; one being paired is waiting for Allow.
                if (paired(d)) relocate(d)?.let { (m, a) -> finish(a, m); return@launch }
                link = Link.ERROR
                // LG and Samsung wait for Yes / Allow on the TV, so a timeout there is usually that.
                failed(if (d.brand == Brand.LG || d.brand == Brand.SAMSUNG) "No answer from ${d.name}. If the TV asks, choose ${if (d.brand == Brand.LG) "Yes" else "Allow"}."
                    else cantReach(d))
            } catch (e: Exception) {
                Trace.error("link", "Connect to ${d.host} failed", e)
                val movable = mayHaveMoved(e)
                if (quiet && redials < 4 && movable) {
                    delay(listOf(300L, 1500L, 4000L, 8000L)[redials]); redials++
                    if (activeId == d.id) { connect(d, quiet = true); return@launch }
                }
                if (movable) relocate(d)?.let { (m, a) -> finish(a, m); return@launch }
                settle()
                link = Link.ERROR
                val msg = when {
                    e is UserFacing -> e.message ?: "Not supported"
                    e.isCertChanged() -> "${d.name}'s certificate changed. Remove and add it again if you reset it."
                    e.causes().any { it is javax.net.ssl.SSLException } && e.causes().none { it is java.net.ConnectException || it is java.net.NoRouteToHostException || it is java.net.SocketTimeoutException } ->
                        "${d.name} answered, but the secure connection failed."
                    else -> cantReach(d)
                }
                failed(msg, needsUser = e is UserFacing || e.isCertChanged(),
                    action = if (e is com.krishna.miniremote.net.NeedsRepair) ToastAction("Re-pair") { repair(d) } else null)
            }
        }
    }

    /** The TV isn't there: short enough to read whole in a toast. */
    private fun cantReach(d: Device) =
        if (Discovery.localPrefix() == null) "Your phone isn't on Wi-Fi" else "Can't reach ${d.name}. Is it turned on?"

    /** Forgets the pairing with this TV and connects again, so it shows a new code to enter. */
    fun repair(d: Device) {
        toastJob?.cancel(); toast = null; toastKey = null; toastAction = null
        updateDevice(d.id) { it.copy(pin = null, token = null) }
        activeId = d.id; store.saveActive(d.id)
        connect(d, quiet = false)
    }

    fun disconnect() {
        connectJob?.cancel()
        adapter?.close(); adapter = null
        tvOn = null
        codeAnswer?.complete(null)
        link = Link.IDLE
    }

    /** Shows the pairing code entry and suspends until the user enters a code (or cancels: null). */
    private suspend fun askCode(tvName: String, error: String?): String? {
        val d = CompletableDeferred<String?>()
        codeAnswer?.complete(null)
        codeAnswer = d
        pairPrompt = PairPrompt(tvName, error)
        return try { d.await() } finally { if (codeAnswer === d) { codeAnswer = null; pairPrompt = null } }
    }

    fun answerCode(code: String?) { codeAnswer?.complete(code) }

    fun select(d: Device) {
        activeId = d.id; store.saveActive(d.id); connect(d)
    }

    /** Update the stored copy by id, so a token and a pin saved in one connect don't overwrite each other. */
    private fun updateDevice(id: String, change: (Device) -> Device) {
        devices = devices.map { if (it.id == id) change(it) else it }
        store.saveDevices(devices)
    }

    /**
     * Saves a found TV and connects to it. A TV that's already saved (same address and brand, or
     * the same named TV now at another address) keeps its entry and pairing instead of doubling.
     * Returns the id of the entry used.
     */
    fun addAndSelect(d: Device): String {
        val named = devices.filter { sameTv(it, d) }
        val keep = devices.firstOrNull { it.host == d.host && it.brand == d.brand } ?: named.singleOrNull()
        if (keep != null) {
            updateDevice(keep.id) { it.copy(host = d.host, tvName = it.tvName ?: d.name.takeUnless(Discovery::generic)) }
            found = found.filter { it.host != d.host }
            select(devices.firstOrNull { it.id == keep.id } ?: keep)
            return keep.id
        }
        // One entry per address: a TV first saved under the wrong brand is replaced, not doubled.
        // A Dish SMRT Hub (Android TV box) starts in Dish TV mode.
        val hub = d.brand == Brand.ANDROID_TV && Regex("dish|smrt", RegexOption.IGNORE_CASE).containsMatchIn(d.name)
        val n = d.copy(tvName = d.name.takeUnless(Discovery::generic), box = d.box ?: if (hub) "dish" else null)
        devices = devices.filter { it.id != n.id && it.host != n.host } + n
        store.saveDevices(devices)
        found = found.filter { it.host != n.host }
        select(n)
        return n.id
    }

    /** True while a typed-in address is being checked. */
    var checkingManual by mutableStateOf(false); private set

    /**
     * Checks a typed-in address before saving it: is something there, and which TV is it?
     * [brand] null = work it out. [done] gets an error to show, or the saved device (then pairing
     * starts). A TV already saved at that address with the same brand keeps its pairing.
     */
    fun addManual(host: String, brand: Brand?, done: (String?, Device?) -> Unit) {
        val h = HostValidator.normalize(host)
            ?: return done("Enter the TV's address as four numbers, like 192.168.1.20.", null)
        if (!HostValidator.isPrivateIPv4(h)) {
            return done("That isn't a home Wi-Fi address. TV addresses start with 192.168, 10 or 172.16 to 172.31.", null)
        }
        if (checkingManual) return
        checkingManual = true
        viewModelScope.launch {
            val r = try { Discovery.check(h, brand) } catch (e: CancellationException) { throw e } catch (e: Exception) { Discovery.Check.Silent }
            finally { checkingManual = false }
            when (r) {
                is Discovery.Check.Tv -> {
                    val id = addAndSelect(devices.firstOrNull { it.id == r.device.id } ?: r.device)
                    val d = devices.firstOrNull { it.id == id } ?: r.device
                    fetchName(d)
                    done(null, d)
                }
                Discovery.Check.Silent -> done("Nothing answered at $h. Check the TV is on, the address matches Settings › Network on the TV, and this phone is on the same Wi-Fi.", null)
                is Discovery.Check.Unknown -> done(
                    if (brand == null) "Something answered at $h, but it doesn't look like a TV. Choose the TV's brand above and try again."
                    else "Something answered at $h, but not like a ${brand.label} TV. Check the address and brand.",
                    null,
                )
            }
        }
    }

    /**
     * Replaces a placeholder name ("LG TV", "Google TV"…) with the name set on the TV, when it says,
     * and remembers that name so the TV can be found again if its address changes.
     */
    private fun fetchName(d0: Device) {
        val d = devices.firstOrNull { it.id == d0.id } ?: d0
        if (!Discovery.generic(d.name) && d.tvName != null) return
        viewModelScope.launch {
            val n = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Discovery.nameOf(d.host, d.brand) } ?: return@launch
            if (devices.none { it.id == d.id }) return@launch
            updateDevice(d.id) {
                it.copy(name = if (Discovery.generic(it.name)) n else it.name, tvName = if (Discovery.generic(n)) it.tvName else n)
            }
        }
    }

    /**
     * Dish TV mode: the TV has a Dish TV box and is showing it (on its HDMI input or live TV),
     * or can't say what it shows. Home then keeps only what a DTH remote has.
     */
    val boxMode: Boolean get() {
        if (active?.hasBox != true) return false
        val n = nowOn ?: return true
        return n.live || n.name.isEmpty()
    }

    fun setBox(id: String, on: Boolean) {
        updateDevice(id) { it.copy(box = if (on) "dish" else null) }
        feel.fire(Feel.DETENT)
    }

    fun rename(id: String, name: String) {
        val n = name.trim().take(30)
        if (n.isNotEmpty()) updateDevice(id) { it.copy(name = n) }
    }

    fun remove(d: Device) {
        devices = devices.filter { it.id != d.id }
        store.saveDevices(devices)
        if (activeId == d.id) {
            disconnect(); activeId = null; store.saveActive(null)
        }
    }

    fun markLocalSeen() = store.setLocalSeen()

    fun scan() {
        if (scanning) return
        scanning = true; found = emptyList()
        Trace.log("scan", "Scanning the Wi-Fi (phone at ${Discovery.localPrefix() ?: "no Wi-Fi address"}…)")
        viewModelScope.launch {
            try {
                // Each TV shows up as soon as it's found, not when the whole scan ends.
                val all = Discovery.scan { d ->
                    viewModelScope.launch { if (isNew(d) && found.none { it.host == d.host }) found = found + d }
                }
                healMoved(all)
                found = all.filter(::isNew)
                Trace.log("scan", "Found ${all.size}: ${all.joinToString { "${it.brand.label} \"${it.name}\" ${it.host}" }}")
            } catch (e: CancellationException) { throw e } catch (e: Exception) {
                Trace.error("scan", "Scan failed", e)
                found = emptyList()
            } finally { scanning = false }
        }
    }

    /** Not one of the saved TVs (at its address, or the same named TV at a new one). */
    private fun isNew(d: Device) = devices.none { it.host == d.host } && devices.count { sameTv(it, d) } != 1

    /** A saved TV found at a new address (and not connected right now) moves there quietly. */
    private fun healMoved(list: List<Device>) {
        for (f in list) {
            if (devices.any { it.host == f.host }) continue
            val d = devices.filter { sameTv(it, f) }.singleOrNull() ?: continue
            if (d.id == activeId && link == Link.READY) continue
            updateDevice(d.id) { it.copy(host = f.host) }
            if (d.id == activeId && link == Link.ERROR) connect(devices.first { it.id == d.id }, quiet = true)
        }
    }

    fun typeText(text: String) {
        val a = adapter ?: return say("Connect to a TV first")
        viewModelScope.launch {
            Trace.log("text", "type ${text.length} chars")
            try { a.typeText(text); txCount++; feel.fire(Feel.SUCCESS) } catch (e: CancellationException) { throw e } catch (e: Exception) {
                Trace.error("text", "Typing failed", e)
                feel.fire(Feel.ERROR); say(if (e is Unsupported) e.message ?: "Not supported" else "Couldn't type")
            }
        }
    }

    fun backspace() {
        val a = adapter ?: return
        viewModelScope.launch { runCatching { a.backspace(); txCount++ }.onFailure { say(it.message ?: "Not supported") } }
    }

    fun update(s0: Settings) {
        val s = unlocks.allowed(s0)
        settings = s; if (!shot) store.saveSettings(s)
        applyFeel(s)
    }

    private fun applyFeel(s: Settings) {
        feel.haptics = s.haptics; feel.sound = s.sound && Later.TOUCH_SOUND
        feel.strength = s.hapticStrength; feel.level = s.soundLevel
    }

    /* --------------------------------------------------- channels & apps */


    /** Runs [block] on the connected TV, reporting problems as a toast. */
    private fun act(fail: String, block: suspend (RemoteAdapter) -> Unit) {
        if (demo) { say("Demo: nothing is sent to a TV"); return }
        val d = active ?: run { feel.fire(Feel.ERROR); say("Choose a TV first"); return }
        val a = adapter
        if (a == null || link != Link.READY) {
            feel.fire(Feel.ERROR)
            if (link == Link.CONNECTING) say("Still connecting to ${d.name}") else { say("Reconnecting to ${d.name}"); connect(d) }
            return
        }
        viewModelScope.launch {
            try { block(a); txCount++ } catch (e: TimeoutCancellationException) {
                Trace.log("act", "$fail: no answer from the TV")
                feel.fire(Feel.ERROR); say("The TV didn't answer")
            } catch (e: CancellationException) { throw e } catch (e: Exception) {
                Trace.error("act", fail, e)
                feel.fire(Feel.ERROR); say(if (e is UserFacing) e.message ?: fail else fail)
            }
        }
    }

    /** Loads the TV's app list once per TV ([force] reloads it). Silent when the TV can't list apps. */
    fun refreshApps(force: Boolean = false) {
        // A manual refresh always answers, even when there's nothing to load.
        val a = adapter
        val id = activeId
        if (a == null || id == null || link != Link.READY) {
            if (force) say("Connect a TV first")
            return
        }
        if (appsLoading) { if (force) say("Loading…"); return }
        if (!force && appsFor == id) return
        appsLoading = true
        val before = tvApps
        viewModelScope.launch {
            try {
                tvApps = a.listApps().sortedBy { it.name.lowercase() }
                appsFor = id
                if (force) say(if (tvApps == before) "Up to date" else "${tvApps.size} apps")
            } catch (e: TimeoutCancellationException) {
                if (force) say("TV didn't answer")
            } catch (e: CancellationException) { throw e } catch (e: Exception) {
                appsFor = id
                Trace.error("app", "Loading the TV's apps failed", e)
                if (force) say(if (e is Unsupported) "Up to date" else "Couldn't load apps")
            } finally { appsLoading = false }
        }
    }

    fun launchApp(name: String, id: String) = launchFirst(name) { listOf(id) }

    /**
     * Opens the first id [resolve] gives that the TV has. A TV that reports a missing app (LG)
     * moves on to the next id; the toast names the app instead of showing the TV's raw error.
     * [resolve] runs once connected, so it can load the TV's app list first.
     */
    private fun launchFirst(name: String, resolve: suspend (RemoteAdapter) -> List<String>?) {
        feel.fire(Feel.PRESS); say(name)
        act("Couldn't open $name") { a ->
            val ids = resolve(a) ?: return@act
            val listed = appsFor == activeId && ids.any { id -> tvApps.any { it.id == id } }
            var failed: LaunchFailed? = null
            for (id in ids) {
                Trace.log("app", "Open $name: trying $id")
                try { a.launchApp(id); return@act } catch (e: NotInstalled) { Trace.log("app", "$id isn't installed") } catch (e: LaunchFailed) { Trace.error("app", "$id failed", e); failed = failed ?: e }
            }
            failed?.let { throw UserFacing("The TV couldn't open $name${if (it.detail.isNotBlank()) " (${it.detail})" else ""}") }
            throw UserFacing(
                if (listed) "$name is on the TV but isn't installed yet. Open it once on the TV to finish installing it."
                else "$name isn't installed on this TV. Install it from the TV's app store."
            )
        }
    }

    /**
     * A popular app: the id this TV lists it under (loading the TV's list first if needed),
     * else the catalog's ids for this kind of TV.
     */
    fun launchCatalog(c: CatalogApp) {
        val brand = active?.brand ?: run { feel.fire(Feel.ERROR); say("Choose a TV first"); return }
        if (brand == Brand.ANDROID_TV) {
            val id = c.link ?: c.ids[brand] ?: run { feel.fire(Feel.ERROR); say("${c.name} isn't set up for this TV. Add it with its app ID."); return }
            launchFirst(c.name) { listOf(id) }
            return
        }
        launchFirst(c.name) { a ->
            val tvId = activeId
            if (appsFor != tvId) {
                // Not loaded yet (tapped right after connecting): ask the TV, briefly.
                val list = kotlinx.coroutines.withTimeoutOrNull(4_000) { runCatching { a.listApps() }.getOrNull() }
                if (list != null && activeId == tvId) { tvApps = list.sortedBy { it.name.lowercase() }; appsFor = tvId }
            }
            val known = if (appsFor == activeId) tvApps else emptyList()
            val onTv = Catalog.onTv(c, brand, known)?.id
            when {
                onTv != null -> listOf(onTv)
                // The TV listed its apps and this isn't one of them.
                known.isNotEmpty() -> throw UserFacing("${c.name} isn't installed on this TV. Install it from the TV's app store.")
                else -> Catalog.idsFor(c, brand).ifEmpty { throw UserFacing("${c.name} isn't set up for this TV. Add it with its app ID.") }
            }
        }
    }

    /** The app's page in the TV's store (Roku, Android / Google TV): install or remove it there. */
    fun openStore(name: String, id: String) {
        feel.fire(Feel.PRESS); say("Opening $name in the TV's store")
        act("Couldn't open the store") { it.openStore(id) }
    }

    /** Whether the TV has this app: true / false when the TV lists its apps, null when it can't tell. */
    fun installed(c: CatalogApp): Boolean? {
        val brand = active?.brand ?: return null
        if (tvApps.isEmpty()) return null
        return Catalog.onTv(c, brand, tvApps) != null
    }

    fun tune(name: String, number: String) {
        feel.fire(Feel.PRESS); say("$number · $name")
        act("Couldn't change the channel") { it.tuneChannel(number) }
    }

    fun launch(s: Shortcut) {
        when {
            s.kind == ShortcutKind.CHANNEL -> tune(s.name, s.value)
            s.brand == null -> Catalog.byKey(s.value)?.let { launchCatalog(it) } ?: say("${s.name} isn't available any more")
            active?.brand != s.brand -> { feel.fire(Feel.ERROR); say("${s.name} was saved from a ${s.brand?.label ?: "different"} TV") }
            else -> launchApp(s.name, s.value)
        }
    }

    /** Opens the TV's search screen when the search panel opens. Quiet: no message if the TV can't. */
    fun openTvSearch() {
        val a = adapter ?: return
        if (link != Link.READY) return
        // Google TV's Search key starts the voice assistant, not a text box: leave the screen as
        // it is and type into whatever box is selected (or search an app from the panel).
        if (a is com.krishna.miniremote.net.AndroidTvAdapter) return
        viewModelScope.launch { runCatching { a.openSearch(); txCount++ } }
    }

    /**
     * Sends what was typed or spoken in the search panel: on Roku straight to its search
     * results, elsewhere typed into the TV's (now open) search box.
     */
    fun sendText(text: String) {
        val t = text.trim()
        if (t.isEmpty()) return
        if (active?.brand == Brand.ROKU) search(t) else typeText(t)
    }

    /** Android TV: search an app straight from the phone (no TV keyboard): YouTube or the Play Store. */
    val searchesApps: Boolean get() = active?.brand == Brand.ANDROID_TV

    fun searchIn(where: String, query: String) {
        val q = query.trim()
        if (q.isEmpty()) return
        val e = java.net.URLEncoder.encode(q, "UTF-8")
        val link = when (where) {
            "youtube" -> "https://www.youtube.com/results?search_query=$e"
            else -> "market://search?q=$e&c=apps"
        }
        say("Searching ${if (where == "youtube") "YouTube" else "Play Store"} for $q")
        act("Couldn't search") { it.launchApp(link) }
    }

    fun search(query: String) {
        val q = query.trim()
        if (q.isEmpty()) return
        say("Searching for $q")
        act("Couldn't search") { it.search(q) }
    }

    private fun saveShortcuts(l: List<Shortcut>) { shortcuts = l; store.saveShortcuts(l) }

    fun addShortcut(kind: ShortcutKind, name: String, value: String, pin0: Boolean) {
        val pin = pin0 && (shortcuts.count { it.pinned } < maxPinned)
        if (pin0 && !pin) say("Quick access is full ($maxPinned); added without pinning")
        val s = Shortcut(
            id = "s${System.currentTimeMillis()}", kind = kind, name = name.trim().take(30), value = value.trim(),
            brand = if (kind == ShortcutKind.APP) active?.brand else null, pinned = pin, added = true,
        )
        saveShortcuts(shortcuts + s)
        feel.fire(Feel.SUCCESS); say("Added ${s.name}")
    }

    fun pinnedCatalog(c: CatalogApp): Shortcut? = shortcuts.firstOrNull { it.kind == ShortcutKind.APP && it.brand == null && it.value == c.key }
    fun pinnedTvApp(app: TvApp): Shortcut? = shortcuts.firstOrNull { it.kind == ShortcutKind.APP && it.brand == active?.brand && it.value == app.id }

    /** Quick access holds at most this many. */
    val maxPinned = 15
    private fun roomToPin(): Boolean {
        if (shortcuts.count { it.pinned } < maxPinned) return true
        feel.fire(Feel.ERROR); say("Quick access is full ($maxPinned). Remove one first.")
        return false
    }

    fun pinCatalog(c: CatalogApp) {
        if (pinnedCatalog(c) == null && !roomToPin()) return
        if (pinnedCatalog(c) == null) saveShortcuts(shortcuts + Shortcut("c${System.currentTimeMillis()}", ShortcutKind.APP, c.name, c.key, pinned = true))
        say("${c.name} added to quick access")
    }

    fun pinTvApp(app: TvApp) {
        val brand = active?.brand ?: return
        if (pinnedTvApp(app) == null && !roomToPin()) return
        if (pinnedTvApp(app) == null) {
            saveShortcuts(shortcuts + Shortcut("t${System.currentTimeMillis()}", ShortcutKind.APP, app.name, app.id, brand, app.icon, pinned = true))
        }
        say("${app.name} added to quick access")
    }

    /** Unpinning something that was only pinned (not added) forgets it. */
    fun setPinned(s: Shortcut, pinned: Boolean) {
        if (pinned && !s.pinned && !roomToPin()) return
        saveShortcuts(if (!pinned && !s.added) shortcuts.filter { it.id != s.id } else shortcuts.map { if (it.id == s.id) it.copy(pinned = pinned) else it })
        say(if (pinned) "${s.name} added to quick access" else "${s.name} removed from quick access")
    }

    fun removeShortcut(s: Shortcut) { saveShortcuts(shortcuts.filter { it.id != s.id }); say("Removed ${s.name}") }

    /** Moves a quick-access item one place left (-1) or right (+1). */
    fun movePinned(s: Shortcut, by: Int) {
        val pinned = shortcuts.filter { it.pinned }
        val i = pinned.indexOfFirst { it.id == s.id }
        val j = i + by
        if (i < 0 || j !in pinned.indices) return
        val order = pinned.toMutableList().apply { add(j, removeAt(i)) }
        saveShortcuts(order + shortcuts.filter { !it.pinned })
    }

    /** Forget every TV: their addresses, pairing tokens and pins, and this phone's Android TV key. */
    fun forgetAllTvs() {
        disconnect()
        devices = emptyList(); store.saveDevices(devices)
        activeId = null; store.saveActive(null)
        tvApps = emptyList(); appsFor = null; nowOn = null
        com.krishna.miniremote.net.ClientCert.reset()
        say("All TVs forgotten")
    }

    /** Erase all app data: TVs, keys, quick access, channels and settings. */
    fun eraseAll() {
        forgetAllTvs()
        store.clearAll()
        Vault.destroy()
        shortcuts = emptyList()
        settings = unlocks.allowed(Settings()); applyFeel(settings)
        runCatching { java.io.File(getApplication<Application>().cacheDir, "updates").deleteRecursively() }
        Logos.clear(getApplication())
        Trace.discard(getApplication())
        say("All data erased")
    }

    override fun onCleared() { adapter?.close(); bt?.stop(); unlocks.close() }

    /* ---------------------------------------------------- wake, voice, more */

    /** Bumps when the TV asks for a keyboard (a text box got focus): the Search sheet opens. */
    var keyboardAsk by mutableIntStateOf(0); private set

    /**
     * The power key: opens the "Turn on?" sheet (ask(true)) or the "Turn off?" one (ask(false)).
     * Not connected: Turn on. Connected: asks the TV whether it's on (where it can tell); off
     * (standby, still on the network) is Turn on; on, or it can't tell, is Turn off.
     */
    fun powerTap(ask: (off: Boolean) -> Unit) {
        if (demo) { ask(false); return }
        val a = adapter
        if (active == null) { say("Choose a TV first"); return }
        if (a == null || link != Link.READY) { ask(true); return }
        viewModelScope.launch {
            val fresh = withTimeoutOrNull(1500) { runCatching { a.isOn() }.getOrNull() }
            if (adapter !== a) return@launch
            if (fresh != null) tvOn = fresh
            ask(tvOn == false)
        }
    }

    /** Where to allow waking over the network, said when a TV in standby didn't wake. */
    private fun wakeHint(d: Device) = when (d.brand) {
        Brand.LG -> "${d.name} didn't turn on. On the TV, turn on TV On With Mobile (Settings › General › External Devices). On 2025 and newer sets: Settings › Support › IP control settings › Wake on LAN."
        Brand.SAMSUNG -> "${d.name} didn't turn on. On the TV, turn on Power On with Mobile (Settings › Connection › Network › Expert Settings; under General on sets before 2022)."
        Brand.ROKU -> "${d.name} didn't turn on. On the TV, turn on Fast TV start (Settings › System › Power)."
        Brand.ANDROID_TV -> "${d.name} didn't answer. Use its own remote this time. If it keeps happening, turn on Network standby or Remote start in the TV's settings."
        else -> "${d.name} didn't turn on. Use the TV's own remote this time."
    }

    /** The Turn on in progress (its connect attempts don't show their own errors). */
    private var wakeJob: Job? = null
    private var wakingId: String? = null

    /** Linked to the TV: waits up to [ms] for it to say whether it's on (Android TV says so just after connecting). */
    private suspend fun powerState(a: com.krishna.miniremote.net.RemoteAdapter, ms: Long = 2500): Boolean? {
        val end = System.currentTimeMillis() + ms
        while (true) {
            val on = withTimeoutOrNull(1500) { runCatching { a.isOn() }.getOrNull() }
            if (on != null || adapter !== a) return on
            if (System.currentTimeMillis() >= end) return null
            delay(250)
        }
    }

    /**
     * Turns the TV on. Linked to it in standby: its own power-on. Not linked (the app just opened,
     * or the TV was just plugged in and the link dropped): Wake-on-LAN if its network address is
     * known, and keep connecting for up to 40 s; once linked, a TV that says it's in standby is
     * turned on over that link. This is what makes a first press work: before, a TV with no saved
     * network address (every Android TV) gave up without trying to connect.
     */
    fun wake() {
        val d = active ?: run { say("Choose a TV first"); return }
        feel.fire(Feel.HEAVY)
        wakeJob?.cancel()
        wakingId = d.id
        val job = viewModelScope.launch {
            val mac = d.mac
            /** Wake-on-LAN, when the TV's network address is known. */
            suspend fun magic() = mac != null && com.krishna.miniremote.net.Wol.wake(mac, devices.firstOrNull { it.id == d.id }?.host ?: d.host)
            /** Linked: true once the TV is on, or turns itself on now. False: it's in standby and can't. */
            suspend fun onOrTurnOn(a: com.krishna.miniremote.net.RemoteAdapter): Boolean = when (powerState(a)) {
                false -> if (a.powerOn()) { tvOn = true; say("Turning on ${d.name}"); true } else false
                true -> { tvOn = true; true }
                // It can't tell: it answered, so it's most likely awake. Wake-on-LAN too, in case it's in standby.
                null -> { magic(); tvOn = tvOn ?: true; true }
            }
            /** Linked in standby, with Wake-on-LAN sent: wait for the TV to say it's on. */
            suspend fun awaitOn(a: com.krishna.miniremote.net.RemoteAdapter) {
                repeat(6) {
                    delay(2000)
                    if (adapter !== a) return
                    if (runCatching { a.isOn() }.getOrNull() == true) { tvOn = true; return }
                }
                say(wakeHint(d))
            }

            adapter?.takeIf { link == Link.READY }?.let { a ->
                if (onOrTurnOn(a)) return@launch
                if (!magic()) { say(wakeHint(d)); return@launch }
                say("Turning on ${d.name}…")
                awaitOn(a); return@launch
            }

            var sent = magic()
            say(if (sent) "Waking ${d.name}…" else "Turning on ${d.name}…")
            // A TV joins the network a few seconds after waking; one just plugged in can take much longer.
            val until = System.currentTimeMillis() + 40_000
            var tick = 0
            while (System.currentTimeMillis() < until) {
                if (activeId != d.id) return@launch
                val a = adapter
                if (link == Link.READY && a != null) {
                    if (onOrTurnOn(a)) return@launch
                    if (!sent) { say(wakeHint(d)); return@launch }
                    awaitOn(a); return@launch
                }
                if (link != Link.CONNECTING) { redials = 0; connect(d, quiet = true) }
                delay(1000)
                // The packet can be missed while the TV's network is still starting: send it again.
                if (++tick % 4 == 0 && mac != null) sent = magic() || sent
            }
            if (link != Link.READY) say(
                if (mac == null && d.brand != Brand.ANDROID_TV) "Couldn't reach ${d.name}. Turn it on with its own remote once; after that the app can wake it."
                else wakeHint(d)
            )
        }
        wakeJob = job
        job.invokeOnCompletion { if (wakeJob === job) { wakeJob = null; wakingId = null } }
    }

    /** True while a Turn on is trying to reach [d]: its connect attempts fail quietly. */
    private fun waking(d: Device) = wakingId == d.id && wakeJob?.isActive == true

    /** Hold OK on an Android TV: the phone's mic goes to the TV's Assistant while held. */
    private var voiceJob: Job? = null
    @Volatile private var voiceOn = false

    /** Bumps when the microphone permission is needed: the screen asks for it, then voice starts. */
    var micAsk by mutableIntStateOf(0); private set
    /** Bumps when the TV doesn't take the phone's voice: Search opens in Voice mode instead (speech typed on the TV). */
    var voiceTyping by mutableIntStateOf(0); private set
    /** True while the phone's mic is going to the TV. */
    var listening by mutableStateOf(false); private set

    /**
     * The Assistant screen is open: it stays up across questions (tap its mic to ask a
     * follow-up, like holding the TV remote's Assistant key) until it's closed.
     */
    var assistant by mutableStateOf(false); private set

    /** Opens the Assistant screen and starts listening. */
    fun openAssistant() { if (voiceStart()) assistant = true }

    /** Closes the Assistant screen: stops listening. */
    fun closeAssistant() { voiceStop(); assistant = false }

    fun voiceStart(): Boolean {
        if (active == null || link != Link.READY) { say("Choose a TV first"); return false }
        val a = adapter as? com.krishna.miniremote.net.AndroidTvAdapter
        // LG keeps voice to its own remote's mic, so listen on the phone and type it into LG's Search.
        if (a == null && active?.brand == Brand.LG) { voiceTyping++; return false }
        if (a == null) { press(RemoteKey.VOICE); return false }
        val ctx = getApplication<Application>()
        val mic = androidx.core.content.ContextCompat.checkSelfPermission(ctx, android.Manifest.permission.RECORD_AUDIO) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        if (!mic) { micAsk++; return false }
        if (voiceOn) return true
        voiceOn = true
        listening = true
        voiceJob = viewModelScope.launch(kotlinx.coroutines.Dispatchers.IO) { streamVoice(a) }
        return true
    }

    /**
     * Talk to the TV's Assistant, as Google's own remote does: Search key → the TV opens a voice
     * session (RemoteVoiceBegin with its id) → we answer it → the phone's mic goes to the TV as
     * 16-bit mono PCM at 8 kHz in 20 KB messages → the TV hears the end of speech (it sends a
     * voice message back) or you stop → RemoteVoiceEnd. AudioRecord works the same on every
     * Android version the app supports (8.0+).
     */
    private suspend fun streamVoice(a: com.krishna.miniremote.net.AndroidTvAdapter) {
        val id = try { a.voiceBegin() } catch (e: Exception) { Trace.error("voice", "Voice session refused", e); null }
        Trace.log("voice", if (id == null) "The TV didn't open a voice session: typing speech instead" else "Voice session $id open")
        if (id == null) {
            // The TV didn't open a voice session for the phone: recognise speech on the phone and type it.
            voiceOn = false
            withContext(kotlinx.coroutines.Dispatchers.Main) { listening = false; assistant = false; voiceTyping++ }
            return
        }
        a.onVoiceDone = { voiceOn = false }
        withContext(kotlinx.coroutines.Dispatchers.Main) { say("Listening…", RemoteKey.VOICE) }
        val rate = 8000
        val fmt = android.media.AudioFormat.ENCODING_PCM_16BIT
        val ch = android.media.AudioFormat.CHANNEL_IN_MONO
        val min = android.media.AudioRecord.getMinBufferSize(rate, ch, fmt).coerceAtLeast(4096)
        @Suppress("MissingPermission")
        val rec = runCatching {
            // VOICE_RECOGNITION: tuned for speech (no noise suppression that clips words); MIC as a fallback.
            android.media.AudioRecord(android.media.MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, ch, fmt, min * 4)
                .takeIf { it.state == android.media.AudioRecord.STATE_INITIALIZED }
                ?: android.media.AudioRecord(android.media.MediaRecorder.AudioSource.MIC, rate, ch, fmt, min * 4)
        }.getOrNull()
        val pending = java.io.ByteArrayOutputStream()
        try {
            if (rec == null || rec.state != android.media.AudioRecord.STATE_INITIALIZED) {
                withContext(kotlinx.coroutines.Dispatchers.Main) { say("Couldn't use the microphone") }
                return
            }
            rec.startRecording()
            val buf = ByteArray(1600) // 100 ms
            val started = System.currentTimeMillis()
            var heard = false
            var quietSince = 0L
            while (voiceOn && System.currentTimeMillis() - started < 12_000) {
                val n = rec.read(buf, 0, buf.size)
                if (n <= 0) continue
                pending.write(buf, 0, n)
                // TVs only recognise 20 KB messages (about 1.3 s of speech each).
                if (pending.size() >= com.krishna.miniremote.net.VOICE_CHUNK) {
                    val all = pending.toByteArray()
                    a.voiceChunk(id, all.copyOf(com.krishna.miniremote.net.VOICE_CHUNK))
                    pending.reset(); pending.write(all, com.krishna.miniremote.net.VOICE_CHUNK, all.size - com.krishna.miniremote.net.VOICE_CHUNK)
                }
                // A backstop if the TV doesn't end it: 2.5 s of quiet after speaking.
                var sum = 0.0
                var i = 0
                while (i + 1 < n) { val v = ((buf[i].toInt() and 0xFF) or (buf[i + 1].toInt() shl 8)).toShort().toDouble(); sum += v * v; i += 2 }
                val rms = kotlin.math.sqrt(sum / (n / 2).coerceAtLeast(1))
                val now = System.currentTimeMillis()
                if (rms > 700) { heard = true; quietSince = 0L } else if (heard) { if (quietSince == 0L) quietSince = now else if (now - quietSince > 2500) break }
            }
            // The rest of the speech (padded to the 8 KB minimum by voiceChunk).
            if (pending.size() > 0) a.voiceChunk(id, pending.toByteArray())
        } catch (e: Exception) {
            Trace.error("voice", "Voice stream failed", e)
        } finally {
            runCatching { rec?.stop() }; rec?.release()
            a.onVoiceDone = null
            a.voiceEnd(id)
            voiceOn = false
            withContext(kotlinx.coroutines.Dispatchers.Main) { listening = false }
        }
    }

    fun voiceStop() { voiceOn = false }

    /** Inputs of the TV, for the More sheet. */
    var inputs by mutableStateOf<List<com.krishna.miniremote.net.TvInput>>(emptyList()); private set

    fun loadInputs() {
        val a = adapter ?: return
        if (link != Link.READY) return
        viewModelScope.launch { inputs = runCatching { a.listInputs() }.getOrDefault(emptyList()) }
    }

    fun switchInput(i: com.krishna.miniremote.net.TvInput) {
        val a = adapter ?: run { say("Choose a TV first"); return }
        feel.fire(Feel.PRESS); say(i.name)
        viewModelScope.launch {
            try { a.switchInput(i.id); txCount++ } catch (e: CancellationException) { throw e } catch (e: Exception) {
                say((e as? UserFacing)?.message ?: "Couldn't switch input")
            }
        }
    }

    /** Sleep timer: turns the TV off after the chosen minutes (while the app is running). */
    var sleepAt by mutableStateOf<Long?>(null); private set
    private var sleepJob: Job? = null

    fun setSleep(minutes: Int?) {
        sleepJob?.cancel(); sleepJob = null
        if (minutes == null) { sleepAt = null; say("Sleep timer off"); return }
        val at = System.currentTimeMillis() + minutes * 60_000L
        sleepAt = at
        say("TV turns off in $minutes min")
        sleepJob = viewModelScope.launch {
            while (System.currentTimeMillis() < at) delay(1000)
            sleepAt = null
            if (active != null) { if (link != Link.READY) active?.let { connect(it, quiet = false, byUser = false) }; delay(1500); press(RemoteKey.POWER, quiet = true) }
        }
    }

    /** Sends a key from outside the app's screen (notification, tile): connects first if needed. */
    fun remoteKey(k: RemoteKey) {
        val d = active ?: return
        if (link != Link.READY) { connect(d, quiet = false, byUser = false); viewModelScope.launch { repeat(60) { if (link == Link.READY) { press(k, quiet = true); return@launch }; delay(100) } } }
        else press(k, quiet = true)
    }

    /** A launcher shortcut: opens that Quick access app once the TV is connected. */
    fun launchWhenReady(id: String) {
        val s = shortcuts.firstOrNull { it.id == id } ?: return
        viewModelScope.launch {
            if (link != Link.READY) { active?.let { if (link != Link.CONNECTING) connect(it, quiet = false, byUser = false) } }
            repeat(100) { if (link == Link.READY) { launch(s); return@launch }; delay(100) }
            say("Couldn't reach the TV")
        }
    }

    /** What the TV is showing, as far as it tells us. */
    enum class Screen { HOME, APP, LIVE, UNKNOWN }

    val screen: Screen get() {
        if (boxMode) return Screen.LIVE
        val n = nowOn ?: return Screen.UNKNOWN
        return when {
            n.name.isEmpty() -> Screen.UNKNOWN
            n.live -> Screen.LIVE
            n.name == "Home" -> Screen.HOME
            else -> Screen.APP
        }
    }

    /**
     * Whether [k] does something right now: the TV must have the key, and it must fit what's on
     * screen (no playback keys on the home screen, no channel keys in apps). Unknown = allowed.
     */
    fun can(k: RemoteKey): Boolean {
        val a = adapter
        if (a != null && link == Link.READY && !a.supports(k)) return false
        return whyNot(k) == null
    }

    private val playbackKeys = setOf(RemoteKey.PLAY_PAUSE, RemoteKey.REWIND, RemoteKey.FAST_FORWARD)
    private val liveKeys = setOf(RemoteKey.CH_UP, RemoteKey.CH_DOWN, RemoteKey.GUIDE, RemoteKey.CH_LIST)
    private val colourKeys = setOf(RemoteKey.RED, RemoteKey.GREEN, RemoteKey.YELLOW, RemoteKey.BLUE)

    /** Why [k] isn't available right now, in a few words for a toast; null when it is. */
    fun whyNot(k: RemoteKey): String? {
        // Nothing works until a TV is connected.
        val d = active ?: return "Choose a TV first"
        if (link != Link.READY && btReady) return if (bt?.supports(k) == true) null else "${k.word} needs ${d.name} on Wi-Fi"
        if (link == Link.CONNECTING) return "Connecting to ${d.name}…"
        if (link != Link.READY) return "${d.name} isn't connected. Tap the TV at the top to connect."
        val a = adapter
        if (a != null && link == Link.READY && !a.supports(k)) return "${active?.name ?: "This TV"} doesn't have ${k.word}"
        return when (screen) {
            Screen.HOME -> when (k) {
                in playbackKeys -> "Playback keys work while something's playing"
                RemoteKey.SUBTITLES, RemoteKey.AUDIO -> "${k.word} works while something's playing"
                RemoteKey.INFO -> "Info shows programme details on live TV"
                in liveKeys -> "Channel keys work on live TV"
                in colourKeys -> "Colour keys work on live TV"
                else -> null
            }
            Screen.APP -> when (k) {
                in liveKeys -> "Channel keys work on live TV"
                // Google TV apps ignore the Info key; it shows programme details on live TV.
                RemoteKey.INFO -> if (active?.brand == Brand.ANDROID_TV) "Info shows programme details on live TV" else null
                in colourKeys -> "Colour keys work on live TV"
                else -> null
            }
            else -> null
        }
    }

    /** Whether the TV has [k] at all (whatever is on screen). */
    fun adapterHas(k: RemoteKey): Boolean { val a = adapter; return a == null || link != Link.READY || a.supports(k) }

    /** A dimmed key was tapped: say why. */
    fun explain(k: RemoteKey) { whyNot(k)?.let { feel.fire(Feel.ERROR); say(it) } }

    /* ------------------------------------------------------------- profile */

    /**
     * The profile as a file: your name, every setting, Quick access and the app icon. Paired
     * TVs aren't in it: their pairing keys belong to this phone (pair again on another one).
     */
    fun exportProfile(appIcon: String): String {
        val st = settings
        val o = org.json.JSONObject()
            .put("app", "Mini Remote").put("kind", "profile").put("version", 1)
            .put("name", st.profileName).put("email", st.profileEmail).put("appIcon", appIcon)
            .put("settings", org.json.JSONObject()
                .put("haptics", st.haptics).put("hapticStrength", st.hapticStrength.toDouble())
                .put("sound", st.sound).put("soundLevel", st.soundLevel.toDouble())
                .put("accentHex", st.accentHex).put("scrubStepDp", st.scrubStepDp.toDouble())
                .put("keepAwake", st.keepAwake).put("autoUpdate", st.autoUpdate)
                .put("controlStyle", st.controlStyle).put("layout", st.layout).put("appsIn", st.appsIn)
                .put("volumeKeys", st.volumeKeys).put("logos", st.logos)
                .put("autoKeyboard", st.autoKeyboard).put("notifRemote", st.notifRemote).put("autoClose", st.autoClose).put("theme", st.theme))
            .put("shortcuts", org.json.JSONArray(Shortcut.listToJson(shortcuts)))
        return o.toString(2)
    }

    /** Applies a profile file; returns its app icon (or null if the file isn't a profile). */
    fun importProfile(text: String): String? = runCatching {
        val o = org.json.JSONObject(text)
        require(o.optString("kind") == "profile" && o.optString("app") == "Mini Remote")
        val j = o.optJSONObject("settings") ?: org.json.JSONObject()
        val d = settings
        fun f(k: String, def: Float) = if (j.has(k)) j.getDouble(k).toFloat() else def
        val next = d.copy(
            profileName = o.optString("name", d.profileName).take(30),
            profileEmail = o.optString("email", d.profileEmail).take(80),
            haptics = j.optBoolean("haptics", d.haptics),
            hapticStrength = f("hapticStrength", d.hapticStrength).let { v -> HAPTIC_STRENGTHS.firstOrNull { it.first == v }?.first ?: d.hapticStrength },
            sound = j.optBoolean("sound", d.sound),
            soundLevel = f("soundLevel", d.soundLevel).let { v -> SOUND_LEVELS.firstOrNull { it.first == v }?.first ?: d.soundLevel },
            accentHex = j.optString("accentHex", d.accentHex).let { h -> ACCENTS.firstOrNull { it.second.equals(h, true) }?.second ?: d.accentHex },
            scrubStepDp = f("scrubStepDp", d.scrubStepDp).coerceIn(24f, 60f),
            keepAwake = j.optBoolean("keepAwake", d.keepAwake),
            autoUpdate = j.optBoolean("autoUpdate", d.autoUpdate),
            controlStyle = j.optString("controlStyle", d.controlStyle).takeIf { it == "dial" || it == "trackpad" || it == "touch" } ?: d.controlStyle,
            layout = j.optString("layout", d.layout).takeIf { it == "strip" || it == "cards" } ?: d.layout,
            appsIn = j.optString("appsIn", d.appsIn).takeIf { it == "home" || it == "more" } ?: d.appsIn,
            volumeKeys = j.optBoolean("volumeKeys", d.volumeKeys),
            logos = j.optBoolean("logos", d.logos),
            autoKeyboard = j.optBoolean("autoKeyboard", d.autoKeyboard),
            notifRemote = j.optBoolean("notifRemote", d.notifRemote),
            autoClose = j.optBoolean("autoClose", d.autoClose),
            theme = j.optString("theme", d.theme).takeIf { it in setOf("auto", "dark", "light", "navy") } ?: d.theme,
        )
        update(next)
        o.optJSONArray("shortcuts")?.let {
            // No icon links from a file: the app would fetch whatever address they name.
            saveShortcuts(Shortcut.listFromJson(it.toString()).take(60).map { s -> s.copy(icon = null) })
        }
        say("Profile loaded")
        o.optString("appIcon").ifEmpty { "dial" }
    }.getOrElse { say("That file isn't a Mini Remote profile"); null }

    /* ----------------------------------------------------------- Bluetooth */

    /** The phone as a Bluetooth remote (Android 9+); null on older phones. */
    private val bt: com.krishna.miniremote.net.BtRemote? =
        if (android.os.Build.VERSION.SDK_INT >= 28) com.krishna.miniremote.net.BtRemote(app) { viewModelScope.launch { btTick++ } } else null
    /** Bumps when the Bluetooth state changes (for the screens). */
    var btTick by mutableIntStateOf(0); private set
    /** Bumps when Bluetooth permission is needed, and when the phone should become visible to the TV. */
    var btAsk by mutableIntStateOf(0); private set
    var btDiscover by mutableIntStateOf(0); private set
    /** The TV waiting to pair over Bluetooth. */
    var btPairing by mutableStateOf<String?>(null); private set

    val btAvailable: Boolean get() = bt?.available == true
    /** Keys can go over Bluetooth to the TV in use right now. */
    val btReady: Boolean get() { btTick; val d = active ?: return false; val b = bt ?: return false; return d.bt != null && b.connected && b.host?.address == d.bt }

    private fun btPermitted(): Boolean {
        if (android.os.Build.VERSION.SDK_INT < 31) return true
        val c = getApplication<Application>()
        return androidx.core.content.ContextCompat.checkSelfPermission(c, android.Manifest.permission.BLUETOOTH_CONNECT) == android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    /** Starts the Bluetooth remote (if any TV uses it) and reconnects to the TV in use. */
    fun btResume() {
        val b = bt ?: return
        if (devices.none { it.bt != null } && btPairing == null) return
        if (!btPermitted() || !b.enabled) return
        b.onPaired = { addr, _ -> viewModelScope.launch { btPaired(addr) } }
        b.start()
        viewModelScope.launch { delay(800); active?.bt?.let { b.connect(it) } }
    }

    /** Pair [d] over Bluetooth: the phone becomes visible as "Mini Remote"; pick it on the TV. */
    fun btPair(d: Device) {
        val b = bt ?: run { say("Bluetooth remote needs Android 9 or newer"); return }
        if (!b.available) { say("This phone has no Bluetooth"); return }
        btPairing = d.id
        if (!btPermitted()) { btAsk++; return }
        if (!b.enabled) { say("Turn on Bluetooth, then try again"); btPairing = null; return }
        b.onPaired = { addr, _ -> viewModelScope.launch { btPaired(addr) } }
        b.start()
        btDiscover++
    }

    /** After the permission prompt. */
    fun btPermissionResult(ok: Boolean) {
        if (!ok) { btPairing = null; say("Bluetooth permission is off for Mini Remote"); return }
        btPairing?.let { id -> devices.firstOrNull { it.id == id }?.let { btPair(it) } } ?: btResume()
    }

    private fun btPaired(address: String) {
        val id = btPairing ?: return
        btPairing = null
        updateDevice(id) { it.copy(bt = address) }
        feel.fire(Feel.SUCCESS)
        say("Paired over Bluetooth")
    }

    fun btCancelPairing() { btPairing = null }

    fun btForget(d: Device) { updateDevice(d.id) { it.copy(bt = null) }; say("Bluetooth forgotten. Remove Mini Remote on the TV too.") }

    // Last, once every property above exists: with a TV that isn't paired yet, connecting starts right here.
    init { autoConnect() }
}

/** Where Help & feedback goes: an email address (when set), else new issues on GitHub. */
const val SUPPORT_EMAIL = "iamyourdev123@gmail.com"
/** The privacy policy, the same page the store listings link to. */
const val PRIVACY_URL = "https://github.com/krishnaar21/mini-remote/blob/main/PRIVACY.md"
const val SUPPORT_ISSUES = "https://github.com/krishnaar21/mini-remote/issues/new"

/** [this] and what caused it, a few levels down. */
private fun Throwable.causes(): Sequence<Throwable> = generateSequence(this) { it.cause }.take(8)
