package com.krishna.miniremote

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams

fun makeShop(ctx: Context, events: ShopEvents): Shop? = PlayShop(ctx, events)

/**
 * The unlocks through Google Play: one-time purchases (see [Products]), never consumed, so they come
 * back on every phone with the same Google account. Google handles the payment; the app only learns
 * which ones are owned.
 */
private class PlayShop(ctx: Context, private val events: ShopEvents) : Shop {
    @Volatile private var details: Map<String, ProductDetails> = emptyMap()

    private val client: BillingClient = BillingClient.newBuilder(ctx)
        .setListener { r, _ ->
            when (r.responseCode) {
                // Ask for everything owned: this list holds only the new purchase.
                BillingResponseCode.OK -> refresh()
                BillingResponseCode.USER_CANCELED -> events.cancelled()
                BillingResponseCode.ITEM_ALREADY_OWNED -> refresh()
                else -> events.problem(explain(r))
            }
        }
        // Cash and other slow payments: the purchase counts once the money has arrived.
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

    /** Fetches the products and their prices in the buyer's currency. */
    private fun load(then: () -> Unit) {
        val products = Products.ids.map { QueryProductDetailsParams.Product.newBuilder().setProductId(it).setProductType(BillingClient.ProductType.INAPP).build() }
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(products).build()) { _, found ->
            val got = found.productDetailsList.associateBy { it.productId }
            if (got.isNotEmpty()) details = got
            events.prices(got.mapNotNull { (id, d) -> d.oneTimePurchaseOfferDetails?.formattedPrice?.let { id to it } }.toMap())
            then()
        }
    }

    override fun buy(activity: Activity, id: String): Unit = connected {
        load {
            val d = details[id]
            if (d == null) { events.problem("Google Play can't sell this right now. Try again later."); return@load }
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

    private fun settle(list: List<Purchase>) {
        val paid = list.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        // Google refunds a purchase that isn't acknowledged within three days. If this fails, the
        // next refresh (every time the app opens) tries again.
        paid.filter { !it.isAcknowledged }.forEach {
            client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(it.purchaseToken).build()) {}
        }
        events.owned(paid.flatMap { it.products }.toSet(), list.any { it.purchaseState == Purchase.PurchaseState.PENDING })
    }

    private fun explain(r: BillingResult) = when (r.responseCode) {
        BillingResponseCode.NETWORK_ERROR, BillingResponseCode.SERVICE_UNAVAILABLE, BillingResponseCode.SERVICE_DISCONNECTED ->
            "Couldn't reach Google Play. Check your internet and try again."
        BillingResponseCode.BILLING_UNAVAILABLE -> "Google Play isn't available. Check that you're signed in to the Play Store."
        else -> "Google Play couldn't finish that. Nothing was charged."
    }

    override fun close() = client.endConnection()
}
