import Combine
import Foundation
import SwiftUI
import UIKit
import AVFoundation

/** The app's state and actions; the iOS twin of the Android RemoteVM. */
@MainActor
final class RemoteModel: ObservableObject {
    private let store = Store()
    let feel = FeelEngine()

    @Published private(set) var settings: Settings
    @Published private(set) var devices: [Device]
    @Published private(set) var activeId: String?
    @Published private(set) var link: Link = .idle
    @Published private(set) var toast: String?
    @Published private(set) var toastKey: RemoteKey?
    /** A button on the toast (e.g. Re-pair), when there's one thing to do about the message. */
    @Published private(set) var toastAction: ToastAction?
    @Published private(set) var scanning = false
    @Published private(set) var found: [Device] = []
    @Published private(set) var lastError: String?
    @Published private(set) var txCount = 0 { didSet { lastTxAt = Date() } }
    /** When the app last sent something to the TV (to tell its text boxes from the physical remote's). */
    private var lastTxAt = Date.distantPast
    /** When you last pressed, turned or typed anything here (menus close 10 s after). */
    private var userAt = Date.distantPast
    /** Rewind / forward: Play / Pause within 10 s confirms the seek with OK (Android TV). */
    private var seekAt = Date.distantPast
    /** A TV menu opened from here: when it closes unless used again, and what was on screen behind it. */
    private var menuUntil: Date?
    private var menuBehind: String?
    private var menuTask: Task<Void, Never>?
    @Published private(set) var muted = false
    @Published private(set) var playing = false
    @Published private(set) var pairPrompt: PairPrompt?
    @Published private(set) var shortcuts: [Shortcut]
    @Published private(set) var tvApps: [TvApp] = []
    @Published private(set) var appsLoading = false
    @Published private(set) var nowOn: NowOn?
    /** The TV's own volume, when it tells us (Android TV, LG, most Samsung). */
    @Published private(set) var tvVolume: TvVolume?
    /**
     * Whether the connected TV is on: true / false when it says so (LG, Android TV, Roku, newer
     * Samsung), nil when it can't tell. Many TVs stay connected in standby, so the power key
     * reads this to turn the TV on instead of asking to turn it off.
     */
    @Published private(set) var tvOn: Bool?
    /** Bumps when the TV asks for a keyboard: the Search sheet opens. */
    @Published var keyboardAsk = 0
    /** The TV's inputs, for the More sheet. */
    @Published private(set) var inputs: [TvInput] = []
    /** Sleep timer: when the TV turns off. */
    @Published private(set) var sleepAt: Date?
    var sleepTask: Task<Void, Never>?
    var voiceSession: (engine: AVAudioEngine, id: UInt64, adapter: AndroidTvAdapter, buffer: VoiceBuffer)?
    /** Voice is streaming to the TV. */
    @Published var listening = false
    /** The Assistant screen is open (Android / Google TV). */
    @Published var assistant = false
    /** The TV didn't take the phone's voice: Search opens in Voice mode instead. */
    @Published var voiceTyping = 0

    let maxPinned = 15
    var active: Device? { devices.first { $0.id == activeId } }
    var localSeen: Bool { store.localSeen }

    private var adapter: RemoteAdapter?
    private var connectTask: Task<Void, Never>?
    /** The Turn on in progress, and its TV: its connect attempts fail quietly. */
    private var wakeTask: Task<Void, Never>?
    private var wakingId: String?
    private var wakeSeq = 0
    private var toastTask: Task<Void, Never>?
    private var nowTask: Task<Void, Never>?
    private var codeAnswer: CheckedContinuation<String?, Never>?
    private var appsFor: String?
    private var keys: AsyncStream<RemoteKey>.Continuation?
    private var textOps: AsyncStream<String>.Continuation?
    private var volTask: Task<Void, Never>?
    private var redials = 0

    /** The settings as saved. [settings] is what the remote uses: these, less anything not paid for (see Support). */
    private var chosen: Settings
    private var paid: AnyCancellable?

