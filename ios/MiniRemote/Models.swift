import Foundation

enum Brand: String, Codable, CaseIterable, Identifiable {
    case ROKU, SAMSUNG, LG, ANDROID_TV
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ROKU: return "Roku"
        case .SAMSUNG: return "Samsung"
        case .LG: return "LG webOS"
        case .ANDROID_TV: return "Android / Google TV"
        }
    }
}

enum RemoteKey: String, CaseIterable {
    case up, down, left, right, ok, back, home, playPause, power, volUp, volDown, mute, voice
    case rewind, fastForward, chUp, chDown, guide, chList, info, input, menu, audio
    case subtitles, settings, red, green, yellow, blue
    case n0, n1, n2, n3, n4, n5, n6, n7, n8, n9

    var word: String {
        switch self {
        case .up: return "Up"; case .down: return "Down"; case .left: return "Left"; case .right: return "Right"
        case .ok: return "OK"; case .back: return "Back"; case .home: return "Home"; case .playPause: return "Play / Pause"
        case .power: return "Power"; case .volUp: return "Volume +"; case .volDown: return "Volume -"; case .mute: return "Mute"
        case .voice: return "Voice"; case .rewind: return "Rewind"; case .fastForward: return "Fast forward"
        case .chUp: return "Channel +"; case .chDown: return "Channel -"; case .guide: return "TV Guide"
        case .chList: return "Channel list"; case .info: return "Info"; case .input: return "Input"
        case .menu: return "Display settings"; case .audio: return "Audio"
        case .subtitles: return "Subtitles"; case .settings: return "Settings"
        case .red: return "Red"; case .green: return "Green"; case .yellow: return "Yellow"; case .blue: return "Blue"
        default: return digit.map(String.init) ?? rawValue
        }
    }

    var digit: Character? {
        switch self {
        case .n0: return "0"; case .n1: return "1"; case .n2: return "2"; case .n3: return "3"; case .n4: return "4"
        case .n5: return "5"; case .n6: return "6"; case .n7: return "7"; case .n8: return "8"; case .n9: return "9"
        default: return nil
        }
    }

    static func forDigit(_ c: Character) -> RemoteKey? { allCases.first { $0.digit == c } }
}

/** A saved TV. [token] and [pin] are secrets: the whole list lives in the Keychain. */
struct Device: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var host: String
    var brand: Brand
    var token: String? = nil
    /** SHA-256 (base64) of the TV's TLS certificate, recorded on first pairing. */
    var pin: String? = nil
    /** The TV's network (MAC) address, saved after connecting, for waking it (Wake-on-LAN). */
    var mac: String? = nil
    /** The name the TV gives itself, so it can be found again when its address changes. */
    var tvName: String? = nil
    /**
     * A set-top box this TV shows: "dish" = a Dish TV box. For a TV, the box is on one of its
     * HDMI inputs and the keys reach it through the TV (HDMI-CEC); for a Dish SMRT Hub (an
     * Android TV box) paired directly, it is the device itself.
     */
    var box: String? = nil
    var hasBox: Bool { box != nil }
    /** A Dish SMRT Hub, by the name it gives itself. */
    var isDishHub: Bool { brand == .ANDROID_TV && (tvName ?? name).range(of: "dish|smrt", options: [.regularExpression, .caseInsensitive]) != nil }
}

/** Built, but hidden until a later update. The settings under them keep working as saved (or their defaults). */
enum Later {
    /** Landscape on iPhone, and Settings › Landscape layout. Also put the two landscape orientations back for iPhone in project.yml. */
    static let landscape = false
    /** Settings › TV controls (auto keyboard, closing idle menus). */
    static let tvControls = false
    /** Settings › Touch & sound. */
    static let touchSound = false
}

struct Settings: Codable, Equatable {
    var haptics = true
    var hapticStrength: Double = 1
    var sound = true
    var soundLevel: Double = 1
    var accentHex = "FF453A"
    var scrubStep: Double = 36
    var keepAwake = true
    /** "dial" or "trackpad". */
    var controlStyle = "dial"
    /** In landscape, the thumb that works the dial: "right" (dial on the right, keys on the left) or "left". */
    var hand = "right"
    /** Home layout: "strip" (Black) or "cards". */
    var layout = "strip"
    /** Open the typing sheet by itself when the TV focuses a text box (Android TV). */
    var autoKeyboard = true
    /** Where quick access lives: "home" (pages of circles) or "more" (top of More). */
    var appsIn = "more"
    /** Close TV menus opened from here with Back after 10 s without use. */
    var autoClose = true
    /** "auto" (follows the iPhone), "dark", "light" or "navy". */
    var theme = "dark"
    var profileName = ""
    var profileEmail = ""
    /** The welcome pages and the guided tour have been seen. */
    var onboarded = false
    var toured = false
    /** Keys, dial and trackpad drawn raised (light and shadow) instead of flat glass. */
    var depth = true
}

