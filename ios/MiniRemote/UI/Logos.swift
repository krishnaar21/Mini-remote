import SwiftUI
import UIKit

/**
 * App logos for Quick access and the app tiles: the home-screen icon the app's own website offers
 * browsers (apple-touch-icon, HTTPS), else the app's name in plain text. Only the website is
 * contacted. Cached on disk.
 *
 * Don't take icons from the App Store: Apple allows its artwork only for promoting App Store
 * content, next to a store badge. Two are shipped in the app because their sites offer none: JioHotstar
 * and SonyLIV (Krishna's pick, see art). Don't add more: other companies' logos are a review risk (5.2).
 */
enum Logos {
    /** Official website of each catalog app. */
    static let sites: [String: String] = [
        "netflix": "netflix.com", "youtube": "youtube.com", "prime": "primevideo.com", "hotstar": "jiohotstar.com",
        "disney": "disneyplus.com", "sonyliv": "sonyliv.com", "zee5": "zee5.com", "spotify": "spotify.com",
        "appletv": "tv.apple.com", "ytmusic": "music.youtube.com", "plex": "plex.tv", "hulu": "hulu.com",
        "max": "hbomax.com", "peacock": "peacocktv.com", "paramount": "paramountplus.com", "tubi": "tubitv.com",
        "pluto": "pluto.tv", "rokuchannel": "therokuchannel.roku.com",
    ]

    private static let mem = NSCache<NSString, UIImage>()
    private static var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("logos")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /** Removes downloaded logos (with "Erase all data"). */
    static func clear() { try? FileManager.default.removeItem(at: dir); mem.removeAllObjects() }

    /** Artwork shipped with the app (Assets: logo-<key>): squares whose own gradient already runs to the edges. */
    static func art(_ key: String) -> UIImage? { key == "hotstar" || key == "sonyliv" ? UIImage(named: "logo-\(key)") : nil }

    static func icon(site: String) async -> UIImage? {
        if let key = sites.first(where: { $0.value == site })?.key, let a = art(key) { return a }
        guard !site.isEmpty, site.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        if let m = mem.object(forKey: site as NSString) { return m }
        let file = dir.appendingPathComponent(site + ".png")
        if let d = try? Data(contentsOf: file), let img = UIImage(data: d) { mem.setObject(img, forKey: site as NSString); return img }
        let www = site.filter { $0 == "." }.count == 1 ? "www." + site : site
        for url in ["https://\(www)/apple-touch-icon.png", "https://\(site)/apple-touch-icon.png", "https://\(www)/apple-touch-icon-precomposed.png"] {
            if let u = URL(string: url), let img = await take(u, file, site) { return img }
        }
        // Not at the usual address: ask the home page where its icon is, as a browser does.
        guard let home = URL(string: "https://\(www)/"), let (html, page) = await fetch(home, max: 2_000_000) else { return nil }
        for u in iconLinks(String(decoding: html.prefix(300_000), as: UTF8.self), page: page) {
            if let img = await take(u, file, site) { return img }
        }
        return nil
    }

