package com.krishna.miniremote

import android.app.Activity
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The store that sells the app: Google Play in the release build, none in the GitHub one (see makeShop). */
interface Shop {
    /** Asks for the price and whether the app is already bought; answers through [ShopEvents]. */
    fun refresh()
    /** Opens the store's own payment sheet. */
    fun buy(activity: Activity)
    fun close()
}

/** Answers from the [Shop]. May arrive on any thread. */
interface ShopEvents {
    fun price(text: String)
    /** What the store says this account owns. [pending]: paid with a method that's still clearing (cash, for example). */
    fun owned(yes: Boolean, pending: Boolean)
    /** The payment sheet was closed without buying. */
    fun cancelled()
    fun problem(text: String)
}

/**
 * Whether this copy may be used: a 3-day free trial, then one purchase that unlocks it for good.
 *
 * Google Play has no trials for one-time purchases, so the app keeps the trial's start itself. It
 * begins when the person taps Start, after being told what it costs and that the remote locks.
 * Only the Play build sells ([BuildConfig.PAID]); the GitHub build is always unlocked.
 *
 * Kept in its own file, so Erase all data doesn't hand out a second trial.
 */
class License(ctx: Context, private val scope: CoroutineScope) : ShopEvents {
    enum class Access { FULL, NEW, TRIAL, ENDED }

    private val p = ctx.getSharedPreferences("license", Context.MODE_PRIVATE)
    private val shop: Shop? = if (BuildConfig.PAID) makeShop(ctx.applicationContext, this) else null

    /** Whether this build is sold at all. */
    var sells by mutableStateOf(BuildConfig.PAID); private set
    var access by mutableStateOf(Access.FULL); private set
    /** Milliseconds left of the trial. */
    var left by mutableLongStateOf(0L); private set
    /** The price in the buyer's own currency, once Google Play has told us. */
    var price by mutableStateOf<String?>(null); private set
    var pending by mutableStateOf(false); private set
    /** The person asked for something and the store hasn't answered yet. */
    var busy by mutableStateOf(false); private set
    /** What happened, shown on the unlock screen. */
    var note by mutableStateOf<String?>(null); private set

    val usable: Boolean get() = access == Access.FULL || access == Access.TRIAL

    private var restoring = false
    private var endJob: Job? = null
    /** Screenshot runs show a made-up state; nothing real may replace it. */
    private var preview = false

    init { check() }

    /** Works out where the trial is now. Cheap: called on every key, so it also ends while the app is open. */
    fun check(): Boolean {
        if (preview) return usable
        if (!BuildConfig.PAID || p.getBoolean("bought", false)) { access = Access.FULL; endJob?.cancel(); return true }
        val start = p.getLong("start", 0L)
        if (start == 0L) { access = Access.NEW; return false }
        val now = System.currentTimeMillis()
        val seen = p.getLong("seen", 0L)
        // Once a minute is plenty for noticing the time.
        if (now - seen > 60_000L) p.edit().putLong("seen", now).apply()
        left = Trial.left(start, now, seen)
        access = if (left > 0) Access.TRIAL else Access.ENDED
        return usable
    }

    /** The app came to the front: check the trial and ask the store what's been bought. */
    fun onStart() {
        check(); watchEnd()
        if (!preview) shop?.refresh()
    }

    /** Locks the app when the trial runs out while it's open. */
    private fun watchEnd() {
        endJob?.cancel()
        if (access != Access.TRIAL) return
        endJob = scope.launch { while (check() && access == Access.TRIAL) delay(left.coerceIn(1_000L, 60_000L)) }
    }

    fun startTrial() {
        if (preview || access != Access.NEW) return
        val now = System.currentTimeMillis()
        p.edit().putLong("start", now).putLong("seen", now).apply()
        note = null
        check(); watchEnd()
    }

    fun buy(activity: Activity) {
        if (busy || preview) return
        val s = shop ?: return
        busy = true; restoring = false; note = null
        s.buy(activity)
    }

    fun restore() {
        if (busy || preview) return
        val s = shop ?: return
        busy = true; restoring = true; note = null
        s.refresh()
    }

    fun clearNote() { note = null }

    /** True once, during the last day of the trial: time for a reminder. */
    fun remindOnce(): Boolean {
        if (access != Access.TRIAL || left > Trial.DAY || p.getBoolean("reminded", false) || preview) return false
        p.edit().putBoolean("reminded", true).apply()
        return true
    }

    fun close() { shop?.close() }

    /** Screenshot runs only (see RemoteVM.shot). */
    fun preview(a: Access, left: Long = 2 * Trial.DAY) { preview = true; sells = true; access = a; this.left = left; price = "$2.00" }

    override fun price(text: String) { scope.launch { if (!preview) price = text } }

    override fun owned(yes: Boolean, pending: Boolean) {
        scope.launch {
            // Google Play said so itself (never a guess from being offline), so a refund locks it again.
            p.edit().putBoolean("bought", yes).apply()
            this@License.pending = pending && !yes
            if (restoring && !yes && !pending) note = "No purchase found on this Google account"
            busy = false; restoring = false
            if (yes) note = null
            check(); watchEnd()
        }
    }

    override fun cancelled() { scope.launch { busy = false } }

    override fun problem(text: String) {
        // The quiet check on opening the app keeps its troubles to itself.
        scope.launch { if (busy) note = text; busy = false; restoring = false }
    }
}
