import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum Route: Hashable { case device(String), local, scan, manual, pair(String), settings, privacy, policy, licenses, gestures, news }

/** The TV sheet: your TVs, adding and pairing a TV, and (behind the gear) Settings. */
struct DevicesSheet: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.inPanel) private var inPanel
    /** Pages to open straight away (screenshots). */
    var start: [Route] = []
    /** [start] was used: once only, as the list also appears again when Settings is closed. */
    @State private var started = false
    @State private var path: [Route] = []
    @State private var stack = 0
    /** How tall each page is (its title bar and content), so the sheet fits the page showing (and grows with it). */
    /** Kept across openings, so the sheet opens straight at its fitted height (no resize while it appears). */
    @State private var heights: [String: CGFloat] = DevicesSheet.known
    /** A page has a sheet open over it: the whole TV sheet (title bar too) blurs behind it. */
    @State private var covered = false
    private static var known: [String: CGFloat] = [:]
    /** The pages showing, so the sheet opens on the same one when the iPhone is turned. */
    static var resume: [Route] = []

    /**
     * Fits the page showing; Settings (and the pages under it) are long, so they get the full height.
     * A page not measured yet starts at a middling height: from full height the sheet could stay there.
     */
    private var detent: PresentationDetent {
        if path.contains(.settings) { return .large }
        guard let h = heights[path.last.map { "\($0)" } ?? "root"] else { return .height(420) }
        return .height(max(200, h))
    }

    /**
     * Settings opens straight at full height, with no slide: pushed with the usual slide while the
     * sheet was still small, it was laid out in the small sheet and only its first rows showed
     * until the sheet caught up; growing the sheet first showed the TV list stretched for a moment.
     */
    private func openSettings() {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { path.append(.settings) }
    }

    /**
     * Back from Settings in the side panel, with no slide either: Settings fills the screen there and the
     * TV list doesn't, so during the system's slide (or swipe) the list showed as wide as the screen.
     * The stack starts afresh: a page taken off it without a slide left it ignoring taps the next time Settings opened.
     */
    private func closeSettings() {
        guard path.last == .settings else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { path = []; stack += 1 }
    }

    var body: some View {
        NavigationStack(path: $path) {
            DevicesList(vm: vm, accent: accent, path: $path)
                .environment(\.pageKey, "root")
                .onAppear {
                    guard !started else { return }
                    started = true
                    if !start.isEmpty { path = start }
                }
                .navigationTitle("Choose a TV").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) { Button(action: openSettings) { Image(systemName: "gearshape") }.accessibilityLabel("Settings") }
                    ToolbarItem(placement: .navigationBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close") }
                }
                .navigationDestination(for: Route.self) { r in
                    Group {
                        switch r {
                        case .device(let id): DeviceDetail(vm: vm, accent: accent, id: id, path: $path)
                        case .local: LocalPage(vm: vm, path: $path)
                        case .scan: ScanPage(vm: vm, accent: accent, path: $path)
                        case .manual: ManualPage(vm: vm, path: $path)
                        case .pair(let id): PairPage(vm: vm, accent: accent, id: id)
                        case .settings: SettingsPage(vm: vm, accent: accent, path: $path).modifier(PlainBack(on: inPanel, back: closeSettings))
                        case .privacy: PrivacyPage(vm: vm, path: $path)
                        case .policy: PolicyPage()
                        case .licenses: LicensesPage()
                        case .news: NewsPage()
                        case .gestures: GesturesPage(accent: accent, trackpad: Unlocks.shared.level >= Level.control("trackpad"))
                        }
                    }
                    .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close") } }
                    .environment(\.pageKey, "\(r)")
                }
        }
        .id(stack)
        .environment(\.pageHeight) { key, h in
            // On its side the panel is full height: keep the heights measured upright.
            guard vertical != .compact, abs((heights[key] ?? -1) - h) > 0.5 else { return }
            heights[key] = h; DevicesSheet.known[key] = h
        }
        .onChange(of: path) { _, p in DevicesSheet.resume = p }
        .environment(\.coverSheet) { covered = $0 }
        .sheetBackdrop(covered)
        .tint(T.ink)
        .panelBar()
        .background(T.sheet)
        .panelDetent(detent)
        .panelWide(path.contains(.settings))
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: detent)
        .grabber()
    }
}

/** Its own back button and swipe in place of the system's, which slide the page under it into view. */
private struct PlainBack: ViewModifier {
    let on: Bool
    let back: () -> Void
    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(on)
            .toolbar {
                if on { ToolbarItem(placement: .navigationBarLeading) { Button(action: back) { Image(systemName: "chevron.left") }.accessibilityLabel("Back") } }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
                if v.translation.width > 100, abs(v.translation.height) < v.translation.width / 2 { back() }
            }, including: on ? .all : .subviews)
    }
}

private struct PageKey: EnvironmentKey { static let defaultValue = "" }
private struct PageHeight: EnvironmentKey { static let defaultValue: (String, CGFloat) -> Void = { _, _ in } }
private struct CoverSheet: EnvironmentKey { static let defaultValue: (Bool) -> Void = { _ in } }
extension EnvironmentValues {
    /** Which page of the TV sheet this is (its route). */
    fileprivate var pageKey: String { get { self[PageKey.self] } set { self[PageKey.self] = newValue } }
    /** Reports a page's content height to the TV sheet. */
    fileprivate var pageHeight: (String, CGFloat) -> Void { get { self[PageHeight.self] } set { self[PageHeight.self] = newValue } }
    /** Tells the TV sheet a page has a sheet open over it, so it blurs as a whole (title bar too). */
    fileprivate var coverSheet: (Bool) -> Void { get { self[CoverSheet.self] } set { self[CoverSheet.self] = newValue } }
}

/**
 * A page of the TV sheet: comfortable margins, an opaque background (so the page sliding in
 * covers the one under it), and its height reported so the sheet fits it.
 */
