import SwiftUI

enum Deck { case dial, trackpad, numpad }

/** Width of the volume ring around the dial. */
let RING_BAND: CGFloat = 26
/** The rows of circles: four keys of [Layout.key] with 14 pt between (sized to the screen). */
var KEY: CGFloat { Layout.key }
var KEYROW_W: CGFloat { 4 * Layout.key + 3 * Layout.gap }
/** Space kept around a scrolling row of keys so their soft shadows aren't clipped. */
let SHADOW_ROOM: CGFloat = 28

/**
 * The remote, in Liquid Glass: the TV (and what's on it) and power on top; the dial with its
 * volume ring, or the trackpad, in the middle; pages of circles below (swipe across: the main
 * keys, more keys, then quick access apps). OK: tap = OK, double tap = mute, hold = voice.
 */
struct HomeView: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    @Binding var numpad: Bool
    @Binding var keyPage: Int?
    @Binding var keyShowing: Int
    /** The power sheet is open (held by ContentView, which dims the whole screen behind it). */
    @Binding var askPower: Bool
    /** Landscape: the TV and power were brought out from behind their handle. */
    @Binding var peek: Bool
    let openDevices: () -> Void
    let openKeys: () -> Void
    var openMore: () -> Void = {}
    var openApps: (Bool) -> Void = { _ in }
    var openSleep: () -> Void = {}

    @State private var pad = PadState()
    /** The screen's height with no keyboard up (landscape). */
    @State private var tall: CGFloat = 0
    /** The power sheet offers Turn on (the TV is off: not connected, or in standby and says so) rather than Turn off. */
    @State private var powerOn = false
    @State private var pendingOk: Task<Void, Never>?
    @State private var lastTwoTap: TimeInterval = 0

    private var style: Deck { vm.settings.controlStyle == "dial" ? .dial : .trackpad }
    /** Touch (Settings › Control): one big surface over a short row of keys. */
    private var touchStyle: Bool { vm.settings.controlStyle == "touch" && !numpad }
    private var deck: Deck { numpad ? .numpad : style }
    private var offline: Bool { vm.active == nil || vm.link == .error }
    private var connected: Bool { vm.link == .ready }
    private var offlineTitle: String { vm.active.map { "Can't reach \($0.name)" } ?? "No TV connected" }
    private var volText: String? { vm.tvVolume.map { $0.muted ? "Muted" : "\($0.level)" } }

    private func okTap() {
        if let p = pendingOk {
            p.cancel(); pendingOk = nil
            vm.press(.mute)
        } else {
            pendingOk = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 260_000_000)
                if Task.isCancelled { return }
                pendingOk = nil
                vm.press(.ok, quiet: true)
            }
        }
    }

    private func key(_ k: RemoteKey) { if k == .ok { okTap() } else { vm.press(k) } }

    private func twoTap() {
        if vm.settings.controlStyle == "touch" { return } // its own layout: nothing to swap with
        let now = CACurrentMediaTime()
        if now - lastTwoTap < 0.45 {
            lastTwoTap = 0
            if vm.settings.controlStyle == "dial" && Unlocks.shared.level < Level.control("trackpad") { vm.say("Unlock Trackpad in Settings › Control"); return }
            var s = vm.settings
            s.controlStyle = s.controlStyle == "trackpad" ? "dial" : "trackpad"
            vm.update(s)
            vm.feel.fire(.detent)
        } else { lastTwoTap = now }
    }

    var body: some View {
        GeometryReader { g in
            if g.size.width > g.size.height {
                sideways(layout(g))
                    .onChange(of: g.safeAreaInsets.bottom < 60 ? g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom : 0, initial: true) { _, h in if h > 0 { tall = h } }
            } else {
                VStack(spacing: 0) {
                    topBar.frame(width: KEYROW_W).padding(.top, 30)
                    middle.padding(.top, 14)
                    if touchStyle {
                        // Where the Trackpad style's rows of circles sit, in the same block, so the pad above
                        // lands in the same place; the keys fill the block, no gap under them.
                        TouchKeys(vm: vm, accent: accent, width: KEYROW_W).coach("keys")
                            .frame(width: KEYROW_W + 40, height: KEY * 2 + 14, alignment: .bottom)
                            .padding(.top, 10).padding(.bottom, 56)
                    } else {
                        KeyPages(vm: vm, accent: accent, numpad: $numpad, page: $keyPage, showing: $keyShowing, openKeys: openKeys, openMore: openMore, openApps: openApps, openSleep: openSleep)
                            .padding(.top, 10).padding(.bottom, 56)
                    }
                }
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear { vm.followNowOn(vm.link == .ready) }
        .onChange(of: vm.link) { _, l in vm.followNowOn(l == .ready) }
        .onDisappear { vm.followNowOn(false) }
        .panel(isPresented: $askPower) {
            let name = vm.active.map { shortName($0.name, $0.brand.label) } ?? "the TV"
            if powerOn {
                ConfirmSheet(title: "Turn on \(name)?", text: "It can take a few seconds to wake up.",
                             action: "Turn on", danger: false, symbol: "power") { vm.wake() }
            } else {
                ConfirmSheet(title: "Turn off \(name)?",
                             // Known to be on: say what happens. Can't tell (it may be in standby): hedge.
                             text: vm.tvOn == true ? "It goes to standby. Tap power again to turn it on." : "If the TV is already off, this turns it on.",
                             action: "Turn off", symbol: "power") { vm.press(.power) }
            }
        }
    }

    /* ----------------------------------------------------------- landscape */

    /** The screen's size and edges. The keyboard counts as an edge while it's up, and the remote
        mustn't move for it: then the height is the one from before. */
    private func layout(_ g: GeometryProxy) -> SideLayout {
        var e = g.safeAreaInsets
        if e.bottom >= 60, tall > 0 { e.bottom = tall - g.size.height - e.top }
        return SideLayout(size: g.size, safe: e, right: vm.settings.hand != "left")
    }

    /** Landscape (and iPad): the TV and power in the corners on the dial's side (Settings › Landscape layout), the keys on the other. */
    private func sideways(_ l: SideLayout) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                if touchStyle {
                    TouchGrid(vm: vm, width: KEYROW_W, openKeys: openKeys, openMore: openMore)
                } else {
                    KeyPages(vm: vm, accent: accent, wide: true, numpad: $numpad, page: $keyPage, showing: $keyShowing, openKeys: openKeys, openMore: openMore, openApps: openApps, openSleep: openSleep)
                }
            }
            .position(x: l.keysLeft + KEYROW_W / 2, y: l.keysMiddle)
            // After the keys, so a page fading out passes under it.
            switch deck {
            case .dial: dial(size: l.radius * 2 - RING_BAND * 2, track: true).position(l.centre)
            case .trackpad: trackpad(width: l.trackpad.width, height: l.trackpad.height).coach("dial").position(l.centre)
            case .numpad: Numpad(vm: vm).frame(width: l.numbers.width, height: l.numbers.height).position(x: l.numbers.midX, y: l.numbers.midY)
            }
            corners(l)
        }
        .frame(width: l.size.width, height: l.size.height)
        .offset(x: -l.safe.leading, y: -l.safe.top)
    }

    /** The TV and power stay out of the way: a small handle in the corner, tapped or swiped in from,
        brings them out for a few seconds. The same with or without a connection; only in the tour, which points at them, they stay. */
    static func cornersOut(_ vm: RemoteModel, _ peek: Bool) -> Bool {
        peek || touring(vm)
    }

    /** Brought out by hand, so they can be put away again. */
    static func peeking(_ vm: RemoteModel, _ peek: Bool) -> Bool { peek && !touring(vm) }
    static func touring(_ vm: RemoteModel) -> Bool { vm.settings.onboarded && !vm.settings.toured }

    private func corners(_ l: SideLayout) -> some View {
        let out = Self.cornersOut(vm, peek)
        let edge: UnitPoint = l.right ? .trailing : .leading
        return ZStack {
            // The column outside the dial: swipe in to show them, back out to hide them.
            Color.clear.frame(width: l.margin).contentShape(Rectangle())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: l.right ? .trailing : .leading)
                .accessibilityHidden(true)
            Group {
                if out {
                    tvCircle.transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    handle(l).transition(.opacity)
                }
            }
            .frame(width: SideLayout.corner, height: SideLayout.corner)
            .padding(l.inset).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: l.right ? .topTrailing : .topLeading)
            if out {
                powerKey.transition(.scale(scale: 0.6, anchor: edge).combined(with: .opacity))
                    .padding(l.inset).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: l.right ? .bottomTrailing : .bottomLeading)
            }
            if Self.peeking(vm, peek) {
                // Between the two, where the text was: put them away. As slim as the text, since the
                // camera can be right beside it.
                Button { show(false) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: l.right ? "chevron.right" : "chevron.left").font(.system(size: 13, weight: .semibold)).rotationEffect(.degrees(-90))
                        Text("Hide").font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(T.ink).fixedSize().rotationEffect(.degrees(90))
                    .frame(width: SideLayout.corner, height: 96).contentShape(Rectangle())
                }
                .buttonStyle(Pressable()).accessibilityLabel("Hide TV and power")
                .position(x: l.line.midX, y: l.line.midY).transition(.opacity)
            }
        }
        // Using the remote puts them away too.
        .onChange(of: vm.toastKey) { _, k in if k != nil { peek = false } }
        .simultaneousGesture(DragGesture(minimumDistance: 14).onEnded { v in
            let inward = v.translation.width * (l.right ? -1 : 1)
            if abs(inward) > 24, abs(inward) > abs(v.translation.height) { show(inward > 0) }
        })
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: out)
        .task(id: peek) {
            guard peek, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { peek = false }
        }
    }

    private func show(_ on: Bool) { if peek != on { vm.feel.fire(.tick); peek = on } }

    /** What's left of the TV and power while they're away: a small arrow, with the connection dot. */
    private func handle(_ l: SideLayout) -> some View {
        Button { show(true) } label: {
            Image(systemName: l.right ? "chevron.left" : "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(T.dim)
                .frame(width: 32, height: 32).background(Circle().fill(T.key))
                .overlay(alignment: .topTrailing) { if let c = statusColour { Circle().fill(c).frame(width: 7, height: 7) } }
                .frame(width: SideLayout.corner, height: SideLayout.corner).contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("Show TV and power")
    }

    /* ---------------------------------------------------------------- top */

    private var statusColour: Color? {
        guard vm.active != nil else { return nil }
        switch vm.link { case .ready: return T.ok; case .connecting: return T.warn; default: return T.danger }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            tvKey
            Spacer(minLength: 0)
            powerKey
        }
    }

    /** The TV: its icon and name, with a small connection dot after the name. As tall as the power
        key; as wide as the name needs, within limits. */
    private var tvKey: some View {
        Button(action: openDevices) {
            HStack(spacing: 8) {
                Image(systemName: "tv").font(.system(size: 16, weight: .medium)).foregroundStyle(T.ink)
                Text(vm.active.map { shortName($0.name, $0.brand.label) } ?? "Choose a TV")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(T.ink).lineLimit(1)
                if let c = statusColour { Circle().fill(c).frame(width: 6, height: 6).padding(.leading, -2) }
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.dim).padding(.leading, 2)
            }
            .padding(.leading, 18).padding(.trailing, 16)
            .frame(minWidth: 150, maxWidth: 236, minHeight: 52, maxHeight: 52, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            // Same fill and depth as the round keys, so the top row matches the rest.
            .background(Capsule().fill(T.key))
            .depth(Capsule())
        }
        .buttonStyle(Pressable())
        .coach("tv")
        .accessibilityLabel(vm.active.map { "TV: \($0.name), \(linkWord(vm.link))" } ?? "Choose a TV")
    }

    /** On its side: the TV as a circle, a pair with the power key, with the connection dot on its edge.
        Its name is in the sheet it opens (and in the bottom line while nothing is playing). */
    private var tvCircle: some View {
        GlassKey(symbol: "tv", label: vm.active.map { "TV: \($0.name), \(linkWord(vm.link))" } ?? "Choose a TV", size: SideLayout.corner, icon: 19, action: openDevices)
            .overlay {
                if let c = statusColour {
                    // At the circle's top right, with a ring of the background so it reads as its own mark.
                    Circle().fill(c).frame(width: 9, height: 9).padding(3).background(Circle().fill(T.screen))
                        .offset(x: SideLayout.corner * 0.354, y: -SideLayout.corner * 0.354).allowsHitTesting(false)
                }
            }
            .coach("tv")
    }

    /** Off (not reachable, or in standby and says so): ask to turn it on. On, or can't tell: ask to turn it off. */
    private var powerKey: some View {
        GlassKey(symbol: "power", label: vm.active != nil && (vm.link != .ready || vm.tvOn == false) ? "Turn on" : "Power", size: SideLayout.corner, icon: 19) {
            if vm.active == nil { openDevices() } else { vm.powerTap { off in powerOn = off; askPower = true } }
        }
        .coach("power")
    }

    /* ------------------------------------------------------------ middle */

    private var middle: some View {
        GeometryReader { g in
            let s = min(g.size.width - 40 - RING_BAND * 2, g.size.height - RING_BAND * 2, 300)
            Group {
                switch deck {
                case .numpad: Numpad(vm: vm).frame(width: min(g.size.width - 40, 320), height: min(g.size.height, 340))
                case .trackpad:
                    if touchStyle {
                        // Touch: the pad (as wide as the key rows) with Mute / Input / Apps / Search / More
                        // right under it.
                        let rowH = TouchKeys.small(KEYROW_W), gap: CGFloat = 30
                        let t = max(120, min(g.size.width - 8, g.size.height - rowH - gap - 20, KEYROW_W))
                        // Centred in the space between the top bar and the keys.
                        VStack(spacing: gap) {
                            trackpad(width: t, height: t).coach("dial")
                            touchRow(width: t, size: rowH)
                        }
                        // The keys below sit low in their block: nudge down so the space above the pad
                        // and below the row look even.
                        .offset(y: 14)
                    } else {
                        let t = min(g.size.width - 8, g.size.height, KEYROW_W)
                        trackpad(width: t, height: t)
                    }
                case .dial: dial(size: s)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .padding(.vertical, 8)
    }

    /** Touch style: Mute, Input, Apps, Search and More in a row under the pad. */
    private func touchRow(width: CGFloat, size: CGFloat) -> some View {
        HStack(spacing: 0) {
            GlassKey(symbol: vm.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: vm.muted ? "Unmute" : "Mute", size: size, icon: 17,
                     enabled: vm.can(.mute), onDisabled: { vm.explain(.mute) }) { vm.press(.mute) }
            Spacer(minLength: 0)
            GlassKey(symbol: "rectangle.portrait.and.arrow.right", label: "Input", size: size, icon: 17,
                     enabled: vm.can(.input), onDisabled: { vm.explain(.input) }) { vm.press(.input) }
            Spacer(minLength: 0)
            GlassKey(symbol: "square.grid.2x2", label: "All apps", size: size, icon: 18) { openApps(false) }
            Spacer(minLength: 0)
            GlassKey(symbol: "magnifyingglass", label: "Search", size: size, icon: 19,
                     enabled: vm.can(.home), onDisabled: { vm.explain(.home) }, action: openKeys).coach("search")
            Spacer(minLength: 0)
            GlassKey(symbol: "ellipsis", label: "More: keys, inputs and apps", size: size, icon: 18, action: openMore).coach("more")
        }
        .frame(width: width)
    }

    private func touch(_ mode: TouchPadView.Mode, ring: Bool) -> TouchPad {
        TouchPad(mode: mode, stepPx: CGFloat(vm.settings.scrubStep), offline: offline,
                 onKey: key, onTick: { vm.scrubTick($0) },
                 onVoice: { vm.feel.fire(.heavy); vm.openAssistant() },
                 onTwo: { vm.scrubTick($0) }, onTwoTap: twoTap,
                 onOffline: { vm.feel.fire(.press); if let d = vm.active, vm.link == .error { vm.connect(d) } else { openDevices() } },
                 ring: ring ? RING_BAND : 0, onRing: { up in vm.scrubTick(up ? .volUp : .volDown) },
                 onVoiceEnd: { vm.voiceStop() }, state: $pad)
    }

    /** The dial inside its volume ring; the ring shows (and turns) only while a TV is connected. */
    /** track: the empty ring stays round the dial without a connection, so the dial keeps its size (landscape). */
    private func dial(size s: CGFloat, track: Bool = false) -> some View {
        let outer = s + RING_BAND * 2
        let center: String? = pad.turning ? (volText ?? "Volume") : nil
        return ZStack {
            VolumeRing(size: outer, accent: accent, level: vm.tvVolume.map { $0.muted ? 0 : Double($0.level) / Double(max(1, $0.max)) },
                       value: volText, pad: pad)
                .opacity(connected ? 1 : track ? 0.6 : 0)
                .animation(.easeOut(duration: 0.3), value: connected)
            DialFace(size: s, pad: pad, toast: center,
                     toastSymbol: center != nil ? (vm.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") : nil,
                     offline: offline, offlineTitle: offlineTitle)
            touch(.dial, ring: connected).frame(width: outer, height: outer)
        }
        .frame(width: outer, height: outer)
        .coach("dial")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Direction pad")
        .accessibilityActions {
            Button("OK") { vm.press(.ok) }; Button("Up") { vm.press(.up) }; Button("Down") { vm.press(.down) }
            Button("Left") { vm.press(.left) }; Button("Right") { vm.press(.right) }; Button("Mute") { vm.press(.mute) }
            Button("Volume up") { vm.press(.volUp) }; Button("Volume down") { vm.press(.volDown) }
        }
    }

    /** The trackpad lines up with the rows of circles under it. */
    private func trackpad(width w: CGFloat, height h: CGFloat) -> some View {
        ZStack {
            TrackpadFace(width: w, height: h, pad: pad, offline: offline, offlineTitle: offlineTitle)
            touch(.trackpad, ring: false).frame(width: w, height: h)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trackpad")
        .accessibilityActions {
            Button("OK") { vm.press(.ok) }; Button("Up") { vm.press(.up) }; Button("Down") { vm.press(.down) }
            Button("Left") { vm.press(.left) }; Button("Right") { vm.press(.right) }; Button("Mute") { vm.press(.mute) }
        }
    }
}

/* ------------------------------------------------------------------ pieces */

/**
 * Where everything goes in landscape, measured from the screen's real edges (not the safe area).
 * Right hand (the usual): the dial on the right, the keys on the left; left hand is its mirror image.
 * Outside the dial is one column: the handle for the TV and power on top, then what's playing and
 * the page pills, turned on their side. The TV and the power key come out at the column's two ends,
 * as far from the side as from the top or bottom, so they follow the iPhone's rounded corners, and
 * the line between them gets shorter. The dial is centred between the column and the keys.
 */
struct SideLayout {
    /** The TV and power circles. */
    static let corner: CGFloat = 52
    /** The gaps from the keys to the dial, and from the dial to the column outside it. */
    static let gap: CGFloat = 20
    static let out: CGFloat = 10
    /** Between rows of apps, and the height of three of them, which the two rows of named keys share. */
    static let row: CGFloat = 24
    static var keys: CGFloat { KEY * 3 + row * 2 }

    let size: CGSize
    let safe: EdgeInsets
    let inset: CGFloat
    let keysLeft: CGFloat
    let right: Bool

    init(size inner: CGSize, safe: EdgeInsets, right: Bool) {
        let w = inner.width + safe.leading + safe.trailing, h = inner.height + safe.top + safe.bottom
        self.safe = safe
        self.right = right
        size = CGSize(width: w, height: h)
        // Square-cornered iPhones (no side safe area): closer to the edge.
        inset = Self.inset(safe, h)
        keysLeft = right ? safe.leading + Self.end(safe.leading) : w - safe.trailing - Self.end(safe.trailing) - KEYROW_W
    }

    private static func inset(_ safe: EdgeInsets, _ h: CGFloat) -> CGFloat { safe.leading == 0 && h < 500 ? 16 : 36 }
    /** From the safe edge to the keys. */
    private static func end(_ safe: CGFloat) -> CGFloat { safe == 0 ? 16 : 8 }

    /**
     * The circle size for a screen on its side. The dial and the keys share its width, so both grow with it:
     * the dial's place takes up to 84% of the height, but no more than its share, and the four circles get the rest.
     */
    static func keyFor(size inner: CGSize, safe: EdgeInsets) -> CGFloat {
        let w = inner.width + safe.leading + safe.trailing, h = inner.height + safe.top + safe.bottom
        let free = w - safe.leading - end(safe.leading) - inset(safe, h) - corner - gap - out - 3 * Layout.gap
        let ring = min(h * 0.84, free * 0.53, 460)
        return min(110, max(64, (free - ring) / 4)).rounded(.down)
    }

    var keysMiddle: CGFloat { size.height / 2 }
    /** The column outside the dial: as wide as the circles in it, and their gap to the edge. */
    var margin: CGFloat { inset + Self.corner }
    /** The standing line: in the middle of the column, clear of the handle above and the page pills below. */
    var line: CGRect {
        let top = inset + Self.corner + 6
        return CGRect(x: right ? size.width - inset - Self.corner : inset, y: top, width: Self.corner, height: size.height - top * 2)
    }

    /** The space between the column and the keys. */
    var pad: CGRect {
        let from = right ? keysLeft + KEYROW_W + Self.gap : margin + Self.out, to = right ? size.width - margin - Self.out : keysLeft - Self.gap
        return CGRect(x: from, y: 28, width: max(120, to - from), height: size.height - 56)
    }
    /** The trackpad: a little smaller than the dial with its ring, so it doesn't outweigh the keys. */
    var trackpad: CGSize { CGSize(width: radius * 1.8, height: radius * 1.8) }
    var centre: CGPoint { CGPoint(x: pad.midX, y: pad.midY) }
    /** The volume ring's radius: 90% of what fits, so the dial has air around it and doesn't outweigh the keys. */
    var radius: CGFloat { min(230, size.height * 0.42, pad.width / 2) * 0.9 }
    var numbers: CGRect { CGRect(x: centre.x - radius * 0.88, y: centre.y - radius * 0.88, width: radius * 1.76, height: radius * 1.76) }
}

extension View {
    /** A short name under a round key, in landscape only. VoiceOver already reads the key's full name. */
    @ViewBuilder func captioned(_ text: String, _ show: Bool, on: Bool = true) -> some View {
        if show {
            VStack(spacing: 6) {
                self
                Text(text).font(.system(size: min(14, max(12, KEY * 0.15)), weight: .medium)).foregroundStyle(T.dim).opacity(on ? 1 : 0.5)
                    .lineLimit(1).fixedSize().frame(width: 0, height: 15).accessibilityHidden(true)
            }
        } else { self }
    }
}

/** A round Liquid Glass key with an SF Symbol (or a short word); dimmed (and explaining why) when it can't be used. */
struct GlassKey: View {
    var symbol: String? = nil
    var word: String? = nil
    var caption: String? = nil
    let label: String
    var size: CGFloat = 62
    var icon: CGFloat = 21
    var active = false
    var enabled = true
    var onDisabled: () -> Void = {}
    let action: () -> Void

    var body: some View {
        Button(action: { if enabled { action() } else { onDisabled() } }) {
            VStack(spacing: 1) {
                // Icons grow with the circle (sizes are given for a 68 pt key).
                let k = min(1.2, max(1, size / 68))
                // − and + share one box so they sit at the same height; the minus is a step bolder
                // and a touch wider, as a bare bar reads lighter than a cross.
                if let symbol {
                    Image(systemName: symbol).font(.system(size: icon * k * (symbol == "minus" ? 1.08 : 1), weight: symbol == "minus" ? .semibold : .medium))
                        .frame(height: caption != nil ? icon * k * 1.15 : nil)
                }
                if let word { Text(word).font(.system(size: 16 * k, weight: .medium)) }
                if let caption { Text(caption).font(.system(size: 9 * k, weight: .semibold)).tracking(0.8).foregroundStyle(T.dim) }
            }
            .foregroundStyle(T.ink.opacity(enabled ? 1 : 0.32))
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(KeyCircle(active: active))
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityHint(enabled ? "" : "Not available right now")
    }
}

/**
 * The Touch style's keys under the big surface: Home over Play / Pause on the left, a large
 * Back in the middle, and a tall pill on the right (volume, or channels on live TV, like the
 * second row of circles). Everything scales from [width].
 */
struct TouchKeys: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    let width: CGFloat

    /** The small round keys' size (Home, Play; also the row under the Touch pad). */
    static func small(_ width: CGFloat) -> CGFloat { min(68, max(52, width * 0.17)) }

    var body: some View {
        let small = Self.small(width)
        let gap = small * 0.2
        let big = small * 2 + gap
        let box = vm.boxMode
        let live = vm.nowOn?.live == true || box
        HStack(spacing: 0) {
            // Dish TV mode: Menu and Guide where Home and Play are (Home would leave the box's input).
            if box {
                VStack(spacing: gap) {
                    GlassKey(symbol: "line.3.horizontal", label: "Menu", size: small, icon: 19, enabled: vm.can(.menu), onDisabled: { vm.explain(.menu) }) { vm.press(.menu) }
                    GlassKey(symbol: "list.bullet.rectangle", label: "Guide", size: small, icon: 19, enabled: vm.can(.guide), onDisabled: { vm.explain(.guide) }) { vm.press(.guide) }
                }
            } else {
            VStack(spacing: gap) {
                GlassKey(symbol: "tv", label: "Home", size: small, icon: 19, enabled: vm.can(.home), onDisabled: { vm.explain(.home) }) { vm.press(.home) }
                GlassKey(symbol: vm.playing ? "pause.fill" : "play.fill", label: vm.playing ? "Pause" : "Play", size: small, icon: 19,
                         enabled: vm.can(.playPause), onDisabled: { vm.explain(.playPause) }) { vm.press(.playPause) }
            }
            }
            Spacer(minLength: 0)
            GlassKey(symbol: "chevron.left", label: "Back", size: big, icon: 30, enabled: vm.can(.back), onDisabled: { vm.explain(.back) }) { vm.press(.back) }
            Spacer(minLength: 0)
            if live {
                TouchRocker(word: "CH", upLabel: "Channel up", downLabel: "Channel down", width: small, height: big,
                            enabled: vm.can(.chUp), onDisabled: { vm.explain(.chUp) },
                            onUp: { vm.press(.chUp) }, onDown: { vm.press(.chDown) })
            } else {
                TouchRocker(word: "VOL", upLabel: "Volume up", downLabel: "Volume down", width: small, height: big,
                            enabled: vm.can(.volUp), onDisabled: { vm.explain(.volUp) },
                            onUp: { vm.press(.volUp, quiet: true) }, onDown: { vm.press(.volDown, quiet: true) })
            }
        }
        .frame(width: width)
    }
}

/**
 * The Touch style's keys in landscape, the same on both sides of a big round Back: volume (with
 * mute) and playback in tall pills, and four named circles on top. While the TV shows live TV
 * (or a Dish TV box) the playback pill turns into channels, with the guide in the middle.
 */
struct TouchGrid: View {
    @ObservedObject var vm: RemoteModel
    let width: CGFloat
    let openKeys: () -> Void
    let openMore: () -> Void

    var body: some View {
        let size = (width * 0.19).rounded()
        let gap = (width - size * 4) / 3
        let row: CGFloat = 20
        // As tall as two circles and the name between them.
        let big = size * 2 + 21 + row
        let live = vm.nowOn?.live == true || vm.boxMode
        VStack(spacing: row) {
            HStack(spacing: gap) {
                // Dish TV mode: Menu instead of Home, which would leave the box's input.
                if vm.boxMode { key("line.3.horizontal", "Menu", size, .menu) { vm.press(.menu) } } else { home(size) }
                search(size); voice(size); more(size)
            }
            HStack(alignment: .top, spacing: 0) {
                tall(size, big, "Volume", [("plus", "Volume up", .volUp), (vm.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", vm.muted ? "Unmute" : "Mute", .mute), ("minus", "Volume down", .volDown)])
                Spacer(minLength: 0)
                bigBack(big)
                Spacer(minLength: 0)
                if live {
                    tall(size, big, "Channel", [("chevron.up", "Channel up", .chUp), ("list.bullet.rectangle", "Guide", .guide), ("chevron.down", "Channel down", .chDown)])
                } else {
                    tall(size, big, "Playback", [("goforward.10", "Forward", .fastForward), (vm.playing ? "pause.fill" : "play.fill", vm.playing ? "Pause" : "Play", .playPause), ("gobackward.10", "Rewind", .rewind)])
                }
            }
            .coach("keys")
        }
        .frame(width: width)
        .animation(.easeOut(duration: 0.2), value: live)
    }

    private func search(_ size: CGFloat) -> some View { key("magnifyingglass", "Search", size, .home, action: openKeys).coach("search") }
    private func voice(_ size: CGFloat) -> some View { key("mic.fill", "Voice", size, .home, say: "Voice assistant", active: vm.listening) { vm.openAssistant() }.coach("voice") }
    private func more(_ size: CGFloat) -> some View { key("ellipsis", "More", size, nil, say: "More: keys, inputs and apps", action: openMore).coach("more") }
    private func home(_ size: CGFloat) -> some View { key("tv", "Home", size, .home) { vm.press(.home) } }

    private func bigBack(_ big: CGFloat) -> some View {
        GlassKey(symbol: "chevron.left", label: "Back", size: big, icon: 28, enabled: vm.can(.back), onDisabled: { vm.explain(.back) }) { vm.press(.back) }
            .captioned("Back", true, on: vm.can(.back))
    }

    /** A tall pill of three keys. Volume and channels repeat while held; the middle one doesn't. */
    private func tall(_ w: CGFloat, _ h: CGFloat, _ name: String, _ keys: [(String, String, RemoteKey)]) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<keys.count, id: \.self) { i in
                let (symbol, label, k) = keys[i]
                let on = vm.can(k)
                let press = { if on { vm.press(k, quiet: k == .volUp || k == .volDown) } else { vm.explain(k) } }
                let icon = Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(T.ink.opacity(on ? 1 : 0.32))
                    .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                if [.volUp, .volDown, .chUp, .chDown].contains(k) {
                    RepeatKey(action: press) { icon }.accessibilityLabel(label)
                } else {
                    Button(action: press) { icon }.buttonStyle(Pressable()).accessibilityLabel(label)
                }
            }
        }
        .padding(.vertical, 5).frame(width: w, height: h)
        .background(Capsule().fill(T.key)).clipShape(Capsule()).depth(Capsule())
        .captioned(name, true, on: keys.contains { vm.can($0.2) })
    }

    private func key(_ symbol: String, _ name: String, _ size: CGFloat, _ needs: RemoteKey?, say: String? = nil, active: Bool = false, action: @escaping () -> Void) -> some View {
        let on = needs.map { vm.can($0) } ?? true
        return GlassKey(symbol: symbol, label: say ?? name, size: size, icon: 20, active: active, enabled: on, onDisabled: { if let needs { vm.explain(needs) } }, action: action)
            .captioned(name, true, on: on)
    }
}

/** The Touch style's tall pill: up, the word (VOL / CH), down; both ends repeat while held. Same fill as the round keys. */
struct TouchRocker: View {
    let word: String
    let upLabel: String
    let downLabel: String
    let width: CGFloat
    let height: CGFloat
    var enabled = true
    var onDisabled: () -> Void = {}
    let onUp: () -> Void
    let onDown: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RepeatKey(action: { enabled ? onUp() : onDisabled() }) {
                Image(systemName: "chevron.up").font(.system(size: 20, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityLabel(upLabel)
            Text(word).font(.system(size: 13, weight: .semibold)).tracking(1).accessibilityHidden(true)
            RepeatKey(action: { enabled ? onDown() : onDisabled() }) {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityLabel(downLabel)
        }
        .foregroundStyle(T.ink.opacity(enabled ? 1 : 0.32))
        .frame(width: width, height: height)
        .background(Capsule().fill(T.key))
        .clipShape(Capsule())
        .depth(Capsule())
    }
}

/**
 * Home's pages of circles, swiped across, or up and down in landscape (the page leaving fades and shrinks a little as the
 * next fades in): the main keys; more keys; then quick access apps (eight, then seven more
 * and All apps). With quick access in More, only the first two.
 */
struct KeyPages: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    /** The iPhone on its side: three rows of apps, and pages that go up and down, like the dots beside them. */
    var wide = false
    @Binding var numpad: Bool
    @Binding var page: Int?
    /** The page really in view, from the scroll position. */
    @Binding var showing: Int
    let openKeys: () -> Void
    let openMore: () -> Void
    let openApps: (Bool) -> Void
    let openSleep: () -> Void

    // Dish TV mode has no apps: just the two pages of keys.
    static func count(_ vm: RemoteModel, wide: Bool) -> Int {
        if vm.settings.appsIn == "more" || vm.boxMode { return 2 }
        return 2 + AppsPage.pages(vm.shortcuts.filter(\.pinned).count, wide: wide)
    }
    private var count: Int { Self.count(vm, wide: wide) }
    /** Not being swiped, or gliding to a page. */
    @State private var still = true
    private var side: CGFloat { wide ? 34 : 20 }
    private var pageHeight: CGFloat { (wide ? SideLayout.keys : KEY * 2 + 14) + 2 * SHADOW_ROOM }

    var body: some View {
        ScrollView(wide ? .vertical : .horizontal) {
            Group {
                if wide { LazyVStack(spacing: 0) { allPages } } else { LazyHStack(spacing: 0) { allPages } }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $page)
        .onScrollGeometryChange(for: Int.self) { g in
            let along = wide ? g.contentOffset.y : g.contentOffset.x, page = wide ? g.containerSize.height : g.containerSize.width
            return page > 0 ? Int((along / page).rounded()) : 0
        } action: { showing = max(0, $1) }
        // Turning the iPhone rebuilds the pages at their new size, which can leave the first one in
        // view while the pills say another: go back to the page that was showing.
        .task(id: wide) {
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled, let p = page, p != showing, p < count else { return }
            page = nil
            try? await Task.sleep(nanoseconds: 20_000_000)
            page = p
        }
        // Whatever happened while the screen settled, the dots end up on the page in view.
        .onScrollPhaseChange { _, phase in still = phase == .idle }
        .task(id: [showing, page ?? -1, still ? 1 : 0]) {
            guard still, page != showing else { return }
            try? await Task.sleep(nanoseconds: wide ? 60_000_000 : 500_000_000)
            if !Task.isCancelled { page = showing }
        }
        .frame(width: KEYROW_W + side * 2, height: pageHeight)
        // On its side the pages move up and down: they melt away above and below the keys
        // instead of being cut off in a straight line.
        .mask {
            if wide {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: SHADOW_ROOM)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: SHADOW_ROOM)
                }
            } else { Color.black }
        }
        .padding(.vertical, -SHADOW_ROOM)   // the extra room overlaps the space around; layout is unchanged
        // The tour outlines the keys themselves, not the 20 pt of scroll room on each side.
        .padding(.horizontal, -side).coach("keys").padding(.horizontal, wide ? 0 : side)
    }

    private var allPages: some View {
        ForEach(0..<count, id: \.self) { i in
            Group {
                switch i {
                case 0: if vm.boxMode { boxKeys } else { mainKeys }
                case 1: if vm.boxMode { boxMoreKeys } else { moreKeys }
                default: AppsPage(vm: vm, accent: accent, part: i - 2, wide: wide, openApps: openApps)
                }
            }
            // Room above and below the keys for their shadows: a scroll view clips to its
            // frame, which cut the shadows off square and left a grey band behind the rows.
            .frame(width: KEYROW_W + side * 2, height: pageHeight)
            .modifier(PageBlend(wide: wide))
            // Only the page showing takes touches.
            .allowsHitTesting(!wide || i == showing)
            .accessibilityHidden(wide && i != showing)
            .id(i)
        }
    }

    /** Between the two rows of keys: a little more on its side, where each key has its name under it. */
    private var rows: CGFloat { wide ? 44 : 14 }

    private func k(_ sym: String, _ label: String, _ key: RemoteKey, icon: CGFloat = 21, quiet: Bool = false, short: String? = nil) -> some View {
        GlassKey(symbol: sym, label: label, size: KEY, icon: icon, enabled: vm.can(key), onDisabled: { vm.explain(key) }) { vm.press(key, quiet: quiet) }
            .captioned(short ?? label, wide, on: vm.can(key))
    }

    private var mainKeys: some View {
        Group {
            VStack(spacing: rows) {
                HStack(spacing: 14) {
                    k("arrow.uturn.backward", "Back", .back, icon: 21)
                    k("tv", "Home", .home, icon: 21)
                    // Live TV (a set-top box: Tata Play, Airtel, Dish TV…): Mute where Play / Pause would be.
                    if vm.nowOn?.live == true { k(vm.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", vm.muted ? "Unmute" : "Mute", .mute, icon: 19) }
                    else { k(vm.playing ? "pause.fill" : "play.fill", vm.playing ? "Pause" : "Play", .playPause) }
                    GlassKey(symbol: "magnifyingglass", label: "Search", size: KEY, icon: 22, enabled: vm.can(.home), onDisabled: { vm.explain(.home) }, action: openKeys).coach("search").captioned("Search", wide, on: vm.can(.home))
                }
                HStack(spacing: 14) {
                    // Live TV: channels and numbers. Apps: volume and the voice assistant.
                    if vm.nowOn?.live == true {
                        GlassKey(symbol: "minus", caption: "CH", label: "Channel down", size: KEY, icon: 18, enabled: vm.can(.chDown), onDisabled: { vm.explain(.chDown) }) { vm.press(.chDown) }.captioned("Ch down", wide, on: vm.can(.chDown))
                        GlassKey(symbol: "plus", caption: "CH", label: "Channel up", size: KEY, icon: 18, enabled: vm.can(.chUp), onDisabled: { vm.explain(.chUp) }) { vm.press(.chUp) }.captioned("Ch up", wide, on: vm.can(.chUp))
                        GlassKey(word: "123", label: "Number pad", size: KEY, active: numpad, enabled: vm.can(.n0), onDisabled: { vm.explain(.n0) }) { numpad.toggle() }.captioned("Numbers", wide, on: vm.can(.n0))
                    } else {
                        k("speaker.wave.1.fill", "Volume down", .volDown, icon: 19, quiet: true, short: "Vol down")
                        k("speaker.wave.3.fill", "Volume up", .volUp, icon: 19, quiet: true, short: "Vol up")
                        GlassKey(symbol: "mic.fill", label: "Voice assistant", size: KEY, icon: 21, active: vm.listening, enabled: vm.can(.home), onDisabled: { vm.explain(.home) }) { vm.openAssistant() }.coach("voice").captioned("Voice", wide, on: vm.can(.home))
                    }
                    GlassKey(symbol: "ellipsis", label: "More: keys, inputs and apps", size: KEY, icon: 20, action: openMore).coach("more").captioned("More", wide)
                }
            }
        }
    }

    /**
     * Dish TV mode, first page: Back · Menu · Mute · Guide, then channel down / up, numbers and
     * More. No Home, Search, voice or playback: a DTH box has none of them, and Home would take
     * the TV away from the box's input.
     */
    private var boxKeys: some View {
        VStack(spacing: rows) {
            HStack(spacing: 14) {
                k("arrow.uturn.backward", "Back", .back, icon: 21)
                k("line.3.horizontal", "Menu", .menu, icon: 21)
                k(vm.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", vm.muted ? "Unmute" : "Mute", .mute, icon: 19)
                k("list.bullet.rectangle", "Guide", .guide)
            }
            HStack(spacing: 14) {
                GlassKey(symbol: "minus", caption: "CH", label: "Channel down", size: KEY, icon: 18, enabled: vm.can(.chDown), onDisabled: { vm.explain(.chDown) }) { vm.press(.chDown) }.captioned("Ch down", wide, on: vm.can(.chDown))
                GlassKey(symbol: "plus", caption: "CH", label: "Channel up", size: KEY, icon: 18, enabled: vm.can(.chUp), onDisabled: { vm.explain(.chUp) }) { vm.press(.chUp) }.captioned("Ch up", wide, on: vm.can(.chUp))
                GlassKey(word: "123", label: "Number pad", size: KEY, active: numpad, enabled: vm.can(.n0), onDisabled: { vm.explain(.n0) }) { numpad.toggle() }.captioned("Numbers", wide, on: vm.can(.n0))
                GlassKey(symbol: "ellipsis", label: "More keys", size: KEY, icon: 20, action: openMore).coach("more").captioned("More", wide)
            }
        }
    }

    /** Dish TV mode, second page: Info · Audio language · Input · Sleep, then the four colour keys. */
    private var boxMoreKeys: some View {
        VStack(spacing: rows) {
            HStack(spacing: 14) {
                k("info.circle", "Info", .info)
                k("captions.bubble", "Audio language", .audio, icon: 20, short: "Audio")
                k("rectangle.portrait.and.arrow.right", "Input", .input, icon: 20)
                GlassKey(symbol: "moon.zzz", label: vm.sleepAt == nil ? "Sleep timer" : "Sleep timer, on", size: KEY, icon: 21, active: vm.sleepAt != nil,
                         enabled: vm.can(.power), onDisabled: { vm.explain(.power) }, action: openSleep).captioned("Sleep", wide, on: vm.can(.power))
            }
            HStack(spacing: 14) {
                ForEach([(RemoteKey.red, "Red", Color(hex: 0xE5484D)), (.green, "Green", Color(hex: 0x30A46C)),
                         (.yellow, "Yellow", Color(hex: 0xF5D90A)), (.blue, "Blue", Color(hex: 0x3E63DD))], id: \.1) { key, label, c in
                    ZStack {
                        GlassKey(label: "\(label) key", size: KEY, enabled: vm.can(key), onDisabled: { vm.explain(key) }) { vm.press(key) }
                        // The colour itself, as a dot (draws only; taps go to the key under it).
                        Circle().fill(c).frame(width: KEY * 0.26, height: KEY * 0.26).opacity(vm.can(key) ? 1 : 0.32).allowsHitTesting(false)
                    }
                    .captioned(label, wide, on: vm.can(key))
                }
            }
        }
    }

    private var moreKeys: some View {
        Group {
            VStack(spacing: rows) {
                HStack(spacing: 14) {
                    k("gobackward.10", "Rewind", .rewind, icon: 21)
                    k("goforward.10", "Fast forward", .fastForward, icon: 21, short: "Forward")
                    k(vm.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", vm.muted ? "Unmute" : "Mute", .mute, icon: 19)
                    // Sleep: the minutes left while it counts down.
                    TimelineView(.periodic(from: .now, by: 15)) { t in
                        let left = vm.sleepAt.map { max(1, Int(ceil($0.timeIntervalSince(t.date) / 60))) }
                        GlassKey(symbol: left == nil ? "moon.zzz" : nil, word: left.map { "\($0)m" },
                                 label: left.map { "Sleep timer, \($0) minutes left" } ?? "Sleep timer", size: KEY, icon: 21, active: left != nil,
                                 enabled: vm.can(.power), onDisabled: { vm.explain(.power) }, action: openSleep).captioned("Sleep", wide, on: vm.can(.power))
                    }
                }
                HStack(spacing: 14) {
                    k("info.circle", "Info", .info)
                    k("list.bullet.rectangle", "Guide", .guide)
                    k("rectangle.portrait.and.arrow.right", "Input", .input, icon: 20)
                    k("slider.horizontal.3", "TV settings", .settings, icon: 20, short: "Settings")
                }
            }
        }
    }
}

/** How a page leaves and the next arrives while swiping. */
private struct PageBlend: ViewModifier {
    let wide: Bool
    func body(content: Content) -> some View {
        if wide {
            // On its side the pages go up and down; a page is mostly gone before the next one fills in.
            content.scrollTransition(.interactive, axis: .vertical) { c, phase in
                c.opacity(1 - min(1, abs(phase.value) * 1.6)).scaleEffect(1 - 0.08 * abs(phase.value))
            }
        } else {
            content.scrollTransition(.interactive, axis: .horizontal) { c, phase in
                c.opacity(1 - min(1, abs(phase.value) * 1.4)).scaleEffect(1 - 0.08 * abs(phase.value))
            }
        }
    }
}

/**
 * A page of quick access circles: eight apps on the first, seven more and All apps (always
 * the very last place) on the second. Empty places are faint rings with a +. Drag an app onto
 * another to move it there.
 */
struct AppsPage: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    let part: Int
    var wide = false
    let openApps: (Bool) -> Void

    /** Index into the pinned list, nil for an empty place, -1 for All apps. */
    static func cells(_ count: Int, _ part: Int) -> [Int?] {
        part == 0 ? (0..<8).map { $0 < count ? $0 : nil } : (8..<15).map { $0 < count ? $0 : nil } + [-1]
    }

    /** On its side a page holds twelve: up to eleven apps and All apps fit on one page. */
    static func pages(_ count: Int, wide: Bool) -> Int { wide && count <= 11 ? 1 : 2 }
    static func wideCells(_ count: Int, _ part: Int) -> [Int?] {
        if count <= 11 { return (0..<11).map { $0 < count ? $0 : nil } + [-1] }
        return part == 0 ? (0..<12).map { $0 } : (12..<15).map { $0 < count ? $0 : nil } + [-1]
    }

    var body: some View {
        let pinned = vm.shortcuts.filter(\.pinned)
        let cells = wide ? Self.wideCells(pinned.count, part) : Self.cells(pinned.count, part)
        let ready = vm.active != nil && vm.link == .ready
        VStack(spacing: wide ? SideLayout.row : 14) {
            ForEach(0..<(cells.count / 4), id: \.self) { r in
                HStack(spacing: 14) {
                    ForEach(0..<4, id: \.self) { c in
                        let cell = cells[r * 4 + c]
                        if cell == -1 {
                            GlassKey(symbol: "square.grid.2x2", label: "All apps", size: KEY, icon: 21) { openApps(false) }
                        } else if let i = cell {
                            let s = pinned[i]
                            AppTile(s: s, size: KEY)
                                .onTapGesture { if ready { vm.launch(s) } else { vm.explain(.home) } }
                                .draggable(s.id)
                                .dropDestination(for: String.self) { ids, _ in
                                    guard let id = ids.first, let from = pinned.firstIndex(where: { $0.id == id }), from != i else { return false }
                                    vm.movePinned(pinned[from], i - from); vm.feel.fire(.tick)
                                    return true
                                }
                        } else {
                            Button { openApps(true) } label: {
                                Image(systemName: "plus").font(.system(size: 16, weight: .medium)).foregroundStyle(T.ink.opacity(0.3))
                                    .frame(width: KEY, height: KEY)
                                    .overlay(Circle().strokeBorder(T.ink.opacity(0.1), lineWidth: 1))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add apps")
                        }
                    }
                }
            }
        }
    }
}

/** Back · ◀ · ▲ · OK · ▼ · ▶ in one capsule, for sheets that cover the dial (More, Search). */
struct NavPad: View {
    @ObservedObject var vm: RemoteModel
    var body: some View {
        let keys: [(RemoteKey, String?)] = [(.back, "arrow.uturn.backward"), (.left, "chevron.left"), (.up, "chevron.up"), (.ok, nil), (.down, "chevron.down"), (.right, "chevron.right")]
        HStack(spacing: 0) {
            ForEach(0..<keys.count, id: \.self) { i in
                let (k, sym) = keys[i]
                Button { if vm.can(k) { vm.press(k) } else { vm.explain(k) } } label: {
                    Group {
                        if let sym { Image(systemName: sym).font(.system(size: 18, weight: .semibold)) }
                        else { Text("OK").font(.system(size: 13, weight: .semibold)).frame(width: 38, height: 38).background(Circle().fill(T.ink.opacity(0.12))) }
                    }
                    .foregroundStyle(T.ink.opacity(vm.can(k) ? 1 : 0.3))
                    .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(k.word)
                if i == 0 { Rectangle().fill(T.ink.opacity(0.08)).frame(width: 1, height: 24) }
            }
        }
        .frame(height: 54)
        .background(Capsule().fill(T.high)).depth(Capsule(), soft: true)
    }
}

/** Page dots: a pill in the accent colour for the page showing; tap anywhere on them for the next page (and round again). */
struct PagePills: View {
    let count: Int
    let page: Int
    let accent: Color
    let next: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(i == page ? accent : T.dotOff).frame(width: i == page ? 18 : 6, height: 6)
            }
        }
        .animation(.easeOut(duration: 0.2), value: page)
        .padding(.horizontal, 10).frame(height: 40).contentShape(Rectangle())
        .onTapGesture(perform: next)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(page + 1) of \(count)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows the next page")
    }
}

/** Text that scrolls round when it's wider than its space. */
struct Marquee: View {
    let text: String
    var font: Font = .system(size: 13)
    var color: Color = T.dim
    @State private var w: CGFloat = 0
    @State private var box: CGFloat = 0
    @State private var go = false
    var body: some View {
        GeometryReader { g in
            let over = w > g.size.width
            HStack(spacing: 40) {
                Text(text).font(font).foregroundStyle(color).fixedSize()
                    .background(GeometryReader { t in Color.clear.onAppear { w = t.size.width } .onChange(of: text) { _, _ in w = t.size.width } })
                if over { Text(text).font(font).foregroundStyle(color).fixedSize() }
            }
            .offset(x: over && go ? -(w + 40) : 0)
            .animation(over && go ? .linear(duration: Double(w + 40) / 30).delay(1.2).repeatForever(autoreverses: false) : .default, value: go)
            .onAppear { box = g.size.width; go = true }
            .onChange(of: text) { _, _ in go = false; DispatchQueue.main.async { go = true } }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/**
 * The volume ring around the dial. With the TV's volume known, it fills from the bottom,
 * clockwise, with the number at its foot; otherwise an arc follows the finger while turning.
 */
struct VolumeRing: View {
    let size: CGFloat
    let accent: Color
    let level: Double?
    let value: String?
    let pad: PadState

    var body: some View {
        let r = size / 2 - RING_BAND / 2
        ZStack {
            Circle().stroke(T.ink.opacity(0.14), lineWidth: 3).frame(width: r * 2, height: r * 2)
            if let level {
                Circle().trim(from: 0, to: max(0.001, level))
                    .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(90)) // start at the bottom
                    .frame(width: r * 2, height: r * 2)
                    .animation(.easeOut(duration: 0.16), value: level)
            } else if pad.turning && pad.ringSweep != 0 {
                let from = pad.ringSweep > 0 ? pad.ringStart : pad.ringStart + pad.ringSweep
                Circle().trim(from: 0, to: abs(pad.ringSweep) / 360)
                    .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(from))
                    .frame(width: r * 2, height: r * 2)
            }
            if let value, !pad.turning {
                Text(value).font(.system(size: 12, weight: .medium)).foregroundStyle(T.dim)
                    .padding(.horizontal, 8).background(Capsule().fill(T.screen))
                    .offset(y: r)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/** What the two-finger slide is doing: louder / quieter speaker, or + / − channel, in white. */
struct TwoHint: View {
    let key: RemoteKey?
    var big: CGFloat = 34
    var body: some View {
        VStack(spacing: 6) {
            if let k = key {
                let (sym, word): (String, String) = {
                    switch k {
                    case .volUp: return ("speaker.wave.3.fill", "Vol")
                    case .volDown: return ("speaker.wave.1.fill", "Vol")
                    case .chUp: return ("chevron.forward.2", "Channel")
                    default: return ("chevron.backward.2", "Channel")
                    }
                }()
                Image(systemName: sym).font(.system(size: big, weight: .medium)).foregroundStyle(T.ink)
                Text(word).font(.system(size: 14, weight: .medium)).foregroundStyle(T.ink)
            }
        }
    }
}

struct DialFace: View {
    let size: CGFloat
    let pad: PadState
    let toast: String?
    let toastSymbol: String?
    let offline: Bool
    /** "No TV connected", or which TV can't be reached (a tap tries it again). */
    var offlineTitle = "No TV connected"

    var body: some View {
        let well = size * 0.385
        let cs = size * 0.075
        ZStack {
            Circle().fill(T.container).depth(Circle())
            if offline {
                VStack(spacing: 8) {
                    Image(systemName: "tv").font(.system(size: size * 0.13)).foregroundStyle(T.dim)
                    Text(offlineTitle).font(.system(size: 15, weight: .semibold)).foregroundStyle(T.dim)
                        .multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, size * 0.16)
                    Text(offlineTitle == "No TV connected" ? "Tap to choose a TV" : "Tap to try again").font(.system(size: 13)).foregroundStyle(T.muted)
                }
            } else {
                if !pad.two {
                    let arrows: [(RemoteKey, String, CGSize)] = [
                        (.up, "chevron.up", CGSize(width: 0, height: -size * 0.39)),
                        (.down, "chevron.down", CGSize(width: 0, height: size * 0.39)),
                        (.left, "chevron.left", CGSize(width: -size * 0.39, height: 0)),
                        (.right, "chevron.right", CGSize(width: size * 0.39, height: 0))]
                    ForEach(0..<4, id: \.self) { i in
                        Image(systemName: arrows[i].1).font(.system(size: cs, weight: .semibold))
                            .foregroundStyle(pad.lit == arrows[i].0 ? T.ink : T.dim).offset(arrows[i].2)
                    }
                }
                Circle().fill(pad.wellDown ? T.pressed : T.highest).frame(width: well, height: well)
                    .scaleEffect(pad.wellDown ? 0.97 : 1)
                Group {
                    if pad.two { TwoHint(key: pad.twoKey, big: 26) }
                    else if let toast {
                        VStack(spacing: 4) {
                            if let s = toastSymbol { Image(systemName: s).font(.system(size: 22, weight: .medium)).foregroundStyle(T.ink) }
                            Text(toast).font(.system(size: pad.turning ? 22 : 12.5, weight: .medium)).foregroundStyle(T.ink)
                                .multilineTextAlignment(.center).padding(.horizontal, 10)
                        }
                        .frame(width: well)
                    } else {
                        Text("OK").font(.system(size: 17, weight: .semibold)).tracking(1).foregroundStyle(pad.wellDown ? T.ink : T.dim)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.12), value: pad)
    }
}

struct TrackpadFace: View {
    let width: CGFloat
    let height: CGFloat
    let pad: PadState
    let offline: Bool
    var offlineTitle = "No TV connected"

    /** Arrows appear only as the finger nears their edge, and light up when a step goes that way. */
    private func near(_ k: RemoteKey) -> Double {
        if pad.lit == k { return 1 }
        guard let t = pad.touch else { return 0 }
        let d: CGFloat = { switch k { case .up: return t.y; case .down: return height - t.y; case .left: return t.x; default: return width - t.x } }()
        return Double(max(0, min(1, 1 - d / (min(width, height) * 0.5)))) * 0.85
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous).fill(T.container).depth(RoundedRectangle(cornerRadius: 32, style: .continuous))
            if !offline { TrackDots(pad: pad, width: width, height: height) }
            if offline {
                VStack(spacing: 6) {
                    Image(systemName: "tv").font(.system(size: 34)).foregroundStyle(T.dim)
                    Text(offlineTitle).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.dim)
                        .multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, 24)
                    Text(offlineTitle == "No TV connected" ? "Tap to choose a TV" : "Tap to try again").font(.system(size: 12)).foregroundStyle(T.muted)
                }
            } else if pad.two {
                TwoHint(key: pad.twoKey)
            } else {
                let arrows: [(RemoteKey, String, Alignment)] = [
                    (.up, "chevron.up", .top), (.down, "chevron.down", .bottom), (.left, "chevron.left", .leading), (.right, "chevron.right", .trailing)]
                ForEach(0..<4, id: \.self) { i in
                    Image(systemName: arrows[i].1).font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(T.ink).opacity(near(arrows[i].0))
                        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: arrows[i].2)
                }
            }
        }
        .frame(width: width, height: height)
    }
}

/** 1–9, then channel list · 0 · OK, as glass capsules. */
struct Numpad: View {
    @ObservedObject var vm: RemoteModel
    var body: some View {
        let rows: [[String]] = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["L", "0", "K"]]
        Group {
            VStack(spacing: 12) {
                ForEach(rows, id: \.self) { r in
                    HStack(spacing: 14) {
                        ForEach(r, id: \.self) { c in
                            Button {
                                switch c {
                                case "L": vm.press(.chList)
                                case "K": vm.press(.ok)
                                default: if let k = RemoteKey.forDigit(Character(c)) { vm.press(k) }
                                }
                            } label: {
                                Group {
                                    if c == "L" { Image(systemName: "list.bullet") } else { Text(c == "K" ? "OK" : c) }
                                }
                                .font(.system(size: c == "K" || c == "L" ? 17 : 22, weight: .medium, design: .rounded))
                                .foregroundStyle(T.ink)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .background(Capsule().fill(T.key)).depth(Capsule())
                            .accessibilityLabel(c == "L" ? "Channel list" : (c == "K" ? "OK" : c))
                        }
                    }
                }
            }
        }
    }
}



/** A round key: the key colour, a step lighter (and a touch smaller) while pressed or on; dims when it can't be used. */
struct KeyCircle: ButtonStyle {
    var active = false
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Circle().fill(configuration.isPressed || active ? T.container : T.key))
            .depth(Circle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.07) : .spring(response: 0.3, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

/** Any tappable surface: a touch smaller while pressed. */
struct Pressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/**
 * The trackpad's dot grid: dots near the finger grow brighter and larger and lean towards it,
 * with a soft glow under the finger; at rest they're a faint even grid.
 */
struct TrackDots: View {
    let pad: PadState
    let width: CGFloat
    let height: CGFloat
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 22, r: CGFloat = 1.4
            let t = pad.touch
            if let t {
                ctx.fill(Path(ellipseIn: CGRect(x: t.x - 90, y: t.y - 90, width: 180, height: 180)),
                         with: .radialGradient(Gradient(colors: [T.ink.opacity(0.10), .clear]), center: t, startRadius: 0, endRadius: 90))
            }
            var y = step / 2 + (size.height.truncatingRemainder(dividingBy: step)) / 2
            while y < size.height {
                var x = step / 2 + (size.width.truncatingRemainder(dividingBy: step)) / 2
                while x < size.width {
                    var p = CGPoint(x: x, y: y)
                    var f: CGFloat = 0
                    if let t {
                        let d = hypot(t.x - x, t.y - y)
                        f = max(0, 1 - d / 90)
                        p = CGPoint(x: x + (t.x - x) * 0.14 * f, y: y + (t.y - y) * 0.14 * f)
                    }
                    let rr = r * (1 + 0.9 * f)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)), with: .color(T.ink.opacity(0.09 + 0.55 * f)))
                    x += step
                }
                y += step
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.25), value: pad.touch == nil)
    }
}
