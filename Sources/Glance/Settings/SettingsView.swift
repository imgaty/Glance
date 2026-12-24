//
//  SettingsView.swift
//  Glance
//
//  Created by Gaty on 07/10/2026.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The sidebar of pages with its search field, and the page chosen, with back and forward.
struct SettingsView: View {
    /// The page shown in the sidebar.
    var onPage: (SettingsPane) -> Void = { _ in }
    /// The window's title follows the page shown; it's hidden while General's own header shows it.
    var onTitle: (_ title: String, _ shows: Bool) -> Void = { _, _ in }
    /// The page shown: one of the sidebar's, or a page inside it, such as General's Software Update.
    @State private var shown = SettingsPlace(SettingsPane.last)
    @State private var query = ""
    /// The pages visited, for back and forward.
    @State private var history: [SettingsPlace] = []
    @State private var place = 0
    @State private var travelling = false
    @StateObject private var preview = SettingsPreview()
    @State private var shownPage = ShownPage(page: SettingsPane.last)
    @FocusState private var searching: Bool

    private var panes: [SettingsPane] { SettingsPane.matching(query) }

    var body: some View {
        NavigationSplitView {
            List(panes, selection: selection) { pane in
                // Not a Label: the sidebar would shrink and dim its icon. System Settings' tiles are
                // 20 points, 19 from the window's edge and 7 from the name.
                HStack(spacing: 7) {
                    PaneIcon(pane: pane)
                    Text(pane.title)
                }
                .padding(.leading, 3)
                .tag(pane)
            }
            .overlay {
                if panes.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search")
            .searchFocused($searching)
            .toolbar(removing: .sidebarToggle)
            // Last, or the toolbar change above loses it.
            .navigationSplitViewColumnWidth(
                min: SettingsWindowController.sidebarWidth, ideal: SettingsWindowController.sidebarWidth,
                max: SettingsWindowController.sidebarWidth)
        } detail: {
            // The preview stays put; only the page under it scrolls.
            let shown = self.shown
            VStack(spacing: 0) {
                // Kept on the pages without it, folded away, so it's never built again on the way
                // back, and carries on where it was.
                PreviewPanel(pane: shown.pane)
                    .frame(height: shown.showsPreview ? NotchPreview.size.height + 20 : 0, alignment: .top)
                    .clipped()
                    .opacity(shown.showsPreview ? 1 : 0)
                    .allowsHitTesting(shown.showsPreview)
                    .accessibilityHidden(true, isEnabled: !shown.showsPreview)
                Pages(page: shown)
                    // What scrolls fades away on its way under the preview, in the margin above the
                    // first group, rather than being cut off at its edge.
                    .mask { PageTopFade(fades: shown.showsPreview) }
            }
            .formStyle(.grouped)
            .modifier(PictureSong())
            .environmentObject(preview)
            .environment(\.shownPage, shownPage)
            .toolbar {
                // The system's own back and forward, as System Settings has them: one capsule with a
                // line between the arrows, and its hover and press.
                ToolbarItem(placement: .navigation) {
                    ControlGroup {
                        Button {
                            go(by: -1)
                        } label: {
                            Label("Go Back", systemImage: "chevron.backward")
                        }
                        .disabled(place == 0)
                        .help("Go Back")
                        Button {
                            go(by: 1)
                        } label: {
                            Label("Go Forward", systemImage: "chevron.forward")
                        }
                        .disabled(place >= history.count - 1)
                        .help("Go Forward")
                    }
                    .controlGroupStyle(.navigation)
                }
            }
        }
        .frame(width: SettingsWindowController.width)
        .frame(minHeight: SettingsWindowController.minHeight, idealHeight: 700, maxHeight: .infinity)
        // Next time the window opens, the notch opens with it again, and the desktop pictures are
        // read again.
        .onDisappear {
            SettingsPane.last = shown.pane
            preview.revealed = false
            Wallpapers.shared.forget()
        }
        .onChange(of: shown, initial: true) {
            shownPage.page = shown.pane
            shownPage.subpage = shown.subpage
            guard !travelling else { return travelling = false }
            history = Array(history.prefix(place + 1)) + (history.last == shown && place == history.count - 1 ? [] : [shown])
            place = history.count - 1
        }
        // Saving the last page broadcasts a defaults change to every appearance binding.
        // Let the page and preview settle first; rapid navigation saves only its final choice.
        .task(id: shown.pane) {
            let selected = shown.pane
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            if SettingsPane.last != selected { SettingsPane.last = selected }
        }
        .onChange(of: query) { if let first = panes.first, !panes.contains(shown.pane) { shown = SettingsPlace(first) } }
        // What the View menu asks for goes through here, and what it can do follows the pages visited.
        .onAppear {
            let commands = SettingsCommands.shared
            commands.go = { go(by: $0) }
            commands.show = { shown = SettingsPlace($0) }
            commands.visit = { shown = $0 }
            commands.search = { searching = true }
            // A page asked for before the window was there, such as Software Update from the menu.
            if let pending = commands.pending {
                commands.pending = nil
                shown = pending
            }
        }
        .onDisappear { SettingsCommands.shared.reset() }
        // System Settings' General names itself in its header, and in the title only once that's
        // scrolled away.
        .onChange(of: "\(shown) \(shownPage.headerHoldsTitle)", initial: true) {
            onPage(shown.pane)
            onTitle(shown.title, shown != SettingsPlace(.general) || !shownPage.headerHoldsTitle)
        }
        .onChange(of: "\(place) \(history.count) \(shown)", initial: true) {
            let commands = SettingsCommands.shared
            commands.canGoBack = place > 0
            commands.canGoForward = place < history.count - 1
            commands.shown = shown.pane
        }
    }

    /// The sidebar's choice: a page there shows it from its top, leaving any page inside it.
    private var selection: Binding<SettingsPane?> {
        Binding {
            shown.pane
        } set: { pane in
            guard let pane, SettingsPlace(pane) != shown else { return }
            shown = SettingsPlace(pane)
        }
    }

    private func go(by step: Int) {
        let target = place + step
        guard history.indices.contains(target) else { return }
        place = target
        travelling = true
        shown = history[target]
    }
}

/// A page inside one of the sidebar's, as System Settings' General opens About and Software Update:
/// in the same place, with its name for the window's title, back returning to the page it's in.
enum SettingsSubpage: String, CaseIterable {
    case about, softwareUpdate, permissions