    private static func fetch(_ u: URL, max: Int) async -> (Data, URL)? {
        var r = URLRequest(url: u); r.timeoutInterval = 8
        guard let (data, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
              let at = resp.url, at.scheme == "https", data.count < max else { return nil }
        return (data, at)
    }

    /** The picture at [u], kept as [site]'s icon, unless it's too small to be a logo. */
    private static func take(_ u: URL, _ file: URL, _ site: String) async -> UIImage? {
        guard let (data, _) = await fetch(u, max: 400_000), let img = UIImage(data: data), img.size.width * img.scale >= 96 else { return nil }
        try? data.write(to: file)
        mem.setObject(img, forKey: site as NSString)
        return img
    }

    private static func attr(_ tag: String, _ name: String) -> String? {
        firstMatch("(?i)\\s\(name)\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)", in: tag)?[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    /** The icons a page names for home screens (apple-touch-icon, or an icon of 96 px and up), best first; HTTPS only. */
    static func iconLinks(_ html: String, page: URL) -> [URL] {
        var found: [(url: URL, touch: Bool, px: Int)] = []
        for m in allMatches("(?i)(<link\\b[^>]*>)", in: html) {
            guard let rel = attr(m[1], "rel")?.lowercased().split(separator: " ") else { continue }
            let px = attr(m[1], "sizes").flatMap { Int($0.lowercased().prefix { $0 != "x" }) } ?? 0
            let touch = rel.contains { $0.hasPrefix("apple-touch-icon") }
            guard touch || (rel.contains("icon") && px >= 96), let href = attr(m[1], "href")?.replacingOccurrences(of: "&amp;", with: "&"),
                  let u = URL(string: href, relativeTo: page)?.absoluteURL, u.scheme == "https", !found.contains(where: { $0.url == u }) else { continue }
            found.append((u, touch, px))
        }
        return found.sorted { $0.touch != $1.touch ? $0.touch : $0.px > $1.px }.prefix(3).map(\.url)
    }

    /**
     * An app's name on one or two short lines, for a tile without a logo ("Prime Video" is Prime /
     * Video, "JioHotstar" is Jio / Hotstar), or nil if it's too long to read there.
     */
    static func nameLines(_ name: String) -> [String]? {
        let words = name.replacingOccurrences(of: "(?<=\\p{Ll}{2})(?=\\p{Lu})", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        let lines = words.count == 1 ? words : (1..<words.count)
            .map { [words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")] }
            .min { a, b in a.map(\.count).max()! < b.map(\.count).max()! }!
        return lines.allSatisfy { $0.count <= 10 } ? lines : nil
    }
}

/** A logo if there is one, else the fallback. */
struct SiteLogo<Fallback: View>: View {
    let site: String?
    @ViewBuilder let fallback: () -> Fallback
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14)) } else { fallback() }
        }
        .task(id: site) { if let site { image = await Logos.icon(site: site) } }
    }
}

extension Logos {
    /** How an icon sits on a tile: drawn to fill it (its background carried to the edges), or as a plate on the tile's colour. */
    enum Fit { case extend(UIImage), plate(Color?), art(UIImage) }


