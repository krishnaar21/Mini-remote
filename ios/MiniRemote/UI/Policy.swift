import SwiftUI

/** The privacy policy (the repository's PRIVACY.md, put inside the app by the build), read without internet. */
enum Policy {
    enum Kind { case head, point, text, note }
    struct Block { let kind: Kind; let text: String }

    static let blocks: [Block] = {
        guard let url = Bundle.main.url(forResource: "PRIVACY", withExtension: "md"), let md = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(md)
    }()

    /** Only what PRIVACY.md uses: headings, "- " points, a whole line in _italics_, **bold** and `code`. */
    static func parse(_ md: String) -> [Block] {
        md.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") }
            .filter { !$0.isEmpty && !$0.hasPrefix("# ") } // the page has its own title
            .map { l in
                if l.hasPrefix("## ") { return Block(kind: .head, text: String(l.dropFirst(3))) }
                if l.hasPrefix("- ") { return Block(kind: .point, text: String(l.dropFirst(2))) }
                if l.count > 2, l.hasPrefix("_"), l.hasSuffix("_") { return Block(kind: .note, text: String(l.dropFirst().dropLast())) }
                return Block(kind: .text, text: l)
            }
    }

    /** The words, with **bold** ones in [strong]. */
    static func styled(_ s: String, strong: Color) -> AttributedString {
        var out = AttributedString()
        for (i, part) in s.components(separatedBy: "**").enumerated() where !part.isEmpty {
            var a = AttributedString(part)
            if i % 2 == 1 { a.foregroundColor = strong; a.inlinePresentationIntent = .stronglyEmphasized }
            out += a
        }
        return out
    }
}

/** What goes on the policy's page. */
struct PolicyText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Policy.blocks.enumerated()), id: \.offset) { _, b in
                switch b.kind {
                case .head:
                    Text(b.text).font(.system(size: 17, weight: .semibold)).foregroundStyle(T.ink)
                        .padding(.top, 18).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                case .note:
                    Text(b.text).font(.system(size: 13)).foregroundStyle(T.muted).padding(.bottom, 14)
                case .text:
                    words(b.text).padding(.bottom, 10)
                case .point:
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("•").font(.system(size: 15)).foregroundStyle(T.muted).accessibilityHidden(true)
                        words(b.text)
                    }
                    .padding(.bottom, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func words(_ s: String) -> some View {
        Text(Policy.styled(s, strong: T.ink)).font(.system(size: 15)).lineSpacing(4).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
    }
}