private struct Page<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.pageKey) private var key
    @Environment(\.pageHeight) private var report
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.panelMargin) private var margin
    @Environment(\.panelLeft) private var left
    @State private var h: CGFloat = 0
    /** The title bar's real height (with the grabber), so the sheet is no taller than it needs. About right until it's measured. */
    @State private var bar: CGFloat = 64
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content() }
                // In the side panel the strip beside the camera is the outer margin: the inner side gets the same.
                .padding(left ? .trailing : .leading, margin > 0 ? margin + Panel.own - Panel.barInset(margin) : 24)
                .padding(left ? .leading : .trailing, margin > 0 ? 0 : 24)
                .padding(.top, 12).sheetFoot()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h = $0 }
                // On its side, long text keeps a comfortable line length.
                .frame(maxWidth: vertical == .compact ? 640 : nil).frame(maxWidth: vertical == .compact ? .infinity : nil)
        }
        .footScroll()
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { if $0 > 0 { bar = $0 } }
        // While a sheet opens it's laid out a few times in a row (its first width, then with the status bar
        // counted in the title bar), and iOS can miss a height set straight after another. So only a size that stays is told.
        .task(id: h + bar) {
            guard h > 0, (try? await Task.sleep(for: .milliseconds(60))) != nil else { return }
            report(key, h + bar)
        }
        .scrollBounceBehavior(.basedOnSize)
        .focusEffectDisabled()
        .background(T.sheet.ignoresSafeArea())
    }
}

private struct Illustration: View {
    let accent: Color
    var body: some View {
        ZStack {
            Circle().fill(accent.opacity(0.07)).frame(width: 150, height: 150)
            Circle().fill(accent.opacity(0.12)).frame(width: 112, height: 112)
            VStack(spacing: 2) {
                Image(systemName: "wifi").font(.system(size: 22, weight: .semibold)).foregroundStyle(T.ink)
                Image(systemName: "tv").font(.system(size: 40)).foregroundStyle(T.ink)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 18)
    }
}

private struct DevicesList: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    @Binding var path: [Route]
    var body: some View {
        Page {
            if vm.devices.isEmpty && vm.found.isEmpty && !vm.scanning {
                Illustration(accent: accent)
                Text("No TVs yet").font(.system(size: 18, weight: .semibold)).foregroundStyle(T.ink).frame(maxWidth: .infinity)
                Text("Add your TV to start. Your phone and TV need to be on the same Wi-Fi.").font(.system(size: 13))
                    .foregroundStyle(T.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 10)
            }
            // Like the Google TV app: tap a TV to connect to it. The chevron opens its details.
            ForEach(vm.devices) { d in
                let on = vm.activeId == d.id && vm.link == .ready
                Button {
                    if on { path.append(.device(d.id)) } else { vm.select(d); path.append(.pair(d.id)) }
                } label: { DeviceRow(vm: vm, d: d) }
                .buttonStyle(Pressable())
                .overlay(alignment: .trailing) {
                    Button { path.append(.device(d.id)) } label: { Color.clear.frame(width: 64).frame(maxHeight: .infinity).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("\(d.name) details")
                }
                .padding(.bottom, 12)
            }
            // TVs on this Wi-Fi that aren't saved yet show up by themselves: one tap adds and connects.
            if vm.scanning && vm.found.isEmpty && vm.localSeen {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(T.sub)
                    Text("Looking for TVs on your Wi-Fi…").font(.system(size: 13)).foregroundStyle(T.sub)
                }
                .padding(.horizontal, 4).padding(.bottom, 14)
            }
            ForEach(vm.found) { d in
                Button { let id = vm.addAndSelect(d); path.append(.pair(id)) } label: { FoundRow(d: d) }
                    .buttonStyle(Pressable()).padding(.bottom, 12)
            }
            // With no TVs yet, adding one is the main thing to do: keep the strong button there.
            if vm.devices.isEmpty && vm.found.isEmpty { WideButton(title: "Add a TV") { path.append(vm.localSeen ? .scan : .local) } }
            else { AddTvButton { path.append(vm.localSeen ? .scan : .local) } }
        }
        // With no TV saved yet, TVs on this Wi-Fi show up by themselves. With one saved, the list
        // just opens: looking for TVs is Add a TV's job.
        .onAppear { if vm.localSeen && vm.devices.isEmpty { vm.scan() } }
    }
}

/** A TV found on the Wi-Fi that isn't saved yet: same card as a saved TV, with a plus. */
private struct FoundRow: View {
    let d: Device
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "tv").font(.system(size: 19, weight: .medium)).foregroundStyle(T.ink)
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(T.high))
            VStack(alignment: .leading, spacing: 3) {
                Text(d.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(T.ink).lineLimit(1)
                Text("On your Wi-Fi · \(d.brand.label)").font(.system(size: 13)).foregroundStyle(T.sub).lineLimit(1)
                Text(d.host).font(.system(size: 12, design: .monospaced)).foregroundStyle(T.sub.opacity(0.75))
            }
            Spacer(minLength: 8)
            Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(T.sub)
        }
        .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 76)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.container))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Adds this TV and connects")
    }
}

private struct DeviceRow: View {
    @ObservedObject var vm: RemoteModel
    let d: Device
    var body: some View {
        let active = vm.activeId == d.id
        let status: (String, Color)? = !active ? nil : (vm.link == .ready ? ("Connected", T.ok) : (vm.link == .connecting ? ("Connecting…", T.warn) : ("Not connected", Color(hex: 0x8A8A8E))))
        let on = status?.0 == "Connected"
        HStack(spacing: 14) {
            // The TV on its tile, with the connection as a dot on the corner.
            ZStack(alignment: .topTrailing) {
                Image(systemName: "tv").font(.system(size: 19, weight: .medium)).foregroundStyle(T.ink)
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(on ? T.ok.opacity(0.16) : T.high))
                if let st = status {
                    Circle().fill(st.1).frame(width: 10, height: 10).padding(2.5).background(Circle().fill(T.container)).offset(x: 4, y: -4)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(d.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(T.ink).lineLimit(1)
                HStack(spacing: 0) {
                    if let st = status { Text(st.0).foregroundStyle(st.1 == T.ok ? T.ok : T.sub); Text(" · ").foregroundStyle(T.sub) }
                    Text(d.brand.label).foregroundStyle(T.sub)
                }
                .font(.system(size: 13)).lineLimit(1)
                Text(d.host).font(.system(size: 12, design: .monospaced)).foregroundStyle(T.sub.opacity(0.75))
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(T.sub)
        }
        .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 76)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.container))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(on ? T.ok.opacity(0.45) : .clear, lineWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/** Add a TV: a quiet row with a plus, below the TVs (not a heavy solid bar). */
private struct AddTvButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 16, weight: .semibold))
                Text("Add a TV").font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(T.ink)
            .frame(maxWidth: .infinity).frame(height: 56)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.high))
        }
        .buttonStyle(Pressable())
        .padding(.top, 4)
    }
}