    init() {
        chosen = store.loadSettings()
        settings = chosen.allowed(Unlocks.shared.level)
        devices = store.loadDevices()
        activeId = store.activeId
        shortcuts = store.loadShortcuts()
        applyFeel()
        let stream = AsyncStream<RemoteKey>(bufferingPolicy: .bufferingNewest(64)) { self.keys = $0 }
        Task { [weak self] in
            for await k in stream {
                guard let self else { return }
                guard self.link == .ready, let a = self.adapter else { Trace.shared.log("key", "\(k) dropped: not connected (\(self.link))"); continue }
                Trace.shared.log("key", "\(k)")
                do { try await a.send(k); self.txCount += 1 } catch {
                    Trace.shared.error("key", "\(k) failed", error)
                    if let u = error as? UserFacing, u.unsupported { self.feel.fire(.error); self.say(u.message); continue }
                    // The socket died under us: reconnect quietly, then send this key again.
                    guard let d = self.active else { continue }
                    self.adapter = nil; self.redials = 0
                    self.connect(d, quiet: true)
                    var waited = 0
                    while self.link != .ready && waited < 120 { try? await Task.sleep(nanoseconds: 100_000_000); waited += 1 }
                    if self.link == .ready, let b = self.adapter, (try? await b.send(k)) != nil { self.txCount += 1 }
                    else { self.feel.fire(.error); self.say("Lost connection") }
                }
            }
        }
        let ops = AsyncStream<String>(bufferingPolicy: .unbounded) { self.textOps = $0 }
        Task { [weak self] in
            var warned = false
            for await op in ops {
                guard let self, self.link == .ready, let a = self.adapter else { Trace.shared.log("text", "dropped: not connected"); continue }
                Trace.shared.log("text", op.hasPrefix("\u{1}") ? "set box (\(op.count - 1) chars)" : op == "\u{8}" ? "backspace" : op == "\u{2}" ? "submit" : op.hasPrefix("\u{3}") ? "clear box" : "type \(op.count) chars")
                do {
                    if op.hasPrefix("\u{1}") { try await a.setText(String(op.dropFirst())) }
                    else if op == "\u{8}" { try await a.backspace() }
                    else if op == "\u{2}" { try await a.submit() }
                    else if op.hasPrefix("\u{3}") { try await a.clearBox(Int(op.dropFirst()) ?? 0) }
                    else { try await a.typeText(op) }
                    self.txCount += 1
                } catch {
                    Trace.shared.error("text", "Typing failed", error)
                    if !warned { warned = true; self.say((error as? UserFacing)?.message ?? "Couldn't type") }
                }
            }
        }
        // Paid for, restored or refunded: the choices it covers come (back) into use at once.
        paid = Unlocks.shared.$level.dropFirst().sink { [weak self] l in
            guard let self else { return }
            let s = self.chosen.allowed(l)
            if s != self.settings { self.settings = s }
        }
        if let d = active { connect(d, quiet: false, byUser: false) }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.resumed() }
        }
        UIApplication.shared.isIdleTimerDisabled = settings.keepAwake
    }

    /* ------------------------------------------------------------ keys */

    func press(_ key: RemoteKey, quiet: Bool = false) {
        if demo {
            feel.fire(.press)
            if key == .mute { muted.toggle() }; if key == .playPause { playing.toggle() }
            nudgeVolume(key); if !quiet { say(key.word, key) }; return
        }
        guard let d = active else { feel.fire(.error); say("Choose a TV first"); return }
        if link != .ready { notices.keyPressed() }
        if link == .error { connect(d, quiet: false, byUser: false) }
        feel.fire(key == .power ? .heavy : .press)
        if key == .mute { muted.toggle() }
        if key == .volUp { muted = false }
        if key == .playPause { playing.toggle() }
        nudgeVolume(key)
        if !quiet { say(key == .playPause ? (playing ? "Play" : "Pause") : key.word, key) }
        userAt = Date()
        watchMenu(key)
        // Android TV players hold a rewind / forward in a seek preview until it's confirmed, and
        // ignore Play / Pause meanwhile: within 10 s of seeking, Play / Pause sends OK instead.
        if key == .rewind || key == .fastForward { seekAt = Date() }
        if key == .playPause, d.brand == .ANDROID_TV, Date().timeIntervalSince(seekAt) < 10 {
            seekAt = .distantPast; playing = true; keys?.yield(.ok); return
        }
        keys?.yield(key)
    }

    func scrubTick(_ key: RemoteKey) { userAt = Date(); menuUsed(); feel.fire(.tick); nudgeVolume(key); if !demo { keys?.yield(key) } }

    /** The guided tour's pretend TV: the remote as it is when connected; nothing is sent or saved. */
    @Published private(set) var demo = false

    func startDemo() {
        guard !demo else { return }
        disconnect()
        demo = true
        devices = [Device(id: "demo", name: "Demo TV", host: "192.168.1.20", brand: .ANDROID_TV)]
        activeId = "demo"
        link = .ready
        tvOn = true
        tvVolume = TvVolume(level: 24, max: 100, muted: false)
        nowOn = NowOn(name: "Netflix", live: false, positionMs: 1_204_000, durationMs: 2_710_000)
    }

    /** Back to the real app: your saved TVs (none if you have none yet), connecting as usual. */
    func endDemo() {
        guard demo else { return }
        demo = false
        link = .idle; tvVolume = nil; nowOn = nil; muted = false; playing = false
        devices = store.loadDevices(); activeId = store.activeId
        if let d = active { connect(d, quiet: false, byUser: false) }
    }

    /* ------------------------------------------------- idle TV menus */

    private static let menuKeys: Set<RemoteKey> = [.settings, .input, .menu, .info, .guide, .chList, .subtitles, .audio]

    /**
     * A TV menu opened from here (settings, quick settings, inputs…) closes itself: 10 s with
     * nothing done in the app and Back is pressed once. Back, Home or Power end the watch, and
     * so does the screen behind changing (an input or app was picked and took the menu with it).
     */
    private func watchMenu(_ key: RemoteKey) {
        if !settings.autoClose || key == .back || key == .home || key == .power { menuUntil = nil; menuTask?.cancel(); menuTask = nil; return }
        if Self.menuKeys.contains(key) {
            menuBehind = nowOn?.name
            menuUntil = Date().addingTimeInterval(10)
            if menuTask == nil {
                menuTask = Task { [weak self] in
                    while let self, let until = self.menuUntil, !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        if let b = self.menuBehind, let n = self.nowOn?.name, n != b { self.menuUntil = nil; break }
                        if Date() >= until, self.menuUntil == until {
                            self.menuUntil = nil
                            if self.link == .ready { self.keys?.yield(.back); self.say("Closed the TV's menu (unused for 10 s)") }
                        }
                    }
                    self?.menuTask = nil
                }
            }
        } else { menuUsed() }
    }

    private func menuUsed() { if menuUntil != nil { menuUntil = Date().addingTimeInterval(10) } }

    /** Moves the shown volume at once, then asks the TV for the real value a moment later. */
    private func nudgeVolume(_ key: RemoteKey) {
        guard key == .volUp || key == .volDown || key == .mute else { return }
        if var v = tvVolume {
            switch key {
            case .volUp: v.level = min(v.max, v.level + 1); v.muted = false
            case .volDown: v.level = max(0, v.level - 1)
            default: v.muted.toggle()
            }
            tvVolume = v
        }
        refreshVolume(after: 0.7)
    }

    private func refreshVolume(after: Double) {
        volTask?.cancel()
        volTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(after * 1e9))
            guard !Task.isCancelled, let self, let a = self.adapter, let v = await a.readVolume() else { return }
            self.tvVolume = v; self.muted = v.muted
        }
    }

    /** Mirrors an edit of the search box on the TV: deletes what changed, types what's new. */
    func liveType(_ old: String, _ new: String) {
        guard active != nil else { say("Choose a TV first"); return }
        userAt = Date(); menuUsed()
        // Android TV takes the whole box at once (any characters).
        if adapter?.replacesText == true { textOps?.yield("\u{1}" + new); return }
        let o = Array(old), n = Array(new)
        var common = 0
        while common < o.count && common < n.count && o[common] == n[common] { common += 1 }
        for _ in 0..<(o.count - common) { textOps?.yield("\u{8}") }
        if n.count > common { textOps?.yield(String(n[common...])) }
    }

    func say(_ t: String, _ key: RemoteKey? = nil, action: ToastAction? = nil) {
        if key == nil { Trace.shared.log("toast", t) }
        toast = t; toastKey = key; toastAction = action
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(key != nil ? 1.1e9 : (action != nil ? 6e9 : 2.2e9) + 60e6 * Double(min(t.count, 90))))
            if Task.isCancelled { return }
            self?.toast = nil; self?.toastKey = nil; self?.toastAction = nil
        }
    }

    /* ------------------------------------------------------- connection */

    /** The link broke by itself: reconnect quietly, a few tries, waiting longer each time. */
    private func dropped(_ d: Device, _ a: RemoteAdapter) {
        guard adapter === a, activeId == d.id else { return }
        Trace.shared.log("link", "Connection to \(d.brand.label) at \(d.host) dropped (redial \(redials + 1))")
        adapter = nil
        guard redials < 4 else { link = .error; say("Lost connection to \(d.name)"); return }
        let wait = [0.3, 1.5, 4, 8][redials]
        redials += 1
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            guard let self, self.activeId == d.id, self.adapter == nil else { return }
            self.connect(d, quiet: true)
        }
    }

    /** Whether a failed connection gets a message (see [ConnectNotices]). */
    private var notices = ConnectNotices()

    func connect(_ d: Device) { connect(d, quiet: false) }

    /* ------------------------------------------------------- troubleshooting log */

    /** Settings › Troubleshooting log: starts a recording, headed by this iPhone's setup. */
    func startLog() {
        let s = settings
        let tvs = devices.map { d in
            "  \(d.id == activeId ? "*" : "-") \(d.brand.label) \"\(d.name)\"\(d.tvName.map { " (TV calls itself \"\($0)\")" } ?? "") at \(d.host) · paired: \(d.token != nil || d.pin != nil), wake address saved: \(d.mac != nil)"
        }.joined(separator: "\n")
        Trace.shared.start(header: "Phone Wi-Fi: \(Discovery.localPrefix() ?? "not on Wi-Fi") · link: \(link)\n" +
            "Settings: control \(s.controlStyle), theme \(s.theme), auto keyboard \(s.autoKeyboard)\n" +
            "TVs (* = current):\n\(tvs.isEmpty ? "  (none saved)" : tvs)")
        say("Recording. Do what went wrong, then stop it at the top of the screen.")
    }

    /** Stops the recording and opens the share sheet with the file. */
    func stopLogAndShare() {
        let started = Trace.shared.stop()
        Task.detached {
            let url = Trace.shared.export(started: started)
            await MainActor.run {
                guard let url else { self.say("The log is empty"); return }
                let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                share.setValue("Mini Remote troubleshooting log", forKey: "subject")
                guard let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else {
                    self.say("Couldn't open the share sheet"); return
                }
                var top = root
                while let p = top.presentedViewController, !p.isBeingDismissed { top = p }
                share.popoverPresentationController?.sourceView = top.view
                top.present(share, animated: true)
            }
        }
    }

    func discardLog() { Trace.shared.discard(); say("Log deleted") }

    /** What the connecting screen says while it works (e.g. looking for a TV that moved). */
    @Published private(set) var connectNote: String?

    /** A failure that may mean the TV is now at another address (not a refusal or a changed TV). */
    private static func mayHaveMoved(_ e: Error) -> Bool { !(e is CertChanged) && !(e is UserFacing) }

    /** Opens a link to [d] at its saved address, wired to the model. */
    private func open(_ d: Device) async throws -> RemoteAdapter {
        let a = try adapterFor(d,
            onToken: { tok in Task { @MainActor in self.updateDevice(d.id) { $0.token = tok } } },
            onPin: { pin in Task { @MainActor in self.updateDevice(d.id) { $0.pin = pin } } },
            askCode: { err in await self.askCode(d.name, err) })
        self.tvVolume = nil
        self.tvOn = nil
        a.onVolume = { v in Task { @MainActor in self.tvVolume = v; self.muted = v.muted } }
        a.onPower = { on in Task { @MainActor in if self.activeId == d.id { self.tvOn = on } } }
        a.onDropped = { [weak a] in Task { @MainActor in if let a { self.dropped(d, a) } } }
        // A text box got focus on the TV: the phone keyboard opens if the phone is what's
        // driving it (something sent from here in the last 20 s), not the physical remote.
        (a as? AndroidTvAdapter)?.onKeyboard = { Task { @MainActor in
            if self.settings.autoKeyboard && Date().timeIntervalSince(self.lastTxAt) < 20 { self.keyboardAsk += 1 }
        } }
        do { try await a.connect() } catch { a.close(); throw error }
        return a
    }

    /** Whether [found] looks like the saved TV [d] (same brand and the same, non-generic name). */
    private func sameTv(_ d: Device, _ found: Device) -> Bool {
        found.brand == d.brand && !Discovery.generic(found.name)
            && (found.name.caseInsensitiveCompare(d.name) == .orderedSame || found.name.caseInsensitiveCompare(d.tvName ?? "") == .orderedSame)
    }

    /**
     * The TV didn't answer at its saved address. Home routers hand out new addresses, so look for
     * it on the Wi-Fi (like the Google TV app does) and, if it's there, connect at its new address
     * with the pairing kept: no code, no second entry in the list. A paired TV proves it's the same
     * one with its certificate; an unpaired one must have the same name.
     */
    private func relocate(_ d: Device) async -> (Device, RemoteAdapter)? {
        guard Discovery.localPrefix() != nil else { return nil }
        connectNote = "Looking for \(d.name) on your Wi-Fi…"
        defer { connectNote = nil }
        let taken = Set(devices.filter { $0.id != d.id }.map(\.host))
        let near = await Discovery.scan().filter { $0.brand == d.brand && $0.host != d.host && !taken.contains($0.host) }
        if Task.isCancelled { return nil }
        Trace.shared.log("link", "Looking for \(d.name) on the Wi-Fi: \(near.count) \(d.brand.label) TV(s) at other addresses \(near.map(\.host))")
        let named = near.filter { sameTv(d, $0) }
        let others = d.pin != nil ? near.filter { !sameTv(d, $0) } : []
        for c in (named + others).prefix(3) {
            var m = d; m.host = c.host
            connectNote = "Found \(d.name) at a new address. Connecting…"
            do {
                let a = try await open(m)
                if Task.isCancelled { a.close(); return nil }
                updateDevice(d.id) { $0.host = c.host; if $0.tvName == nil, !Discovery.generic(c.name) { $0.tvName = c.name } }
                Trace.shared.log("link", "Found \(d.name) at its new address \(c.host)")
                return (m, a)
            } catch { Trace.shared.error("link", "Not it at \(c.host)", error); continue }
        }
        return nil
    }

    /** The TV isn't there: short enough to read whole in a toast. */
    private func cantReach(_ d: Device) -> String {
        Discovery.localPrefix() == nil ? "Your iPhone isn't on Wi-Fi" : "Can't reach \(d.name). Is it turned on?"
    }

    /**
     * [quiet]: a redial, tried a few times before giving up. [byUser]: someone asked for this TV and
     * is waiting for the answer (nil = not a redial); otherwise a failure only shows on the remote.
     */
    private func connect(_ d0: Device, quiet: Bool, byUser: Bool? = nil) {
        // Always the saved copy: a reconnect must carry the pin and token saved since (or the TV asks to pair again).
        let d = devices.first { $0.id == d0.id } ?? d0
        if d.id != appsFor { tvApps = []; appsFor = nil }
        nowOn = nil
        connectTask?.cancel()
        adapter?.close(); adapter = nil
        link = .connecting
        lastError = nil
        connectNote = nil
        Trace.shared.log("link", "Connecting to \(d.brand.label) \"\(d.name)\" at \(d.host)\(quiet ? " (quietly)" : "") · paired: \(d.token != nil || d.pin != nil)")
        let started = Date()
        connectTask = Task { [weak self] in
            guard let self else { return }
            @MainActor func finish(_ a: RemoteAdapter, _ d: Device) {
                self.adapter = a
                self.link = .ready
                self.redials = 0
                self.notices.connected()
                self.refreshVolume(after: 0)
                Task { if let on = await a.isOn(), self.adapter === a { self.tvOn = on } }
                // Remember the TV's network address so it can be woken later.
                if d.mac == nil { Task { if let m = await a.macAddress() { self.updateDevice(d.id) { $0.mac = m } } } }
                self.fetchName(d)
                if !quiet { self.feel.fire(.success) }
            }
            do {
                let a = try await self.open(d)
                if Task.isCancelled { a.close(); return }
                Trace.shared.log("link", "Connected to \(d.host) in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
                finish(a, d)
            } catch {
                if Task.isCancelled { return }
                Trace.shared.error("link", "Connect to \(d.host) failed after \(Int(Date().timeIntervalSince(started) * 1000)) ms", error)
                let movable = Self.mayHaveMoved(error)
                if quiet && self.redials < 4 && movable {
                    let wait = [0.3, 1.5, 4, 8][self.redials]
                    self.redials += 1
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
                    if self.activeId == d.id && !Task.isCancelled { self.connect(d, quiet: true) }
                    return
                }
                if movable, let moved = await self.relocate(d) {
                    if Task.isCancelled { moved.1.close(); return }
                    finish(moved.1, moved.0)
                    return
                }
                if Task.isCancelled { return }
                // A quick refusal shouldn't flash: the connecting state stays up for a moment.
                let shown = Date().timeIntervalSince(started)
                if shown < 0.9 { try? await Task.sleep(nanoseconds: UInt64((0.9 - shown) * 1e9)) }
                if Task.isCancelled { return }
                self.link = .error
                let msg: String
                let u = error as? UserFacing
                if u?.noAnswer == true {
                    // LG and Samsung wait for Yes / Allow on the TV, so a timeout there is usually that.
                    msg = d.brand == .LG || d.brand == .SAMSUNG
                        ? "No answer from \(d.name). If the TV asks, choose \(d.brand == .LG ? "Yes" : "Allow")."
                        : self.cantReach(d)
                } else if let u { msg = u.message }
                else if error is CertChanged { msg = "\(d.name)'s certificate changed. Remove and add it again if you reset it." }
                else if let u = error as? URLError, u.code.rawValue <= -1200 && u.code.rawValue >= -1206 {
                    msg = "\(d.name) answered, but the secure connection failed."
                } else { msg = self.cantReach(d) }
                self.lastError = msg
                let repair = u?.repair == true
                if !repair && self.waking(d) { return } // Turn on has its own messages
                let needsUser = (u != nil && u?.noAnswer != true) || error is CertChanged
                guard self.notices.shouldShow(d.id, msg, byUser: byUser ?? !quiet, needsUser: needsUser) else {
                    Trace.shared.log("link", "Not shown: \(msg)"); return
                }
                self.say(msg, action: repair ? ToastAction(label: "Re-pair") { [weak self] in self?.repair(d) } : nil)
                self.feel.fire(.error)
            }
        }
    }

    /** Back in the app: pick up the TV again by itself, as a remote should. */
    func resumed() {
        guard !demo, let d = active, link != .ready, link != .connecting, pairPrompt == nil else { return }
        redials = 0
        connect(d, quiet: true)
    }

    func disconnect() {
        connectTask?.cancel()
        adapter?.close(); adapter = nil
        tvOn = nil
        codeAnswer?.resume(returning: nil); codeAnswer = nil
        pairPrompt = nil
        link = .idle
    }

    private func askCode(_ tvName: String, _ error: String?) async -> String? {
        await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            codeAnswer?.resume(returning: nil)
            codeAnswer = c
            pairPrompt = PairPrompt(tvName: tvName, error: error)
        }
    }

    func answerCode(_ code: String?) {
        let c = codeAnswer
        codeAnswer = nil
        pairPrompt = nil
        c?.resume(returning: code)
    }

    func select(_ d: Device) { activeId = d.id; store.activeId = d.id; connect(d) }

    private func updateDevice(_ id: String, _ change: (inout Device) -> Void) {
        devices = devices.map { var d = $0; if d.id == id { change(&d) }; return d }
        store.saveDevices(devices)
    }

    /**
     * Saves a found TV and connects to it. A TV that's already saved (same address and brand, or
     * the same named TV now at another address) keeps its entry and pairing instead of doubling.
     * Returns the id of the entry used.
     */
    @discardableResult
    func addAndSelect(_ d: Device) -> String {
        let sameHost = devices.first { $0.host == d.host && $0.brand == d.brand }
        let named = devices.filter { sameTv($0, d) }
        if let keep = sameHost ?? (named.count == 1 ? named.first : nil) {
            updateDevice(keep.id) { $0.host = d.host; if $0.tvName == nil, !Discovery.generic(d.name) { $0.tvName = d.name } }
            found = found.filter { $0.host != d.host }
            select(devices.first { $0.id == keep.id } ?? keep)
            return keep.id
        }
        // One entry per address: a TV first saved under the wrong brand is replaced, not doubled.
        var n = d
        if !Discovery.generic(d.name) { n.tvName = d.name }
        // A Dish SMRT Hub (Android TV box) starts in Dish TV mode.
        if n.box == nil, n.isDishHub { n.box = "dish" }
        devices = devices.filter { $0.id != n.id && $0.host != n.host } + [n]
        store.saveDevices(devices)
        found = found.filter { $0.host != n.host }
        select(n)
        return n.id
    }

    /// True while a typed-in address is being checked.
    @Published private(set) var checkingManual = false

    /// Checks a typed-in address before saving it: is something there, and which TV is it?
    /// [brand] nil = work it out. Returns an error to show, or the saved device (pairing starts).
    /// A TV already saved at that address with the same brand keeps its pairing.
    func addManual(_ host: String, _ brand: Brand?) async -> (String?, Device?) {
        guard let h = HostValidator.normalize(host) else { return ("Enter the TV's address as four numbers, like 192.168.1.20.", nil) }
        guard HostValidator.isPrivateIPv4(h) else {
            return ("That isn't a home Wi-Fi address. TV addresses start with 192.168, 10 or 172.16 to 172.31.", nil)
        }
        guard !checkingManual else { return (nil, nil) }
        checkingManual = true
        defer { checkingManual = false }
        switch await Discovery.check(h, brand) {
        case .tv(let found):
            let id = addAndSelect(devices.first(where: { $0.id == found.id }) ?? found)
            let d = devices.first { $0.id == id } ?? found
            fetchName(d)
            return (nil, d)
        case .silent:
            return ("Nothing answered at \(h). Check the TV is on, the address matches Settings › Network on the TV, and this iPhone is on the same Wi-Fi.", nil)
        case .unknown:
            return (brand == nil ? "Something answered at \(h), but it doesn't look like a TV. Choose the TV's brand and try again."
                    : "Something answered at \(h), but not like a \(brand!.label) TV. Check the address and brand.", nil)
        }
    }

    /**
     * Replaces a placeholder name ("LG TV", "Google TV"…) with the name set on the TV, when it says,
     * and remembers that name so the TV can be found again if its address changes.
     */
    func fetchName(_ d: Device) {
        let saved = devices.first { $0.id == d.id } ?? d
        guard Discovery.generic(saved.name) || saved.tvName == nil else { return }
        Task { [weak self] in
            guard let n = await Discovery.nameOf(saved.host, saved.brand), let self,
                  self.devices.contains(where: { $0.id == d.id }) else { return }
            self.updateDevice(d.id) {
                if Discovery.generic($0.name) { $0.name = n }
                if !Discovery.generic(n) { $0.tvName = n }
            }
        }
    }

    /**
     * Dish TV mode: the TV has a Dish TV box and is showing it (on its HDMI input or live TV),
     * or can't say what it shows. Home then keeps only what a DTH remote has.
     */
    var boxMode: Bool {
        guard active?.hasBox == true else { return false }
        guard let n = nowOn else { return true }
        return n.live || n.name.isEmpty
    }

    func setBox(_ id: String, _ on: Bool) {
        updateDevice(id) { $0.box = on ? "dish" : nil }
        feel.fire(.press)
    }

    func rename(_ id: String, _ name: String) {
        let n = String(name.trimmingCharacters(in: .whitespaces).prefix(30))
        if !n.isEmpty { updateDevice(id) { $0.name = n } }
    }

    /** Forgets the pairing with this TV and connects again, so it shows a new code to enter. */
    func repair(_ d: Device) {
        toastTask?.cancel(); toast = nil; toastKey = nil; toastAction = nil
        updateDevice(d.id) { $0.pin = nil; $0.token = nil }
        activeId = d.id; store.activeId = d.id
        connect(d, quiet: false)
    }

    func remove(_ d: Device) {
        devices = devices.filter { $0.id != d.id }
        store.saveDevices(devices)
        if activeId == d.id { disconnect(); activeId = nil; store.activeId = nil }
    }

    func markLocalSeen() { store.localSeen = true }

    func scan() {
        guard !scanning else { return }
        scanning = true; found = []
        Task { [weak self] in
            // Each TV shows up as soon as it's found.
            let list = await Discovery.scan { [weak self] d in
                Task { @MainActor [weak self] in
                    guard let self, self.isNew(d), !self.found.contains(where: { $0.host == d.host }) else { return }
                    self.found.append(d)
                }
            }
            guard let self else { return }
            self.healMoved(list)
            self.found = list.filter { self.isNew($0) }
            self.scanning = false
        }
    }

    /** Not one of the saved TVs (at its address, or the same named TV at a new one). */
    private func isNew(_ d: Device) -> Bool {
        !devices.contains { $0.host == d.host } && devices.filter { sameTv($0, d) }.count != 1
    }

    /** A saved TV found at a new address (and not connected right now) moves there quietly. */
    private func healMoved(_ list: [Device]) {
        for f in list where !devices.contains(where: { $0.host == f.host }) {
            let named = devices.filter { sameTv($0, f) }
            guard named.count == 1, let d = named.first, !(d.id == activeId && link == .ready) else { continue }
            updateDevice(d.id) { $0.host = f.host }
            if d.id == activeId && link == .error { connect(devices.first { $0.id == d.id } ?? d, quiet: true) }
        }
    }

    /* ------------------------------------------------------- run on TV */

    private func act(_ fail: String, _ block: @escaping (RemoteAdapter) async throws -> Void) {
        if demo { say("Demo: nothing is sent to a TV"); return }
        guard let d = active else { feel.fire(.error); say("Choose a TV first"); return }
        guard let a = adapter, link == .ready else {
            feel.fire(.error)
            if link == .connecting { say("Still connecting to \(d.name)") } else { say("Reconnecting to \(d.name)"); connect(d) }
            return
        }
        Task { [weak self] in
            do { try await block(a); self?.txCount += 1 } catch {
                Trace.shared.error("act", fail, error)
                self?.feel.fire(.error)
                self?.say((error as? UserFacing)?.message ?? fail)
            }
        }
    }

    /** Opens the TV's own search screen where the TV has a key for it (Roku, Android TV). */
    func openTvSearch() {
        // Google TV's Search key starts the voice assistant, not a text box: Roku only.
        guard let a = adapter, link == .ready, active?.brand == .ROKU else { return }
        Task { try? await a.send(.voice) }
    }

    /** Android TV: search an app straight from the phone (YouTube, Play Store). */
    var searchesApps: Bool { active?.brand == .ANDROID_TV }

    func searchIn(_ whereTo: String, _ q: String) {
        let s = q.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, let e = s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return }
        let link = whereTo == "youtube" ? "https://www.youtube.com/results?search_query=\(e)" : "market://search?q=\(e)&c=apps"
        say("Searching \(whereTo == "youtube" ? "YouTube" : "Play Store") for \(s)")
        act("Couldn't search") { try await $0.launchApp(link) }
    }

    /** Runs the search: Roku searches for it; other TVs press Enter in their box (after the typing). */
    func submitSearch(_ text: String) {
        guard active != nil else { say("Choose a TV first"); return }
        if active?.brand == .ROKU { search(text); return }
        textOps?.yield("\u{2}")
    }

    /** Clears the TV's box: all of it, not only what was typed from here. */
    func clearTvBox(_ typed: Int) { if active != nil { textOps?.yield("\u{3}\(typed)") } }

    func typeText(_ t: String) { act("Couldn't type") { try await $0.typeText(t) }; feel.fire(.success) }
    func backspace() { act("Couldn't delete") { try await $0.backspace() } }
    func search(_ q: String) {
        let s = q.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        say("Searching for \(s)")
        act("Couldn't search") { try await $0.search(s) }
    }

    func followNowOn(_ on: Bool) {
        nowTask?.cancel(); nowTask = nil
        guard on else { return }
        nowTask = Task { [weak self] in
            while !Task.isCancelled {
                if let self, let a = self.adapter, self.link == .ready {
                    do { self.nowOn = try await a.nowOn() } catch {
                        if let u = error as? UserFacing, u.unsupported { self.nowOn = nil; return }
                    }
                }
                try? await Task.sleep(nanoseconds: 3_500_000_000)
            }
        }
    }

    /* ---------------------------------------------------- apps, channels */

    func refreshApps(force: Bool = false) {
        guard let a = adapter, let id = activeId, link == .ready else { if force { say("Connect a TV first") }; return }
        if appsLoading { if force { say("Loading…") }; return }
        if !force && appsFor == id { return }
        appsLoading = true
        let before = tvApps
        Task { [weak self] in
            guard let self else { return }
            do {
                self.tvApps = try await a.listApps().sorted { $0.name.lowercased() < $1.name.lowercased() }
                self.appsFor = id
                if force { self.say(self.tvApps == before ? "Up to date" : "\(self.tvApps.count) apps") }
            } catch {
                self.appsFor = id
                if force { self.say((error as? UserFacing)?.unsupported == true ? "Up to date" : "Couldn't load apps") }
            }
            self.appsLoading = false
        }
    }

    func launchApp(_ name: String, _ id: String) { launchFirst(name) { _ in [id] } }

    /**
     * Opens the first id `resolve` gives that the TV has. A TV that reports a missing app (LG)
     * moves on to the next id; the toast names the app instead of showing the TV's raw error.
     * `resolve` runs once connected, so it can load the TV's app list first.
     */
    private func launchFirst(_ name: String, _ resolve: @escaping (RemoteAdapter) async throws -> [String]) {
        feel.fire(.press); say(name)
        act("Couldn't open \(name)") { [weak self] a in
            guard let self else { return }
            let ids = try await resolve(a)
            let listed = self.appsFor == self.activeId && ids.contains { id in self.tvApps.contains { $0.id == id } }
            var failed: LaunchFailed?
            for id in ids {
                Trace.shared.log("app", "Open \(name): trying \(id)")
                do { try await a.launchApp(id); return } catch is NotInstalled { Trace.shared.log("app", "\(id) isn't installed"); continue } catch let e as LaunchFailed { Trace.shared.error("app", "\(id) didn't open", e); if failed == nil { failed = e } }
            }
            if let f = failed { throw UserFacing("The TV couldn't open \(name)" + (f.detail.isEmpty ? "" : " (\(f.detail))")) }
            throw UserFacing(listed ? "\(name) is on the TV but isn't installed yet. Open it once on the TV to finish installing it."
                                    : "\(name) isn't installed on this TV. Install it from the TV's app store.")
        }
    }

    /** A popular app: the id this TV lists it under (loading the TV's list first if needed), else the catalog's ids. */
    func launchCatalog(_ c: CatalogApp) {
        guard let brand = active?.brand else { feel.fire(.error); say("Choose a TV first"); return }
        if brand == .ANDROID_TV {
            guard let id = c.link ?? c.ids[brand] else { feel.fire(.error); say("\(c.name) isn't set up for this TV. Add it with its app ID."); return }
            launchFirst(c.name) { _ in [id] }
            return
        }
        launchFirst(c.name) { [weak self] a in
            guard let self else { return [] }
            let tvId = self.activeId
            if self.appsFor != tvId, let list = try? await a.listApps(), self.activeId == tvId {
                self.tvApps = list.sorted { $0.name.lowercased() < $1.name.lowercased() }; self.appsFor = tvId
            }
            let known = self.appsFor == self.activeId ? self.tvApps : []
            if let on = Catalog.onTv(c, brand, known) { return [on.id] }
            if !known.isEmpty { throw UserFacing("\(c.name) isn't installed on this TV. Install it from the TV's app store.") }
            let ids = Catalog.ids(c, brand)
            if ids.isEmpty { throw UserFacing("\(c.name) isn't set up for this TV. Add it with its app ID.") }
            return ids
        }
    }

    func openStore(_ name: String, _ id: String) {
        feel.fire(.press); say("Opening \(name) in the TV's store")
        act("Couldn't open the store") { try await $0.openStore(id) }
    }

    func installed(_ c: CatalogApp) -> Bool? {
        guard let brand = active?.brand, !tvApps.isEmpty else { return nil }
        return Catalog.onTv(c, brand, tvApps) != nil
    }

    func tune(_ name: String, _ number: String) {
        feel.fire(.press); say("\(number) · \(name)")
        act("Couldn't change the channel") { try await $0.tuneChannel(number) }
    }

    func launch(_ s: Shortcut) {
        if s.kind == .channel { tune(s.name, s.value); return }
        guard let b = s.brand else {
            if let c = Catalog.byKey(s.value) { launchCatalog(c) } else { say("\(s.name) isn't available any more") }
            return
        }
        if active?.brand != b { feel.fire(.error); say("\(s.name) was saved from a \(b.label) TV"); return }
        launchApp(s.name, s.value)
    }

    private func saveShortcuts(_ l: [Shortcut]) { shortcuts = l; store.saveShortcuts(l) }
    func replaceShortcuts(_ l: [Shortcut]) { saveShortcuts(l) }

    private func roomToPin() -> Bool {
        if shortcuts.filter(\.pinned).count < maxPinned { return true }
        feel.fire(.error); say("Quick access is full (\(maxPinned)). Remove one first.")
        return false
    }

    func addShortcut(_ kind: ShortcutKind, _ name: String, _ value: String, pin pin0: Bool) {
        let pin = pin0 && shortcuts.filter(\.pinned).count < maxPinned
        let s = Shortcut(id: "s\(Int(Date().timeIntervalSince1970 * 1000))", kind: kind, name: String(name.trimmingCharacters(in: .whitespaces).prefix(30)),
                         value: value.trimmingCharacters(in: .whitespaces), brand: kind == .app ? active?.brand : nil, pinned: pin, added: true)
        saveShortcuts(shortcuts + [s])
        feel.fire(.success); say(pin0 && !pin ? "Added (quick access is full)" : "Added \(s.name)")
    }

    func pinnedCatalog(_ c: CatalogApp) -> Shortcut? { shortcuts.first { $0.kind == .app && $0.brand == nil && $0.value == c.key } }
    func pinnedTvApp(_ a: TvApp) -> Shortcut? { shortcuts.first { $0.kind == .app && $0.brand == active?.brand && $0.value == a.id } }

    func pinCatalog(_ c: CatalogApp) {
        guard pinnedCatalog(c) == nil else { say("Already in quick access"); return }
        guard roomToPin() else { return }
        saveShortcuts(shortcuts + [Shortcut(id: "c\(Int(Date().timeIntervalSince1970 * 1000))", kind: .app, name: c.name, value: c.key, pinned: true)])
        say("\(c.name) added to quick access")
    }

    func pinTvApp(_ a: TvApp) {
        guard let b = active?.brand else { return }
        guard pinnedTvApp(a) == nil else { say("Already in quick access"); return }
        guard roomToPin() else { return }
        saveShortcuts(shortcuts + [Shortcut(id: "t\(Int(Date().timeIntervalSince1970 * 1000))", kind: .app, name: a.name, value: a.id, brand: b, icon: a.icon, pinned: true)])
        say("\(a.name) added to quick access")
    }

    func setPinned(_ s: Shortcut, _ pinned: Bool) {
        if pinned && !s.pinned && !roomToPin() { return }
        saveShortcuts(!pinned && !s.added ? shortcuts.filter { $0.id != s.id } : shortcuts.map { var x = $0; if x.id == s.id { x.pinned = pinned }; return x })
        say(pinned ? "\(s.name) added to quick access" : "\(s.name) removed from quick access")
    }

    func removeShortcut(_ s: Shortcut) { saveShortcuts(shortcuts.filter { $0.id != s.id }); say("Removed \(s.name)") }

    func movePinned(_ s: Shortcut, _ by: Int) {
        var pinned = shortcuts.filter(\.pinned)
        guard let i = pinned.firstIndex(where: { $0.id == s.id }), pinned.indices.contains(i + by) else { return }
        let item = pinned.remove(at: i); pinned.insert(item, at: i + by)
        saveShortcuts(pinned + shortcuts.filter { !$0.pinned })
    }

    /* ---------------------------------------------------------- settings */

    func update(_ s: Settings) {
        chosen = chosen.keeping(s, inUse: settings)
        settings = chosen.allowed(Unlocks.shared.level)
        store.saveSettings(chosen)
        applyFeel()
        UIApplication.shared.isIdleTimerDisabled = s.keepAwake
    }

    private func applyFeel() {
        feel.haptics = settings.haptics; feel.sound = settings.sound
        feel.strength = settings.hapticStrength; feel.level = settings.soundLevel
    }

    func forgetAllTvs() {
        disconnect()
        devices = []; store.saveDevices([])
        activeId = nil; store.activeId = nil
        tvApps = []; appsFor = nil; nowOn = nil
        ClientIdentity.reset()
        say("All TVs forgotten")
    }

    func eraseAll() {
        forgetAllTvs()
        store.clearAll()
        shortcuts = []
        chosen = Settings(); settings = chosen; applyFeel()
        Task { await Unlocks.shared.refresh() }
        Trace.shared.discard()
        Logos.clear()
        say("All data erased")
    }
}

