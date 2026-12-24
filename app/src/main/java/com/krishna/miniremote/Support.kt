package com.krishna.miniremote

import android.app.Activity
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** One amount people can give, with its [price] as the store writes it in the buyer's own currency. */
data class Tip(val id: String, val price: String)

/** The store that takes the payment: Google Play in the release build, none in the GitHub one (see makeShop). */
interface Shop {
    /** Asks for the amounts, and finishes any payment still open; answers through [ShopEvents]. */
    fun refresh()
    /** Opens the store's own payment sheet. */
    fun buy(activity: Activity, id: String)
    fun close()
}

/** Answers from the [Shop]. May arrive on any thread. */
interface ShopEvents {
    fun tips(list: List<Tip>)
    fun paid()
    /** Paid with a method that's still clearing (cash, for example). */
    fun pending()
    /** The payment sheet was closed without paying. */
    fun cancelled()
    fun problem(text: String)
}

/**
 * Optional support: the app is free with everything open, and anyone who likes it can give a small
 * amount, as often as they want. It unlocks nothing, and nothing about it is kept on the phone.
 */
class Support(ctx: Context, private val scope: CoroutineScope) : ShopEvents {
    private val shop: Shop? = makeShop(ctx.applicationContext, this)

    /** Smallest first. Empty until the store answers, and always in the GitHub build: then there's nothing to show. */
    var tips by mutableStateOf<List<Tip>>(emptyList()); private set
    /** The amount being paid. */
    var busy by mutableStateOf<String?>(null); private set
    var thanks by mutableStateOf(false); private set
    /** What went wrong, or that a payment is on its way. */
    var note by mutableStateOf<String?>(null); private set

    fun refresh() { shop?.refresh() }

    fun give(activity: Activity, tip: Tip) {
        val s = shop ?: return
        if (busy != null) return
        busy = tip.id; note = null
        s.buy(activity, tip.id)
    }

    /** The sheet opened: start clean. */
    fun opened() { thanks = false; note = null }

    fun close() { shop?.close() }

    /** Screenshot runs only (see RemoteVM.shot). */
    fun preview(done: Boolean) { tips = listOf(Tip("a", "$1.00"), Tip("b", "$2.00"), Tip("c", "$5.00")); thanks = done }

    override fun tips(list: List<Tip>) { scope.launch { if (list.isNotEmpty()) tips = list } }
    override fun paid() { scope.launch { busy = null; note = null; thanks = true } }
    override fun pending() { scope.launch { busy = null; note = "Your payment is still going through. Thank you!" } }
    override fun cancelled() { scope.launch { busy = null } }
    override fun problem(text: String) {
        // The quiet check on opening the app keeps its troubles to itself.
        scope.launch { if (busy != null) note = text; busy = null }
    }
}
