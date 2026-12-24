import SwiftUI

/* ------------------------------------------------------------ onboarding */

/**
 * First run: four short pages (what the app is, connecting, the remote's gestures, apps and
 * typing), each with a picture. Skip or Get started ends it; the guided tour follows.
 */
struct OnboardingView: View {
    let accent: Color
    let onDone: () -> Void
    @State private var page = 0
    @Environment(\.verticalSizeClass) private var vertical

    private let slides: [(String, String, String)] = [
        ("Your TV remote, on your iPhone", "Control Google TV, Android TV, Roku, Samsung and LG TVs: no account, no ads.", "dial"),
        ("Same Wi-Fi as your TV", "Turn the TV on and keep your iPhone on the same Wi-Fi. Mini Remote finds it; Google TVs show a code to pair once.", "wifi"),
        ("Swipe, tap, turn", "Swipe or tap the arrows on the dial, tap OK to select and hold it to talk. Turn your finger round the ring for volume.", "gesture"),
        ("Your apps, one tap away", "Your favourite apps are at the top of More. Swipe across the circles for more keys. Search types on the TV from your iPhone's keyboard.", "apps"),
    ]

    var body: some View {
        // On its side: the picture on the left, the words beside it.
        let side = vertical == .compact
        let slide = side ? AnyLayout(HStackLayout(spacing: 40)) : AnyLayout(VStackLayout(spacing: 0))
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < slides.count - 1 { Button("Skip", action: onDone).font(.system(size: 15, weight: .medium)).foregroundStyle(T.dim).padding(.horizontal, 20) }
            }
            .frame(height: 44)
            TabView(selection: $page) {
                ForEach(0..<slides.count, id: \.self) { i in
                    slide {
                        art(slides[i].2).frame(width: side ? 260 : nil, height: side ? 200 : 240)
                        VStack(alignment: side ? .leading : .center, spacing: 0) {
                            Text(slides[i].0).font(.system(size: 24, weight: .semibold)).foregroundStyle(T.ink).multilineTextAlignment(side ? .leading : .center).padding(.top, side ? 0 : 28)
                            Text(slides[i].1).font(.system(size: 15)).foregroundStyle(T.dim).multilineTextAlignment(side ? .leading : .center).lineSpacing(3)
                                .padding(.top, 12).frame(maxWidth: 360, alignment: side ? .leading : .center)
                        }
                    }
                    .padding(.horizontal, 32)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 6) {
                ForEach(0..<slides.count, id: \.self) { i in Capsule().fill(i == page ? accent : T.dotOff).frame(width: i == page ? 18 : 6, height: 6) }
            }
            .animation(.easeOut(duration: 0.2), value: page)
            .padding(.vertical, side ? 12 : 18)
            Button { if page < slides.count - 1 { withAnimation { page += 1 } } else { onDone() } } label: {
                Text(page < slides.count - 1 ? "Next" : "Get started").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Look.p.light ? .white : Color(hex: 0x111111))
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Look.p.light ? Color(hex: 0x1C1C1E) : Color(hex: 0xE3E3E3)))
            }
            .frame(maxWidth: side ? 360 : .infinity)
            .padding(.horizontal, 24).padding(.bottom, side ? 8 : 20)
        }
        .background(T.screen.ignoresSafeArea())
    }

    @ViewBuilder private func art(_ kind: String) -> some View {
        switch kind {
        case "dial", "gesture":
            ZStack {
                Circle().stroke(T.ink.opacity(0.12), lineWidth: 3).frame(width: 196, height: 196)
                Circle().trim(from: 0, to: 0.6).stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(90)).frame(width: 196, height: 196)
                Circle().fill(T.container).frame(width: 160, height: 160)
                Circle().fill(T.highest).frame(width: 62, height: 62)
                Text("OK").font(.system(size: 15, weight: .semibold)).foregroundStyle(T.dim)
                ForEach(0..<4, id: \.self) { i in
                    Image(systemName: ["chevron.up", "chevron.right", "chevron.down", "chevron.left"][i]).font(.system(size: 15, weight: .semibold)).foregroundStyle(T.ink)
                        .offset(x: [0, 58, 0, -58][i], y: [-58, 0, 58, 0][i])
                }
                if kind == "gesture" {
                    Image(systemName: "hand.point.up.left.fill").font(.system(size: 40)).foregroundStyle(accent).offset(x: 40, y: 54)
                    Image(systemName: "arrow.left.and.right").font(.system(size: 18, weight: .bold)).foregroundStyle(accent).offset(x: 0, y: 36)
                }
            }
        case "wifi":
            ZStack {
                Circle().fill(accent.opacity(0.07)).frame(width: 190, height: 190)
                Circle().fill(accent.opacity(0.12)).frame(width: 140, height: 140)
                VStack(spacing: 4) {
                    Image(systemName: "wifi").font(.system(size: 30, weight: .semibold)).foregroundStyle(accent)
                    Image(systemName: "tv").font(.system(size: 56, weight: .light)).foregroundStyle(T.ink)
                }
            }
        default:
            let colours: [UInt32] = [0xE50914, 0xFF0000, 0x1A98FF, 0x1DB954, 0x6B21A8, 0x0E2A5C, 0xE5A00D]
            VStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { r in
                    HStack(spacing: 12) {
                        ForEach(0..<4, id: \.self) { c in
                            let i = r * 4 + c
                            if i < 7 { Circle().fill(Color(hex: colours[i])).frame(width: 56, height: 56) }
                            else { Image(systemName: "square.grid.2x2").font(.system(size: 20)).foregroundStyle(T.ink).frame(width: 56, height: 56).background(Circle().fill(T.key)) }
                        }
                    }
                }
            }
        }
    }
}