/* ------------------------------------------------ wake, voice, more */

extension RemoteModel {
    /**
     * The power key: opens the "Turn on?" sheet (ask(true)) or the "Turn off?" one (ask(false)).
     * Not connected: Turn on. Connected: asks the TV whether it's on (where it can tell); off
     * (standby, still on the network) is Turn on; on, or it can't tell, is Turn off.
     */
    func powerTap(ask: @escaping (_ off: Bool) -> Void) {
        if demo { ask(false); return }
        guard active != nil else { say("Choose a TV first"); return }
        guard let a = adapter, link == .ready else { ask(true); return }
        // Ask the TV, but wait at most 1.5 s: past that, go by what it last said.
        final class Decided { var done = false }
        let once = Decided()
        let decide: (Bool?) -> Void = { [weak self] fresh in
            guard let self, !once.done, self.adapter === a else { return }
            once.done = true
            if let fresh { self.tvOn = fresh }
            ask(self.tvOn == false)
        }
        Task { decide(await a.isOn()) }
        Task { try? await Task.sleep(nanoseconds: 1_500_000_000); decide(nil) }
    }

    /** Where to allow waking over the network, said when a TV in standby didn't wake. */
    private func wakeHint(_ d: Device) -> String {
        switch d.brand {
        case .LG: return "\(d.name) didn't turn on. On the TV, turn on TV On With Mobile (Settings › General › External Devices). On 2025 and newer sets: Settings › Support › IP control settings › Wake on LAN."
        case .SAMSUNG: return "\(d.name) didn't turn on. On the TV, turn on Power On with Mobile (Settings › Connection › Network › Expert Settings; under General on sets before 2022)."
        case .ROKU: return "\(d.name) didn't turn on. On the TV, turn on Fast TV start (Settings › System › Power)."
        case .ANDROID_TV: return "\(d.name) didn't answer. Use its own remote this time. If it keeps happening, turn on Network standby or Remote start in the TV's settings."
        default: return "\(d.name) didn't turn on. Use the TV's own remote this time."
        }
    }

