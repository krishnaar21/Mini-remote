package com.krishna.miniremote.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.krishna.miniremote.BuildConfig
import com.krishna.miniremote.Paid
import com.krishna.miniremote.Tier

/*
 * Settings › What's new. To announce something, add an Item to the newest month in NEWS, or a new
 * month at the top (and the same in the iOS app). Only things people will notice:
 * a short title, then one line on what it does or where to find it. Grouped by month, not by
 * version, because every build gets its own version number.
 */

/** [paid]: the Play Store build says which unlock it comes with. */
internal class NewsItem(val ico: Ico, val title: String, val text: String, val paid: Paid? = null)
internal class NewsMonth(val name: String, val items: List<NewsItem>)

internal val NEWS = listOf(
    NewsMonth("December 2026", listOf(
        NewsItem(Ico.TV, "Dish TV keys", "Channel, guide and colour keys for your set-top box. Turn them on in the TV's details."),
        NewsItem(Ico.MIC, "Assistant stays open", "Ask a follow-up without starting again, on Android and Google TV."),
        NewsItem(Ico.SEARCH, "Voice search on LG", "Speak into your phone and it's typed into LG Search."),
        NewsItem(Ico.POWER, "Turn on works first time", "Even if the TV was only just plugged in."),
        NewsItem(Ico.WIFI, "Finds your TV again", "Reconnects by itself when the TV's Wi-Fi address changes."),
        NewsItem(Ico.INFO, "Clearer TV help", "Pairing and power steps match today's Roku, Samsung and LG menus."),
        NewsItem(Ico.INFO, "Guided tour", "A quick look at every key. Replay it from Help & feedback."),
    )),
    NewsMonth("November 2026", listOf(
        NewsItem(Ico.TRACKPAD, "Touch control", "One big swipe area with a few keys. Choose it in Control.", Paid.TOUCH),
        NewsItem(Ico.LAYERS, "Depth", "Raised keys with soft shadows. Find it in Appearance."),
        NewsItem(Ico.PLUS, "Older LG TVs", "Add one by its IP address if a scan doesn't find it."),
    )),
)

@Composable
internal fun NewsSheet(onClose: () -> Unit) {
    SetSheet("What's new", "The latest changes to Mini Remote.", onClose) {
        NEWS.forEachIndexed { i, month ->
            SetHead(month.name, first = i == 0)
            SetCard {
                month.items.forEachIndexed { n, item ->
                    if (n > 0) SetLine()
                    NewsRow(item)
                }
            }
        }
    }
}

/** Like a settings row, but only to read: no tap, no chevron, and the text may wrap. */
@Composable
private fun NewsRow(item: NewsItem) {
    Row(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.padding(start = 16.dp, end = 16.dp, top = 15.dp, bottom = 15.dp),
        verticalAlignment = Alignment.Top,
    ) {
        IconTile(item.ico, SetTint.grey)
        Column(Modifier.weight(1f).padding(start = 14.dp)) {
            Text(item.title, color = T.Ink, fontSize = 17.sp, lineHeight = 21.sp)
            val part = item.paid?.takeIf { BuildConfig.SELLS }?.let { Tier.of(it.level) }?.let { " Part of the ${it.label} unlock." }.orEmpty()
            Text(item.text + part, color = SubInk, fontSize = 13.sp, lineHeight = 17.sp, modifier = Modifier.padding(top = 2.dp))
        }
    }
}