private struct DeviceDetail: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    let id: String
    @Binding var path: [Route]
    @State private var name = ""
    @State private var arm = false
    var body: some View {
        if let d = vm.devices.first(where: { $0.id == id }) {
            let on = vm.activeId == d.id && vm.link == .ready
            Page {
                Card {
                    row("Brand", d.brand.label); RowDivider(); row("Address", d.host); RowDivider()
                    row("Status", on ? "Connected" : (vm.activeId == d.id && vm.link == .connecting ? "Connecting…" : "Not connected"))
                }
                .padding(.top, 8)
                Text("Name").font(.system(size: 13)).foregroundStyle(T.muted).padding(.top, 18).padding(.bottom, 8)
                TextField("Name", text: $name).padding(.horizontal, 12).frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 12).fill(T.high)).foregroundStyle(T.ink)
                if on { WideButton(title: "Disconnect") { vm.disconnect() } } else { WideButton(title: "Connect") { vm.select(d); path.append(.pair(d.id)) } }
                WideButton(title: "Save name", kind: .secondary, enabled: !name.trimmingCharacters(in: .whitespaces).isEmpty && name != d.name) { vm.rename(d.id, name); vm.say("Saved") }
                // Dish TV: Home keeps only a DTH remote's keys while the TV shows the box.
                Text("Set-top box").font(.system(size: 13)).foregroundStyle(T.muted).padding(.top, 18).padding(.bottom, 8)
                SCard {
                    SToggle(symbol: "tv", title: "Dish TV", sub: d.isDishHub ? "Channel keys while live TV is on" : "Channel keys while the TV shows the box",
                            accent: accent, on: Binding(get: { d.hasBox }, set: { vm.setBox(d.id, $0) }))
                }
                if d.hasBox {
                    Text(d.isDishHub ? "Keys go straight to your Dish SMRT Hub over Wi-Fi."
                         : "Keys go to the box through the TV's HDMI (CEC). If the TV's own remote can't change Dish channels, turn on HDMI-CEC in the TV's settings (Anynet+, SimpLink, Bravia Sync). Some Dish HD boxes don't support it.")
                        .font(.system(size: 13)).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }
                WideButton(title: arm ? "Tap again to forget this TV" : "Forget this TV", kind: .danger) {
                    if !arm { arm = true; vm.feel.fire(.heavy) } else { vm.remove(d); path.removeAll() }
                }
            }
            .navigationTitle(d.name).navigationBarTitleDisplayMode(.inline)
            .onAppear { name = d.name }
        }
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(T.muted); Spacer(); Text(v).foregroundStyle(T.ink) }.font(.system(size: 14)).padding(.vertical, 14)
    }
}

private struct LocalPage: View {
    @ObservedObject var vm: RemoteModel
    @Binding var path: [Route]
    var body: some View {
        Page {
            Illustration(accent: Color(hex: 0x6FB1FF))
            Text("Remote will look for TVs on your Wi-Fi. It only talks to devices on your own network, and it needs no account.")
                .font(.system(size: 14.5)).foregroundStyle(T.lead).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            WideButton(title: "Continue") { vm.markLocalSeen(); path.removeLast(); path.append(.scan) }
        }
        .navigationTitle("Local network access").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ScanPage: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    @Binding var path: [Route]
    var body: some View {
        Page {
            if vm.scanning {
                ProgressView().controlSize(.large).tint(accent).frame(maxWidth: .infinity).padding(.vertical, 30)
                Text("Looking for TVs on your Wi-Fi…").foregroundStyle(T.muted).frame(maxWidth: .infinity)
            } else {
                Text(vm.found.isEmpty ? "No new TVs found. Check that your phone and TV are on the same Wi-Fi, or enter the TV's address." : "Found \(vm.found.count) on your network.")
                    .font(.system(size: 15)).foregroundStyle(T.lead).padding(.bottom, 16)
                ForEach(vm.found) { d in
                    Button { let id = vm.addAndSelect(d); path.append(.pair(id)) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(d.name).font(.system(size: 15)).foregroundStyle(T.ink)
                                Text(d.host).font(.system(size: 13)).foregroundStyle(T.muted)
                            }
                            Spacer()
                            Text(d.brand.label).font(.system(size: 12)).foregroundStyle(T.sub)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(T.high))
                        }
                        .padding(16).background(RoundedRectangle(cornerRadius: 16).fill(T.container))
                    }
                    .padding(.bottom, 12)
                }
                WideButton(title: "Enter an IP address", kind: .secondary) { path.append(.manual) }
                if vm.found.isEmpty { WideButton(title: "Scan again", kind: .secondary) { vm.scan() } }
            }
        }
        .navigationTitle("Add a TV").navigationBarTitleDisplayMode(.inline)
        .onAppear { vm.scan() }
    }
}

