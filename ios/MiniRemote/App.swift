import SwiftUI

@main
struct MiniRemoteApp: App {
    @StateObject private var vm = RemoteModel()
    var body: some Scene {
        WindowGroup {
            // Auto follows the iPhone; the others set light or dark.
            // While a troubleshooting log records, a pill at the top stops it and shares the file.
            ContentView(vm: vm).overlay(alignment: .top) { LogPill(vm: vm) }.preferredColorScheme(["auto", "retro"].contains(vm.settings.theme) ? nil : (Palettes.of(vm.settings.theme).light ? .light : .dark))
        }
    }
}

/** At the top while a troubleshooting log records: tap to stop it and share the file. */
private struct LogPill: View {
    let vm: RemoteModel
    @ObservedObject private var trace = Trace.shared
    var body: some View {
        if trace.recording {
            Button { vm.stopLogAndShare() } label: {
                HStack(spacing: 8) {
                    RecDot()
                    Text("Recording log · Stop").font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                }
                .padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(Color(red: 0.165, green: 0.165, blue: 0.17)))
            }
            .buttonStyle(.plain).padding(.top, 4)
            .accessibilityLabel("Recording log. Stop and share")
        }
    }
}

/**
 * The remote, with the sheets around it: the TV (and Settings), Search, More, the sleep timer
 * and the apps screen. At the foot: what's playing (or the key just pressed) and the page pills.
 */
struct ContentView: View {
    @ObservedObject var vm: RemoteModel
    @ObservedObject private var shop = Shop.shared
    @Environment(\.colorScheme) private var scheme
    /** The trial / purchase page may come up: held back a moment while open sheets close, which would block it. */
    @State private var gate = true
    @State private var numpad = false
    @State private var keyPage: Int? = 0
    /** The page of keys really in view, also halfway through a swipe. */
    @State private var keyShowing = 0
    @State private var showDevices = false
    @State private var showKeys = false
    @State private var keysVoice = false
    @State private var connecting = false
    @State private var startRoute: [Route] = []
    @State private var showMore = false
    @State private var showSleep = false
    @State private var keysFromTv = false
    /** The apps screen; picking = opened from a + place (tapping an app adds it to quick access). */
    @State private var apps: Bool? = nil
    /** Home's circle size for this screen (see [Layout]). */
    @State private var keySize: CGFloat = Layout.key
    #if DEBUG
    @State private var showIcons = false
    #endif

    private var accent: Color { Color(hexString: vm.settings.accentHex) }
    /** The iPhone (or iPad) on its side: three rows of apps, so fewer pages. */
    @State private var wide = false
    private var pages: Int { KeyPages.count(vm, wide: wide) }
    /** The "Turn off the TV?" sheet, from the power key. */
    @State private var askPower = false
    @State private var peek = false

    // Kept out of body so the compiler can type-check it.
    private var isCovered: Bool {
        if showDevices || showKeys || showMore || showSleep || askPower { return true }
        return vm.assistant || apps != nil || vm.pairPrompt != nil
    }
    private var themeId: String {
        let mode: String = scheme == .dark ? "-d" : "-l"
        let depth: String = vm.settings.depth ? "-3d" : ""
        return "\(vm.settings.theme)\(mode)\(depth)-k\(Int(keySize))"
    }
    private var assistantShown: Binding<Bool> {
        Binding(get: { vm.assistant }, set: { if !$0 { vm.closeAssistant() } })
    }