/* ------------------------------------------------------------ guided tour */

/** Where the tour's spots are: each part it points at reports its bounds. */
struct CoachKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}

extension View {
    /** Marks a part of the screen the guided tour can point at (keeps the marks inside it too). */
    func coach(_ id: String) -> some View { transformAnchorPreference(key: CoachKey.self, value: .bounds) { $0[id] = $1 } }
}

/**
 * The guided tour, shown once to everyone (new installs after the welcome pages, and once to
 * people updating, see Storage's "tour2"): the screen dims, the part being explained shows through a spotlight with an
 * accent outline, and a card says what it does. Tap Next (or anywhere) to go on; Skip ends it.
 */
struct CoachTour: View {
    let rects: [String: CGRect]
    let accent: Color
    /** The control style in use ("dial", "trackpad" or "touch"): some stops are for one style only. */
    let style: String
    let onDone: () -> Void
    @State private var i = 0
    /** The card's measured height: it grows with its text, so the buttons always sit inside it. */
    @State private var cardH: CGFloat = 170

    private static let pads: Set<String> = ["trackpad", "touch"]

    /** The tour, in screen order: top bar, the middle, the keys, the bottom line, then Settings. nil styles: every style. */
    private static let steps: [(id: String, title: String, text: String, round: Bool, styles: Set<String>?)] = [
        ("tv", "Your TV", "Tap to find and pair your TV. A green dot means it's connected.", false, nil),
        ("power", "Power", "Turns the TV off, or back on.", true, nil),
        ("dial", "Move and select", "Swipe or tap the arrows to move. Tap OK to select, hold it to talk.", true, ["dial"]),
        ("dial", "Volume", "Run your finger round the ring to change the volume.", true, ["dial"]),
        ("dial", "Swipe to move", "Slide to move, tap to select. Two fingers up or down for volume.", false, pads),
        ("search", "Search", "Type on your iPhone and it goes to the TV.", true, nil),
        ("voice", "Voice", "Tap and speak to search by voice.", true, nil),
        ("more", "More", "Subtitles, inputs, sleep timer and all your apps.", true, nil),
        ("keys", "More keys", "Swipe sideways for more keys.", false, ["dial", "trackpad"]),
        ("keys", "Home, Back and volume", "The keys you use most, always in reach.", false, ["touch"]),
        ("pills", "Pages", "Tap for the next page of keys.", false, nil),
        ("tv", "Settings", "Tap your TV, then the gear, to change the remote's style, colours and apps.", false, nil),
    ]