private struct ManualPage: View {
    @ObservedObject var vm: RemoteModel
    @Binding var path: [Route]
    @State private var ip = ""
    /// nil = work out the brand from what answers at the address (the usual case).
    @State private var brand: Brand?
    @State private var err: String?
    var body: some View {
        Page {
            Text("IP address").font(.system(size: 13)).foregroundStyle(T.muted).padding(.bottom, 8)
            TextField("192.168.1.20", text: $ip).keyboardType(.decimalPad).padding(.horizontal, 12).frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.high)).foregroundStyle(T.ink)
                .onChange(of: ip) { _, _ in err = nil }
            Text("Brand").font(.system(size: 13)).foregroundStyle(T.muted).padding(.top, 18).padding(.bottom, 8)
            Picker("Brand", selection: $brand) {
                Text("Detect automatically").tag(Brand?.none)
                ForEach(Brand.allCases) { Text($0.label).tag(Brand?.some($0)) }
            }.pickerStyle(.menu).disabled(vm.checkingManual)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.high))
            Text(err ?? " ").font(.system(size: 13)).foregroundStyle(T.errorInk).padding(.top, 8)
            WideButton(title: vm.checkingManual ? "Checking \(HostValidator.normalize(ip) ?? ip)…" : "Continue") {
                guard !vm.checkingManual else { return }
                Task {
                    let (e, d) = await vm.addManual(ip, brand)
                    if let e { err = e; vm.feel.fire(.error) } else if let d { path.append(.pair(d.id)) }
                }
            }
            .disabled(vm.checkingManual || ip.isEmpty)
            Text("Find it on the TV under Settings › Network, in the Wi-Fi or connection details. The TV must be on.")
                .font(.system(size: 13)).foregroundStyle(T.muted).padding(.top, 18)
        }
        .holdsPanel(!ip.isEmpty)
        .navigationTitle("Enter an address").navigationBarTitleDisplayMode(.inline)
    }
}

/** Connecting, the pairing code, connected or not; closes itself once the TV is ready. */
private struct PairPage: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    let id: String
    @State private var code = ""
    @State private var left = 30
    @Environment(\.dismiss) private var dismissPage

    var body: some View {
        if let d = vm.devices.first(where: { $0.id == id }) {
            let active = vm.activeId == d.id
            Page {
                VStack(alignment: .leading, spacing: 0) {
                if let p = vm.pairPrompt {
                    Text("\(p.tvName) is showing a 6-character code. Type it here.").foregroundStyle(T.lead).padding(.bottom, 16)
                    TextField("A1B2C3", text: $code).font(.system(size: 26, design: .monospaced)).multilineTextAlignment(.center)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .onChange(of: code) { _, v in code = String(v.uppercased().filter { $0.isHexDigit }.prefix(6)) }
                        .padding(.horizontal, 12).frame(height: 60).background(RoundedRectangle(cornerRadius: 12).fill(T.high)).foregroundStyle(T.ink)
                    Text(p.error ?? " ").font(.system(size: 13)).foregroundStyle(T.errorInk).padding(.top, 10)
                    WideButton(title: "Pair", enabled: code.count == 6) { vm.answerCode(code); code = "" }
                } else if active && vm.link == .ready {
                    Illustration(accent: T.ok)
                    Text("\(d.name) is ready.").foregroundStyle(T.lead).frame(maxWidth: .infinity)
                } else if active && vm.link == .error {
                    Illustration(accent: Color(hex: 0xFF8A8A))
                    Text(vm.lastError ?? "The TV didn't answer.").foregroundStyle(T.lead).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                    WideButton(title: "Try again") { vm.connect(d) }
                } else if active && vm.link == .connecting {
                    // In the middle of the shared height, not at the top with a gap under it.
                    ProgressView().controlSize(.large).tint(accent).frame(maxWidth: .infinity).padding(.top, 84).padding(.bottom, 30)
                    Text(vm.connectNote ?? (d.brand == .SAMSUNG || d.brand == .LG ? (d.token == nil ? "Choose Allow on the TV when it asks. Waiting… \(left)s" : "Connecting to \(d.name)…")
                         : (d.brand == .ANDROID_TV && d.pin == nil ? "Connecting to \(d.name). It will show a 6-character code." : "Connecting to \(d.name)…")))
                        .foregroundStyle(T.lead).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        .animation(nil, value: vm.connectNote)
                        .task { while left > 0 { try? await Task.sleep(nanoseconds: 1_000_000_000); left -= 1 } }
                } else {
                    Illustration(accent: Color(hex: 0xB69CFF))
                    WideButton(title: "Connect") { vm.select(d) }
                }
                }
                // Every state (connecting, code, error) gets the same height, so the sheet doesn't jump between them.
                .frame(maxWidth: .infinity, minHeight: 290, alignment: .top)
            }
            .navigationTitle(vm.pairPrompt != nil ? "Enter the code" : (active && vm.link == .ready ? "Connected" : "Connect \(shortName(d.name, d.brand.label))"))
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { if vm.pairPrompt != nil { vm.answerCode(nil) } }
            .holdsPanel(vm.pairPrompt != nil || vm.link == .connecting)
        }
    }
}

/** A settings icon on its own rounded square (one calm colour for all). */
struct IconTile: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(T.ink)
            .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(T.highest))
    }
}

/**
 * Settings in the iPhone's own style: a profile row, then grouped rows with an icon, what's set
 * on the right and a chevron. Rows with more to them open a sheet; switches flip in place.
 */
private struct SettingsPage: View {
    @ObservedObject var vm: RemoteModel
    @ObservedObject private var trace = Trace.shared
    @ObservedObject private var shop = Unlocks.shared
    let accent: Color
    @Binding var path: [Route]
    @State private var open: String?
    @Environment(\.verticalSizeClass) private var vertical

    private func set(_ change: (inout Settings) -> Void) { var s = vm.settings; change(&s); vm.update(s) }
    private func b(_ get: @escaping (Settings) -> Bool, _ put: @escaping (inout Settings, Bool) -> Void) -> Binding<Bool> {
        Binding(get: { get(vm.settings) }, set: { v in set { put(&$0, v) } })
    }

    private func row(_ sym: String, _ title: String, _ value: String? = nil, _ action: @escaping () -> Void) -> some View {
        SRow(symbol: sym, title: title, value: value, action: action)
    }