extension Settings {
    /** Reads older saved settings too: any missing field keeps its default. */
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        haptics = try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? haptics
        hapticStrength = try c.decodeIfPresent(Double.self, forKey: .hapticStrength) ?? hapticStrength
        sound = try c.decodeIfPresent(Bool.self, forKey: .sound) ?? sound
        soundLevel = try c.decodeIfPresent(Double.self, forKey: .soundLevel) ?? soundLevel
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? accentHex
        scrubStep = try c.decodeIfPresent(Double.self, forKey: .scrubStep) ?? scrubStep
        keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? keepAwake
        controlStyle = try c.decodeIfPresent(String.self, forKey: .controlStyle) ?? controlStyle
        hand = try c.decodeIfPresent(String.self, forKey: .hand) ?? hand
        let l = try c.decodeIfPresent(String.self, forKey: .layout) ?? layout
        layout = ["strip", "cards"].contains(l) ? l : "strip"
        autoKeyboard = try c.decodeIfPresent(Bool.self, forKey: .autoKeyboard) ?? autoKeyboard
        appsIn = try c.decodeIfPresent(String.self, forKey: .appsIn) ?? appsIn
        autoClose = try c.decodeIfPresent(Bool.self, forKey: .autoClose) ?? autoClose
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? theme
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName) ?? profileName
        profileEmail = try c.decodeIfPresent(String.self, forKey: .profileEmail) ?? profileEmail
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? onboarded
        toured = try c.decodeIfPresent(Bool.self, forKey: .toured) ?? toured
        depth = try c.decodeIfPresent(Bool.self, forKey: .depth) ?? depth
    }
}

let HAPTIC_STRENGTHS: [(Double, String)] = [(0.6, "Light"), (1, "Medium"), (1.5, "Strong")]
let SOUND_LEVELS: [(Double, String)] = [(0.5, "Soft"), (1, "Medium"), (1.7, "Loud")]
let ACCENTS: [(String, String)] = [("Red", "FF453A"), ("Green", "30D158"), ("Blue", "0A84FF"), ("Purple", "BF5AF2"), ("Pink", "FF375F"), ("White", "F5F5F7")]

enum Link { case idle, connecting, ready, error }

enum ShortcutKind: String, Codable { case app = "APP", channel = "CHANNEL" }

/** Something saved on the Apps page: a channel (value = number) or an app (brand nil = catalog key). */
struct Shortcut: Codable, Identifiable, Equatable {
    var id: String
    var kind: ShortcutKind
    var name: String
    var value: String
    var brand: Brand? = nil
    var icon: String? = nil
    var pinned = false
    var added = false
}

struct PairPrompt: Equatable { var tvName: String; var error: String? }

struct TvApp: Equatable, Identifiable { var id: String; var name: String; var icon: String? = nil; var version: String? = nil }

/** What's on the TV: app or input name, whether it's live TV, and (Roku) playback position. */
struct NowOn: Equatable { var name: String; var live: Bool; var positionMs: Int? = nil; var durationMs: Int? = nil }

/** A TV input (HDMI 1, antenna…) the app can switch to. */
struct TvInput: Equatable, Identifiable { var id: String; var name: String }

struct CatalogApp: Identifiable {
    var key: String; var name: String; var bg: UInt32; var ink: UInt32; var ids: [Brand: String]
    var vendor: String = ""; var link: String? = nil
    /** More ids per TV, tried after `ids`: older or regional builds of the same app. */
    var alts: [Brand: [String]] = [:]
    /** Other names TVs list it under (old brand names, regional names). */
    var aliases: [String] = []
    var id: String { key }
}

