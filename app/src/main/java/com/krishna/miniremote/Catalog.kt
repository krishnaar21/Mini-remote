package com.krishna.miniremote

import com.krishna.miniremote.net.TvApp

/**
 * Popular streaming apps and their ids on each kind of TV. Ids differ per platform, and a
 * TV only shows the ones it has an id for. Apps that aren't listed here still appear under
 * "On your TV" when the TV can list its apps (Roku, Samsung, LG), or can be added by id.
 *
 * Android / Google TV ids are package names, launched with market://launch?id=…
 */
data class CatalogApp(
    val key: String, val name: String, val bg: Long, val ink: Long, val ids: Map<Brand, String>,
    /** Who publishes it, for the app's details sheet. */
    val vendor: String = "",
    /** Android / Google TV app link, tried before the package name (some TVs ignore market:// launches). */
    val link: String? = null,
    /** Simple Icons slug for its logo (see [Logos]). */
    val logo: String = "",
    /** The app's website, whose own icon is used when Simple Icons has no logo. */
    val site: String = "",
    /** More ids per TV, tried after [ids]: older or regional builds of the same app. */
    val alts: Map<Brand, List<String>> = emptyMap(),
    /** Other names TVs list it under (old brand names, regional names). */
    val aliases: List<String> = emptyList(),
)

object Catalog {
    private val R = Brand.ROKU
    private val S = Brand.SAMSUNG
    private val L = Brand.LG
    private val A = Brand.ANDROID_TV

    val apps: List<CatalogApp> = listOf(
        CatalogApp("netflix", "Netflix", 0xFF0B0B0B, 0xFFE50914,
            mapOf(R to "12", S to "3201907018807", L to "netflix", A to "com.netflix.ninja"), alts = mapOf(S to listOf("11101200001")), vendor = "Netflix, Inc.", link = "https://www.netflix.com/title", logo = "netflix", site = "netflix.com"),
        CatalogApp("youtube", "YouTube", 0xFFFF0000, 0xFFFFFFFF,
            mapOf(R to "837", S to "111299001912", L to "youtube.leanback.v4", A to "com.google.android.youtube.tv"), vendor = "Google LLC", link = "https://www.youtube.com", logo = "youtube", site = "youtube.com"),
        CatalogApp("prime", "Prime Video", 0xFF0F79AF, 0xFFFFFFFF,
            mapOf(R to "13", S to "3201910019365", L to "amazon", A to "com.amazon.amazonvideo.livingroom"), alts = mapOf(S to listOf("3201512006785")), aliases = listOf("Amazon Prime Video", "Prime"), vendor = "Amazon", link = "https://app.primevideo.com", logo = "primevideo", site = "primevideo.com"),
        CatalogApp("hotstar", "JioHotstar", 0xFF0C1B4D, 0xFFFFFFFF,
            mapOf(A to "in.startv.hotstar.dplus.tv"), aliases = listOf("Hotstar", "Disney+ Hotstar", "Disney Plus Hotstar", "Star Hotstar", "Jio Hotstar"), vendor = "JioStar", logo = "hotstar", site = "jiohotstar.com"),
        CatalogApp("disney", "Disney+", 0xFF0E2A5C, 0xFFFFFFFF,
            mapOf(R to "291097", S to "3201901017640", L to "com.disney.disneyplus-prod", A to "com.disney.disneyplus"), alts = mapOf(S to listOf("3202009021709", "3202204027038")), vendor = "Disney", link = "https://www.disneyplus.com", logo = "disneyplus", site = "disneyplus.com"),
        CatalogApp("sonyliv", "SonyLIV", 0xFF111111, 0xFFF5F5F5,
            mapOf(A to "com.sonyliv"), aliases = listOf("Sony LIV"), vendor = "Sony Pictures Networks India", logo = "sonyliv", site = "sonyliv.com"),
        CatalogApp("zee5", "ZEE5", 0xFF6B21A8, 0xFFFFFFFF,
            mapOf(S to "3201810017104", A to "com.graymatrix.did"), vendor = "Zee Entertainment", logo = "zee5", site = "zee5.com"),
        CatalogApp("spotify", "Spotify", 0xFF1DB954, 0xFF0B0B0B,
            mapOf(R to "22297", S to "3201606009684", L to "spotify-beehive", A to "com.spotify.tv.android"), vendor = "Spotify AB", logo = "spotify", site = "spotify.com"),
        CatalogApp("appletv", "Apple TV", 0xFF3A3A3D, 0xFFFFFFFF,
            mapOf(R to "551012", S to "3201807016597", L to "com.apple.appletv", A to "com.apple.atve.androidtv.appletv"), vendor = "Apple Inc.", logo = "appletv", site = "tv.apple.com"),
        CatalogApp("ytmusic", "YouTube Music", 0xFFFF0000, 0xFFFFFFFF,
            mapOf(A to "com.google.android.youtube.tvmusic"), vendor = "Google LLC", logo = "youtubemusic", site = "music.youtube.com"),
        CatalogApp("plex", "Plex", 0xFF1F1F1F, 0xFFE5A00D,
            mapOf(R to "13535", S to "3201512006963", L to "cdp-30", A to "com.plexapp.android"), vendor = "Plex, Inc.", logo = "plex", site = "plex.tv"),
        CatalogApp("hulu", "Hulu", 0xFF1CE783, 0xFF0B0B0B,
            mapOf(R to "2285", S to "3201601007625", A to "com.hulu.livingroomplus"), vendor = "Hulu, LLC", logo = "hulu", site = "hulu.com"),
        CatalogApp("max", "Max", 0xFF002BE7, 0xFFFFFFFF,
            mapOf(R to "61322", S to "3202301029760", A to "com.wbd.stream"), alts = mapOf(S to listOf("3201601007230")), aliases = listOf("HBO Max"), vendor = "Warner Bros. Discovery", logo = "max", site = "max.com"),
        CatalogApp("peacock", "Peacock", 0xFF0B0B0B, 0xFFFFFFFF,
            mapOf(R to "593099", S to "3202006020991", A to "com.peacocktv.peacockandroid"), aliases = listOf("Peacock TV"), vendor = "NBCUniversal", logo = "peacock", site = "peacocktv.com"),
        CatalogApp("paramount", "Paramount+", 0xFF0064FF, 0xFFFFFFFF,
            mapOf(R to "31440", S to "3201710014981", A to "com.cbs.ott"), alts = mapOf(S to listOf("3202110025305")), aliases = listOf("Paramount Plus"), vendor = "Paramount", logo = "paramountplus", site = "paramountplus.com"),
        CatalogApp("tubi", "Tubi", 0xFF7408FF, 0xFFFFF200,
            mapOf(R to "41468", S to "3201504001965", A to "com.tubitv"), aliases = listOf("Tubi TV", "Tubi - Free Movies & TV"), vendor = "Tubi, Inc.", logo = "tubi", site = "tubitv.com"),
        CatalogApp("pluto", "Pluto TV", 0xFF2B2B2B, 0xFFFFF200,
            mapOf(R to "74519", S to "3201808016802", A to "tv.pluto.android"), vendor = "Paramount", logo = "plutotv", site = "pluto.tv"),
        CatalogApp("rokuchannel", "The Roku Channel", 0xFF6C3C97, 0xFFFFFFFF,
            mapOf(R to "151908"), vendor = "Roku, Inc.", logo = "roku", site = "therokuchannel.roku.com"),
    )