    var pane: SettingsPane { .general }

    var title: String {
        switch self {
        case .about: String(localized: "About")
        case .softwareUpdate: String(localized: "Software Update")
        case .permissions: String(localized: "Permissions")
        }
    }
}

/// Where the Settings window is: one of the sidebar's pages, or a page inside it.
struct SettingsPlace: Hashable, CustomStringConvertible {
    var pane: SettingsPane
    var subpage: SettingsSubpage?

    init(_ pane: SettingsPane) {
        self.pane = pane
    }

    init(_ subpage: SettingsSubpage) {
        pane = subpage.pane
        self.subpage = subpage
    }

    var title: String { subpage?.title ?? pane.title }
    /// Pages inside another have no picture of the notch.
    var showsPreview: Bool { subpage == nil && pane.showsPreview }
    var description: String { [pane.rawValue, subpage?.rawValue].compactMap(\.self).joined(separator: "/") }
}

/// What the View menu asks of the Settings window, which keeps the pages visited. With the window
/// closed, there's nothing to ask.
@MainActor
final class SettingsCommands {
    static let shared = SettingsCommands()
    var go: ((Int) -> Void)?
    var show: ((SettingsPane) -> Void)?
    var visit: ((SettingsPlace) -> Void)?
    var search: (() -> Void)?
    /// A page to open on, asked for while the window was closed.
    var pending: SettingsPlace?
    var canGoBack = false
    var canGoForward = false
    var shown: SettingsPane?

    /// Shows a page, or, with the window closed, has it open there.
    func open(_ place: SettingsPlace) {
        if let visit { visit(place) } else { pending = place }
    }

    func reset() {
        go = nil
        show = nil
        visit = nil
        search = nil
        canGoBack = false
        canGoForward = false
        shown = nil
    }
}

/// The live preview has its own graph, so its animation transactions never flush the sidebar or
/// the selected form's controls.
private struct PreviewPanel: NSViewRepresentable {
    let pane: SettingsPane
    @EnvironmentObject private var preview: SettingsPreview
    @EnvironmentObject private var nowPlaying: NowPlaying

