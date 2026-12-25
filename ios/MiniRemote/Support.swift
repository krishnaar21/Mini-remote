import StoreKit
import SwiftUI

/**
 * What's paid for. The remote is free (the dial, quick access in More, the Dark theme in red); three
 * one-time purchases open the rest, each with everything in the ones before it:
 * 1: Trackpad, quick access on the Home page. 2: Touch, every theme and accent. 5: Backup & restore.
 */
enum Level: Int, CaseIterable, Comparable {
    case free = 0, one = 1, two = 2, five = 5
    static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }

    static let paid: [Level] = [.one, .two, .five]
    var id: String { "com.krishna.miniremote.unlock\(rawValue)" }

    /** Moving up from a level already paid for costs the difference, through a purchase of its own. */
    static let upgrades: [(from: Level, to: Level)] = [(.one, .two), (.one, .five), (.two, .five)]
    static func upgradeID(_ from: Level, _ to: Level) -> String { "com.krishna.miniremote.upgrade\(from.rawValue)to\(to.rawValue)" }
    static var ids: [String] { paid.map(\.id) + upgrades.map { upgradeID($0.from, $0.to) } }

    /** What someone at [level] buys to get this one; nil if they have it already. */
    func toBuy(from level: Level) -> String? { level >= self ? nil : level == .free ? id : Level.upgradeID(level, self) }

    /** The level these purchases add up to. An upgrade counts only on top of the level it starts from. */
    static func of(owned: Set<String>) -> Level {
        var best = paid.last { owned.contains($0.id) } ?? .free
        for u in upgrades where best >= u.from && owned.contains(upgradeID(u.from, u.to)) { best = max(best, u.to) }
        return best
    }

    var symbol: String { self == .one ? "hand.draw" : self == .two ? "paintpalette" : "externaldrive" }
    var title: String { self == .one ? "Basic" : self == .two ? "Plus" : "Full" }
    /** One short line, so every row on the unlock sheet is as tall as the next. [level]: what they have already. */
    func text(from level: Level) -> String {
        switch self {
        case .free: return ""
        case .one: return "Trackpad and home page apps"
        case .two: return level == .one ? "Adds Touch, themes, colours" : "Basic, Touch, themes, colours"
        case .five: return level == .two ? "Adds Backup & restore" : "Plus, and Backup & restore"
        }
    }
    /** Everything this level opens. */
    var included: [String] {
        [(Level.one, "Trackpad control"), (.one, "Quick access on the Home page"), (.two, "Touch control"), (.two, "Every theme"), (.two, "Every accent colour"), (.five, "Backup & restore")]
            .filter { $0.0 <= self }.map { $0.1 }
    }

    /** What the unlock sheet's button buys: the row that was picked, or else (or once that's owned) the first on offer. */
    static func chosen(_ pick: Level?, of more: [Level]) -> Level? { more.first { $0 == pick } ?? more.first }

    static func control(_ c: String) -> Level { c == "trackpad" ? .one : c == "touch" ? .two : .free }
    static func appsIn(_ a: String) -> Level { a == "more" ? .free : .one }
    static func theme(_ t: String) -> Level { t == Settings().theme ? .free : .two }
    static func accent(_ hex: String) -> Level { hex.caseInsensitiveCompare(Settings().accentHex) == .orderedSame ? .free : .two }
    static let backup = Level.five
}

extension Settings {
    /** As the remote runs with this level: anything not paid for goes back to the free choice. */
    func allowed(_ level: Level) -> Settings {
        var s = self
        let free = Settings()
        if Level.control(controlStyle) > level { s.controlStyle = free.controlStyle }
        if Level.appsIn(appsIn) > level { s.appsIn = free.appsIn }
        if Level.theme(theme) > level { s.theme = free.theme }
        if Level.accent(accentHex) > level { s.accentHex = free.accentHex }
        return s
    }

    /**
     * What to save when the settings in use change to [new]: a choice that's locked for now, and wasn't
     * touched, is kept, so it comes back once it's paid for (or a purchase is restored).
     */
    func keeping(_ new: Settings, inUse: Settings) -> Settings {
        var s = new
        if new.controlStyle == inUse.controlStyle { s.controlStyle = controlStyle }
        if new.appsIn == inUse.appsIn { s.appsIn = appsIn }
        if new.theme == inUse.theme { s.theme = theme }
        if new.accentHex == inUse.accentHex { s.accentHex = accentHex }
        return s
    }
}