    var body: some View {
        // The theme: every colour reads from it; the whole tree is rebuilt when it changes.
        let _ = { Look.p = Palettes.resolve(vm.settings.theme, dark: scheme == .dark); Look.depth = vm.settings.depth; Layout.key = keySize }()
        // Something is open over the remote: blur and darken it.
        let covered: Bool = isCovered
        ZStack(alignment: .bottom) {
            T.screen.ignoresSafeArea()
                // The window behind everything matches too: iOS shows it above the page when a
                // full-height sheet pushes the page back (see WindowBackground).
                .background(WindowBackground(color: UIColor(hex: Look.p.screen)))
            HomeView(vm: vm, accent: accent, numpad: $numpad, keyPage: $keyPage, keyShowing: $keyShowing, askPower: $askPower, peek: $peek,
                     openDevices: { showDevices = true }, openKeys: { keysVoice = false; showKeys = true },
                     openMore: { showMore = true }, openApps: { pick in apps = pick }, openSleep: { showSleep = true })
                // The dial would otherwise take taps meant for the tour's card over it.
                .allowsHitTesting(!touring)
                // The remote stays the same size when a sheet brings up the keyboard.
                .ignoresSafeArea(.keyboard)

            if wide {
                // On its side: what's playing and the page pills stand in the column outside the dial,
                // under the handle, reading down. A message still reads across, above the keys.
                landscape { l in
                    let out = HomeView.cornersOut(vm, peek), away = HomeView.peeking(vm, peek), r = l.line
                    Group {
                        // In the middle of the column; swipes over it reach the column under it.
                        line.frame(width: r.height, height: 40).rotationEffect(.degrees(90)).frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY).allowsHitTesting(false)
                            // The tour moves the pills up, over this place.
                            .opacity(out ? 0 : 1)
                        // At its end, or above the power key when that stays out (the tour).
                        if vm.settings.controlStyle != "touch" {
                            let long = CGFloat(pages) * 12 + 26
                            pills.fixedSize().rotationEffect(.degrees(90)).frame(width: 40, height: long)
                                .position(x: r.midX, y: l.size.height - l.inset - long / 2 + 10 - (out ? SideLayout.corner + 18 : 0))
                        }
                    }
                    // While the TV and power are brought out, the arrow that hides them is here instead.
                    .opacity(away ? 0 : 1).allowsHitTesting(!away).accessibilityHidden(away)
                    .animation(.easeOut(duration: 0.2), value: away)
                    chip(from: .top).frame(width: KEYROW_W, height: 44).position(x: l.keysLeft + KEYROW_W / 2, y: 28)
                }
            } else {
                // Bottom centre, just above the foot line.
                chip(from: .bottom).padding(.bottom, 44)
                // Under the keyboard too, so it doesn't climb over the pad while typing in Search.
                foot.frame(maxHeight: .infinity, alignment: .bottom).ignoresSafeArea(.keyboard)
            }
        }
        .sheetBackdrop(covered)
        // The screen sets the circle size; the remote is rebuilt once when it changes.
        // Measured without the keyboard, which would make a landscape screen look half as tall.
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { g in
                    g.size.width > g.size.height ? SideLayout.keyFor(size: g.size, safe: g.safeAreaInsets)
                        : Layout.keyFor(side: g.size.width)
                } action: { k in
                    if k != keySize { keySize = k }
                }
                .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { wide = $0 }
                .ignoresSafeArea(.keyboard)
        }
        // Fewer pages on its side: stay on the last one rather than on one that's gone.
        .onChange(of: pages) { _, n in if (keyPage ?? 0) >= n { keyPage = n - 1 } }
        .overlayPreferenceValue(CoachKey.self) { anchors in tour(anchors) }
        // A pretend TV for as long as the tour is up, so the remote shows as it does when connected.
        // Not on the tour appearing and going: when it's rebuilt, the old one goes after the new one appears.
        .onChange(of: touring, initial: true) { _, on in if on { vm.startDemo() } else { vm.endDemo() } }
        .id(themeId)
        // First the welcome, then the free trial; the trial's end brings the same page back to buy the app.
        .fullScreenCover(isPresented: Binding(get: { !vm.settings.onboarded || (shop.locked && gate) }, set: { _ in })) {
            if !vm.settings.onboarded { OnboardingView(accent: accent) { var s = vm.settings; s.onboarded = true; vm.update(s) } }
            else { GateView(shop: shop, accent: accent) }
        }
        .onChange(of: shop.locked) { _, locked in
            guard locked, isCovered else { return }
            gate = false; closeSheets()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { gate = true }
        }
        .tint(accent)
        .panel(isPresented: $showDevices, onDismiss: { DevicesSheet.resume = [] }) { DevicesSheet(vm: vm, accent: accent, start: DevicesSheet.resume.isEmpty ? startRoute : DevicesSheet.resume) }
        .panel(isPresented: $showKeys, onDismiss: { keysFromTv = false; keysVoice = false }) { KeyboardSheet(vm: vm, accent: accent, openSearch: !keysFromTv, startVoice: keysVoice) }
        .panel(isPresented: $showMore) { MoreSheet(vm: vm, accent: accent, openApps: { pick in showMore = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { apps = pick } }) }
        .panel(isPresented: $showSleep) { SleepSheet(vm: vm, accent: accent) }
        .panel(isPresented: assistantShown) { AssistantSheet(vm: vm, accent: accent) }
        .panel(item: Binding(get: { apps.map { AppsMode(picking: $0) } }, set: { apps = $0?.picking })) { m in
            AppsView(vm: vm, accent: accent, picking: m.picking, openDevices: { apps = nil; showDevices = true }, onFull: { apps = nil; vm.say("Quick access is full") })
                .panelDetent(.large).panelWide().grabber()
        }
        // The TV focused a text box (login, search): open the typing sheet, without pressing Search again.
        .onChange(of: vm.keyboardAsk) { _, _ in if !showKeys { keysFromTv = true; showKeys = true } }
        // The TV didn't take the phone's voice: Search in Voice mode.
        .onChange(of: vm.voiceTyping) { _, _ in keysFromTv = true; keysVoice = true; showKeys = true }
        .onChange(of: vm.settings.appsIn) { _, _ in keyPage = 0 }
        // Take the tour (or Show the welcome again) in Settings: close everything so it starts at once.
        .onChange(of: vm.settings.toured) { _, toured in
            if !toured { closeSheets(); keyPage = 0 }
        }
        .onAppear {
            shop.start()
            IntentInbox.shared.model = vm
            if let f = IntentInbox.shared.pending { IntentInbox.shared.pending = nil; f(vm) }
        }
        .panel(item: Binding(get: { showDevices ? nil : vm.pairPrompt.map { PromptBox(p: $0) } }, set: { if $0 == nil { vm.answerCode(nil) } })) { b in
            CodeSheet(vm: vm, accent: accent, prompt: b.p)
        }
        // Once a TV finishes connecting, the TV sheet has done its job.
        .onChange(of: vm.link) { _, l in
            switch l {
            case .connecting: connecting = true
            case .ready:
                if connecting && showDevices { DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { showDevices = false } }
                connecting = false
            default: connecting = false
            }
        }
        .onChange(of: vm.nowOn?.live == true || vm.boxMode) { _, live in if !live { numpad = false } }
        #if DEBUG
        .overlay { if showIcons { HomeIconChoices() } }
        .onAppear { screenshot() }
        #endif
        .environment(\.leftHand, vm.settings.hand == "left")
    }

    private func closeSheets() {
        showDevices = false; showMore = false; showKeys = false; showSleep = false; askPower = false; apps = nil
        if vm.assistant { vm.closeAssistant() }
    }

    private func chip(from edge: Edge) -> some View {
        ToastChip(text: vm.toastKey == nil ? vm.toast : nil, action: vm.toastAction, accent: accent, edge: edge)
            .animation(.easeOut(duration: 0.2), value: vm.toast)
    }

    /** Places things by the landscape layout's own measures, from the screen's real edges. */
    private func landscape<V: View>(@ViewBuilder _ content: @escaping (SideLayout) -> V) -> some View {
        GeometryReader { g in
            let l = SideLayout(size: g.size, safe: g.safeAreaInsets, right: vm.settings.hand != "left")
            ZStack { content(l) }
                .frame(width: l.size.width, height: l.size.height)
                .offset(x: -l.safe.leading, y: -l.safe.top)
        }
        .ignoresSafeArea(.keyboard)
    }

    /** At the foot: what's playing, or the key just pressed, and the page pills on the right. */
    private var foot: some View {
        HStack(spacing: 8) {
            line
            // Touch has no pages of circles (its More key sits in the top bar).
            if vm.settings.controlStyle != "touch" { pills }
        }
        .animation(.easeOut(duration: 0.16), value: vm.toast)
        // As wide as the rows of circles: the text starts at the first, the pills end at the last.
        .frame(width: KEYROW_W)
        .padding(.bottom, 4)
    }

    /** What's playing, scrolling when it's long, or the key just pressed. In landscape it stands in the middle of the edge column. */
    @ViewBuilder private var line: some View {
        let keyName = vm.toastKey != nil ? vm.toast : nil
        // On its side the TV is a circle with no name: say it here while nothing is playing.
        let tvName = wide ? vm.active?.name : nil
        if let text = keyName ?? vm.nowLine ?? tvName {
            let color = keyName != nil ? T.ink : T.dim
            let icon = Image(systemName: keyName != nil ? (vm.toastKey.flatMap { keySymbol($0, muted: vm.muted, playing: vm.playing) } ?? "circle.fill") : (vm.nowLine != nil ? "play.fill" : "tv"))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
                // The line reads downwards in landscape; its icon stays upright, so an arrow points the right way.
                .rotationEffect(.degrees(wide ? -90 : 0))
            Group {
                if wide {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { icon; Text(text).font(.system(size: 13)).foregroundStyle(color).lineLimit(1).fixedSize() }
                        HStack(spacing: 8) { icon; Marquee(text: text, color: color).frame(height: 18) }
                    }
                } else {
                    HStack(spacing: 8) { icon; Marquee(text: text, color: color).frame(height: 18) }
                }
            }
            .transition(.opacity)
            .id(text)
        } else { Spacer() }
    }

    private var pills: some View {
        let now = min(wide ? keyShowing : keyPage ?? 0, pages - 1)
        return PagePills(count: pages, page: now, accent: accent) {
            vm.feel.fire(.tick)
            withAnimation(.easeInOut(duration: 0.3)) { keyPage = (now + 1) % pages }
        }
        .coach("pills")
    }

    private var touring: Bool { vm.settings.onboarded && !shop.locked && !vm.settings.toured && !showDevices && !showMore && !showKeys && apps == nil }

    /** The guided tour, over the remote (after the welcome pages). */
    @ViewBuilder private func tour(_ anchors: [String: Anchor<CGRect>]) -> some View {
        if touring {
            GeometryReader { g in
                CoachTour(rects: anchors.mapValues { g[$0] }, accent: accent, style: vm.settings.controlStyle) {
                    var s = vm.settings; s.toured = true; vm.update(s)
                    vm.endDemo()
                    if vm.active == nil { showDevices = true }
                }
            }
        }
    }
}

