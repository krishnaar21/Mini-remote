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
 * Buying through Google Play. One product, [UNLOCK]: a one-time purchase that's never consumed, so
 * it comes back on every phone with the same Google account. Google handles the payment; the app
 * only learns whether it's bought.
 */
private class PlayShop(ctx: Context, private val events: ShopEvents) : Shop {
    @Volatile private var details: ProductDetails? = null

    private val client: BillingClient = BillingClient.newBuilder(ctx)
        .setListener { r, purchases ->
            when (r.responseCode) {
                BillingResponseCode.OK -> settle(purchases.orEmpty())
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

    /** Fetches the product and its price. [then] gets null if Google Play doesn't have it. */
    private fun load(then: (ProductDetails?) -> Unit) {
        details?.let { then(it); return }
        val product = QueryProductDetailsParams.Product.newBuilder().setProductId(UNLOCK).setProductType(BillingClient.ProductType.INAPP).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(listOf(product)).build()) { _, found ->
            val d = found.productDetailsList.firstOrNull { it.productId == UNLOCK }
            details = d
            d?.oneTimePurchaseOfferDetails?.formattedPrice?.let(events::price)
            then(d)
        }
    }

    override fun buy(activity: Activity): Unit = connected {
        load { d ->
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
        val ours = list.filter { UNLOCK in it.products }
        val paid = ours.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        // Google refunds a purchase that isn't acknowledged within three days. If this fails, the
        // next refresh (every time the app opens) tries again.
        paid.filter { !it.isAcknowledged }.forEach {
            client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(it.purchaseToken).build()) {}
        }
        events.owned(paid.isNotEmpty(), ours.any { it.purchaseState == Purchase.PurchaseState.PENDING })
    }

    private fun explain(r: BillingResult) = when (r.responseCode) {
        BillingResponseCode.NETWORK_ERROR, BillingResponseCode.SERVICE_UNAVAILABLE, BillingResponseCode.SERVICE_DISCONNECTED ->
            "Couldn't reach Google Play. Check your internet and try again."
        BillingResponseCode.BILLING_UNAVAILABLE -> "Google Play isn't available. Check that you're signed in to the Play Store."
        else -> "Google Play couldn't finish that. Nothing was charged."
    }

    override fun close() = client.endConnection()

    private companion object { const val UNLOCK = "unlock_full" }
}