/** Popular apps and their ids per TV platform (Android TV: package names). */
enum Catalog {
    static let apps: [CatalogApp] = [
        CatalogApp(key: "netflix", name: "Netflix", bg: 0x0B0B0B, ink: 0xE50914, ids: [.ROKU: "12", .SAMSUNG: "3201907018807", .LG: "netflix", .ANDROID_TV: "com.netflix.ninja"], vendor: "Netflix, Inc.", link: "https://www.netflix.com/title", alts: [.SAMSUNG: ["11101200001"]]),
        CatalogApp(key: "youtube", name: "YouTube", bg: 0xFF0000, ink: 0xFFFFFF, ids: [.ROKU: "837", .SAMSUNG: "111299001912", .LG: "youtube.leanback.v4", .ANDROID_TV: "com.google.android.youtube.tv"], vendor: "Google LLC", link: "https://www.youtube.com"),
        CatalogApp(key: "prime", name: "Prime Video", bg: 0x0F79AF, ink: 0xFFFFFF, ids: [.ROKU: "13", .SAMSUNG: "3201910019365", .LG: "amazon", .ANDROID_TV: "com.amazon.amazonvideo.livingroom"], vendor: "Amazon", link: "https://app.primevideo.com", alts: [.SAMSUNG: ["3201512006785"]], aliases: ["Amazon Prime Video", "Prime"]),
        CatalogApp(key: "hotstar", name: "JioHotstar", bg: 0x0C1B4D, ink: 0xFFFFFF, ids: [.ANDROID_TV: "in.startv.hotstar.dplus.tv"], vendor: "JioStar", aliases: ["Hotstar", "Disney+ Hotstar", "Disney Plus Hotstar", "Star Hotstar", "Jio Hotstar"]),
        CatalogApp(key: "disney", name: "Disney+", bg: 0x0E2A5C, ink: 0xFFFFFF, ids: [.ROKU: "291097", .SAMSUNG: "3201901017640", .LG: "com.disney.disneyplus-prod", .ANDROID_TV: "com.disney.disneyplus"], vendor: "Disney", link: "https://www.disneyplus.com", alts: [.SAMSUNG: ["3202009021709", "3202204027038"]]),
        CatalogApp(key: "sonyliv", name: "SonyLIV", bg: 0x111111, ink: 0xF5F5F5, ids: [.ANDROID_TV: "com.sonyliv"], vendor: "Sony Pictures Networks India", aliases: ["Sony LIV"]),
        CatalogApp(key: "zee5", name: "ZEE5", bg: 0x6B21A8, ink: 0xFFFFFF, ids: [.SAMSUNG: "3201810017104", .ANDROID_TV: "com.graymatrix.did"], vendor: "Zee Entertainment"),
        CatalogApp(key: "spotify", name: "Spotify", bg: 0x1DB954, ink: 0x0B0B0B, ids: [.ROKU: "22297", .SAMSUNG: "3201606009684", .LG: "spotify-beehive", .ANDROID_TV: "com.spotify.tv.android"], vendor: "Spotify AB"),
        CatalogApp(key: "appletv", name: "Apple TV", bg: 0x3A3A3D, ink: 0xFFFFFF, ids: [.ROKU: "551012", .SAMSUNG: "3201807016597", .LG: "com.apple.appletv", .ANDROID_TV: "com.apple.atve.androidtv.appletv"], vendor: "Apple Inc."),
        CatalogApp(key: "ytmusic", name: "YouTube Music", bg: 0xFF0000, ink: 0xFFFFFF, ids: [.ANDROID_TV: "com.google.android.youtube.tvmusic"], vendor: "Google LLC"),
        CatalogApp(key: "plex", name: "Plex", bg: 0x1F1F1F, ink: 0xE5A00D, ids: [.ROKU: "13535", .SAMSUNG: "3201512006963", .LG: "cdp-30", .ANDROID_TV: "com.plexapp.android"], vendor: "Plex, Inc."),
        CatalogApp(key: "hulu", name: "Hulu", bg: 0x1CE783, ink: 0x0B0B0B, ids: [.ROKU: "2285", .SAMSUNG: "3201601007625", .ANDROID_TV: "com.hulu.livingroomplus"], vendor: "Hulu, LLC"),
        CatalogApp(key: "max", name: "Max", bg: 0x002BE7, ink: 0xFFFFFF, ids: [.ROKU: "61322", .SAMSUNG: "3202301029760", .ANDROID_TV: "com.wbd.stream"], vendor: "Warner Bros. Discovery", alts: [.SAMSUNG: ["3201601007230"]], aliases: ["HBO Max"]),
        CatalogApp(key: "peacock", name: "Peacock", bg: 0x0B0B0B, ink: 0xFFFFFF, ids: [.ROKU: "593099", .SAMSUNG: "3202006020991", .ANDROID_TV: "com.peacocktv.peacockandroid"], vendor: "NBCUniversal", aliases: ["Peacock TV"]),
        CatalogApp(key: "paramount", name: "Paramount+", bg: 0x0064FF, ink: 0xFFFFFF, ids: [.ROKU: "31440", .SAMSUNG: "3201710014981", .ANDROID_TV: "com.cbs.ott"], vendor: "Paramount", alts: [.SAMSUNG: ["3202110025305"]], aliases: ["Paramount Plus"]),
        CatalogApp(key: "tubi", name: "Tubi", bg: 0x7408FF, ink: 0xFFF200, ids: [.ROKU: "41468", .SAMSUNG: "3201504001965", .ANDROID_TV: "com.tubitv"], vendor: "Tubi, Inc.", aliases: ["Tubi TV", "Tubi - Free Movies & TV"]),
        CatalogApp(key: "pluto", name: "Pluto TV", bg: 0x2B2B2B, ink: 0xFFF200, ids: [.ROKU: "74519", .SAMSUNG: "3201808016802", .ANDROID_TV: "tv.pluto.android"], vendor: "Paramount"),
        CatalogApp(key: "rokuchannel", name: "The Roku Channel", bg: 0x6C3C97, ink: 0xFFFFFF, ids: [.ROKU: "151908"], vendor: "Roku, Inc."),
    ]
    static func byKey(_ k: String) -> CatalogApp? { apps.first { $0.key == k } }