private struct AppsMode: Identifiable { let picking: Bool; var id: Bool { picking } }

#if DEBUG
extension ContentView {
    /** SHOT=<screen> opens one screen with a pretend TV, for the CI screenshot run. */
    func screenshot() {
        guard let s = ProcessInfo.processInfo.environment["SHOT"] else { return }
        vm.screenshotDemo(trackpad: s == "trackpad", cards: false, live: s == "live" || s == "touchlive")
        if let t = ProcessInfo.processInfo.environment["SHOT_THEME"] { var st = vm.settings; st.theme = t; vm.update(st) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            switch s {
            case "more": showMore = true
            case "moreapps": var st = vm.settings; st.appsIn = "more"; vm.update(st); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showMore = true }
            case "depthmore": var st = vm.settings; st.depth = true; vm.update(st); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showMore = true }
            case "sleep": showSleep = true
            case "homeicons": showIcons = true
            case "depth": var st = vm.settings; st.depth = true; vm.update(st)
            // An app is playing, then live TV comes on by itself.
            // Other states of the remote: SHOT=off (can't reach the TV), offtouch, offpad, connecting, notv, numbers, twopages, longname.
            case "off", "offtouch", "offpad", "connecting", "notv", "twopages", "longname":
                var st = vm.settings
                if s == "offtouch" { st.controlStyle = "touch" }
                if s == "offpad" { st.controlStyle = "trackpad" }
                if s == "off" || s == "twopages" { st.appsIn = "more" }
                vm.update(st)
                vm.screenshotState(s)
            case "numbers": numpad = true
            case "touchswitch":
                var st = vm.settings; st.controlStyle = "touch"; vm.update(st)
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { vm.screenshotDemo(trackpad: false, cards: false, live: true); vm.update(st) }
            case "touchtour": var st = vm.settings; st.controlStyle = "touch"; st.toured = false; vm.update(st)
            case "touch", "touchlive": var st = vm.settings; st.controlStyle = "touch"; vm.update(st)
            case "touchdepth": var st = vm.settings; st.controlStyle = "touch"; st.depth = true; vm.update(st)
            case "welcome", "gate-welcome": var st = vm.settings; st.onboarded = false; vm.update(st)
            case "tour": var st = vm.settings; st.toured = false; vm.update(st)
            case "lefthand": var st = vm.settings; st.hand = "left"; vm.update(st)
            case "page2": keyPage = 1
            case "page3": keyPage = 2
            case "light": var st = vm.settings; st.theme = "light"; vm.update(st)
            case "navy": var st = vm.settings; st.theme = "navy"; vm.update(st)
            case "auto": var st = vm.settings; st.theme = "auto"; vm.update(st)
            case "gestures": startRoute = [.settings, .gestures]; showDevices = true
            case "apps": apps = false
            case "devices": showDevices = true
            case "scan": startRoute = [.scan]; showDevices = true
            case "settings": startRoute = [.settings]; showDevices = true
            case "settingsheet": Shot.openSetting = "look"; startRoute = [.settings]; showDevices = true
            case "settingsheet2": Shot.openSetting = "apps"; startRoute = [.settings]; showDevices = true
            case "log": vm.startLog(); Shot.openSetting = "log"; startRoute = [.settings]; showDevices = true
            case "privacy": startRoute = [.settings, .privacy]; showDevices = true
            case "licenses": startRoute = [.settings, .licenses]; showDevices = true
            case "keys": showKeys = true
            case "poweroff": askPower = true
            case "assistant": vm.assistant = true
            case "manual": startRoute = [.manual]; showDevices = true
            case "device": startRoute = [.device("demo")]; showDevices = true
            case "pair": startRoute = [.pair("demo")]; showDevices = true
            // Any Settings sheet by its name: SHOT=set:hand.
            case let x where x.hasPrefix("set:"): Shot.openSetting = String(x.dropFirst(4)); startRoute = [.settings]; showDevices = true
            default: break
            }
        }
    }
}
#endif

