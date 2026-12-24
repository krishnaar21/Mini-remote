import SwiftUI

/** The strong button of a full page: the welcome, the trial and the purchase. */
struct MainButton: View {
    let title: String
    var busy = false
    let action: () -> Void
    var body: some View {
        let ink: Color = Look.p.light ? .white : Color(hex: 0x111111)
        Button(action: action) {
            ZStack {
                Text(title).font(.system(size: 16, weight: .semibold)).opacity(busy ? 0 : 1)
                if busy { ProgressView().tint(ink) }
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Look.p.light ? Color(hex: 0x1C1C1E) : Color(hex: 0xE3E3E3)))
        }
        .disabled(busy)
    }
}

/** Buy, start the trial, and restore, with what went wrong under them. */
private struct ShopButtons: View {
    @ObservedObject var shop: Shop
    private var buyTitle: String { shop.price.map { "Buy for \($0)" } ?? "Buy Mini Remote" }
    var body: some View {
        VStack(spacing: 10) {
            if shop.access == .fresh {
                MainButton(title: "Start free trial", busy: shop.busy) { Task { await shop.startTrial() } }
                quiet(buyTitle) { await shop.buyFull() }
            } else {
                MainButton(title: buyTitle, busy: shop.busy) { Task { await shop.buyFull() } }
            }
            quiet("Restore purchase") { await shop.restore() }
            if let n = shop.note ?? (shop.pretend ? "Test build: nothing is charged." : nil) {
                Text(n).font(.system(size: 13)).foregroundStyle(T.sub).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private func quiet(_ title: String, _ run: @escaping () async -> Void) -> some View {
        Button { Task { await run() } } label: {
            Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(T.dim).frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
        }
        .disabled(shop.busy)
    }
}

/** Over the remote until the trial is started, and again once it has ended. */
struct GateView: View {
    @ObservedObject var shop: Shop
    let accent: Color
    @Environment(\.verticalSizeClass) private var vertical
    var body: some View {
        let side = vertical == .compact
        let ended = shop.access == .ended
        let price = shop.price ?? "a one-time price"
        let layout = side ? AnyLayout(HStackLayout(spacing: 40)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            VStack(spacing: 0) {
                if !side { Spacer(minLength: 0) }
                ZStack {
                    Circle().fill(accent.opacity(0.07)).frame(width: 190, height: 190)
                    Circle().fill(accent.opacity(0.12)).frame(width: 140, height: 140)
                    Image(systemName: ended ? "lock.open" : "gift").font(.system(size: 52, weight: .light)).foregroundStyle(T.ink)
                }
                .frame(height: side ? 150 : 200).scaleEffect(side ? 0.75 : 1).accessibilityHidden(true)
                Text(ended ? "Your free trial has ended" : "Free for \(Access.trialDays) days").font(.system(size: 24, weight: .semibold)).foregroundStyle(T.ink)
                    .multilineTextAlignment(.center).padding(.top, side ? 4 : 28).accessibilityAddTraits(.isHeader)
                Text(ended ? "Buy Mini Remote once and keep it: no subscription. Your TVs and settings are still here."
                     : "Use the whole remote. After \(Access.trialDays) days it stops working unless you buy it for \(price), once. No subscription, and nothing is charged by itself.")
                    .font(.system(size: 15)).foregroundStyle(T.dim).multilineTextAlignment(.center).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 12).frame(maxWidth: 360)
                if !side { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity)
            ShopButtons(shop: shop).frame(maxWidth: side ? 320 : 480)
        }
        .padding(.horizontal, 24).padding(.bottom, side ? 8 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(T.screen.ignoresSafeArea())
        .task { await shop.load() }
    }
}

/** Settings › Purchase: how long the trial has left and the purchase, or a thank you. */
struct PurchaseSheet: View {
    @ObservedObject var shop: Shop
    var body: some View {
        switch shop.access {
        case .trial(let end):
            SheetTitle(title: "Free trial", sub: "\(Access.left(until: end)), until \(end.formatted(date: .abbreviated, time: .shortened)). Buy it once to keep the remote after that. No subscription.").padding(.top, 28)
            ShopButtons(shop: shop)
        default:
            SheetTitle(title: "Purchased", sub: "Mini Remote is yours to keep. It works on every iPhone and iPad with your Apple Account.").padding(.top, 28)
        }
    }
}

/** Settings › What's new. Newest first: add a release here when the version in project.yml goes up. */
struct Release: Identifiable {
    struct Item { let symbol: String, title: String, text: String }
    let version: String
    let items: [Item]
    var id: String { version }

    static let all = [
        Release(version: "0.3.0", items: [
            Item(symbol: "rectangle.landscape.rotate", title: "Landscape remote", text: "Turn your iPhone: dial on one side, keys on the other. Swap them for your left hand in Landscape layout."),
            Item(symbol: "hand.tap", title: "Touch control", text: "A big swipe area with the keys you use most under it."),
            Item(symbol: "mic", title: "Assistant stays open", text: "Ask a follow-up, or go Back and Home, without closing it."),
            Item(symbol: "power", title: "Turn on with one press", text: "The power key wakes the TV and connects to it."),
            Item(symbol: "tv", title: "Dish TV", text: "Channel keys for your set-top box. Switch it on in your TV's details."),
            Item(symbol: "hand.point.up.left", title: "Guided tour", text: "Take it again any time from Help & feedback."),
        ]),
    ]
}

struct WhatsNewSheet: View {
    var body: some View {
        ForEach(Release.all) { r in
            SheetTitle(title: r.id == Release.all.first?.id ? "What's new" : "Version \(r.version)", sub: r.id == Release.all.first?.id ? "Version \(r.version)" : nil).padding(.top, 28)
            SCard {
                ForEach(Array(r.items.enumerated()), id: \.offset) { i, it in
                    if i > 0 { SLine() }
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: it.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(T.ink)
                            .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(T.high)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.title).font(.system(size: 17)).foregroundStyle(T.ink)
                            Text(it.text).font(.system(size: 13)).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14).accessibilityElement(children: .combine)
                }
            }
        }
    }
}
