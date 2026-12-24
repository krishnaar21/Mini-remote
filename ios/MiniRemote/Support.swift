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

    var symbol: String { self == .one ? "cup.and.saucer" : self == .two ? "popcorn" : "gift" }
    var title: String { self == .one ? "Basic" : self == .two ? "Plus" : "Full" }
    var text: String {
        switch self {
        case .free: return ""
        case .one: return "Trackpad, and quick access on the Home page"
        case .two: return "All of Basic, with Touch, every theme and accent colour"
        case .five: return "All of Plus, with Backup & restore"
        }
    }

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

/** Settings › Support Mini Remote, and what a locked choice opens ([need]: the least that unlocks it). */
struct SupportSheet: View {
    @ObservedObject private var shop = Unlocks.shared
    let accent: Color
    var need: Level = .free
    /** What was tapped ("Touch"). */
    var what: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetTitle(title: what.map { "Unlock \($0)" } ?? (shop.level == .five ? "Thank you" : "Support Mini Remote"), sub: sub).padding(.top, 28)
            SCard {
                let shown = Level.paid.filter { $0 >= need }
                ForEach(shown, id: \.self) { l in
                    if l != shown.first { SLine() }
                    row(l)
                }
            }
            if shop.state == .unavailable { WideButton(title: "Try again", kind: .secondary) { Task { await shop.load() } } }
            Text(message).font(.system(size: 13)).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
            if shop.level != .five {
                Button { Task { await shop.restore() } } label: {
                    ZStack {
                        Text("Restore purchases").font(.system(size: 15, weight: .medium)).foregroundStyle(T.ink).opacity(shop.restoring ? 0 : 1)
                        if shop.restoring { ProgressView().tint(T.ink) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(Pressable()).disabled(shop.busy)
            }
        }
        .task { shop.clearNote(); await shop.load() }
    }

    private var sub: String {
        if what != nil { return "Pay once and keep it. It also supports the app." }
        return shop.level == .five ? "Everything is unlocked. Your support keeps the remote free for everyone."
            : "The remote is free. Pay once to unlock more and support the app."
    }

    private var message: String {
        if let n = shop.note { return n }
        if shop.state == .unavailable { return "Couldn't reach the App Store. Check your connection and try again." }
        if shop.pretend { return "Test build: nothing is charged." }
        return shop.level == .one || shop.level == .two ? "You pay only the difference. Paid once, through Apple. No subscription." : "Paid once, through Apple. No subscription."
    }

    private func row(_ l: Level) -> some View {
        let owned = shop.level >= l, price = shop.price(l)
        return HStack(spacing: 14) {
            Image(systemName: l.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(T.ink)
                .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(T.high)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(l.title).font(.system(size: 17)).foregroundStyle(T.ink)
                Text(l.text).font(.system(size: 13)).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if owned {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(accent).frame(minWidth: 44).accessibilityLabel("Unlocked")
            } else {
                Button { Task { await shop.buy(l) } } label: {
                    ZStack {
                        Text(price ?? "$0.00").font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                            .redacted(reason: price == nil ? .placeholder : []).opacity(shop.paying == l ? 0 : 1)
                        if shop.paying == l { ProgressView().controlSize(.small).tint(T.sheet) }
                    }
                    .foregroundStyle(T.sheet).padding(.horizontal, 14).frame(minWidth: 64).frame(height: 36)
                    .background(Capsule().fill(T.ink))
                    .frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(Pressable()).disabled(price == nil || shop.busy)
                .accessibilityLabel(price.map { "Buy \(l.title), \($0)" } ?? "Loading price")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}