    /** True while a Turn on is trying to reach [d]: its connect attempts fail quietly. */
    fileprivate func waking(_ d: Device) -> Bool { wakingId == d.id && wakeTask != nil }

    /** Linked to the TV: waits up to [seconds] for it to say whether it's on (Android TV says so just after connecting). */
    private func powerState(_ a: RemoteAdapter, seconds: Double = 2.5) async -> Bool? {
        let end = Date().addingTimeInterval(seconds)
        while true {
            if let on = await a.isOn() { return on }
            if adapter !== a || Date() >= end { return nil }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    /**
     * Turns the TV on. Linked to it in standby: its own power-on. Not linked (the app just opened,
     * or the TV was just plugged in and the link dropped): Wake-on-LAN if its network address is
     * known, and keep connecting for up to 40 s; once linked, a TV that says it's in standby is
     * turned on over that link. This is what makes a first press work: before, a TV with no saved
     * network address (every Android TV) gave up without trying to connect.
     */
    func wake() {
        guard let d = active else { say("Choose a TV first"); return }
        feel.fire(.heavy)
        wakeTask?.cancel()
        wakingId = d.id
        wakeSeq += 1
        let seq = wakeSeq
        wakeTask = Task { [weak self] in
            guard let self else { return }
            defer { if self.wakeSeq == seq { self.wakeTask = nil; self.wakingId = nil } }
            let mac = d.mac
            /** Wake-on-LAN, when the TV's network address is known. */
            @MainActor func magic() async -> Bool {
                guard let mac else { return false }
                let host = self.devices.first { $0.id == d.id }?.host ?? d.host
                return await Task.detached { Wol.wake(mac: mac, host: host) }.value
            }
            /** Linked: true once the TV is on, or turns itself on now. False: it's in standby and can't. */
            @MainActor func onOrTurnOn(_ a: RemoteAdapter) async -> Bool {
                switch await self.powerState(a) {
                case true?: self.tvOn = true; return true
                case false?:
                    guard await a.powerOn() else { return false }
                    self.tvOn = true; self.say("Turning on \(d.name)"); return true
                case nil:
                    // It can't tell: it answered, so it's most likely awake. Wake-on-LAN too, in case it's in standby.
                    _ = await magic()
                    if self.tvOn == nil { self.tvOn = true }
                    return true
                }
            }
            /** Linked in standby, with Wake-on-LAN sent: wait for the TV to say it's on. */
            @MainActor func awaitOn(_ a: RemoteAdapter) async {
                for _ in 0..<6 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard self.adapter === a, !Task.isCancelled else { return }
                    if await a.isOn() == true { self.tvOn = true; return }
                }
                self.say(self.wakeHint(d))
            }

            if self.link == .ready, let a = self.adapter {
                if await onOrTurnOn(a) { return }
                guard await magic() else { self.say(self.wakeHint(d)); return }
                self.say("Turning on \(d.name)…")
                await awaitOn(a); return
            }

            var sent = await magic()
            self.say(sent ? "Waking \(d.name)…" : "Turning on \(d.name)…")
            // A TV joins the network a few seconds after waking; one just plugged in can take much longer.
            let until = Date().addingTimeInterval(40)
            var tick = 0
            while Date() < until {
                if Task.isCancelled || self.activeId != d.id { return }
                if self.link == .ready, let a = self.adapter {
                    if await onOrTurnOn(a) { return }
                    guard sent else { self.say(self.wakeHint(d)); return }
                    await awaitOn(a); return
                }
                if self.link != .connecting { self.redials = 0; self.connect(d, quiet: true) }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                // The packet can be missed while the TV's network is still starting: send it again.
                tick += 1
                if tick % 4 == 0, mac != nil { sent = await magic() || sent }
            }
            if self.link != .ready, !Task.isCancelled {
                self.say(mac == nil && d.brand != .ANDROID_TV
                    ? "Couldn't reach \(d.name). Turn it on with its own remote once; after that the app can wake it."
                    : self.wakeHint(d))
            }
        }
    }

    /**
     * Voice to the TV's Assistant (Android TV): Search, answer the TV's voice session, then the
     * iPhone's mic as 16-bit mono 8 kHz PCM in 20 KB messages (TVs ignore small ones). It stops
     * when the TV hears the end of speech, when you let go / tap again, after 2.5 s of quiet once
     * you've spoken, or at 12 s. If the TV doesn't open a session, Search opens in Voice mode.
     */
    /**
     * Opens the Assistant screen and starts listening. It stays up across questions (tap its mic
     * to ask a follow-up, like holding the TV remote's Assistant key) until it's closed.
     */
    func openAssistant() {
        guard let d = active, link == .ready else { say("Choose a TV first"); return }
        if d.brand == .ANDROID_TV, adapter is AndroidTvAdapter { assistant = true }
        if voiceSession == nil { voiceStart() }
    }

    /** Closes the Assistant screen: stops listening. */
    func closeAssistant() { voiceStop(); assistant = false }

    func voiceStart() {
        guard let d = active, link == .ready else { say("Choose a TV first"); return }
        // LG keeps voice to its own remote's mic: listen on the iPhone and type it into LG's Search.
        if d.brand == .LG, let lg = adapter as? LgAdapter { Task { await lg.openSearch() }; voiceTyping += 1; return }
        guard let a = adapter as? AndroidTvAdapter, d.brand == .ANDROID_TV else { press(.voice); return }
        if voiceSession != nil { voiceStop(); return }
        Task {
            let granted = await AVAudioApplication.requestRecordPermission()
            guard granted else { assistant = false; say("Allow the microphone to talk to the TV"); return }
            guard let id = await a.voiceBegin() else { assistant = false; voiceTyping += 1; return }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                try session.setActive(true)
                let engine = AVAudioEngine()
                let input = engine.inputNode
                let inFmt = input.outputFormat(forBus: 0)
                guard let outFmt = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 8000, channels: 1, interleaved: true),
                      let conv = AVAudioConverter(from: inFmt, to: outFmt) else { await a.voiceEnd(id); return }
                let buf = VoiceBuffer()
                input.installTap(onBus: 0, bufferSize: 2048, format: inFmt) { pcm, _ in
                    let cap = AVAudioFrameCount(Double(pcm.frameLength) * 8000 / inFmt.sampleRate) + 16
                    guard let out = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: cap) else { return }
                    var fed = false
                    conv.convert(to: out, error: nil) { _, status in
                        if fed { status.pointee = .noDataNow; return nil }
                        fed = true; status.pointee = .haveData; return pcm
                    }
                    guard let ch = out.int16ChannelData, out.frameLength > 0 else { return }
                    let n = Int(out.frameLength)
                    var sum: Double = 0
                    for i in 0..<n { let v = Double(ch[0][i]); sum += v * v }
                    let chunk = buf.add(Data(bytes: ch[0], count: n * 2), rms: (sum / Double(n)).squareRoot())
                    if let chunk { Task { await a.voiceChunk(id, chunk) } }
                }
                try engine.start()
                voiceSession = (engine, id, a, buf)
                listening = true
                // Cleared in voiceStop, so holding self here is only for the session.
                a.onVoiceDone = { Task { @MainActor in if self.voiceSession?.id == id { self.voiceStop() } } }
                say("Listening…", .voice)
                let start = Date()
                while voiceSession?.id == id {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    let quiet = buf.heard && Date().timeIntervalSince(buf.lastLoud) > 2.5
                    if quiet || Date().timeIntervalSince(start) > 12 { voiceStop(); break }
                }
            } catch { await a.voiceEnd(id) }
        }
    }

    func voiceStop() {
        guard let v = voiceSession else { return }
        voiceSession = nil
        listening = false
        v.engine.inputNode.removeTap(onBus: 0)
        v.engine.stop()
        v.adapter.onVoiceDone = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let rest = v.buffer.flush()
        Task {
            if let rest { await v.adapter.voiceChunk(v.id, rest) }
            await v.adapter.voiceEnd(v.id)
        }
    }

    func loadInputs() {
        guard let a = adapter, link == .ready else { return }
        Task { inputs = await a.listInputs() }
    }

    func switchInput(_ i: TvInput) {
        guard let a = adapter else { say("Choose a TV first"); return }
        feel.fire(.press); say(i.name)
        Task { do { try await a.switchInput(i.id); txCount += 1 } catch { say((error as? UserFacing)?.message ?? "Couldn't switch input") } }
    }

    /** Turns the TV off after [minutes] while the app is running; nil turns the timer off. */
    func setSleep(_ minutes: Int?) {
        sleepTask?.cancel(); sleepTask = nil
        guard let minutes else { sleepAt = nil; say("Sleep timer off"); return }
        let at = Date().addingTimeInterval(Double(minutes) * 60)
        sleepAt = at
        say("TV turns off in \(minutes) min")
        sleepTask = Task {
            while Date() < at { try? await Task.sleep(nanoseconds: 1_000_000_000); if Task.isCancelled { return } }
            sleepAt = nil
            if let d = active { if link != .ready { connect(d, quiet: false, byUser: false) }; try? await Task.sleep(nanoseconds: 1_500_000_000); press(.power, quiet: true) }
        }
    }

    /** From Siri / Shortcuts: opens a Quick access or catalog app by name once the TV is connected. */
    func openByName(_ name: String) {
        Task {
            if link != .ready, let d = active, link != .connecting { connect(d, quiet: false, byUser: false) }
            for _ in 0..<100 { if link == .ready { break }; try? await Task.sleep(nanoseconds: 100_000_000) }
            guard link == .ready else { say("Couldn't reach the TV"); return }
            let n = name.lowercased()
            if let s = shortcuts.first(where: { $0.kind == .app && $0.name.lowercased() == n }) { launch(s); return }
            if let c = Catalog.apps.first(where: { $0.name.lowercased() == n || $0.key == n }) { launchCatalog(c); return }
            if let t = tvApps.first(where: { $0.name.lowercased().contains(n) }) { launchApp(t.name, t.id); return }
            say("Couldn't find \(name) on the TV")
        }
    }
}

