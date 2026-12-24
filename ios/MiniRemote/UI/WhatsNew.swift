import SwiftUI

/*
 * Settings › What's new. To announce something, add an item to the newest month in NEWS, or a new
 * month at the top (and the same in the Android app's News.kt). Only things people will notice:
 * a short title, then what it does or where to find it in under 38 letters, so it stays on one line
 * and every row is as tall as the next.
 */
struct NewsItem: Identifiable {
    let symbol: String, title: String, text: String
    var id: String { title }
}
struct NewsMonth: Identifiable {
    let name: String
    let items: [NewsItem]
    var id: String { name }
}

let NEWS: [NewsMonth] = [
    NewsMonth(name: "December 2026", items: [
        NewsItem(symbol: "tv", title: "Dish TV keys", text: "Channel, guide and colour keys"),
        NewsItem(symbol: "mic", title: "Assistant stays open", text: "Ask again without starting over"),
        NewsItem(symbol: "magnifyingglass", title: "Voice search on LG", text: "Speak to type in LG Search"),
        NewsItem(symbol: "power", title: "Turn on works first time", text: "Even if the TV was just plugged in"),
        NewsItem(symbol: "wifi", title: "Finds your TV again", text: "Even when its Wi-Fi address changes"),
        NewsItem(symbol: "info.circle", title: "Clearer TV help", text: "Updated Roku, Samsung and LG steps"),
        NewsItem(symbol: "hand.point.up.left", title: "Guided tour", text: "Replay it from Help & feedback"),
    ]),
    NewsMonth(name: "November 2026", items: [
        NewsItem(symbol: "hand.tap", title: "Touch control", text: "One big swipe area, part of Plus"),
        NewsItem(symbol: "square.3.layers.3d", title: "Depth", text: "Raised keys, set in Appearance"),
        NewsItem(symbol: "plus", title: "Older LG TVs", text: "Add one by its IP address"),
    ]),
]

/** A page like Gestures: the title stays put, the months scroll under it, newest first, each on its own card. */
struct NewsPage: View {
    var body: some View {
        ScrollView { VStack(spacing: 18) { months }.padding(.horizontal, 20).sheetFoot() }
            .footScroll()
            .background(T.sheet.ignoresSafeArea())
            .navigationTitle("What's new").navigationBarTitleDisplayMode(.inline)
    }

    private var months: some View {
        ForEach(NEWS) { month in
            SHead(text: month.name)
            SCard {
                ForEach(month.items) { item in
                    if item.id != month.items.first?.id { SLine() }
                    NewsRow(item: item)
                }
            }
        }
    }
}

/** Like a settings row, but only to read: no tap and no chevron. */
private struct NewsRow: View {
    let item: NewsItem
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: item.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(T.ink)
                .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(T.high))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 17)).foregroundStyle(T.ink)
                Text(item.text).font(.system(size: 13)).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 15).frame(minHeight: 72)
        .accessibilityElement(children: .combine)
    }
}