/** The purchases, through Apple. Prices come from the App Store, already in the buyer's currency. */
@MainActor
final class Unlocks: ObservableObject {
    static let shared = Unlocks()

    enum State: Equatable { case loading, ready, unavailable }
    /** Starts as it was last time, so the remote doesn't change its look while Apple is asked. */
    @Published private(set) var level = Level(rawValue: UserDefaults.standard.integer(forKey: "level")) ?? .free
    @Published private(set) var state: State = .loading
    @Published private(set) var paying: Level?
    @Published private(set) var restoring = false
    /** What went wrong, or what it's waiting for. */
    @Published private(set) var note: String?
    @Published private var products: [String: Product] = [:]
    /** A build Xcode put on the iPhone, with no App Store products: paying is pretend, and free. */
    @Published private(set) var pretend = false
    private var updates: Task<Void, Never>?

    var busy: Bool { paying != nil || restoring }

    /** What [l] costs from here (the difference, if a lower one is owned), as the App Store writes it where the buyer is: $2.00, ₹199.00, 1,99 €. */
    func price(_ l: Level) -> String? {
        guard let id = l.toBuy(from: level) else { return nil }
        return products[id]?.displayPrice ?? (pretend ? "$\(l.rawValue - level.rawValue).00" : nil)
    }

    /** From launch: what's been bought, and changes that arrive later (Ask to Buy, refunds, another iPhone). */
    func watch() {
        guard updates == nil else { return }
        #if DEBUG
        // Screenshot runs have everything open, or the level in SHOT_LEVEL.
        let env = ProcessInfo.processInfo.environment
        if env["SHOT"] != nil { pretend = true; level = Level(rawValue: Int(env["SHOT_LEVEL"] ?? "5") ?? 5) ?? .five; state = .ready; return }
        #endif
        updates = Task { [weak self] in
            for await r in Transaction.updates {
                if case .verified(let t) = r { await t.finish() }
                await self?.refresh()
            }
        }
        Task { await load(); await refresh() }
    }

    func refresh() async {
        var best = Level.free
        #if DEBUG
        if pretend { best = Level(rawValue: UserDefaults.standard.integer(forKey: "pretend.level")) ?? .free }
        #endif
        var owned: Set<String> = []
        for await r in Transaction.currentEntitlements {
            if case .verified(let t) = r, t.revocationDate == nil { owned.insert(t.productID) }
        }
        best = max(best, Level.of(owned: owned))
        if best != level { level = best }
        UserDefaults.standard.set(best.rawValue, forKey: "level")
    }

    /** Asked each time the sheet opens, so a change of App Store country shows. */
    func load() async {
        if products.isEmpty && !pretend { state = .loading }
        let l = (try? await Product.products(for: Level.ids)) ?? []
        if !l.isEmpty { products = Dictionary(uniqueKeysWithValues: l.map { ($0.id, $0) }); pretend = false }
        #if DEBUG
        if products.isEmpty { pretend = true }
        #endif
        state = products.isEmpty && !pretend ? .unavailable : .ready
    }

    /** A sheet opened afresh doesn't start with the last one's message. */
    func clearNote() { if !busy { note = nil } }