    var body: some View {
        let steps = Self.steps.filter { ($0.styles == nil || $0.styles!.contains(style)) && rects[$0.id] != nil }
        GeometryReader { g in
            if steps.isEmpty { Color.clear.onAppear(perform: onDone) } else {
                let s = steps[min(i, steps.count - 1)]
                let r = rects[s.id] ?? .zero
                // The TV is a pill upright and a circle on its side.
                let round = s.round || (s.id == "tv" && abs(r.width - r.height) < 1)
                // The spotlight: the part with the same gap on every side (10 pt, less near the
                // screen's edges), never closer than 8 pt to them, so the outline is never cut off.
                let hole: CGRect = {
                    // The screen's own edges: in landscape the TV and power sit outside the safe area.
                    let lo = 8 - g.safeAreaInsets.leading, hi = g.size.width + g.safeAreaInsets.trailing - 8
                    let half = max(r.width, r.height) / 2
                    let base = round ? CGRect(x: r.midX - half, y: r.midY - half, width: half * 2, height: half * 2) : r
                    let pad = min(10, max(2, min(base.minX - lo, hi - base.maxX)))
                    let h = base.insetBy(dx: -pad, dy: -pad)
                    if round {
                        let rad = max(0, min(h.width / 2, h.midX - lo, hi - h.midX))
                        return CGRect(x: h.midX - rad, y: h.midY - rad, width: rad * 2, height: rad * 2)
                    }
                    let l = max(h.minX, lo), rr = min(h.maxX, hi)
                    return CGRect(x: l, y: h.minY, width: max(0, rr - l), height: h.height)
                }()
                let corner = round ? hole.width / 2 : 24
                let below = hole.maxY + 16 + cardH + 8 < g.size.height
                // On its side there's no room over or under: the card goes on the other half.
                let wide = g.size.width > g.size.height
                let cardW = wide ? min(360, g.size.width / 2 - 32) : g.size.width - 40
                let cardX = wide ? (hole.midX < g.size.width / 2 ? g.size.width * 0.75 : g.size.width * 0.25) : g.size.width / 2
                let cardY = wide ? g.size.height / 2 : (below ? hole.maxY + 16 + cardH / 2 : max(cardH / 2 + 8, hole.minY - 16 - cardH / 2))
                ZStack(alignment: .topLeading) {
                    // The dim, with the spotlight cut out (even-odd fill; reaching past the safe area).
                    Path { p in
                        p.addRect(CGRect(x: -200, y: -300, width: g.size.width + 400, height: g.size.height + 600))
                        p.addRoundedRect(in: hole, cornerSize: CGSize(width: corner, height: corner), style: .continuous)
                    }
                    .fill(Color.black.opacity(0.72), style: FillStyle(eoFill: true))
                    RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(accent, lineWidth: 2)
                        .frame(width: hole.width, height: hole.height).position(x: hole.midX, y: hole.midY)
                    card(s.title, wide ? s.text.replacingOccurrences(of: "Swipe sideways", with: "Swipe up or down") : s.text, number: min(i, steps.count - 1) + 1, of: steps.count, last: i >= steps.count - 1)
                        .frame(width: cardW)
                        .position(x: cardX, y: cardY)
                        .id(i)
                        .transition(.opacity)
                }
                // Past the safe area too, so a tap on the TV in the corner moves the tour on.
                .contentShape(Rectangle().inset(by: -80))
                .onTapGesture { next(steps.count) }
                .animation(.easeOut(duration: 0.25), value: i)
            }
        }
    }

    private func next(_ n: Int) { if i >= n - 1 { onDone() } else { i += 1 } }

    private func card(_ title: String, _ text: String, number: Int, of n: Int, last: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(number) of \(n)").font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
                Spacer()
                // The tour runs on a pretend TV: say so.
                Text("Demo TV · nothing is sent").font(.system(size: 12)).foregroundStyle(T.sub)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(T.ink.opacity(0.08)))
            }
            Text(title).font(.system(size: 18, weight: .semibold)).foregroundStyle(T.ink).padding(.top, 4)
            Text(text).font(.system(size: 14)).foregroundStyle(T.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            HStack {
                Button("Skip tour", action: onDone).font(.system(size: 14, weight: .medium)).foregroundStyle(T.dim)
                Spacer()
                Button { next(n) } label: {
                    Text(last ? "Done" : "Next").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 20).frame(height: 40).background(Capsule().fill(accent))
                }
            }
            .padding(.top, 14)
        }
        .padding(20)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { p in Color.clear.preference(key: CardHeightKey.self, value: p.size.height) })
        .onPreferenceChange(CardHeightKey.self) { if $0 > 0 { cardH = $0 } }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.sheet))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

/** The tour card's height, measured so it can sit just under (or over) the spotlight. */
private struct CardHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
