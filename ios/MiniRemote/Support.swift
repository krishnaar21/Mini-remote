import StoreKit
import SwiftUI

/**
 * Tips: the app is free with everything in it, and Settings › Support takes an optional $1, $2 or $5
 * through Apple. Nothing is unlocked. Prices come from the App Store, already in the buyer's currency.
 */
@MainActor
final class Tips: ObservableObject {
    static let shared = Tips()
    static let ids = ["com.krishna.miniremote.tip1", "com.krishna.miniremote.tip2", "com.krishna.miniremote.tip5"]

    enum State: Equatable { case loading, ready, unavailable }
    @Published private(set) var state: State = .loading
    /** The tip being paid for. */
    @Published private(set) var paying: String?
    @Published private(set) var thanked = false
    /** What went wrong, or what it's waiting for. */
    @Published private(set) var note: String?
    @Published private var products: [String: Product] = [:]
    /** A build Xcode put on the iPhone, with no App Store products: paying is pretend, and free. */
    @Published private(set) var pretend = false
    private var updates: Task<Void, Never>?

    /** As the App Store writes it where the buyer is: $2.00, ₹199.00, 1,99 €. */
    func price(_ id: String) -> String? {
        products[id]?.displayPrice ?? (pretend ? "$\(id.last ?? "1").00" : nil)
    }

    /** From launch: finishes tips that arrive later (Ask to Buy, or the app closed while paying). */
    func watch() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await r in Transaction.updates {
                guard case .verified(let t) = r, Self.ids.contains(t.productID) else { continue }
                await t.finish()
                if t.revocationDate == nil { self?.thanked = true; self?.note = nil }
            }
        }
    }

    /** Asked each time the sheet opens, so a change of App Store country shows. */
    func load() async {
        if products.isEmpty && !pretend { state = .loading }
        let l = (try? await Product.products(for: Self.ids)) ?? []
        if !l.isEmpty { products = Dictionary(uniqueKeysWithValues: l.map { ($0.id, $0) }); pretend = false }
        #if DEBUG
        if products.isEmpty { pretend = true }
        #endif
        state = products.isEmpty && !pretend ? .unavailable : .ready
    }

    /** A sheet opened afresh doesn't start with the last one's message. */
    func reset() { if paying == nil { thanked = false; note = nil } }

    func pay(_ id: String) async {
        guard paying == nil else { return }
        paying = id; note = nil; thanked = false
        defer { paying = nil }
        if pretend { thanked = true; return }
        guard let p = products[id] else { return }
        do {
            switch try await p.purchase() {
            case .success(.verified(let t)): await t.finish(); thanked = true
            case .success(.unverified): note = "Apple couldn't confirm this payment."
            case .pending: note = "Waiting for approval. Nothing is charged until then."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { note = "The payment didn't go through. Try again." }
    }
}

/** Settings › Support Mini Remote. */
struct SupportSheet: View {
    @ObservedObject private var tips = Tips.shared
    let accent: Color
    private static let look: [(symbol: String, word: String)] = [("cup.and.saucer", "Small tip"), ("popcorn", "Medium tip"), ("gift", "Large tip")]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetTitle(title: tips.thanked ? "Thank you" : "Support Mini Remote",
                       sub: tips.thanked ? "Your support keeps Mini Remote free for everyone." : "Mini Remote is free, with everything in it. If it's useful to you, you can leave a tip.").padding(.top, 28)
            if tips.state == .unavailable {
                WideButton(title: "Try again", kind: .secondary) { Task { await tips.load() } }
            } else {
                HStack(spacing: 10) { ForEach(0..<3, id: \.self) { tile($0) } }
            }
            Text(message).font(.system(size: 13)).foregroundStyle(T.sub).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task { tips.reset(); await tips.load() }
    }

    private var message: String {
        if tips.state == .unavailable { return "Couldn't reach the App Store. Check your connection and try again." }
        return tips.note ?? (tips.pretend ? "Test build: nothing is charged." : "Paid once, through Apple. It doesn't repeat or unlock anything.")
    }

    private func tile(_ i: Int) -> some View {
        let id = Tips.ids[i], price = tips.price(id)
        return Button { Task { await tips.pay(id) } } label: {
            VStack(spacing: 8) {
                Image(systemName: Self.look[i].symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(accent).frame(height: 28)
                ZStack {
                    // Long prices (Rp 29.000) shrink to stay on one line.
                    Text(price ?? "$0.00").font(.system(size: 18, weight: .semibold)).foregroundStyle(T.ink).lineLimit(1).minimumScaleFactor(0.6)
                        .redacted(reason: price == nil ? .placeholder : []).opacity(tips.paying == id ? 0 : 1)
                    if tips.paying == id { ProgressView().tint(T.ink) }
                }
                Text(Self.look[i].word).font(.system(size: 13)).foregroundStyle(T.sub).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 116)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.container))
        }
        .buttonStyle(Pressable())
        .disabled(price == nil || tips.paying != nil)
        .accessibilityLabel(price.map { "\(Self.look[i].word), \($0)" } ?? "Loading price")
    }
}