#if DEBUG
/** Screenshot runs: a Settings row to open once Settings appears. */
enum Shot { static var openSetting: String? }
#endif

private struct PromptBox: Identifiable { let p: PairPrompt; var id: String { p.tvName + (p.error ?? "") } }

/** Pairing code entry when it's needed with the TV sheet closed. */
private struct CodeSheet: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    let prompt: PairPrompt
    @State private var code = ""
    var body: some View {
        VStack(spacing: 14) {
            Text("Pair with \(prompt.tvName)").font(.system(size: 18, weight: .semibold)).foregroundStyle(T.ink)
            Text("Type the 6-character code on the TV.").foregroundStyle(T.muted)
            TextField("A1B2C3", text: $code).font(.system(size: 26, design: .monospaced)).multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .onChange(of: code) { _, v in code = String(v.uppercased().filter { $0.isHexDigit }.prefix(6)) }
                .frame(height: 60).background(RoundedRectangle(cornerRadius: 12).fill(T.high)).foregroundStyle(T.ink)
            if let e = prompt.error { Text(e).font(.system(size: 13)).foregroundStyle(Color(hex: 0xFF8A8A)) }
            WideButton(title: "Pair", enabled: code.count == 6) { vm.answerCode(code) }
        }
        .padding(24).padding(.top, 8)
        .fitSheet()
        .holdsPanel()
    }
}

#if DEBUG
/** Screenshot only: candidate SF Symbols for the Home key, as they'd look on the remote. */
private struct HomeIconChoices: View {
    let names = ["house", "house.fill", "homekit", "house.lodge", "house.circle", "tv", "play.tv", "appletv",
                 "square.grid.2x2", "circle.grid.2x2", "rectangle.grid.2x2", "square.grid.3x3", "rectangle.split.2x2", "square.on.square", "dot.circle", "circle.circle"]
    var body: some View {
        ZStack {
            T.screen.ignoresSafeArea()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 18) {
                ForEach(Array(names.enumerated()), id: \.offset) { i, n in
                    VStack(spacing: 6) {
                        GlassKey(symbol: n, label: n, size: 68, icon: 22) {}
                        Text("\(i + 1). \(n)").font(.system(size: 10)).foregroundStyle(T.dim).lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
            }
            .padding(16)
        }
    }
}
#endif
