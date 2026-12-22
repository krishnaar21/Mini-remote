import SwiftUI

/**
 * Sheets that suit the way the iPhone is held. Upright they are the system's own sheets, unchanged.
 * On its side (short height) the same content sits in a panel over a see-through cover, so half the
 * remote stays in view (a system sheet there fills the screen and hides it). It slides in from the
 * side of the hand that works the dial: the right, or the left for Left hand (Settings › Landscape layout). Turning the iPhone swaps one for the other, except while something is being typed
 * or paired (see holdsPanel): that one stays as it is until it's closed, so nothing is lost.
 */
final class PanelState: ObservableObject {
    @Published var open = false
    /** The side it opened from: kept until it's closed, even when the hand is changed meanwhile. */
    var left = false
    /** How many open pages would lose something if they were closed and opened again. */
    static var holds = 0
}

private struct InPanelKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /** This content was opened with the iPhone on its side, in the side panel (not a system sheet). */
    var inPanel: Bool { get { self[InPanelKey.self] } set { self[InPanelKey.self] = newValue } }
    /** How far the side panel's content is kept from each side of the panel, before its own margin. */
    var panelMargin: CGFloat { get { self[PanelMarginKey.self] } set { self[PanelMarginKey.self] = newValue } }
    /** Left hand is chosen: panels opened from now on come from the left. */
    var leftHand: Bool { get { self[LeftHandKey.self] } set { self[LeftHandKey.self] = newValue } }
    /** The panel this content is in came from the left. */
    var panelLeft: Bool { get { self[PanelLeftKey.self] } set { self[PanelLeftKey.self] = newValue } }
}
private struct LeftHandKey: EnvironmentKey { static let defaultValue = false }
private struct PanelLeftKey: EnvironmentKey { static let defaultValue = false }
private struct PanelMarginKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

/** Set by a sheet whose content needs the whole width on its side (Settings, Apps). */
struct PanelWideKey: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct PanelOn: Identifiable { let id = "on" }

enum Panel {
    /** The panel's width beside the dial, out to the screen's edge. */
    static func width(_ screen: CGFloat) -> CGFloat { min(470, max(370, screen * 0.485)) }
    /** The margin sheets have of their own. */
    static let own: CGFloat = 24
    /** Where a title bar starts: its close button ends 15 pt further into the strip than the panel's margin. */
    static func barInset(_ margin: CGFloat) -> CGFloat { max(0, margin - 15) }
    static let slideIn: Animation = .spring(response: 0.36, dampingFraction: 0.92)
    static let slideOut: Animation = .easeIn(duration: 0.2)
}

private struct PanelPresenter<Item: Identifiable, Body: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: () -> Void
    @ViewBuilder let sheet: (Item) -> Body
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.leftHand) private var leftHand
    /** What's on screen, as a sheet or in the side panel: follows [item], but the panel stays until it has slid out. */
    @State private var sheeted: Item?
    @State private var paneled: Item?
    @StateObject private var state = PanelState()

    private var side: Bool { vertical == .compact }

    private func still(_ change: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t, change)
    }

    private func sync() {
        if let item {
            if sheeted != nil { sheeted = item }
            else if paneled != nil {
                paneled = item
                withAnimation(Panel.slideIn) { state.open = true }
            } else if side {
                // The cover itself appears without its own slide (up from the foot); the panel
                // slides in from its side once it's there (see PanelFrame's onAppear). Animating
                // anything in this same update would bring the cover's slide back.
                state.left = leftHand
                still { paneled = item }
            } else { sheeted = item }
        } else {
            sheeted = nil
            guard paneled != nil else { return }
            withAnimation(Panel.slideOut) { state.open = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { if item == nil { still { paneled = nil } } }
        }
    }

    /** Turned with this open: close it and open it again the other way. */
    private func turned() {
        guard item != nil, PanelState.holds == 0, side ? sheeted != nil : paneled != nil else { return }
        still { sheeted = nil; paneled = nil }
        state.open = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sync() }
    }

    private func closed() { if item == nil { onDismiss() } }

    func body(content: Content) -> some View {
        content
            .onChange(of: item?.id, initial: true) { _, _ in sync() }
            .onChange(of: side) { _, _ in turned() }
            .sheet(item: Binding(get: { sheeted }, set: { if $0 == nil && sheeted != nil { sheeted = nil; item = nil } }), onDismiss: closed) { i in
                sheet(i)
            }
            .fullScreenCover(item: Binding(get: { paneled }, set: { if $0 == nil && paneled != nil { item = nil } }), onDismiss: closed) { i in
                sheet(i).modifier(PanelFrame(state: state) { item = nil }).environment(\.inPanel, true).environment(\.panelLeft, state.left)
            }
    }
}

/** Rounds the panel's inner corners and lets everything else reach the screen's edges; upright it cuts nothing. */
private struct PanelShape: Shape {
    let on: Bool
    let left: Bool
    let insets: EdgeInsets
    func path(in r: CGRect) -> Path {
        guard on else { return Path(r.insetBy(dx: -1000, dy: -1000)) }
        let out = (left ? insets.leading : insets.trailing) + 40
        let box = CGRect(x: r.minX - (left ? out : 0), y: r.minY - insets.top, width: r.width + out, height: r.height + insets.top + insets.bottom)
        let l: CGFloat = left ? 0 : 30, t: CGFloat = left ? 30 : 0
        return UnevenRoundedRectangle(topLeadingRadius: l, bottomLeadingRadius: l, bottomTrailingRadius: t, topTrailingRadius: t, style: .continuous).path(in: box)
    }
}