    func makeNSView(context: Context) -> NSHostingView<PreviewRoot> {
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        return host
    }

    func updateNSView(_ host: NSHostingView<PreviewRoot>, context: Context) {
        let previous = host.rootView
        if previous.pane != pane || previous.preview !== preview || previous.nowPlaying !== nowPlaying {
            host.rootView = root
        }
    }

    private var root: PreviewRoot { PreviewRoot(pane: pane, preview: preview, nowPlaying: nowPlaying) }
}

private struct PreviewRoot: View {
    let pane: SettingsPane
    let preview: SettingsPreview
    let nowPlaying: NowPlaying

    var body: some View {
        PreviewHeader(pane: pane)
            .environmentObject(preview)
            .environmentObject(nowPlaying)
    }
}

/// Previously visited forms stay alive in separate hosts; only the selected one is laid out.
private struct Pages: NSViewRepresentable {
    let page: SettingsPlace
    @EnvironmentObject private var preview: SettingsPreview
    @EnvironmentObject private var nowPlaying: NowPlaying
    @Environment(\.shownPage) private var shownPage

    func makeNSView(context: Context) -> PageContainer { PageContainer() }

    func updateNSView(_ container: PageContainer, context: Context) {
        container.show(page, preview: preview, nowPlaying: nowPlaying, shownPage: shownPage ?? ShownPage(page: page.pane))
    }
}

/// Each form owns a hosting graph. Hidden forms keep their scroll and control state, but don't
/// participate in the visible form's layout or the preview's animation transactions.
private final class PageContainer: NSView {
    private var pages: [SettingsPlace: NSHostingView<PageRoot>] = [:]
    private var selected: SettingsPlace?
    private weak var lastSong: NowPlaying?

    func show(_ page: SettingsPlace, preview: SettingsPreview, nowPlaying: NowPlaying, shownPage: ShownPage) {
        if lastSong !== nowPlaying {
            for (pane, host) in pages {
                host.rootView = PageRoot(page: pane, preview: preview, nowPlaying: nowPlaying, shownPage: shownPage)
            }
            lastSong = nowPlaying
        }
        guard page != selected else { return }
        if let selected, let previous = pages[selected] {
            previous.isHidden = true
        }
        let host: NSHostingView<PageRoot>
        if let cached = pages[page] {
            host = cached
        } else {
            host = NSHostingView(rootView: PageRoot(page: page, preview: preview, nowPlaying: nowPlaying, shownPage: shownPage))
            host.sizingOptions = []
            host.frame = NSRect(x: 0, y: 0, width: max(bounds.width, 508), height: max(bounds.height, 400))
            pages[page] = host
        }
        selected = page
        if bounds.width > 0, bounds.height > 0 { host.frame = bounds }
        if host.superview == nil { addSubview(host) }
        host.isHidden = false
    }

    override func layout() {
        super.layout()
        if let selected, bounds.width > 0, bounds.height > 0 { pages[selected]?.frame = bounds }
    }
}

private struct PageRoot: View {
    let page: SettingsPlace
    let preview: SettingsPreview
    let nowPlaying: NowPlaying
    let shownPage: ShownPage

    var body: some View {
        PageContent(page: page)
            .formStyle(.grouped)
            .environmentObject(preview)
            .environmentObject(nowPlaying)
            .environment(\.settingsPage, page.pane)
            .environment(\.shownPage, shownPage)
    }
}

private struct PageContent: View {
    let page: SettingsPlace

    var body: some View {
        switch page.subpage {
        case .about: AboutPage().modifier(SystemSettingsTop())
        case .softwareUpdate: SoftwareUpdatePage().modifier(SystemSettingsTop())
        case .permissions: PermissionsSubpage().modifier(SystemSettingsTop())
        case nil: pane
        }
    }

    @ViewBuilder private var pane: some View {
        switch page.pane {
        case .general: GeneralPage().modifier(SystemSettingsTop())
        case .appearance: AppearancePage()
        case .player: PlayerPage()
        case .tray: TrayPage()
        case .activities: ActivitiesPage()
        case .opening: OpeningPage()
        case .displays: DisplaysPage()
        }
    }
}

/// System Settings' General and the pages inside it start their first group 12 points under the
/// toolbar, 8 nearer than a form's own margin.
private struct SystemSettingsTop: ViewModifier {
    func body(content: Content) -> some View {
        content.contentMargins(.top, -8, for: .scrollContent)
    }
}

/// What the pictures of the notch play: what's playing, or with nothing playing, a song of their own
/// (see `NowPlaying.fallback`), so there's always something to show. Only that one is made, and only
/// if it's needed.
private struct PictureSong: ViewModifier {
    @EnvironmentObject private var nowPlaying: NowPlaying