    fun byKey(key: String): CatalogApp? = apps.firstOrNull { it.key == key }

    /** Every id this app may have on [brand], best first. */
    fun idsFor(c: CatalogApp, brand: Brand): List<String> = listOfNotNull(c.ids[brand]) + c.alts[brand].orEmpty()

    /** "Disney+ Hotstar" -> "disneyplushotstar": names compared without case, spaces or symbols. */
    private fun norm(s: String) = s.lowercase().replace("+", "plus").filter { it.isLetterOrDigit() }

    /** Whether a TV's app title is this app (whole-name match, so "YouTube" isn't "YouTube Music"). */
    fun named(c: CatalogApp, title: String): Boolean = norm(title).let { t -> t.isNotEmpty() && (listOf(c.name) + c.aliases).any { norm(it) == t } }

    /** This app among the TV's own apps: by a known id first, then by name. */
    fun onTv(c: CatalogApp, brand: Brand, tvApps: List<TvApp>): TvApp? {
        val ids = idsFor(c, brand)
        return ids.firstNotNullOfOrNull { id -> tvApps.firstOrNull { it.id == id } } ?: tvApps.firstOrNull { named(c, it.name) }
    }

    /** Catalog entry for a TV app title, if it's one of ours. */
    fun byName(title: String): CatalogApp? = apps.firstOrNull { named(it, title) }

    /** The catalog app a saved TV-specific app is: by its id on that TV, then by name. */
    fun forTvApp(brand: Brand?, id: String, title: String): CatalogApp? =
        brand?.let { b -> apps.firstOrNull { id in idsFor(it, b) } } ?: byName(title)

    /** Names TVs give their own app list, as [norm] writes them. */
    private val TV_APPS = listOf("apps", "myapps", "applist")

    /** Brand tile colours (background, ink) for well-known TV apps that aren't in [apps]. */
    private val tiles = mapOf(
        "applemusic" to (0xFFFA2D48 to 0xFFFFFFFF), "youtubekids" to (0xFFFF0000 to 0xFFFFFFFF),
        "twitch" to (0xFF9146FF to 0xFFFFFFFF), "crunchyroll" to (0xFFF47521 to 0xFFFFFFFF),
    ) + TV_APPS.associateWith { 0xFF5B5BD6 to 0xFFFFFFFF }

    /**
     * Whether a TV app is the TV's own app list (LG lists it as an app called "Apps"). It has no
     * brand logo, so it gets a drawn one: a TV with apps on it, unlike the grid of the All apps key.
     */
    fun isTvAppList(title: String): Boolean = norm(title) in TV_APPS

    /** Tile colours for an app by name: its catalog colours, or a known brand's. */
    fun tileFor(title: String): Pair<Long, Long>? = byName(title)?.let { it.bg to it.ink } ?: tiles[norm(title)]

    /**
     * Each app's phone package on Google Play: its listing always exists and carries the
     * maker's full-colour icon (TV-only packages often have no web listing).
     */
    private val iconPkgs = mapOf(
        "netflix" to "com.netflix.mediaclient", "youtube" to "com.google.android.youtube",
        "prime" to "com.amazon.avod.thirdpartyclient", "hotstar" to "in.startv.hotstar",
        "disney" to "com.disney.disneyplus", "sonyliv" to "com.sonyliv", "zee5" to "com.graymatrix.did",
        "spotify" to "com.spotify.music", "ytmusic" to "com.google.android.apps.youtube.music",
        "plex" to "com.plexapp.android", "hulu" to "com.hulu.plus", "max" to "com.wbd.stream",
        "peacock" to "com.peacocktv.peacockandroid", "paramount" to "com.cbs.app", "tubi" to "com.tubitv",
        "pluto" to "tv.pluto.android", "rokuchannel" to "com.roku.web.trc",
    )

    /** Package whose Google Play icon to show for [c]. */
    fun iconPkg(c: CatalogApp): String? = iconPkgs[c.key] ?: c.ids[Brand.ANDROID_TV]?.takeIf { "://" !in it }
}