    /** Two cards side by side, with their headings. */
    private func pair(@ViewBuilder _ left: () -> some View, @ViewBuilder _ right: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(spacing: 18, content: left)
            VStack(spacing: 18, content: right)
        }
    }

    var body: some View {
        let s = vm.settings
        let apps = vm.shortcuts.filter(\.pinned).count
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let feel = [s.haptics ? "Haptics" : nil, s.sound ? "Sound" : nil].compactMap { $0 }.joined(separator: ", ")
        // Upright: one long list. On its side: cards with the same number of rows sit side by side.
        let side = vertical == .compact
        let remote = SCard {
            row(s.controlStyle == "dial" ? "circle.circle" : (s.controlStyle == "touch" ? "hand.tap" : "hand.draw"), "Control", s.controlStyle == "touch" ? "Touch" : (s.controlStyle == "trackpad" ? "Trackpad" : "Dial")) { open = "control" }
            SLine()
            row("square.grid.2x2", "Quick access", s.appsIn == "more" ? "More sheet" : "Home page") { open = "apps" }
            SLine()
            row("hand.tap", "Gestures") { path.append(.gestures) }
            if Later.landscape {
                SLine()
                row("rectangle.landscape.rotate", "Landscape layout", s.hand == "left" ? "Left hand" : "Right hand") { open = "hand" }
            }
        }
        let tv = SCard {
            if Later.tvControls { row("tv", "TV controls", "\([s.autoKeyboard, s.autoClose].filter { $0 }.count) of 2 on") { open = "tv" } }
            if Later.tvControls && Later.touchSound { SLine() }
            if Later.touchSound { row("speaker.wave.2", "Touch & sound", feel.isEmpty ? "Off" : feel) { open = "feel" } }
        }
        let showTV = Later.tvControls || Later.touchSound
        let look = SCard {
            row("paintpalette", "Appearance", "\(Palettes.of(s.theme).label) · \(ACCENTS.first { $0.1.caseInsensitiveCompare(s.accentHex) == .orderedSame }?.0 ?? "Custom")") { open = "look" }
            SLine()
            SToggle(symbol: "sun.max", title: "Keep screen on", sub: "While the remote is open", accent: accent, on: b({ $0.keepAwake }, { $0.keepAwake = $1 }))
        }
        let backup = row("externaldrive", "Backup & restore", shop.level < Level.backup ? "Locked" : nil) { open = "backup" }
        let privacy = row("hand.raised", "Privacy & data") { path.append(.privacy) }
        let help = row("questionmark.bubble", "Help & feedback") { open = "support" }
        let log = row("doc.text.magnifyingglass", "Troubleshooting log", trace.recording ? "Recording" : "Off") { open = "log" }
        let news = row("sparkles", "What's new") { path.append(.news) }
        // On its own at the top: what can be unlocked, then the version they have.
        let unlock = SCard {
            SRow(symbol: shop.level == .free ? "lock" : "checkmark", title: shop.level == .free ? "Unlock more" : "Mini Remote \(shop.level.title)",
                 sub: shop.level == .free ? "Trackpad, themes, backup and more" : shop.level == .five ? "Everything is unlocked" : "Your version, and how to upgrade") { open = "tip" }
        }
        let about = row("info.circle", "About", version) { open = "about" }
        ScrollView {
            VStack(spacing: 18) {
                unlock
                if side {
                    pair { SHead(text: "Remote"); remote } _: { SHead(text: "Data & help"); SCard { backup; SLine(); privacy; SLine(); help; SLine(); log } }
                    if showTV { pair { SHead(text: "TV"); tv } _: { SHead(text: "Look"); look } } else { SHead(text: "Look"); look }
                    SHead(text: "Mini Remote")
                    SCard { news; SLine(); about }
                } else {
                    SHead(text: "Remote"); remote
                    if showTV { SHead(text: "TV"); tv }
                    SHead(text: "Look"); look
                    SHead(text: "Data & help")
                    SCard { backup; SLine(); privacy; SLine(); help; SLine(); log }
                    SHead(text: "Mini Remote")
                    SCard { news; SLine(); about }
                }
                Label("No account · Nothing leaves your Wi-Fi", systemImage: "lock.shield")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(T.sub).padding(.top, 18)
            }
            .padding(.horizontal, 20).padding(.top, side ? 0 : 8).sheetFoot()
        }
        .footScroll()
        .background(T.sheet.ignoresSafeArea())
        .focusEffectDisabled()
        .coversSheet(open != nil)
        #if DEBUG
        .task { if let o = Shot.openSetting { Shot.openSetting = nil; try? await Task.sleep(nanoseconds: 700_000_000); open = o } }
        #endif
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .panel(item: Binding(get: { open.map { Opened(id: $0) } }, set: { open = $0?.id })) { o in
            SettingsSheets(vm: vm, accent: accent, which: o.id, openLicenses: { open = nil; path.append(.licenses) })
        }
    }
    private struct Opened: Identifiable { let id: String }
}

func initialsOf(_ name: String) -> String {
    let parts = name.split(separator: " ").prefix(2)
    let s = parts.compactMap { $0.first }.map(String.init).joined().uppercased()
    return s.isEmpty ? "?" : s
}