#if DEBUG
// Screenshot mode (Debug builds only): a pretend TV that's connected, a few apps, nothing saved.
extension RemoteModel {
    /** The pretend TV in another state: out of reach, connecting, none at all, or with a very long title. */
    func screenshotState(_ state: String) {
        if state == "twopages" { return }
        if state == "longname" {
            nowOn = NowOn(name: "The Lord of the Rings: The Rings of Power", live: false, positionMs: 1_204_000, durationMs: 2_710_000)
            return
        }
        link = state == "connecting" ? .connecting : state == "notv" ? .idle : .error
        tvVolume = nil; nowOn = nil
        if state == "notv" { devices = []; activeId = nil }
    }

    func screenshotDemo(trackpad: Bool, cards: Bool, live: Bool = false) {
        devices = [
            Device(id: "demo", name: "Living Room TV", host: "192.168.1.20", brand: .ANDROID_TV),
            Device(id: "demo2", name: "Bedroom Roku", host: "192.168.1.31", brand: .ROKU),
        ]
        activeId = "demo"
        link = .ready
        settings.controlStyle = trackpad ? "trackpad" : "dial"
        settings.onboarded = true; settings.toured = true
        settings.layout = cards ? "cards" : "strip"
        tvVolume = TvVolume(level: 24, max: 100, muted: false)
        nowOn = live ? NowOn(name: "Live TV", live: true) : NowOn(name: "Netflix", live: false, positionMs: 1_204_000, durationMs: 2_710_000)
        inputs = [TvInput(id: "h1", name: "HDMI 1 · PlayStation"), TvInput(id: "h2", name: "HDMI 2"), TvInput(id: "tv", name: "Antenna")]
        shortcuts = [("netflix", "Netflix"), ("youtube", "YouTube"), ("prime", "Prime Video"), ("hotstar", "JioHotstar"),
                     ("disney", "Disney+"), ("sonyliv", "SonyLIV"), ("zee5", "ZEE5"), ("spotify", "Spotify"),
                     ("plex", "Plex"), ("hulu", "Hulu"), ("peacock", "Peacock")].map {
            Shortcut(id: "s-\($0.0)", kind: .app, name: $0.1, value: $0.0, pinned: true)
        }
        tvApps = [
            TvApp(id: "com.netflix.ninja", name: "Netflix"), TvApp(id: "com.google.android.youtube.tv", name: "YouTube"),
            TvApp(id: "com.amazon.amazonvideo.livingroom", name: "Prime Video"), TvApp(id: "com.disney.disneyplus", name: "Disney+"),
            TvApp(id: "com.spotify.tv.android", name: "Spotify"), TvApp(id: "com.plexapp.android", name: "Plex"),
        ]
    }
}
#endif


