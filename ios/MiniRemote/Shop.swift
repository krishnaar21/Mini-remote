import Foundation
import StoreKit

/** What this Apple Account may use: the remote works during the trial and once it's bought. */
enum Access: Equatable {
    /** Still asking StoreKit (a moment at launch). */
    case checking
    /** The free trial hasn't been started. */
    case fresh
    case trial(until: Date)
    case ended
    case owned

    static let trialDays = 3

    static func of(trialStart: Date?, owned: Bool, now: Date = Date()) -> Access {
        if owned { return .owned }
        guard let start = trialStart else { return .fresh }
        let end = start.addingTimeInterval(Double(trialDays) * 86_400)
        return now < end ? .trial(until: end) : .ended
    }

    var locked: Bool { self == .fresh || self == .ended }

    /** "3 days left", then hours on the last day. */
    static func left(until end: Date, now: Date = Date()) -> String {
        let s = end.timeIntervalSince(now)
        if s < 3_600 { return "Less than an hour left" }
        if s <= 86_400 { let h = Int((s / 3_600).rounded(.up)); return h == 24 ? "1 day left" : h == 1 ? "1 hour left" : "\(h) hours left" }
        return "\(Int((s / 86_400).rounded(.up))) days left"
    }
}

/**
 * The 3-day free trial and the one-time purchase, both through Apple. The trial is a free
 * in-app purchase (App Review guideline 3.1.1): Apple keeps its start date with the Apple
 * Account, so deleting and reinstalling the app doesn't start it again.
 */
@MainActor
final class Shop: ObservableObject {
    static let shared = Shop()
    static let trialId = "com.krishna.miniremote.trial"
    static let fullId = "com.krishna.miniremote.full"

    @Published private(set) var access: Access = .checking
    @Published private(set) var busy = false
    /** What went wrong, or what it's waiting for, under the buttons. */
    @Published private(set) var note: String?
    @Published private var products: [String: Product] = [:]
    /** A build Xcode put on the iPhone, with no App Store products: the trial and purchase are pretend, and free. */
    @Published private(set) var pretend = false

    /** The price as the App Store shows it in this country. */
    var price: String? { products[Self.fullId]?.displayPrice ?? (pretend ? "$2.00" : nil) }
    var locked: Bool { access.locked }

    private var updates: Task<Void, Never>?
    private var expiry: Task<Void, Never>?

    /** Starts watching purchases; call once at launch. */
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            // Refunds, Ask to Buy approvals and purchases made on another device.
            for await r in Transaction.updates {
                if case .verified(let t) = r { await t.finish() }
                await self?.refresh()
            }
        }
        Task {
            #if DEBUG
            if shot() { return }
            // Known before anything can lock: products decide whether this is a pretend build.
            await load()
            pretend = products.isEmpty
            #endif
            await refresh()
            #if !DEBUG
            await load()
            #endif
        }
    }

    /** Waits for the first answer (a Siri request can open the app before it's there). */
    func checked() async { while access == .checking { try? await Task.sleep(nanoseconds: 50_000_000) } }

    func load() async {
        guard products.isEmpty, let l = try? await Product.products(for: [Self.trialId, Self.fullId]) else { return }
        products = Dictionary(uniqueKeysWithValues: l.map { ($0.id, $0) })
    }

    func refresh() async {
        var start: Date?
        var owned = false
        #if DEBUG
        if pretend {
            start = UserDefaults.standard.object(forKey: "pretend.trial") as? Date
            owned = UserDefaults.standard.bool(forKey: "pretend.owned")
        }
        #endif
        for await r in Transaction.currentEntitlements {
            guard case .verified(let t) = r, t.revocationDate == nil else { continue }
            if t.productID == Self.fullId { owned = true }
            if t.productID == Self.trialId { start = t.originalPurchaseDate }
        }
        set(.of(trialStart: start, owned: owned))
    }

    private func set(_ a: Access) {
        if a != access { access = a }
        // Ends the trial on time while the app stays open.
        expiry?.cancel(); expiry = nil
        if case .trial(let end) = a {
            expiry = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(1, end.timeIntervalSinceNow + 1) * 1e9))
                if !Task.isCancelled { await self?.refresh() }
            }
        }
    }

    func startTrial() async { await buy(Self.trialId) }
    func buyFull() async { await buy(Self.fullId) }

    private func buy(_ id: String) async {
        guard !busy else { return }
        busy = true; note = nil
        defer { busy = false }
        #if DEBUG
        if pretend {
            if id == Self.fullId { UserDefaults.standard.set(true, forKey: "pretend.owned") }
            else { UserDefaults.standard.set(Date(), forKey: "pretend.trial") }
            await refresh(); return
        }
        #endif
        await load()
        guard let p = products[id] else { note = "Couldn't reach the App Store. Check your connection and try again."; return }
        do {
            switch try await p.purchase() {
            case .success(.verified(let t)): await t.finish(); await refresh()
            case .success(.unverified): note = "Apple couldn't confirm this purchase. Try Restore purchase."
            case .pending: note = "Waiting for approval. This opens by itself once it's approved."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { note = "The purchase didn't go through. Try again." }
    }

    /** Bought before, on this or another iPhone with the same Apple Account. */
    func restore() async {
        guard !busy else { return }
        busy = true; note = nil
        defer { busy = false }
        do { try await AppStore.sync() } catch StoreKitError.userCancelled { return } catch { note = "Couldn't reach the App Store. Check your connection and try again."; return }
        await refresh()
        if access != .owned { note = "No purchase found for this Apple Account." }
    }

    #if DEBUG
    /** Screenshot runs: SHOT=gate-new, gate-ended or gate-welcome (after the welcome) shows that screen; the others are two days into a trial. */
    private func shot() -> Bool {
        guard let s = ProcessInfo.processInfo.environment["SHOT"] else { return false }
        pretend = true
        access = ["gate-new", "gate-welcome"].contains(s) ? .fresh : s == "gate-ended" ? .ended : s == "set:owned" ? .owned : .trial(until: Date().addingTimeInterval(1.9 * 86_400))
        return true
    }
    #endif
}