/** The sheets behind the settings rows: each a short list with its title on the left. */
private struct SettingsSheets: View {
    @ObservedObject var vm: RemoteModel
    @ObservedObject private var trace = Trace.shared
    let accent: Color
    let which: String
    let openLicenses: () -> Void
    @ObservedObject private var shop = Unlocks.shared
    /** A locked choice was tapped: what it takes, its name, and the choice, made once it's paid for. */
    @State private var locked: (level: Level, name: String, pick: () -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var exporting = false
    @State private var importing = false

    private func set(_ change: (inout Settings) -> Void) { var s = vm.settings; change(&s); vm.update(s) }
    @Environment(\.openURL) private var openURL

    /** An email to SUPPORT_EMAIL, with a few details filled in. */
    private func contact(_ kind: String) {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let details = "\n\n---\nMini Remote \(v) · iOS \(UIDevice.current.systemVersion) · \(UIDevice.current.model)" + (vm.active.map { " · TV: \($0.brand.label)" } ?? "")
        let body = (kind == "Bug report" ? "What happened:\n\nWhat you expected:\n\nSteps to see it again:\n" : kind == "Feature request" ? "What you'd like:\n\nWhy it would help:\n" : "") + details
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        let link = "mailto:\(SUPPORT_EMAIL)?subject=\(enc("Mini Remote: " + kind))&body=\(enc(body))"
        if let u = URL(string: link) { openURL(u) }
    }

    private func choice(_ sym: String, _ title: String, _ sub: String, _ sel: Bool, _ level: Level = .free, _ pick: @escaping () -> Void) -> some View {
        let lock = shop.level < level
        return SRow(symbol: sym, title: title, sub: sub, tile: sel ? accent : nil, trailing: lock ? "lock.fill" : sel ? "checkmark" : nil, trailingTint: lock ? T.sub : accent) { unlocked(level, title, pick) }
            .accessibilityHint(lock ? "Locked. Shows how to unlock it" : "")
    }

    /** Does it when it's paid for; else shows what unlocks it, in this same sheet. */
    private func unlocked(_ level: Level, _ name: String, _ pick: @escaping () -> Void) {
        if shop.level >= level { pick() } else { locked = (level, name, pick) }
    }

    private func label(_ t: String) -> some View {
        Text(t.uppercased()).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(T.sub)
            .padding(.leading, 6).padding(.top, 8)
    }
    private func note(_ t: String) -> some View {
        Text(t).font(.system(size: 13)).foregroundStyle(T.sub).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
    }
    private func field(_ placeholder: String, _ text: Binding<String>) -> some View {
        TextField(placeholder, text: text).font(.system(size: 16)).foregroundStyle(T.ink)
            .padding(.horizontal, 16).frame(height: 54)
    }
    private func bind(_ get: @escaping (Settings) -> Bool, _ put: @escaping (inout Settings, Bool) -> Void) -> Binding<Bool> {
        Binding(get: { get(vm.settings) }, set: { v in set { put(&$0, v) } })
    }

    var body: some View {
        let s = vm.settings
        VStack(alignment: .leading, spacing: 12) {
            if let l = locked {
                Button { locked = nil } label: { Label("Back", systemImage: "chevron.left").font(.system(size: 15, weight: .medium)).foregroundStyle(T.ink).frame(height: 44).contentShape(Rectangle()) }
                    .buttonStyle(Pressable()).padding(.top, 20).padding(.bottom, -28)
                SupportSheet(accent: accent, need: l.level, what: l.name)
            } else {
            switch which {
            case "profile":
                SheetTitle(title: "Profile", sub: "Saved on this iPhone.").padding(.top, 28)
                SCard {
                    field("Your name", $name).textContentType(.name)
                    SLine(inset: 16)
                    field("Email (optional)", $email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                WideButton(title: "Save", enabled: email.isEmpty || (email.contains("@") && email.contains("."))) {
                    set { $0.profileName = String(name.trimmingCharacters(in: .whitespaces).prefix(30)); $0.profileEmail = email.trimmingCharacters(in: .whitespaces) }
                    vm.say("Profile saved"); dismiss()
                }
            case "control":
                SheetTitle(title: "Control", sub: "The middle of the remote.").padding(.top, 28)
                SCard {
                    choice("circle.circle", "Dial", "Arrows and OK; turn for volume", s.controlStyle == "dial") { set { $0.controlStyle = "dial" } }
                    SLine()
                    choice("hand.draw", "Trackpad", "Swipe to move, tap to select", s.controlStyle == "trackpad", Level.control("trackpad")) { set { $0.controlStyle = "trackpad" } }
                    SLine()
                    choice("hand.tap", "Touch", "Big swipe area, four keys", s.controlStyle == "touch", Level.control("touch")) { set { $0.controlStyle = "touch" } }
                }
            case "hand":
                SheetTitle(title: "Landscape layout", sub: "The hand you move and select with.").padding(.top, 28)
                SCard {
                    choice("rectangle.righthalf.inset.filled", "Right hand", "Dial right, keys left", s.hand != "left") { set { $0.hand = "right" } }
                    SLine()
                    choice("rectangle.lefthalf.inset.filled", "Left hand", "Dial left, keys right", s.hand == "left") { set { $0.hand = "left" } }
                }
            case "apps":
                SheetTitle(title: "Quick access", sub: "Where your apps sit.").padding(.top, 28)
                SCard {
                    choice("ellipsis", "More sheet", "At the top of More", s.appsIn == "more") { set { $0.appsIn = "more" } }
                    SLine()
                    choice("house", "Home page", "Swipe across the circles", s.appsIn != "more", Level.appsIn("home")) { set { $0.appsIn = "home" } }
                }
            case "tv":
                SheetTitle(title: "TV controls", sub: "How the phone works with the TV.").padding(.top, 28)
                SCard {
                    SToggle(symbol: "keyboard", title: "Auto keyboard", sub: "When the TV asks for text", accent: accent, on: bind({ $0.autoKeyboard }, { $0.autoKeyboard = $1 }))
                    SLine()
                    SToggle(symbol: "timer", title: "Close idle TV menus", sub: "After 10 s idle", accent: accent, on: bind({ $0.autoClose }, { $0.autoClose = $1 }))
                }
            case "feel":
                SheetTitle(title: "Touch & sound", sub: "Feel and sound of presses.").padding(.top, 28)
                SCard {
                    SToggle(symbol: "iphone.radiowaves.left.and.right", title: "Haptics", accent: accent, on: bind({ $0.haptics }, { $0.haptics = $1 }))
                    if s.haptics {
                        Picker("Strength", selection: Binding(get: { vm.settings.hapticStrength }, set: { v in set { $0.hapticStrength = v } })) {
                            ForEach(0..<HAPTIC_STRENGTHS.count, id: \.self) { i in Text(HAPTIC_STRENGTHS[i].1).tag(HAPTIC_STRENGTHS[i].0) }
                        }.pickerStyle(.segmented).padding(.horizontal, 16).padding(.bottom, 14)
                    }
                    SLine()
                    SToggle(symbol: "speaker.wave.2", title: "Sound", accent: accent, on: bind({ $0.sound }, { $0.sound = $1 }))
                    if s.sound {
                        Picker("Level", selection: Binding(get: { vm.settings.soundLevel }, set: { v in set { $0.soundLevel = v }; vm.feel.fire(.press) })) {
                            ForEach(0..<SOUND_LEVELS.count, id: \.self) { i in Text(SOUND_LEVELS[i].1).tag(SOUND_LEVELS[i].0) }
                        }.pickerStyle(.segmented).padding(.horizontal, 16).padding(.bottom, 14)
                    }
                }
                SCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text("Scrub step").font(.system(size: 16)).foregroundStyle(T.ink); Spacer(); Text("\(Int(s.scrubStep)) pt").foregroundStyle(accent) }
                        Text("Distance per step when you swipe. Shorter is faster.").font(.system(size: 13)).foregroundStyle(T.sub)
                        Slider(value: Binding(get: { vm.settings.scrubStep }, set: { v in set { $0.scrubStep = v.rounded() } }), in: 24...60, step: 2).tint(accent)
                    }
                    .padding(16)
                }
            case "look":
                SheetTitle(title: "Appearance", sub: "Theme, colour and depth.").padding(.top, 28)
                SCard {
                    SToggle(symbol: "square.3.layers.3d", title: "Depth", sub: "Raised keys with soft shadows", accent: accent, on: bind({ $0.depth }, { $0.depth = $1 }))
                }
                SHead(text: "Theme")
                HStack(spacing: 10) {
                    ForEach(Palettes.all, id: \.key) { p in
                        let sel = s.theme == p.key
                        let lock = shop.level < Level.theme(p.key)
                        Button { unlocked(Level.theme(p.key), "\(p.label) theme") { set { $0.theme = p.key } } } label: {
                            VStack(spacing: 8) {
                                VStack(spacing: 6) {
                                    Circle().fill(Color(hex: p.high)).frame(width: 30, height: 30).overlay(Circle().fill(Color(hex: p.highest)).frame(width: 12, height: 12))
                                    HStack(spacing: 4) { ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(hex: p.high)).frame(width: 8, height: 8) } }
                                    Capsule().fill(accent).frame(width: 20, height: 3)
                                }
                                .frame(maxWidth: .infinity).frame(height: 84)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(p.key == "auto"
                                    ? AnyShapeStyle(LinearGradient(stops: [.init(color: Color(hex: Palettes.light.screen), location: 0.5), .init(color: Color(hex: Palettes.dark.screen), location: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    : AnyShapeStyle(Color(hex: p.screen))))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(sel ? accent : Color(hex: p.line), lineWidth: sel ? 2 : 1))
                                .overlay(alignment: .topTrailing) { if lock { LockDot().padding(6) } }
                                Text(p.label).font(.system(size: 13, weight: sel ? .semibold : .regular)).foregroundStyle(sel ? T.ink : T.sub)
                            }
                        }
                        .buttonStyle(Pressable())
                        .accessibilityLabel("\(p.label) theme\(lock ? ", locked" : "")").accessibilityAddTraits(sel ? .isSelected : [])
                    }
                }
                SHead(text: "Accent colour")
                SCard {
                    HStack {
                        ForEach(0..<ACCENTS.count, id: \.self) { i in
                            let hex = ACCENTS[i].1
                            let lock = shop.level < Level.accent(hex)
                            let sel = s.accentHex.caseInsensitiveCompare(hex) == .orderedSame
                            Circle().fill(Color(hexString: hex)).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(T.ink, lineWidth: sel ? 2 : 0).padding(-5))
                                .overlay(alignment: .topTrailing) { if lock { LockDot().offset(x: 6, y: -6) } }
                                .frame(maxWidth: .infinity)
                                .onTapGesture { unlocked(Level.accent(hex), "\(ACCENTS[i].0) accent") { set { $0.accentHex = hex } } }
                                .accessibilityLabel(ACCENTS[i].0 + (lock ? ", locked" : "")).accessibilityAddTraits(sel ? [.isSelected, .isButton] : .isButton)
                        }
                    }
                    .padding(.vertical, 18).padding(.horizontal, 8)
                }
            case "support":
                SheetTitle(title: "Help & feedback", sub: "Straight to the developer.").padding(.top, 28)
                SCard {
                    SRow(symbol: "lightbulb", title: "Request a feature") { contact("Feature request") }
                    SLine()
                    SRow(symbol: "ladybug", title: "Report a bug") { contact("Bug report") }
                    SLine()
                    SRow(symbol: "questionmark.circle", title: "Ask a question") { contact("Question") }
                }
                SNote(text: "Your app version, iPhone and TV type are added so it's easier to help. Nothing else is sent.")
                SCard {
                    SRow(symbol: "hand.point.up.left", title: "Take the tour") { set { $0.toured = false }; dismiss() }
                    SLine()
                    SRow(symbol: "sparkles", title: "Show the welcome again") { set { $0.onboarded = false; $0.toured = false }; dismiss() }
                }
            case "log":
                SheetTitle(title: "Troubleshooting log", sub: "Records what the app does while you repeat a problem, so it can be found and fixed.").padding(.top, 28)
                SCard {
                    if !trace.recording {
                        SRow(symbol: "record.circle", title: "Start recording", sub: "Then do what went wrong", trailing: nil) { vm.startLog(); dismiss() }
                    } else {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let secs = max(0, Int(ctx.date.timeIntervalSince(trace.since)))
                            HStack(spacing: 10) {
                                RecDot()
                                Text("Recording · \(secs < 60 ? "\(secs) s" : "\(secs / 60) min") · \((trace.size + 1023) / 1024) KB")
                                    .font(.system(size: 15, weight: .medium)).foregroundStyle(T.ink)
                                Spacer()
                            }
                            .padding(.horizontal, 16).padding(.top, 16).accessibilityElement(children: .combine)
                        }
                        SRow(symbol: "square.and.arrow.up", title: "Stop and share", sub: "Opens the share sheet with the file", trailing: nil) {
                            dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { vm.stopLogAndShare() }
                        }
                        SLine()
                        SRow(symbol: "trash", title: "Stop and delete", trailing: nil) { vm.discardLog(); dismiss() }
                    }
                }
                SNote(text: "The file stays on this iPhone until you share it. It has the app and iOS versions, your TVs' brand, name and Wi-Fi address, the keys sent and any errors. Never what you type, pairing codes or passwords.")
            case "tip": SupportSheet(accent: accent)
            case "backup":
                SheetTitle(title: "Backup & restore", sub: "Everything in one file.").padding(.top, 28)
                SCard {
                    SRow(symbol: "square.and.arrow.up", title: "Back up", sub: "Save or share a file", trailing: shop.level < Level.backup ? "lock.fill" : "chevron.right") { unlocked(Level.backup, "Backup & restore") { exporting = true } }
                    SLine()
                    SRow(symbol: "square.and.arrow.down", title: "Restore", sub: "From a backup file", trailing: shop.level < Level.backup ? "lock.fill" : "chevron.right") { unlocked(Level.backup, "Backup & restore") { importing = true } }
                }
            default:
                SheetTitle(title: "Mini Remote", sub: "Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")").padding(.top, 28)
                SCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No account, no ads, no analytics or tracking.").font(.system(size: 16)).foregroundStyle(T.ink)
                        Text("Roku, Samsung, LG, webOS, Android TV, Google TV and the app names and logos shown are trademarks of their owners. Mini Remote is an independent app, not affiliated with, endorsed or sponsored by any of them. It talks to your TVs directly, on your own network.")
                            .font(.system(size: 13)).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    SLine(inset: 16)
                    SRow(symbol: "doc.text", title: "Open-source licences") { openLicenses() }
                }
            }
            }
        }
        .padding(.horizontal, 24)
        .tint(T.ink)
        .fitSheet()
        .holdsPanel(which == "backup")
        .onChange(of: shop.level) { _, now in
            guard let l = locked, now >= l.level else { return }
            locked = nil
            vm.feel.fire(.success)
            // Once the settings have caught up with the purchase, and Apple's own sheet has gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: l.pick)
        }
        .onAppear { name = vm.settings.profileName; email = vm.settings.profileEmail }
        .fileExporter(isPresented: $exporting, document: ProfileFile(data: vm.exportProfile()), contentType: .json,
                      defaultFilename: "Mini Remote\(vm.settings.profileName.isEmpty ? "" : " - " + vm.settings.profileName)") { r in
            if case .success = r { vm.say("Backup saved") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { r in
            guard case .success(let url) = r else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: url), d.count < 400_000 { vm.importProfile(d) } else { vm.say("Couldn't read that file") }
        }
    }
}

