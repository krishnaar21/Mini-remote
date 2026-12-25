import SwiftUI

/** Round key: lighter while pressed, icon turns the accent colour. */
struct RoundKey: View {
    let symbol: String
    let label: String
    var size: CGFloat = 62
    var iconSize: CGFloat = 21
    var tint: Color = T.ink
    var accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: iconSize, weight: .medium)).frame(width: size, height: size)
        }
        .buttonStyle(KeyStyle(tint: tint, accent: accent))
        .accessibilityLabel(label)
    }
}

struct KeyStyle: ButtonStyle {
    var tint: Color = T.ink
    var accent: Color
    var fill: Color = T.high
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? accent : tint)
            .background(Circle().fill(configuration.isPressed ? T.pressed : fill))
    }
}

/** Fires on touch down and repeats while held (volume and channel steps). */
struct RepeatKey<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var down = false
    @State private var timer: Timer?

    var body: some View {
        label()
            .contentShape(Rectangle())
            .background(down ? Color.black.opacity(0.25) : Color.clear)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !down else { return }
                    down = true
                    action()
                    timer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { _ in
                        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { _ in action() }
                    }
                }
                .onEnded { _ in down = false; timer?.invalidate(); timer = nil })
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}

/** − WORD +: one calm pill (VOL / CH). */
struct StepperPill: View {
    let word: String
    let downLabel: String
    let upLabel: String
    let accent: Color
    let onDown: () -> Void
    let onUp: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            RepeatKey(action: onDown) { Image(systemName: "minus").font(.system(size: 18, weight: .medium)).frame(maxWidth: .infinity, maxHeight: .infinity) }
                .accessibilityLabel(downLabel)
            Text(word).font(.system(size: 12, weight: .medium)).tracking(1).foregroundStyle(T.dim).frame(width: 52).accessibilityHidden(true)
            RepeatKey(action: onUp) { Image(systemName: "plus").font(.system(size: 18, weight: .medium)).frame(maxWidth: .infinity, maxHeight: .infinity) }
                .accessibilityLabel(upLabel)
        }
        .foregroundStyle(T.ink)
        .background(Capsule().fill(T.high))
        .clipShape(Capsule())
    }
}

/** A settings section's rows on one rounded card. */
struct Card<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 20).fill(T.container))
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 12, weight: .medium)).tracking(1).foregroundStyle(T.muted)
            .padding(.top, 28).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
    }
}

struct RowDivider: View { var body: some View { Rectangle().fill(T.divider).frame(height: 1) } }

struct ToggleRow: View {
    let title: String
    let sub: String?
    @Binding var on: Bool
    let accent: Color
    var body: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15)).foregroundStyle(T.ink)
                if let sub { Text(sub).font(.system(size: 13)).foregroundStyle(T.muted) }
            }
        }
        .tint(accent)
        .padding(.vertical, 14)
    }
}

struct InfoBlock: View {
    let title: String
    let body_: String
    init(_ title: String, _ body: String) { self.title = title; self.body_ = body }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 15)).foregroundStyle(T.ink)
            Text(body_).font(.system(size: 13)).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/** Primary (light), secondary (dark) or danger button, full width. */
struct WideButton: View {
    enum Kind { case primary, secondary, danger }
    let title: String
    var kind: Kind = .primary
    var enabled = true
    /** Raised like the keys, when Depth is on. */
    var raised = false
    let action: () -> Void
    var body: some View {
        // Disabled: a flat, faded fill and label only, with no shadow or stroke, so no grey rim shows
        // around it (a tester saw one on Android's raised Save button).
        let a: Double = enabled ? 1 : 0.45
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 52)
                .foregroundStyle((kind == .primary ? Color(hex: 0x111111) : (kind == .danger ? Color(hex: 0xFF8A8A) : T.ink)).opacity(a))
                .background {
                    let shape = RoundedRectangle(cornerRadius: 16)
                    let face = shape.fill((kind == .primary ? Color(hex: 0xE3E3E3) : (kind == .danger ? Color(hex: 0x601410) : T.high)).opacity(a))
                    if raised && enabled { face.depth(shape) } else { face }
                }
        }
        .disabled(!enabled)
        .padding(.top, 12)
    }
}

/** "Are you sure?" as a small sheet. */
struct ConfirmSheet: View {
    let title: String
    let text: String
    let action: String
    var danger = true
    /** An SF Symbol drawn large above the title, in soft rings (e.g. "power" for turning the TV off). */
    var symbol: String? = nil
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            if let symbol {
                let tint = danger ? Color(hex: 0xFF5A4F) : T.ink
                ZStack {
                    Circle().fill(tint.opacity(0.08)).frame(width: 112, height: 112)
                    Circle().fill(tint.opacity(0.16)).frame(width: 80, height: 80)
                    Image(systemName: symbol).font(.system(size: 32, weight: .semibold)).foregroundStyle(tint)
                }
                .padding(.top, 12).padding(.bottom, 18)
                .accessibilityHidden(true)
            }
            Text(title).font(.system(size: 19, weight: .semibold)).foregroundStyle(T.ink).multilineTextAlignment(.center)
            Text(text).font(.system(size: 14)).foregroundStyle(T.muted).multilineTextAlignment(.center).padding(.top, 8).padding(.bottom, 10)
            WideButton(title: action, kind: danger ? .danger : .primary) { onConfirm(); dismiss() }
            WideButton(title: "Cancel", kind: .secondary) { dismiss() }
        }
        .padding([.horizontal, .top], 24).padding(.top, 8)
        .fitSheet(center: true)
    }
}

/**
 * Messages and errors: a rounded card at the bottom centre of the screen. It hugs its text, up to three lines; an [action] (like Re-pair) sits on the right.
 */
struct ToastChip: View {
    let text: String?
    var action: ToastAction? = nil
    var accent: Color = T.ink
    /** The side it slides in from. */
    var edge: Edge = .bottom
    var body: some View {
        if let text {
            HStack(spacing: 12) {
                Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(T.ink)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(action == nil ? .center : .leading)
                if let action {
                    Button { action.run() } label: {
                        Text(action.label).font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                            .padding(.horizontal, 14).frame(height: 34)
                            .background(Capsule().fill(T.high))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 20).padding(.trailing, action == nil ? 20 : 10).padding(.vertical, action == nil ? 15 : 10)
            .frame(maxWidth: 360)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.container))
            .shadow(color: .black.opacity(Look.p.light ? 0.12 : 0.35), radius: 12, y: 4)
            .padding(.horizontal, 20)
            .transition(.opacity.combined(with: .move(edge: edge)))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/** Two page dots; tap one, or swipe across them. */
struct PageDots: View {
    @Binding var page: Int
    let count: Int
    let accent: Color
    var body: some View {
        HStack(spacing: 18) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(i == page ? accent : Color(hex: 0x7C7C82)).frame(width: i == page ? 18 : 6, height: 6)
                    .frame(width: 24, height: 30).contentShape(Rectangle())
                    .onTapGesture { withAnimation { page = i } }
                    .accessibilityLabel(i == 0 ? "Remote" : "Apps and channels")
                    .accessibilityAddTraits(i == page ? [.isSelected, .isButton] : .isButton)
            }
        }
        .gesture(DragGesture(minimumDistance: 12).onEnded { v in
            withAnimation { page = max(0, min(count - 1, page + (v.translation.width < 0 ? 1 : -1))) }
        })
    }
}