/** Mic audio collected into the 20 KB pieces the TV wants (thread-safe: filled from the audio thread). */
final class VoiceBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private(set) var heard = false
    private(set) var lastLoud = Date()

    /** Adds audio; returns a full 20 KB piece when one is ready. */
    func add(_ d: Data, rms: Double) -> Data? {
        lock.lock(); defer { lock.unlock() }
        if rms > 700 { heard = true; lastLoud = Date() }
        data.append(d)
        guard data.count >= AndroidTvAdapter.voiceChunkSize else { return nil }
        let piece = data.prefix(AndroidTvAdapter.voiceChunkSize)
        data.removeFirst(AndroidTvAdapter.voiceChunkSize)
        return Data(piece)
    }

    /** What's left (padded when sent). */
    func flush() -> Data? {
        lock.lock(); defer { lock.unlock() }
        defer { data = Data() }
        return data.isEmpty ? nil : data
    }
}

/* ------------------------------------------- what works right now */

extension RemoteModel {
    enum Screen { case home, app, live, unknown }

    /** What the TV shows: its home screen, an app, or live TV (from what it reports). */
    var screen: Screen {
        if link == .ready, boxMode { return .live }
        guard link == .ready, let n = nowOn else { return .unknown }
        if n.live { return .live }
        if n.name.isEmpty { return .unknown }
        let p = n.name.lowercased()
        if n.name == "Home" || p.contains("launcher") { return .home }
        return .app
    }