    func body(content: Content) -> some View {
        content.environmentObject(nowPlaying.hasMedia ? nowPlaying : NowPlaying.fallback)
    }
}

/// Clear across the top of the pages, up to where the first group rests, so nothing at rest fades.
private struct PageTopFade: View {
    let fades: Bool
    /// The margin above a form's first group.
    private static let height: CGFloat = 20

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                stops: (0...12).map { i in
                    let t = CGFloat(i) / 12
                    return .init(color: .black.opacity(fades ? t * t * (3 - 2 * t) : 1), location: t)
                },
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: Self.height)
            Color.black
        }
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appearance, player, tray, activities, opening, displays

    var id: Self { self }

    /// The page last shown, which the window opens on; General the first time.
    static var last: SettingsPane {
        get { UserDefaults.standard.string(forKey: Preferences.settingsPane).flatMap(SettingsPane.init) ?? .general }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Preferences.settingsPane) }
    }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .appearance: String(localized: "Appearance")
        case .player: String(localized: "Player")
        case .tray: String(localized: "Tray")
        case .activities: String(localized: "Live Activities")
        case .opening: String(localized: "Behavior")
        case .displays: String(localized: "Displays")
        }
    }

    /// Those of System Settings' own pages where they have one.
    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "circle.lefthalf.filled"
        case .player: "music.note"
        case .tray: "tray.full.fill"
        // macOS's own icon for Live Activities (`com.apple.graphic-icon.live-activities`).
        case .activities: "clock.badge.fill"
        case .opening: "cursorarrow.click.2"
        case .displays: "sun.max.fill"
        }
    }

    /// The pages about how the notch looks and works show it, live, at the top.
    var showsPreview: Bool { [.appearance, .player, .tray, .activities, .opening].contains(self) }
    /// There it rests closed, as the real notch does, rather than open.
    var restsClosed: Bool { [.activities, .opening].contains(self) }

    var color: Color {
        switch self {
        case .general: .gray
        case .appearance: Color(white: 0.15)
        case .player: .pink
        case .tray: .indigo
        case .activities: .blue
        case .opening: .orange
        case .displays: .blue
        }
    }

    /// Words a search in the sidebar finds the page by.
    var keywords: String {
        switch self {
        case .general: String(localized: "login launch startup permissions privacy accessibility about build version source update updates automatically")
        case .appearance: String(localized: "look glass system black clear dark blur opaque liquid transparency gradient spotlight display preview")
        case .player:
            String(
                localized:
                    "music apps sources apple spotify safari browser layout cover progress bar tint controls customize buttons favorite shuffle repeat sound output volume lyrics animated art artwork background spotlight")
        case .tray: String(localized: "shelf files drop drag clipboard copy copies paste history screenshots recordings private passwords keep clear share quick look")
        case .activities:
            String(
                localized:
                    "live activity activities music cover waveform closed announce new audio songs battery charging low power plugged devices airpods beats headphones bluetooth airdrop alarm alarms snooze focus recognize recognition shazam microphone shortcut shortcuts workflow run automation timer timers countdown clock stopwatch menu bar"
            )
        case .opening: String(localized: "opening hover click delay hold haptic feedback gestures swipe slide tool tools scrolling trackpad keyboard shortcut hotkey")
        case .displays: String(localized: "monitor external virtual notch full screen menu bar")
        }
    }

    /// The pages a search finds: those whose name or words hold every word typed.
    static func matching(_ query: String) -> [SettingsPane] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return allCases }
        return allCases.filter { pane in
            let text = (pane.title + " " + pane.keywords).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }
}