    func buy(_ l: Level) async {
        guard !busy else { return }
        paying = l; note = nil
        defer { paying = nil }
        #if DEBUG
        if pretend {
            level = max(level, l)
            UserDefaults.standard.set(level.rawValue, forKey: "pretend.level")
            return
        }
        #endif
        guard let id = l.toBuy(from: level), let p = products[id] else { return }
        do {
            switch try await p.purchase() {
            case .success(.verified(let t)): await t.finish(); await refresh()
            case .success(.unverified): note = "Apple couldn't confirm this payment. Try Restore purchases."
            case .pending: note = "Waiting for approval. It unlocks by itself once it's approved."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { note = "The payment didn't go through. Try again." }
    }

    #if DEBUG
    /** Test builds only: forgets the pretend purchase, to see the app as someone new does. TVs and settings stay. */
    func resetPretend() async {
        guard pretend, !busy else { return }
        note = nil
        UserDefaults.standard.removeObject(forKey: "pretend.level")
        await refresh()
    }
    #endif

    /** Bought before, on this or another iPhone with the same Apple Account. */
    func restore() async {
        guard !busy else { return }
        restoring = true; note = nil
        defer { restoring = false }
        do { try await AppStore.sync() } catch StoreKitError.userCancelled { return } catch { note = "Couldn't reach the App Store. Check your connection and try again."; return }
        await refresh()
        note = level == .free ? "No purchases found for this Apple Account." : "Purchases restored."
    }
}

/**
 * Settings › Unlock more, and what a locked choice opens ([need]: the least that unlocks it). Once
 * something is bought it shows their version, what's in it, and the way up. Tapping a card only picks
 * it; the button under them buys. The twin of Android's UnlockSheet.
 */
struct SupportSheet: View {
    @ObservedObject private var shop = Unlocks.shared
    let accent: Color
    var need: Level = .free
    /** What was tapped ("Touch"). */
    var what: String? = nil
    @State private var pick: Level?

    var body: some View {
        let has = shop.level, more = Level.paid.filter { $0 > has && $0 >= need }, chosen = Level.chosen(pick, of: more)
        VStack(alignment: .leading, spacing: 12) {
            UnlockArt(accent: accent, owned: has != .free).padding(.top, 28)
            SheetTitle(title: title, sub: sub, center: true)
            if what == nil && has != .free {
                SCard {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(has.included, id: \.self) { t in
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent).frame(width: 20).accessibilityHidden(true)
                                Text(t).font(.system(size: 15)).foregroundStyle(T.ink)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 18)
                }
                if !more.isEmpty { SHead(text: "Upgrade").padding(.bottom, 4) }
            }
            if !more.isEmpty {
                VStack(spacing: 10) { ForEach(more, id: \.self) { card($0, selected: $0 == chosen) } }
            }
            if let message {
                Text(message).font(.system(size: 13)).foregroundStyle(T.sub).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.horizontal, 6).padding(.top, 2)
            }
            if shop.state == .unavailable {
                WideButton(title: "Try again") { Task { await shop.load() } }
            } else if let l = chosen {
                let price = shop.price(l)
                WideButton(title: shop.paying != nil ? "One moment…" : price.map { "Unlock \(l.title) for \($0)" } ?? "Unlock \(l.title)",
                           enabled: price != nil && !shop.busy, raised: true) { Task { await shop.buy(l) } }
                    .padding(.top, -8)
            }
            if has != .five {
                Button { Task { await shop.restore() } } label: {
                    ZStack {
                        Text("Restore purchases").font(.system(size: 15, weight: .medium)).foregroundStyle(T.ink).opacity(shop.restoring ? 0 : 1)
                        if shop.restoring { ProgressView().tint(T.ink) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(Pressable()).disabled(shop.busy)
            }
            #if DEBUG
            if shop.pretend && has != .free && what == nil {
                Button { pick = nil; Task { await shop.resetPretend() } } label: {
                    Text("Reset test purchase").font(.system(size: 15, weight: .medium)).foregroundStyle(T.sub)
                        .frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(Pressable()).disabled(shop.busy).padding(.top, has == .five ? 0 : -12)
                .accessibilityHint("Test build only. Shows the app as before buying. Your TVs stay.")
            }
            #endif
        }
        .task { shop.clearNote(); await shop.load() }
    }

    private var title: String {
        if let what { return "Unlock \(what)" }
        return shop.level == .free ? "Unlock more" : "Mini Remote \(shop.level.title)"
    }

    private var sub: String {
        what != nil || shop.level == .free ? "Pay once and keep it. No subscription." : "This is your version. Thank you."
    }

    private var message: String? {
        if let n = shop.note { return n }
        if shop.state == .unavailable { return "Couldn't reach the App Store. Check your connection and try again." }
        if shop.level == .five { return nil }
        if shop.level != .free { return "You pay only the difference." }
        return shop.pretend ? "Test build: nothing is charged." : nil
    }

    private func card(_ l: Level, selected: Bool) -> some View {
        let price = shop.price(l), shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button { pick = l } label: {
            HStack(spacing: 14) {
                Image(systemName: l.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(T.ink)
                    .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(T.high))
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.title).font(.system(size: 17)).foregroundStyle(T.ink)
                    Text(l.text(from: shop.level)).font(.system(size: 13)).foregroundStyle(T.sub).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                Text(price ?? "$0.00").font(.system(size: 17, weight: .semibold)).foregroundStyle(T.ink).lineLimit(1).fixedSize()
                    .redacted(reason: price == nil ? .placeholder : [])
            }
            .padding(.horizontal, 16).frame(minHeight: 72)
            .background(shape.fill(T.container))
            .overlay(shape.strokeBorder(selected ? accent : .clear, lineWidth: 2))
            .contentShape(shape)
        }
        .buttonStyle(Pressable()).disabled(shop.busy)
        .accessibilityLabel([l.title, l.text(from: shop.level), price ?? "Loading price"].joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/**
 * Three small remotes fanned out: the dial in Dark, the trackpad in Navy and Touch in Light, so it
 * shows what the unlocks change. [owned] adds a tick. The twin of Android's UnlockArt.
 */
struct UnlockArt: View {
    let accent: Color
    var owned = false
    private enum Pad { case dial, trackpad, touch }
    /** Smaller on short iPhones, so the button under the cards stays in view. */
    private var scale: CGFloat {
        let h = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.height }.first ?? 852
        return h < 700 ? 0.6 : h < 830 ? 0.75 : 1
    }

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            remote(ctx, CGPoint(x: c.x - 50, y: c.y + 8), 112, -12, Palettes.navy, .trackpad)
            remote(ctx, CGPoint(x: c.x + 50, y: c.y + 8), 112, 12, Palettes.light, .touch)
            remote(ctx, c, 136, 0, Palettes.dark, .dial)
            if owned {
                let b = CGPoint(x: c.x + 30, y: c.y + 58)
                ctx.fill(circle(b, 15), with: .color(T.sheet)); ctx.fill(circle(b, 12), with: .color(T.ink))
                var tick = Path(); tick.move(to: CGPoint(x: b.x - 5, y: b.y + 0.5)); tick.addLine(to: CGPoint(x: b.x - 1.5, y: b.y + 4)); tick.addLine(to: CGPoint(x: b.x + 5, y: b.y - 3.5))
                ctx.stroke(tick, with: .color(T.sheet), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: 240, height: 152)
        // Behind the canvas, not in it: a canvas cuts off what's outside its frame, and the glow is taller.
        .background { Circle().fill(RadialGradient(colors: [accent.opacity(0.16), accent.opacity(0)], center: .center, startRadius: 0, endRadius: 105)).frame(width: 210, height: 210) }
        .scaleEffect(scale).frame(height: 152 * scale)
        .frame(maxWidth: .infinity).allowsHitTesting(false).accessibilityHidden(true)
    }

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }

    /** One remote, [h] tall, drawn around its own middle. */
    private func remote(_ base: GraphicsContext, _ at: CGPoint, _ h: CGFloat, _ turn: Double, _ p: Palette, _ pad: Pad) {
        var ctx = base
        ctx.translateBy(x: at.x, y: at.y); ctx.rotate(by: .degrees(turn))
        let w = h * 0.52
        let body = Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: w * 0.24, style: .continuous)
        ctx.fill(body, with: .color(Color(hex: p.bg)))
        ctx.stroke(body, with: .color(Color(hex: p.highest)), lineWidth: 1.2)
        let high = GraphicsContext.Shading.color(Color(hex: p.high)), highest = GraphicsContext.Shading.color(Color(hex: p.highest))
        let mid = CGPoint(x: 0, y: -h * 0.13)
        switch pad {
        case .dial:
            ctx.fill(circle(mid, w * 0.36), with: high); ctx.fill(circle(mid, w * 0.15), with: highest)
        case .trackpad:
            ctx.fill(Path(roundedRect: CGRect(x: -w * 0.36, y: mid.y - w * 0.36, width: w * 0.72, height: w * 0.72), cornerRadius: w * 0.16, style: .continuous), with: high)
            ctx.fill(circle(mid, w * 0.07), with: highest)
        case .touch:
            ctx.fill(Path(roundedRect: CGRect(x: -w * 0.36, y: -h * 0.36, width: w * 0.72, height: h * 0.54), cornerRadius: w * 0.16, style: .continuous), with: high)
        }
        for i in -1...1 { ctx.fill(circle(CGPoint(x: CGFloat(i) * w * 0.25, y: h * 0.27), w * 0.085), with: high) }
        ctx.fill(Path(roundedRect: CGRect(x: -w * 0.16, y: h * 0.38, width: w * 0.32, height: w * 0.055), cornerRadius: w * 0.03), with: .color(accent))
    }
}