/** A small lock on a theme or colour that isn't paid for. */
private struct LockDot: View {
    var body: some View {
        Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            .frame(width: 18, height: 18).background(Circle().fill(Color.black.opacity(0.55))).accessibilityHidden(true)
    }
}

/** A backup as a document for the Files app. */
struct ProfileFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct PrivacyPage: View {
    @ObservedObject var vm: RemoteModel
    @Binding var path: [Route]
    @State private var ask: String?
    var body: some View {
        Page {
            Card {
                InfoBlock("Stored on this phone", "Your TVs' names and addresses and their pairing keys, in the Keychain (this device only, never synced or backed up), plus quick access, channels and settings."); RowDivider()
                InfoBlock("Network", "Controls only TVs on your home Wi-Fi; public addresses are refused. App logos come from the apps' own websites; only the website is asked for."); RowDivider()
                InfoBlock("Voice", "The mic listens only while Voice mode is on in Search. Speech becomes text on this iPhone where possible (otherwise through Apple's speech service); only the text goes to your TV. On Android / Google TV, the Assistant screen sends your voice to the TV, encrypted, while it listens; the TV's own assistant (Gemini or Google Assistant) answers. Mini Remote saves no audio."); RowDivider()
                InfoBlock("Permissions", "Local network (find and control TVs), microphone and speech recognition (voice search and talking to the TV, only while listening). No location, contacts or photos."); RowDivider()
                InfoBlock("Purchases", "Paid through Apple with your Apple Account. The app sees only what you've unlocked, never your name or how you paid.")
            }
            .padding(.top, 8)
            // App Store guideline 5.1.1: the policy must be easy to reach inside the app.
            WideButton(title: "Read the full privacy policy", kind: .secondary) { path.append(.policy) }
            WideButton(title: "Forget all TVs", kind: .secondary) { ask = "tvs" }
            WideButton(title: "Erase all data", kind: .danger) { ask = "all" }
        }
        .coversSheet(ask != nil)
        .navigationTitle("Privacy & data").navigationBarTitleDisplayMode(.inline)
        .panel(item: Binding(get: { ask.map { Ask(id: $0) } }, set: { ask = $0?.id })) { a in
            if a.id == "tvs" {
                ConfirmSheet(title: "Forget all TVs?", text: "Removes every TV and its pairing keys. You'll pair each TV again to use it.", action: "Forget all TVs") { vm.forgetAllTvs() }
            } else {
                ConfirmSheet(title: "Erase all data?", text: "Removes TVs, pairing keys, quick access, channels and settings.", action: "Erase everything") { vm.eraseAll() }
            }
        }
    }
    private struct Ask: Identifiable { let id: String }
}