    /** Why [k] isn't available right now, in a few words for a toast; nil when it is. */
    func whyNot(_ k: RemoteKey) -> String? {
        guard let d = active else { return "Choose a TV first" }
        if link == .connecting { return "Connecting to \(d.name)…" }
        if link != .ready { return "\(d.name) isn't connected. Tap the TV at the top to connect." }
        let playback: Set<RemoteKey> = [.playPause, .rewind, .fastForward]
        let live: Set<RemoteKey> = [.chUp, .chDown, .guide, .chList]
        let colours: Set<RemoteKey> = [.red, .green, .yellow, .blue]
        switch screen {
        case .home:
            if playback.contains(k) { return "Playback keys work while something's playing" }
            if k == .subtitles || k == .audio { return "\(k.word) works while something's playing" }
            if k == .info { return "Info shows programme details on live TV" }
            if live.contains(k) { return "Channel keys work on live TV" }
            if colours.contains(k) { return "Colour keys work on live TV" }
        case .app:
            if live.contains(k) { return "Channel keys work on live TV" }
            if colours.contains(k) { return "Colour keys work on live TV" }
            if k == .info && d.brand == .ANDROID_TV { return "Info shows programme details on live TV" }
        default: break
        }
        return nil
    }

    func can(_ k: RemoteKey) -> Bool { whyNot(k) == nil }

