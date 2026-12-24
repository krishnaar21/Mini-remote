import SwiftUI

/*
 * Settings › What's new. To announce something, add an item to the newest month in NEWS, or a new
 * month at the top (and the same in the Android app's News.kt). Only things people will notice:
 * a short title, then one line on what it does or where to find it.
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
        NewsItem(symbol: "tv", title: "Dish TV keys", text: "Channel, guide and colour keys for your set-top box. Turn them on in the TV's details."),
        NewsItem(symbol: "mic", title: "Assistant stays open", text: "Ask a follow-up without starting again, on Android and Google TV."),
        NewsItem(symbol: "magnifyingglass", title: "Voice search on LG", text: "Speak into your phone and it's typed into LG Search."),
        NewsItem(symbol: "power", title: "Turn on works first time", text: "Even if the TV was only just plugged in."),
        NewsItem(symbol: "wifi", title: "Finds your TV again", text: "Reconnects by itself when the TV's Wi-Fi address changes."),
        NewsItem(symbol: "info.circle", title: "Clearer TV help", text: "Power and connection steps match today's Roku, Samsung and LG menus."),
        NewsItem(symbol: "hand.point.up.left", title: "Guided tour", text: "A quick look at every key. Replay it from Help & feedback."),
    ]),
    NewsMonth(name: "November 2026", items: [
        NewsItem(symbol: "hand.tap", title: "Touch control", text: "One big swipe area with a few keys. Choose it in Control. Part of the Plus unlock."),
        NewsItem(symbol: "square.3.layers.3d", title: "Depth", text: "Raised keys with soft shadows. Find it in Appearance."),
        NewsItem(symbol: "plus", title: "Older LG TVs", text: "Add one by its IP address if a scan doesn't find it."),
    ]),
]

/** The months, newest first, each on its own card. Goes under the sheet's title. */
struct NewsList: View {
    var body: some View {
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

/** Like a settings row, but only to read: no tap, no chevron, and the text may wrap. */
private struct NewsRow: View {
    let item: NewsItem
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: item.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(T.ink)
                .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(T.high))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 17)).foregroundStyle(T.ink)
                Text(item.text).font(.system(size: 13)).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 15)
        .accessibilityElement(children: .combine)
    }
}