private struct PolicyPage: View {
    var body: some View {
        Page { PolicyText() }
            .navigationTitle("Privacy policy").navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicensesPage: View {
    var body: some View {
        Page {
            Card {
                InfoBlock("Apple frameworks", "SwiftUI, UIKit, Network, Security, CryptoKit, StoreKit: part of iOS.")
            }
            .padding(.top, 8)
            Text("The iOS app uses no third-party code or fonts. App logos belong to their owners.").font(.system(size: 13)).foregroundStyle(T.muted).padding(.top, 10)
        }
        .navigationTitle("Open-source licences").navigationBarTitleDisplayMode(.inline)
    }
}

/** Where Help & feedback goes. */
let SUPPORT_EMAIL = "iamyourdev123@gmail.com"

private struct CoversSheet: ViewModifier {
    let on: Bool
    @Environment(\.coverSheet) private var cover
    func body(content: Content) -> some View {
        content
            .onChange(of: on, initial: true) { _, v in cover(v) }
            .onDisappear { if on { cover(false) } }
    }
}

private extension View {
    /** For a page inside the TV sheet: its own sheet blurs the whole TV sheet, not just the page under its title bar. */
    func coversSheet(_ on: Bool) -> some View { modifier(CoversSheet(on: on)) }
}

/** A red dot that breathes slowly while a troubleshooting log records. */
struct RecDot: View {
    @State private var dim = false
    var body: some View {
        Circle().fill(Color(red: 1, green: 0.27, blue: 0.23)).frame(width: 9, height: 9)
            .opacity(dim ? 0.35 : 1)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true } }
            .accessibilityHidden(true)
    }
}