    /** A dimmed key was tapped: say why. */
    func explain(_ k: RemoteKey) { if let w = whyNot(k) { feel.fire(.error); say(w) } }

    /** What's on the TV, for the line at the foot of the remote: "YouTube · 1:23 / 4:56". */
    var nowLine: String? {
        // Dish TV mode says so, which is also how you can tell it's on.
        if link == .ready, boxMode { return "Dish TV" }
        guard link == .ready, let n = nowOn, !n.name.isEmpty, n.name != "Home" else { return nil }
        // The TV's own tuner or input viewer says nothing useful by name (and an HDMI box or the
        // home screen can report as it), so live TV gets no label; its keys still switch to channels.
        if n.live && (n.name == "Live TV" || n.name.contains(".")) { return nil }
        var name = n.name
        if name.contains("."), !name.contains(" ") {
            if name.lowercased().contains("launcher") { return nil }
            name = Catalog.apps.first(where: { $0.ids.values.contains(name) })?.name ?? tvApps.first(where: { $0.id == name })?.name
                ?? prettyPackage(name)
        }
        func t(_ ms: Int) -> String { let s = ms / 1000; return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60) }
        if let p = n.positionMs, let d = n.durationMs, d > 0 { return "\(name) · \(t(p)) / \(t(d))" }
        return name
    }

    /* ------------------------------------------------ backup, restore */

    /** Settings, quick access and channels as JSON (no TVs: they pair again on a new phone). */
    func exportProfile() -> Data {
        struct Profile: Encodable { let version = 1; let settings: Settings; let shortcuts: [Shortcut] }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? enc.encode(Profile(settings: chosen, shortcuts: shortcuts))) ?? Data()
    }

    func importProfile(_ data: Data) {
        struct Profile: Decodable { let settings: Settings?; let shortcuts: [Shortcut]? }
        guard let p = try? JSONDecoder().decode(Profile.self, from: data), p.settings != nil || p.shortcuts != nil else { say("That isn't a Mini Remote backup"); return }
        if let s = p.settings { update(s) }
        if let l = p.shortcuts {
            // No icon links from a file: the app would fetch whatever address they name.
            replaceShortcuts(l.prefix(60).map { var s = $0; s.icon = nil; return s })
        }
        feel.fire(.success); say("Backup restored")
    }

    /** Opens the apps screen in adding mode: tapping an app adds it; is quick access full? */
    var quickFull: Bool { shortcuts.filter(\.pinned).count >= maxPinned }
}

/** A readable name for an app the catalogue doesn't know: "com.example.tv.coolplayer" → "Coolplayer". */
func prettyPackage(_ pkg: String) -> String {
    let skip: Set<String> = ["com", "org", "net", "in", "tv", "android", "app", "apps", "leanback", "atv", "androidtv", "google", "player", "main", "ui", "mobile", "release"]
    let parts = pkg.split(separator: ".").map(String.init)
    let pick = parts.reversed().first { !skip.contains($0.lowercased()) && $0.count > 1 } ?? parts.last ?? pkg
    let spaced = pick.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
    return spaced.prefix(1).uppercased() + spaced.dropFirst()
}

/** A button on a toast: a short label and what it does. */
struct ToastAction: Equatable {
    let id = UUID()
    let label: String
    let run: @MainActor () -> Void
    static func == (a: ToastAction, b: ToastAction) -> Bool { a.id == b.id }
}

/**
 * Decides when a failed connection is worth a message. The remote already shows "Can't reach …"
 * where the dial is, so a toast is only for someone who is waiting for the TV:
 * - they asked for it (picked the TV, Try again): always;
 * - they pressed a key while it was away: once a minute at most;
 * - the app tried by itself (opened, came back, link dropped): never, unless the user has to do
 *   something about it (pair again, allow it on the TV), and then once until it connects.
 */
struct ConnectNotices {
    private var keyWaiting = false
    private var said: String?
    private var saidAt = Date.distantPast

    /** A key was pressed that couldn't be sent. */
    mutating func keyPressed() { keyWaiting = true }

    mutating func connected() { keyWaiting = false; said = nil }

    mutating func shouldShow(_ tvId: String, _ msg: String, byUser: Bool, needsUser: Bool, now: Date = Date()) -> Bool {
        let waiting = keyWaiting
        keyWaiting = false
        let what = "\(tvId)|\(msg)"
        let again = said == what
        let show = byUser || (waiting && (!again || now.timeIntervalSince(saidAt) >= 60)) || (needsUser && !again)
        if show { said = what; saidAt = now }
        return show
    }
}