private struct PanelFrame: ViewModifier {
    @ObservedObject var state: PanelState
    let close: () -> Void
    @Environment(\.verticalSizeClass) private var vertical
    @State private var wide = false
    @State private var insets = EdgeInsets()
    @State private var screen = CGSize(width: 800, height: 400)
    @State private var drag: CGFloat = 0

    func body(content: Content) -> some View {
        // Turned upright while something is typed here: a card at the foot instead.
        let side = vertical == .compact
        let narrow = side && !wide
        let left = state.left
        let edge = left ? insets.leading : insets.trailing
        let w = Panel.width(screen.width + insets.leading + insets.trailing) - edge
        let away = (narrow ? w : screen.width + (left ? insets.trailing : insets.leading)) + edge + 24
        // The strip beside the camera is kept clear at the screen's edge (whichever side the camera is on),
        // and the same on the inner side, so everything is centred in the panel. The sheet's own margin counts towards it.
        let margin = narrow ? max(0, edge - Panel.own) : 0
        content
            .onPreferenceChange(PanelWideKey.self) { wide = $0 }
            .environment(\.panelMargin, margin)
            .padding(left ? .trailing : .leading, margin).padding(left ? .leading : .trailing, narrow ? margin - edge : 0)
            .frame(maxWidth: narrow ? w : .infinity, maxHeight: side ? .infinity : screen.height * 0.75)
            .background { T.sheet.ignoresSafeArea() }
            .clipShape(PanelShape(on: narrow, left: left, insets: insets))
            .overlay(alignment: left ? .trailing : .leading) { if narrow { handle } }
            .offset(x: side ? (state.open ? drag : away) * (left ? -1 : 1) : 0,
                    y: side || state.open ? 0 : screen.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side ? (left ? .leading : .trailing) : .bottom)
            .background {
                // Beside the panel: tap (or swipe towards the panel's edge) to close.
                if !wide || !side {
                    Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                        .onTapGesture(perform: close).gesture(pull)
                        .accessibilityLabel("Close").accessibilityAddTraits(.isButton).accessibilityAction(.default, close)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
            .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets = $0 }
            // Once the cover is up, in an update of its own, so only the panel moves.
            .onAppear { DispatchQueue.main.async { withAnimation(Panel.slideIn) { state.open = true } } }
            .accessibilityAction(.escape, close)
            .presentationBackground(.clear)
    }

    /** The grabber, on the panel's inner edge: drag it out to close. */
    private var handle: some View {
        Capsule().fill(T.sub.opacity(0.55)).frame(width: 4, height: 30).padding(state.left ? .trailing : .leading, 7)
            .frame(width: 22, alignment: state.left ? .trailing : .leading).frame(maxHeight: .infinity)
            .contentShape(Rectangle()).gesture(pull).accessibilityHidden(true)
    }

    private var pull: some Gesture {
        let out: CGFloat = state.left ? -1 : 1
        return DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { drag = max(0, $0.translation.width * out) }
            .onEnded { v in
                if v.translation.width * out > 90 || v.predictedEndTranslation.width * out > 220 { close() }
                withAnimation(Panel.slideIn) { drag = 0 }
            }
    }
}

/**
 * For a sheet with a title bar. The system keeps its close button and pages clear of the camera
 * strip at the screen's edge only, so the bar starts further in on the inner side by the same amount, which
 * centres its title; pages add the rest of the margin themselves (see Page).
 */
private struct PanelBar: ViewModifier {
    @Environment(\.panelMargin) private var margin
    @Environment(\.panelLeft) private var left
    func body(content: Content) -> some View {
        content.padding(left ? .trailing : .leading, margin > 0 ? Panel.barInset(margin) - margin : 0).padding(left ? .leading : .trailing, -margin)
    }
}

extension View {
    func panelBar() -> some View { modifier(PanelBar()) }
    /** A sheet upright; a panel from the dial's side in landscape. */
    func panel<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: @escaping () -> Void = {}, @ViewBuilder content: @escaping (Item) -> C) -> some View {
        modifier(PanelPresenter(item: item, onDismiss: onDismiss, sheet: content))
    }
    func panel<C: View>(isPresented: Binding<Bool>, onDismiss: @escaping () -> Void = {}, @ViewBuilder content: @escaping () -> C) -> some View {
        modifier(PanelPresenter(item: Binding<PanelOn?>(get: { isPresented.wrappedValue ? PanelOn() : nil }, set: { if $0 == nil { isPresented.wrappedValue = false } }),
                                onDismiss: onDismiss, sheet: { _ in content() }))
    }
    /** Something here would be lost by closing and reopening (typed text, a pairing): don't swap it when the iPhone is turned. */
    func holdsPanel(_ on: Bool = true) -> some View { modifier(HoldsPanel(on: on)) }
    /** This sheet takes the whole width on its side. */
    func panelWide(_ on: Bool = true) -> some View { preference(key: PanelWideKey.self, value: on) }
    /** A sheet's height; in the side panel there's nothing to set (it's full height). */
    func panelDetent(_ d: PresentationDetent) -> some View { modifier(PanelDetent(detent: d)) }
}

private struct PanelDetent: ViewModifier {
    let detent: PresentationDetent
    @Environment(\.inPanel) private var inPanel
    func body(content: Content) -> some View {
        if inPanel { content } else { content.presentationDetents([detent]).presentationBackground(T.sheet) }
    }
}

private struct HoldsPanel: ViewModifier {
    let on: Bool
    @State private var held = false
    private func set(_ v: Bool) { if v != held { held = v; PanelState.holds += v ? 1 : -1 } }
    func body(content: Content) -> some View {
        content.onAppear { set(on) }.onChange(of: on) { _, v in set(v) }.onDisappear { set(false) }
    }
}