/// A page's icon as System Settings draws its own: by macOS, in the icon style chosen in Appearance
/// settings (colored, dark, clear or tinted). Pages System Settings has too use its icons; the
/// others are described the same way and drawn by macOS just the same.
private struct PaneIcon: View {
    let pane: SettingsPane
    /// The tile's side: 20 points in the sidebar, like System Settings'.
    var size: CGFloat = 20
    /// Drawn again when another icon style, or light or dark, is chosen.
    @ObservedObject private var style = IconStyle.shared

    var body: some View {
        if let image = SystemIcons.image(for: pane) {
            // The tile fills four fifths of the picture.
            Image(nsImage: image)
                .resizable()
                .frame(width: size / 0.8, height: size / 0.8)
                .frame(width: size, height: size)
        } else {
            SettingsIcon(symbol: pane.symbol, color: pane.color, size: size)
        }
    }
}

/// The top of a feature's page, as System Settings' Siri page has it: the page's icon, its name, and
/// how it works in a line or two, with the same room on every side of the icon and beside it. A
/// page that's one feature has that feature's switch beside them, as Wi-Fi and Bluetooth do.
struct PageIntro<Control: View>: View {
    let pane: SettingsPane
    let text: String
    @ViewBuilder let control: Control

    /// Around the icon and between it and the words, measured from the Siri page.
    private let room: CGFloat = 15

    init(_ pane: SettingsPane, _ text: String, @ViewBuilder control: () -> Control = { EmptyView() }) {
        self.pane = pane
        self.text = text
        self.control = control()
    }

    var body: some View {
        HStack(spacing: room) {
            PaneIcon(pane: pane, size: 49)
            VStack(alignment: .leading, spacing: 2) {
                Text(pane.title)
                    .font(.system(size: 13, weight: .semibold))
                Text(text)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        // The rest of it comes from the form's row.
        .padding(.leading, room - GroupMetrics.inset)
        .padding(.vertical, room - GroupMetrics.inset)
    }
}

/// The group at the top of a page that's a list of others, as General's: its icon, its name in
/// large type and what's in it, centered.
struct PageHeader: View {
    let pane: SettingsPane
    let text: String

    /// How far down the group the name ends, for when it's scrolled away.
    static let titleBottom: CGFloat = 110

    var body: some View {
        VStack(spacing: 0) {
            PaneIcon(pane: pane, size: 48)
            Text(pane.title)
                .font(.system(size: 24, weight: .bold))
                .padding(.top, 10)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .accessibilityElement(children: .combine)
    }
}

/// The icon style chosen in Appearance settings, and light or dark: when either changes, the
/// icons macOS drew in the old one are let go, to be drawn again in the new one.
@MainActor
private final class IconStyle: ObservableObject {
    static let shared = IconStyle()
    @Published private(set) var changes = 0
    private var appearance: NSKeyValueObservation?

    private init() {
        // AppKit's word that the icon style changed; icons it draws from then on are in the new one.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: Notification.Name("NSWorkspaceIconAppearanceConfigurationDidChangeNotification"),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.changed() }
        }
        appearance = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.changed() }
        }
    }

    private func changed() {
        SystemIcons.forget()
        changes += 1
    }
}

/// One of System Settings' own icons, by the name of the page it's on there, drawn by macOS in the
/// icon style chosen, for a row that opens a page, as General's rows have them.
struct SystemSettingsIcon: View {
    /// The extension's name in /System/Library/ExtensionKit/Extensions, without ".appex", or the type of
    /// an icon that isn't a page's, `com.apple.graphic-icon.…`.
    let name: String
    var size: CGFloat = 24
    /// Should macOS not have it.
    var symbol = "gearshape.fill"
    var color = Color.gray
    @ObservedObject private var style = IconStyle.shared

    var body: some View {
        if let image = SystemIcons.image(named: name) {
            Image(nsImage: image)
                .resizable()
                .frame(width: size / 0.8, height: size / 0.8)
                .frame(width: size, height: size)
        } else {
            SettingsIcon(symbol: symbol, color: color, size: size)
        }
    }
}

@MainActor
private enum SystemIcons {
    private static var images: [SettingsPane: NSImage] = [:]
    private static var named: [String: NSImage] = [:]

    static func forget() {
        images = [:]
        named = [:]
    }