    /** Every id this app may have on `brand`, best first. */
    static func ids(_ c: CatalogApp, _ brand: Brand) -> [String] { (c.ids[brand].map { [$0] } ?? []) + (c.alts[brand] ?? []) }

    /** "Disney+ Hotstar" -> "disneyplushotstar": names compared without case, spaces or symbols. */
    private static func norm(_ s: String) -> String {
        String(s.lowercased().replacingOccurrences(of: "+", with: "plus").filter { $0.isLetter || $0.isNumber })
    }

    /** Whether a TV's app title is this app (whole-name match, so "YouTube" isn't "YouTube Music"). */
    static func named(_ c: CatalogApp, _ title: String) -> Bool {
        let t = norm(title)
        return !t.isEmpty && ([c.name] + c.aliases).contains { norm($0) == t }
    }

    /** Catalog entry for a TV app title, if it's one of ours. */
    static func byName(_ title: String) -> CatalogApp? { apps.first { named($0, title) } }

    /** The catalog app a saved shortcut is: by key, or for a TV-specific app by its id on that TV, then by name. */
    static func forShortcut(_ s: Shortcut) -> CatalogApp? {
        guard s.kind == .app else { return nil }
        guard let b = s.brand else { return byKey(s.value) }
        return apps.first { ids($0, b).contains(s.value) } ?? byName(s.name)
    }

    /** Brand tile colours (background, ink) for well-known TV apps that aren't in `apps`. */
    private static let tiles: [String: (UInt32, UInt32)] = [
        "applemusic": (0xFA2D48, 0xFFFFFF), "youtubekids": (0xFF0000, 0xFFFFFF),
        "twitch": (0x9146FF, 0xFFFFFF), "crunchyroll": (0xF47521, 0xFFFFFF),
        "apps": (0x5B5BD6, 0xFFFFFF), "myapps": (0x5B5BD6, 0xFFFFFF), "applist": (0x5B5BD6, 0xFFFFFF),
    ]

    /** Whether a TV app is the TV's own app list (LG lists it as an app called "Apps"): it gets a drawn icon. */
    static func isTvAppList(_ title: String) -> Bool { ["apps", "myapps", "applist"].contains(norm(title)) }

    /** Tile colours for an app by name: its catalog colours, or a known brand's. */
    static func tile(_ title: String) -> (bg: UInt32, ink: UInt32)? {
        if let c = byName(title) { return (c.bg, c.ink) }
        return tiles[norm(title)].map { (bg: $0.0, ink: $0.1) }
    }

    /** This app among the TV's own apps: by a known id first, then by name. */
    static func onTv(_ c: CatalogApp, _ brand: Brand, _ tvApps: [TvApp]) -> TvApp? {
        for id in ids(c, brand) { if let a = tvApps.first(where: { $0.id == id }) { return a } }
        return tvApps.first { named(c, $0.name) }
    }
}

/** A TV's name for the top bar: without its IP address, at most 18 characters. */
func shortName(_ name: String, _ fallback: String) -> String {
    var n = name.replacingOccurrences(of: #"\(?\b\d{1,3}(\.\d{1,3}){3}\b\)?"#, with: "", options: .regularExpression)
    n = n.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    if n.isEmpty { n = fallback }
    return n.count > 18 ? String(n.prefix(17)).trimmingCharacters(in: .whitespaces) + "…" : n
}
