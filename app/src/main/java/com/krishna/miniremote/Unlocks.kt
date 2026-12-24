package com.krishna.miniremote

import android.app.Activity
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** The store that takes the payment: Google Play in the release build, none in the GitHub one (see makeShop). */
interface Shop {
    /** Asks for the prices and what this account owns; answers through [ShopEvents]. */
    fun refresh()
    /** Opens the store's own payment sheet. */
    fun buy(activity: Activity, id: String)
    fun close()
}

/** Answers from the [Shop]. May arrive on any thread. */
interface ShopEvents {
    /** Product id to its price, as the store writes it in the buyer's own currency. */
    fun prices(p: Map<String, String>)
    /** Everything this account owns. [pending]: something is paid with a method that's still clearing (cash, for example). */
    fun owned(ids: Set<String>, pending: Boolean)
    /** The payment sheet was closed without buying. */
    fun cancelled()
    fun problem(text: String)
}

/**
 * What's unlocked. The app is free; three one-time purchases add to it (see [Tier] and [Paid]).
 * Only the Play build sells: the GitHub build has everything open and no payment code.
 *
 * [onLevel] runs when the level changes. Kept in its own file, so Erase all data doesn't take
 * away what someone paid for.
 */
class Unlocks(ctx: Context, private val scope: CoroutineScope, private val onLevel: (from: Int, to: Int) -> Unit) : ShopEvents {
    private val p = ctx.getSharedPreferences("unlocks", Context.MODE_PRIVATE)
    private val shop: Shop? = if (BuildConfig.SELLS) makeShop(ctx.applicationContext, this) else null

    /** Whether this build sells anything. */
    var sells by mutableStateOf(BuildConfig.SELLS); private set
    /** 0 free, else the [Tier] owned. Remembered, so it holds without internet. */
    var level by mutableIntStateOf(p.getInt("level", 0)); private set
    private var prices by mutableStateOf<Map<String, String>>(emptyMap())
    var pending by mutableStateOf(false); private set
    /** The person asked for something and the store hasn't answered yet. */
    var busy by mutableStateOf(false); private set
    /** What happened, shown on the unlock sheet. */
    var note by mutableStateOf<String?>(null); private set

    private var restoring = false
    /** Screenshot runs show a made-up level; nothing real may replace it. */
    private var preview = false

    fun has(x: Paid) = !sells || level >= x.level

    /** [s] with whatever isn't unlocked put back to its free setting. */
    fun allowed(s: Settings): Settings {
        val d = Settings()
        return s.copy(
            appsIn = if (has(Paid.HOME_APPS)) s.appsIn else "more",
            controlStyle = if (s.controlStyle == "trackpad" && !has(Paid.TRACKPAD) || s.controlStyle == "touch" && !has(Paid.TOUCH)) d.controlStyle else s.controlStyle,
            theme = if (has(Paid.THEMES)) s.theme else d.theme,
            accentHex = if (has(Paid.ACCENTS)) s.accentHex else d.accentHex,
        )
    }

    /** What [tier] costs from here (the difference, if a lower one is owned); null until the store says. */
    fun price(tier: Tier): String? = Products.toBuy(level, tier)?.let { prices[it] }

    fun refresh() { if (!preview) shop?.refresh() }

    fun buy(activity: Activity, tier: Tier) {
        val id = Products.toBuy(level, tier) ?: return
        val s = shop ?: return
        if (busy || preview) return
        busy = true; restoring = false; note = null
        s.buy(activity, id)
    }

    fun restore() {
        val s = shop ?: return
        if (busy || preview) return
        busy = true; restoring = true; note = null
        s.refresh()
    }

    /** Google's reviewer typed their code: everything opens until the app closes, and nothing is saved. */
    var reviewing by mutableStateOf(false); private set
    fun review(code: String): Boolean {
        if (!sells || preview || !Reviewer.accepts(code)) return false
        val old = level
        reviewing = true; level = Tier.FULL.level; onLevel(old, level)
        return true
    }

    fun clearNote() { note = null }

    fun close() { shop?.close() }

    /** Screenshot runs only (see RemoteVM.shot). */
    fun preview(level: Int) {
        preview = true; sells = true; this.level = level
        prices = mapOf("unlock_1" to "$1.00", "unlock_2" to "$2.00", "unlock_5" to "$5.00",
            "upgrade_1_to_2" to "$1.00", "upgrade_1_to_5" to "$4.00", "upgrade_2_to_5" to "$3.00")
        onLevel(level, level)
    }

    override fun prices(p: Map<String, String>) { scope.launch { if (p.isNotEmpty() && !preview) prices = p } }

    override fun owned(ids: Set<String>, pending: Boolean) {
        scope.launch {
            if (preview || reviewing) { busy = false; restoring = false; return@launch }
            // Google Play said so itself (never a guess from being offline), so a refund locks again.
            val l = Products.level(ids)
            this@Unlocks.pending = pending
            if (restoring) note = if (l == 0 && !pending) "No purchases found on this Google account" else "Purchases restored".takeIf { l > 0 }
            busy = false; restoring = false
            val old = level
            if (l != old) { level = l; p.edit().putInt("level", l).apply(); onLevel(old, l) }
        }
    }

    override fun cancelled() { scope.launch { busy = false } }

    override fun problem(text: String) {
        // The quiet check on opening the app keeps its troubles to itself.
        scope.launch { if (busy) note = text; busy = false; restoring = false }
    }
}