    /**
     * Prepares an icon for a tile of [width] × [height] points (a circle, or a wider rounded
     * square), never stretching or cropping the logo itself:
     * - plain edges (Netflix, YouTube, Prime): the icon at about three quarters of the tile's
     *   short side, its own edge pixels carried out to the tile's edges;
     * - busy or very rounded artwork (SonyLIV, Disney+): the icon whole, on a soft blur of itself
     *   that fills the tile, its edge feathered into that blur so no border shows;
     * - a glyph on nothing (see-through): a plate on the tile's colour.
     */
    static func fit(_ img: UIImage, width: CGFloat, height: CGFloat, scale: CGFloat) -> Fit {
        guard var cg = img.cgImage, var stats = edgeStats(cg) else { return .plate(nil) }
        let orig = cg, origStats = stats
        var trimmed = false
        // App Store artwork often comes already rounded (see-through corners, solid sides): trim
        // to just inside the rounding so its own background can carry on.
        if !stats.opaque && stats.sides {
            let inset = CGFloat(min(cg.width, cg.height)) * 0.14
            if let inner = cg.cropping(to: CGRect(x: inset, y: inset, width: CGFloat(cg.width) - 2 * inset, height: CGFloat(cg.height) - 2 * inset)),
               let s2 = edgeStats(inner), s2.opaque { cg = inner; stats = s2; trimmed = true }
        }
        let pw = Int((width * scale).rounded()), ph = Int((height * scale).rounded())
        guard pw > 0, ph > 0 else { return .plate(nil) }
        // A black icon background would melt into the dark remote: lift it to the key grey.
        let lift = !Look.p.light && stats.lum < 0.14
        if !stats.opaque && !origStats.sides { return .plate(nil) }
        if !stats.opaque || stats.busy { return ambient(orig, pw: pw, ph: ph, scale: scale, lift: lift) }
        // Trim the soft, anti-aliased outer pixels.
        let t = Int((CGFloat(min(cg.width, cg.height)) * 0.06).rounded())
        guard let src = cg.cropping(to: CGRect(x: t, y: t, width: cg.width - 2 * t, height: cg.height - 2 * t)) else { return .plate(nil) }
        let sw = src.width, sh = src.height
        guard sw > 6, sh > 6, let c = canvas(pw, ph, lift: lift) else { return .plate(nil) }
        // A trimmed icon has lost its outer margin: draw it a little smaller so the mark keeps its size.
        let k = CGFloat(min(pw, ph)) * (trimmed ? 0.58 : 0.74) / CGFloat(max(sw, sh))
        // Whole pixels everywhere, so the carried-out edges meet the icon without a hairline seam.
        let iw = (CGFloat(sw) * k).rounded(), ih = (CGFloat(sh) * k).rounded()
        let W = CGFloat(pw), H = CGFloat(ph)
        let x0 = ((W - iw) / 2).rounded(), y0 = ((H - ih) / 2).rounded()
        let x1 = x0 + iw, y1 = y0 + ih
        // The tile is a soft blur of the icon itself (for a plain background that's just its colour),
        // and the icon fades into it at the edges: no box, strips, seams or corner patches, even
        // when the background is a gradient (JioHotstar) or the art has its own frame (Zee5).
        let spread = blurFill(c, src, W, H)
        let box = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        // One flat colour (Netflix, Spotify): a crisp edge, just enough fade to hide seams. A gradient
        // or a frame (JioHotstar, Zee5): a wide fade so no box shows.
        // Also clipped to a rounded square: icons often carry their own rounded corners, slightly
        // lighter or darker, which would show as four small marks (Zee5 in the More sheet).
        c.saveGState()
        c.addPath(CGPath(roundedRect: box, cornerWidth: box.width * 0.24, cornerHeight: box.height * 0.24, transform: nil))
        c.clip()
        if let mask = softMask(spread > 0.08 ? 0.24 : 0.06, Int(box.width), Int(box.height)) {
            c.clip(to: box, mask: mask)
        }
        c.draw(src, in: box)
        c.restoreGState()
        guard let out = c.makeImage() else { return .plate(nil) }
        return .extend(UIImage(cgImage: out, scale: scale, orientation: .up))
    }

