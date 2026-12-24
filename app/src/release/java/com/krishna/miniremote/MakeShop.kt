package com.krishna.miniremote

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams

fun makeShop(ctx: Context, events: ShopEvents): Shop? = PlayShop(ctx, events)

/** The one-time products in Play Console, smallest first. */
private val TIPS = listOf("support_1", "support_2", "support_5")

/**
 * Support payments through Google Play. Each is consumed as soon as it's paid, so it can be given
 * again. Google handles the payment; the app only learns that it went through.
 */
private class PlayShop(ctx: Context, private val events: ShopEvents) : Shop {
    @Volatile private var details: Map<String, ProductDetails> = emptyMap()

    private val client: BillingClient = BillingClient.newBuilder(ctx)
        .setListener { r, purchases ->
            when (r.responseCode) {
                BillingResponseCode.OK -> settle(purchases.orEmpty())
                BillingResponseCode.USER_CANCELED -> events.cancelled()
                // The last one was paid but not finished: finish it, then it can be given again.
                BillingResponseCode.ITEM_ALREADY_OWNED -> refresh()
                else -> events.problem(explain(r))
            }
        }
        // Cash and other slow payments: these finish when the app is next opened.
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    /** Runs [then] once connected to Google Play. */
    private fun connected(then: () -> Unit) {
        if (client.isReady) { then(); return }
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(r: BillingResult) {
                if (r.responseCode == BillingResponseCode.OK) then() else events.problem(explain(r))
            }
            override fun onBillingServiceDisconnected() {}
        })
    }

    override fun refresh(): Unit = connected {
        load {}
        val q = QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build()
        client.queryPurchasesAsync(q) { r, list -> if (r.responseCode == BillingResponseCode.OK) settle(list) else events.problem(explain(r)) }
    }

    /** Fetches the amounts and their prices in the buyer's currency. */
    private fun load(then: () -> Unit) {
        val products = TIPS.map { QueryProductDetailsParams.Product.newBuilder().setProductId(it).setProductType(BillingClient.ProductType.INAPP).build() }
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(products).build()) { _, found ->
            val got = found.productDetailsList.associateBy { it.productId }
            if (got.isNotEmpty()) details = got
            events.tips(TIPS.mapNotNull { id -> got[id]?.oneTimePurchaseOfferDetails?.formattedPrice?.let { Tip(id, it) } })
            then()
        }
    }

    override fun buy(activity: Activity, id: String): Unit = connected {
        load {
            val d = details[id]
            if (d == null) { events.problem("Google Play can't take this right now. Try again later."); return@load }
            val item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(d)
            d.oneTimePurchaseOfferDetails?.offerToken?.let { item.setOfferToken(it) }
            val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item.build())).build()
            activity.runOnUiThread {
                val r = client.launchBillingFlow(activity, flow)
                if (r.responseCode == BillingResponseCode.ITEM_ALREADY_OWNED) refresh()
                else if (r.responseCode != BillingResponseCode.OK) events.problem(explain(r))
            }
        }
    }

    /**
     * Finishes paid ones. Google refunds a payment that isn't finished within three days; if this
     * fails, the next refresh (every time the app opens) tries again.
     */
    private fun settle(list: List<Purchase>) {
        val ours = list.filter { p -> p.products.any { it in TIPS } }
        val paid = ours.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        paid.forEach { p ->
            client.consumeAsync(ConsumeParams.newBuilder().setPurchaseToken(p.purchaseToken).build()) { _, _ -> }
        }
        if (paid.isNotEmpty()) events.paid()
        else if (ours.any { it.purchaseState == Purchase.PurchaseState.PENDING }) events.pending()
        else events.cancelled()
    }

    private fun explain(r: BillingResult) = when (r.responseCode) {
        BillingResponseCode.NETWORK_ERROR, BillingResponseCode.SERVICE_UNAVAILABLE, BillingResponseCode.SERVICE_DISCONNECTED ->
            "Couldn't reach Google Play. Check your internet and try again."
        BillingResponseCode.BILLING_UNAVAILABLE -> "Google Play isn't available. Check that you're signed in to the Play Store."
        else -> "Google Play couldn't finish that. Nothing was charged."
    }

    override fun close() = client.endConnection()
}