    static func image(named name: String) -> NSImage? {
        if let image = named[name] { return image }
        if name.hasPrefix("com.apple.graphic-icon."), let type = UTType(name) {
            let image = NSWorkspace.shared.icon(for: type)
            named[name] = image
            return image
        }
        let url = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/\(name).appex")
        guard let bundle = existing(url) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: bundle.path)
        named[name] = image
        return image
    }

    static func image(for pane: SettingsPane) -> NSImage? {
        if let image = images[pane] { return image }
        guard let bundle = bundle(for: pane) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: bundle.path)
        images[pane] = image
        return image
    }

    private static func bundle(for pane: SettingsPane) -> URL? {
        let settings = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions")
        return switch pane {
        case .general: existing(settings.appending(path: "GeneralSettings.appex"))
        case .appearance: existing(settings.appending(path: "Appearance.appex"))
        case .displays: existing(settings.appending(path: "DisplaysExt.appex"))
        case .player: described(pane, symbol: "music.note", color: "Red")
        case .tray: described(pane, symbol: "tray.full.fill", color: "Indigo")
        case .activities: described(pane, symbol: "clock.badge.fill", color: "Blue")
        case .opening: described(pane, symbol: "cursorarrow.click.2", color: "Orange")
        }
    }

    private static func existing(_ url: URL) -> URL? {
        FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// A bundle holding nothing but the description of an icon, a symbol on a colored tile, in the
    /// form System Settings' extensions give theirs.
    private static func described(_ pane: SettingsPane, symbol: String, color: String) -> URL? {
        let bundle = URL.cachesDirectory.appending(path: "dev.vibe.Glance/Settings Icons/\(pane.rawValue).appex")
        let info: [String: Any] = [
            "CFBundleIdentifier": "dev.vibe.Glance.settings-icon.\(pane.rawValue)",
            "CFBundlePackageType": "XPC!",
            "CFBundleName": pane.title,
            "CFBundleIcons": ["ISGraphicIconConfiguration": ["ISSymbolName": symbol, "ISEnclosureColor": color, "ISSymbolColor": "White"]],
        ]
        let plist = bundle.appending(path: "Contents/Info.plist")
        guard let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0) else { return nil }
        if (try? Data(contentsOf: plist)) != data {
            try? FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard (try? data.write(to: plist)) != nil else { return nil }
            // macOS keeps the icon it drew for a bundle until the bundle's date changes: a new
            // description alone would still show the old icon.
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: bundle.path)
        }
        return bundle
    }
}

/// A symbol on a small square in the icon style chosen in Appearance settings, for when macOS
/// can't draw a page's icon itself.
struct SettingsIcon: View {
    var symbol = ""
    /// A drawn glyph, in place of `symbol`.
    var glyph: AnyShape? = nil
    let color: Color
    /// The glyph's own color on it, white but for another app's look.
    var ink = Color.white
    var size: CGFloat = 20
    /// A glyph that isn't a public symbol, such as AirDrop's, in place of `symbol`.
    var image: NSImage? = nil

    private enum Style {
        case regular, dark, clear, tinted

        static var current: Style {
            let theme = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? ""
            if theme.hasPrefix("Clear") { return .clear }
            if theme.hasPrefix("Tinted") { return .tinted }
            return theme.contains("Dark") ? .dark : .regular
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        let drawn = Group {
            if let image {
                Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                    .frame(width: size * 0.58, height: size * 0.58)
            } else if let glyph {
                glyph.frame(width: size * 0.58, height: size * 0.58)
            } else {
                Image(systemName: symbol).font(.system(size: size * 0.55, weight: .medium))
            }
        }
        .frame(width: size, height: size)
        Group {
            switch Style.current {
            case .regular:
                drawn.foregroundStyle(ink).background(color.gradient, in: shape)
            case .dark:
                drawn.foregroundStyle(color.gradient).background(Color(white: 0.13), in: shape)
            case .clear:
                // Measured from System Settings: the same flat gray in light and dark.
                drawn.foregroundStyle(.white).background(Color(white: 0.557), in: shape)
            case .tinted:
                drawn.foregroundStyle(.white).background(Color.accentColor.gradient, in: shape)
            }
        }
    }
}

/// A group's title, as close to the group above it as the page's margin, as in System Settings.
struct SectionTitle: View {
    let title: String
    /// What the group is for, under its title.
    let detail: String?

    init(_ title: String, _ detail: String? = nil) { (self.title, self.detail) = (title, detail) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, -15)
    }
}