    /** A drawing surface; with `lift`, grey underneath and drawing in Lighten mode, so black becomes the key grey. */
    private static func canvas(_ pw: Int, _ ph: Int, lift: Bool) -> CGContext? {
        guard let c = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        if lift {
            let g = Look.p.high
            c.setFillColor(red: CGFloat((g >> 16) & 0xFF) / 255, green: CGFloat((g >> 8) & 0xFF) / 255, blue: CGFloat(g & 0xFF) / 255, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
            c.setBlendMode(.lighten)
        }
        return c
    }

    /**
     * Busy or very rounded artwork (SonyLIV, Disney+): the art itself fills the tile edge to edge.
     * Its rounded corners are cropped off, it's drawn as tall as the tile (a circle clips the rest),
     * and on a wider tile its left and right edges carry on outward as a smooth fade of their own
     * colours, the art's sides feathered into them. No plate, no tile inside a tile.
     */
    private static func ambient(_ cg: CGImage, pw: Int, ph: Int, scale: CGFloat, lift: Bool) -> Fit {
        let W = CGFloat(pw), H = CGFloat(ph)
        // Just inside the rounding of an iOS-style icon (radius about 22%): corners come out opaque.
        let t = Int((CGFloat(min(cg.width, cg.height)) * 0.08).rounded())
        guard let src = cg.cropping(to: CGRect(x: t, y: t, width: cg.width - 2 * t, height: cg.height - 2 * t)),
              let c = canvas(pw, ph, lift: lift) else { return .plate(nil) }
        let sw = CGFloat(src.width), sh = CGFloat(src.height)
        _ = (sw, sh)
        do {
            // Drawing the art to fill would clip its corners and edges on a circle (SonyLIV's "SONY",
            // Disney+'s arc) and need stretched side bands on a wider tile: instead it's drawn whole
            // as a rounded square, on a soft blur of itself (squeezed to a few pixels, then stretched).
            blurFill(c, src, W, H)
            // The whole art, a little inside the tile so its words stay clear of the edges, fading into
            // the gradient of its own background around it.
            let round = abs(W - H) < 2
            let side = (min(W, H) * (round ? 0.9 : 1.0)).rounded()
            let box = CGRect(x: ((W - side) / 2).rounded(), y: ((H - side) / 2).rounded(), width: side, height: side)
            if let mask = softMask(0.22, Int(box.width), Int(box.height)) {
                c.saveGState(); c.clip(to: box, mask: mask); c.draw(src, in: box); c.restoreGState()
            } else { c.draw(src, in: box) }
        }
        guard let img = c.makeImage() else { return .plate(nil) }
        return .extend(UIImage(cgImage: img, scale: scale, orientation: .up))
    }

    /**
     * The whole tile filled with a soft gradient of [src]'s own background, taken from its four
     * corners only (a little inside, past any rounding): a mark that runs close to the edges
     * (Spotify's green circle, Netflix's N) never tints it.
     */
    @discardableResult
    private static func blurFill(_ c: CGContext, _ src: CGImage, _ W: CGFloat, _ H: CGFloat) -> Double {
        let w = src.width, h = src.height, i = max(1, min(w, h) / 25)
        var px = [UInt8](repeating: 0, count: 16)
        let pts = [(i, h - 1 - i), (w - 1 - i, h - 1 - i), (i, i), (w - 1 - i, i)] // image rows run top-down
        for (n, p) in pts.enumerated() {
            guard let dot = src.cropping(to: CGRect(x: p.0, y: p.1, width: 1, height: 1)) else { return 0 }
            px.withUnsafeMutableBytes { buf in
                guard let one = CGContext(data: buf.baseAddress! + n * 4, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                one.draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
        }
        // Blended pixel by pixel at the tile's own size: Core Graphics doesn't smooth a tiny image
        // stretched this far (it shows blocks).
        let pw = max(1, Int(W.rounded())), ph = max(1, Int(H.rounded()))
        var out = [UInt8](repeating: 0, count: pw * ph * 4)
        // px holds the corners as bottom-left, bottom-right, top-left, top-right in CG terms (y up);
        // `out` rows run top-down, so row 0 is the top.
        for y in 0..<ph {
            let fy = ph > 1 ? Double(y) / Double(ph - 1) : 0 // 0 at the top
            for x in 0..<pw {
                let fx = pw > 1 ? Double(x) / Double(pw - 1) : 0
                for ch in 0..<4 {
                    let tl = Double(px[8 + ch]), tr = Double(px[12 + ch]), bl = Double(px[ch]), br = Double(px[4 + ch])
                    let top = tl + (tr - tl) * fx, bottom = bl + (br - bl) * fx
                    out[(y * pw + x) * 4 + ch] = UInt8(min(255, max(0, top + (bottom - top) * fy)))
                }
            }
        }
        guard let prov = CGDataProvider(data: Data(out) as CFData),
              let soft = CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pw * 4,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                 provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return 0 }
        c.draw(soft, in: CGRect(x: 0, y: 0, width: W, height: H))
        // How far apart the corner colours are (0 for one flat colour, about 1 for black against white).
        var spread = 0.0
        for a in 0..<4 { for b in (a + 1)..<4 { for ch in 0..<3 {
            spread = max(spread, abs(Double(px[a * 4 + ch]) - Double(px[b * 4 + ch])) / 255)
        } } }
        return spread
    }

    /**
     * An alpha mask [w]×[h] pixels (the exact size it's drawn at: a clip mask isn't smoothed when
     * scaled, so a small one shows steps): solid in the middle, fading to clear over the outer
     * [edge] of each side.
     */
    private static func softMask(_ edge: Double, _ w: Int, _ h: Int) -> CGImage? {
        let n = max(2, w), m = max(2, h)
        var px = [UInt8](repeating: 0, count: n * m)
        for y in 0..<m { for x in 0..<n {
            let fx = (Double(x) + 0.5) / Double(n), fy = (Double(y) + 0.5) / Double(m)
            let d = min(fx, 1 - fx, fy, 1 - fy)            // 0 at the edge, 0.5 in the middle
            let t = min(1, max(0, d / edge))
            px[y * n + x] = UInt8((t * t * (3 - 2 * t)) * 255) // smoothstep
        } }
        guard let prov = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: n, height: m, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: n,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /** Corners opaque? Border one plain colour (low spread of brightness)? */
    private static func edgeStats(_ cg: CGImage) -> (opaque: Bool, busy: Bool, edge: Color, sides: Bool, lum: Double)? {
        let w = 64, h = 64
        var px = [UInt8](repeating: 0, count: w * h * 4)
        // Draw while the buffer's pointer is valid (an &px argument only lives for the call).
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let c = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        func at(_ x: Int, _ y: Int) -> (Double, Double) {
            let i = (y * w + x) * 4
            let l = (0.299 * Double(px[i]) + 0.587 * Double(px[i + 1]) + 0.114 * Double(px[i + 2])) / 255
            return (l, Double(px[i + 3]) / 255)
        }
        func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) { let i = (y * w + x) * 4; return (Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255) }
        let i = 3
        let corners = [at(i, i), at(w - 1 - i, i), at(i, h - 1 - i), at(w - 1 - i, h - 1 - i)]
        let opaque = corners.allSatisfy { $0.1 > 0.8 }
        var lum: [Double] = []
        for t in 0...15 {
            let x = i + (w - 2 * i - 1) * t / 15, y = i + (h - 2 * i - 1) * t / 15
            lum += [at(x, i).0, at(x, h - 1 - i).0, at(i, y).0, at(w - 1 - i, y).0]
        }
        let m = lum.reduce(0, +) / Double(lum.count)
        let sd = (lum.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(lum.count)).squareRoot()
        let cs = [rgb(i, i), rgb(w - 1 - i, i), rgb(i, h - 1 - i), rgb(w - 1 - i, h - 1 - i)]
        var edge = Color(red: cs.map(\.0).reduce(0, +) / 4, green: cs.map(\.1).reduce(0, +) / 4, blue: cs.map(\.2).reduce(0, +) / 4)
        if !Look.p.light && cs.allSatisfy({ 0.299 * $0.0 + 0.587 * $0.1 + 0.114 * $0.2 < 0.08 }) { edge = T.high }
        // The middle of each side: solid even when the corners are rounded off.
        let sides = [at(w / 2, i), at(w / 2, h - 1 - i), at(i, h / 2), at(w - 1 - i, h / 2)].allSatisfy { $0.1 > 0.8 }
        return (opaque, sd > 0.16, edge, sides, m)
    }
}

/** The TV's own app list: a TV with four apps on its screen (24-unit grid, same drawing as Android). */
struct TvAppsIcon: View {
    let size: CGFloat
    let color: Color

    var body: some View {
        let k = size / 24
        ZStack {
            RoundedRectangle(cornerRadius: 4.6 * k, style: .continuous)
                .stroke(color, lineWidth: 1.53 * k)
                .frame(width: 19 * k, height: 13 * k)
                .position(x: 12 * k, y: 10.5 * k)
            Capsule().fill(color)
                .frame(width: 9.53 * k, height: 1.53 * k)
                .position(x: 12 * k, y: 20.5 * k)
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 0.77 * k).fill(color)
                    .frame(width: 2.83 * k, height: 2.83 * k)
                    .position(x: (i % 2 == 0 ? 9.55 : 14.45) * k, y: (i < 2 ? 8.05 : 12.95) * k)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/**
 * A quick access app as a tile (circle on Home, rounded square in More): its official icon,
 * edges extended to fill the tile; or the icon as a plate on the app's colour; or its name.
 */
struct AppTile: View {
    let s: Shortcut
    let size: CGFloat
    var square = false
    @Environment(\.displayScale) private var scale
    @State private var fit: Logos.Fit?
    @State private var image: UIImage?
    /** The tile's real width (square tiles stretch to their column). */
    @State private var width: CGFloat = 0

    var body: some View {
        let cat = Catalog.forShortcut(s)
        let known = cat.map { $0.bg } ?? (s.kind == .app ? Catalog.tile(s.name)?.bg : nil)
        let base = s.kind == .channel ? Color(hex: 0x263042) : Color(hex: known ?? 0x3A3A3F)
        // Near-black tiles would vanish on a dark remote: lift them to a dark grey.
        let bg = !Look.p.light && (known ?? 0x3A3A3F) < 0x181818 ? T.high : base
        let shape = square ? AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous)) : AnyShape(Circle())
        ZStack {
            // Under a logo drawn to fill the tile, no base: its antialiased edge would show the grey
            // as a light ring round the circle.
            switch fit { case .extend, .art: EmptyView(); default: shape.fill(bg) }
            switch fit {
            // Shipped artwork covers the whole tile: made to be cut to a circle or a wider square.
            case .art(let img): Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() }
            // Made for this exact tile size, so it's shown as it is (never stretched or cropped).
            case .extend(let img): Image(uiImage: img).resizable()
            case .plate(let edge):
                ZStack {
                    if let edge { edge }
                    if let image { Image(uiImage: image).resizable().scaledToFit().frame(width: size * (edge == nil ? 0.74 : 0.64), height: size * (edge == nil ? 0.74 : 0.64))
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)) }
                }
            case nil where s.kind == .app && Catalog.isTvAppList(s.name):
                TvAppsIcon(size: size * 0.46, color: .white)
            case nil:
                let ink = cat.map { Color(hex: $0.ink) } ?? .white
                if s.kind == .app, let lines = Logos.nameLines(s.name) {
                    // Sized to fit; capitals are wider, so they count as one and a quarter letters.
                    let widest = lines.map { $0.reduce(0) { $0 + ($1.isUppercase ? 1.25 : 1) } }.max() ?? 1
                    Text(lines.joined(separator: "\n"))
                        .font(.system(size: min(size * 0.72 / (widest * 0.58), size * 0.23), weight: .bold))
                        .multilineTextAlignment(.center).lineLimit(2).foregroundStyle(ink)
                } else {
                    Text(s.kind == .channel ? s.value : String(s.name.prefix(2)).uppercased())
                        .font(.system(size: size * 0.26, weight: .bold, design: s.kind == .channel ? .monospaced : .default))
                        .foregroundStyle(ink)
                }
            }
        }
        .frame(width: square ? nil : size, height: size)
        .frame(maxWidth: square ? .infinity : nil)
        .clipShape(shape)
        .contentShape(shape)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: "\(s.id)-\(Int(width))") {
            if let key = cat?.key, let a = Logos.art(key) { fit = .art(a); return }
            guard width > 0, let key = cat?.key, let site = Logos.sites[key], let img = await Logos.icon(site: site) else { return }
            image = img
            fit = Logos.fit(img, width: width, height: size, scale: scale)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(s.name)
        .accessibilityAddTraits(.isButton)
    }
}
