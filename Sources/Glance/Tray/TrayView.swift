//
//  TrayView.swift
//  Glance
//
//  Created by Gaty on 12/10/2026.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The tray's measures, shared by what draws it and what scrolls it.
enum Shelf {
    // As Finder's icon view shows a file at its standard sizes (64-point icons, 12-point names, a grid
    // spacing of 54), measured on macOS 27.3.

    /// The icon's square.
    static let icon: CGFloat = 64
    /// Behind a chosen icon, a gray square 4 points out from it on every side, its corners 7 round.
    static let boxInset: CGFloat = 4
    static let box: CGFloat = icon + boxInset * 2
    static let boxRadius: CGFloat = 7
    /// The name, 2 points under the square: 12 points, its lines 16 apart, as wide as 104 points.
    static let nameGap: CGFloat = 2
    static let nameSize: CGFloat = 12
    static let nameLine: CGFloat = 16
    static let nameWidth: CGFloat = 104
    /// From a line's height in the system font to Finder's 16 points.
    static let lineSpacing: CGFloat = nameLine - NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: nameSize))
    /// A chosen name's highlight: each line's own, 13 points above its baseline to the next line's,
    /// and 4 under the last one's; 4.5 points either side of its words; corners 5 round, 3 where a
    /// line meets a wider one.
    static let nameAbove: CGFloat = 13
    static let nameBelow: CGFloat = 4
    static let namePadding: CGFloat = 4.5
    static let nameRadius: CGFloat = 5
    static let nameJoin: CGFloat = 3
    /// The first line's baseline, down from the top of the gray square.
    static let firstBaseline: CGFloat = box + nameGap + nameAbove
    /// An item: its square, and its name under it with room for its widest line's highlight.
    static let tile = CGSize(width: nameWidth + namePadding * 2, height: firstBaseline + nameLine + nameBelow)
    /// Finder's grid: an icon and the grid's spacing from one item to the next.
    static let spacing: CGFloat = icon + 54 - tile.width
    /// A name's second line. A row whose names all fit on one line leaves it out, so that the notch
    /// is as far below them as beside them.
    static let secondLine: CGFloat = nameLine
    /// At the row's ends, the room under it, so that nothing reaches into the notch's round corners.
    static let inset: CGFloat = PlayerLayout.padding

    /// How tall the row is, with its items' names taking one line or two.
    static func rowHeight(wrapping: Bool) -> CGFloat {
        wrapping ? tile.height : tile.height - secondLine
    }

    /// Whether a name takes two lines in an item's place.
    static func wraps(_ name: String) -> Bool {
        let font = NSFont.systemFont(ofSize: nameSize)
        let box = (name as NSString).boundingRect(
            with: NSSize(width: nameWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font])
        return box.height > font.boundingRectForFont.height * 1.5
    }

    /// Between the two places to drop.
    static let dropGap: CGFloat = 8

    /// The row of items, from the first to the last, with its insets at both ends.
    static func width(count: Int) -> CGFloat {
        count == 0 ? 0 : CGFloat(count) * tile.width + CGFloat(count - 1) * spacing + inset * 2
    }

    /// How far the row scrolls in a notch this wide.
    /// The fewest items the tray is ever as narrow as: fewer sit in the middle of that width.
    static let fewest = 3
    /// The most it's as wide as: four items, and half of the next, so a tray with more shows at a
    /// glance that its row goes on. Four of Finder's items take the room six smaller ones did.
    static let most = 4
    static let narrowest: CGFloat = width(count: fewest)
    static let peekWidth: CGFloat = inset + CGFloat(most) * (tile.width + spacing) + tile.width / 2

    static func reach(count: Int, in width: CGFloat) -> CGFloat {
        max(self.width(count: count) - width, 0)
    }
}

/// The empty tray's measures: a few files beside its words, as one group in the middle of the notch.
enum EmptyTray {
    /// The file in front, and the two smaller ones leaning out from behind it.
    static let front: CGFloat = 58
    static let behind: CGFloat = 52
    static let lean: Double = 11
    static let aside: CGFloat = 15
    static let below: CGFloat = 2
    /// All three, as they count beside the words.
    static let files = CGSize(width: 84, height: 64)
    static let besideFiles: CGFloat = 14
    /// The widest the title and the line under it get, which leaves the group about 50 points at
    /// each side of the notch; and a longer message, so that it fits under the camera.
    static let lineLimit: CGFloat = 190
    static let messageLimit: CGFloat = 230
    /// How far the words go up from the middle of their lines, so that what's drawn of them sits in
    /// the middle: their lines have more room above the capitals than below the lowest letters. Half
    /// that room.
    static let inkLift: CGFloat = {
        let font = NSFont.systemFont(ofSize: NotchType.size)
        return ((font.ascender - font.capHeight) - (-font.descender - font.boundingRect(forGlyph: font.glyph(withName: "p")).minY.magnitude)) / 2
    }()

    /// As wide as the line under the title needs, up to `limit`, on as few lines as it takes there
    /// but no wider than that, so they come out about as long as each other rather than a word left
    /// alone on the last one.
    static func lineWidth(_ text: String, weight: NSFont.Weight = .regular, limit: CGFloat = lineLimit) -> CGFloat {
        let font = NSFont.systemFont(ofSize: NotchType.size, weight: weight)
        func height(_ width: CGFloat) -> CGFloat {
            (text as NSString).boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]
            ).height
        }
        let lines = height(limit)
        var (narrow, wide) = (CGFloat(1), limit)
        while wide - narrow > 0.5 {
            let middle = (narrow + wide) / 2
            if height(middle) > lines + 0.5 { narrow = middle } else { wide = middle }
        }
        // A point to spare for SwiftUI's own layout of the same words.
        return min(ceil(wide) + 1, limit)
    }
}

/// Its one view in the middle of its height, but never above `minTop`: the empty tray's words in
/// the middle of the whole notch, which looks one black shape with the camera, never up beside it.
struct MiddleBelow: Layout {
    let minTop: CGFloat

    /// Where the view's top goes, for a view `height` tall in a room `room` tall.
    static func top(of height: CGFloat, in room: CGFloat, below minTop: CGFloat) -> CGFloat {
        max((room - height) / 2, minTop)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            view.place(
                at: CGPoint(x: bounds.midX, y: bounds.minY + Self.top(of: size.height, in: bounds.height, below: minTop)), anchor: .top,
                proposal: ProposedViewSize(size))
        }
    }
}

/// The tray in the open notch, as Finder's icon view: each item's icon with its name under it. It's
/// as wide as its items, up to a point (see `NotchModel.trayWidth`), and past that its row scrolls.
/// A click selects, as in Finder; a drag takes the item, or every selected one, anywhere; a
/// double-click pastes it; a right-click shows the rest. Something dragged in from another app gets
/// two places to go: the tray, and AirDrop.
struct TrayView: View {
    @ObservedObject var tray: Tray
    let isVisible: Bool
    /// Something from another app is being dragged over the notch.
    let dropping: Bool
    /// How far the row is scrolled.
    let scroll: CGFloat
    /// The place to drop something dragged is over, if either.
    var dropTarget: DropTarget? = nil
    @Environment(\.closedNotch) private var closedNotch
    @AppStorage(Preferences.trayClipboard) private var keepsCopies = true
    @AppStorage(Preferences.trayScreenshots) private var keepsScreenshots = true
    /// With Reduce Motion on, items come and go with a fade alone.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Built only while it shows, and a moment after, to fade out: closed, or on the player, the
    /// tray costs nothing.
    @State private var built = false

    var body: some View {
        GeometryReader { proxy in
            if built || dropping { content(proxy) }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(.smooth(duration: 0.24), value: tray.items.map(\.id))
        .animation(.smooth(duration: 0.24), value: dropping)
        .animation(.smooth(duration: 0.2), value: dropTarget)
        .onChange(of: isVisible, initial: true) {
            guard isVisible else { return }
            built = true
            // Files moved to the Trash since it last showed go, once they've been looked for.
            tray.purge()
            Task { await tray.checkFiles() }
        }
        .task(id: isVisible) {
            guard !isVisible else { return }
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { built = false }
        }
    }

    /// Where the room below the camera starts.
    private var top: CGFloat { closedNotch.height + PlayerLayout.cameraGap }
    /// Under the row, the player's padding, as under its buttons.
    private static let bottomRoom = PlayerLayout.padding
    /// Around the places to drop, the player's padding: their corners are then concentric with the
    /// notch's.
    private static let zoneInset = PlayerLayout.padding
    /// Each place's symbol, as a font's size.
    private static let zoneGlyph: CGFloat = 26

    @ViewBuilder private func content(_ proxy: GeometryProxy) -> some View {
        Group {
            if dropping {
                dropZones
                    .padding(.horizontal, Self.zoneInset)
                    .padding(.top, top)
                    .padding(.bottom, Self.zoneInset)
                    .transition(.opacity)
            } else if tray.items.isEmpty {
                // In the middle of the whole notch, which looks one black shape with the camera, and
                // never up beside the camera.
                MiddleBelow(minTop: top) { empty }
                    .transition(.opacity)
            } else {
                row(width: proxy.size.width)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, top)
                    .padding(.bottom, Self.bottomRoom)
                    .transition(.opacity)
            }
        }
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
    }

    // MARK: The row

    /// Only the items in sight, and a few either side, are made; the rest of the row is space. It
    /// fades at an edge only where there's more past it.
    private func row(width: CGFloat) -> some View {
        let step = Shelf.tile.width + Shelf.spacing
        let skipped = max(Int((scroll / step).rounded(.down)) - 3, 0)
        let shown = tray.items.dropFirst(skipped).prefix(Int((width / step).rounded(.up)) + 6)
        let reach = Shelf.reach(count: tray.items.count, in: width)
        return HStack(spacing: Shelf.spacing) {
            if skipped > 0 {
                Color.clear.frame(width: CGFloat(skipped) * step - Shelf.spacing, height: 1)
            }
            ForEach(shown) { item in
                ItemTile(item: item, tray: tray, isVisible: isVisible)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
            }
        }
        .padding(.horizontal, Shelf.inset)
        .offset(x: -scroll)
        // A row that fits sits in the middle, the same room either side; one that doesn't starts at
        // the left and scrolls.
        .frame(width: width, height: Shelf.tile.height, alignment: reach > 0 ? .leading : .center)
        .mask { EdgeFade(start: scroll > 1, end: scroll < reach - 1) }
        // Past its edges, an item can't be seen, and can't be clicked or dragged either.
        .coordinateSpace(Self.rowSpace)
    }

    fileprivate static let rowSpace = NamedCoordinateSpace.named("tray row")

    // MARK: Empty

    /// With nothing in it: what it's for, as a few files beside its words, the title white and the
    /// line under it gray, as the player's title and artist are.
    private var empty: some View {
        HStack(spacing: EmptyTray.besideFiles) {
            EmptyTrayFiles()
            VStack(alignment: .leading, spacing: 2) {
                let title = String(localized: "Drop Files Here")
                Text(title)
                    .font(NotchType.title)
                    .frame(width: EmptyTray.lineWidth(title, weight: .semibold), alignment: .leading)
                if let emptyLine {
                    Text(emptyLine)
                        .font(NotchType.detail)
                        .foregroundStyle(NotchType.detailColor)
                        .frame(
                            width: EmptyTray.lineWidth(emptyLine, limit: asksToPaste ? EmptyTray.messageLimit : EmptyTray.lineLimit), alignment: .leading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: -EmptyTray.inkLift)
            // Legible on clear glass over a light window, as the items' names are; on dark glass the
            // edge doesn't show.
            .modifier(TrayNameShadow(lit: false))
        }
        .accessibilityElement(children: .combine)
    }

    /// Copies are kept, but macOS doesn't let Glance see them.
    private var asksToPaste: Bool { keepsCopies && tray.pasteBlocked }

    /// What shows up here besides what's dropped, as set in Settings, if anything does.
    private var emptyLine: String? {
        if asksToPaste {
            return String(localized: "To keep what you copy, allow Glance in Privacy & Security, under Paste from Other Apps.")
        }
        return switch (keepsCopies, keepsScreenshots) {
        case (true, true): String(localized: "Copies and screenshots show up too.")
        case (true, false): String(localized: "Copies show up too.")
        case (false, true): String(localized: "Screenshots show up too.")
        case (false, false): nil
        }
    }

    // MARK: Dropping

    /// Something dragged in from another app: kept in the tray, or sent with AirDrop, whichever it's
    /// let go over.
    private var dropZones: some View {
        HStack(spacing: Shelf.dropGap) {
            // Neither is lit until the drag is over it, nor once it has left.
            DropZone(title: String(localized: "Keep in Tray"), lit: dropTarget == .keep, radius: PlayerLayout.cornerRadius - Self.zoneInset) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: Self.zoneGlyph))
            }
            .reportsFrame(KeepFrame.self)
            // Both places in one style: a white symbol each, the same size.
            DropZone(title: "AirDrop", lit: dropTarget == .airDrop, radius: PlayerLayout.cornerRadius - Self.zoneInset) {
                AirDropSymbol.glyph(size: Self.zoneGlyph)
            }
            .reportsFrame(AirDropFrame.self)
        }
    }
}

/// A few files as macOS draws them, a document, a picture and a sound, gathered as files dragged
/// together are.
private struct EmptyTrayFiles: View {
    var body: some View {
        ZStack {
            file(.pdf, size: EmptyTray.behind)
                .rotationEffect(.degrees(-EmptyTray.lean), anchor: .bottom)
                .offset(x: -EmptyTray.aside, y: EmptyTray.below)
            file(.mp3, size: EmptyTray.behind)
                .rotationEffect(.degrees(EmptyTray.lean), anchor: .bottom)
                .offset(x: EmptyTray.aside, y: EmptyTray.below)
            file(.png, size: EmptyTray.front)
        }
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        .frame(width: EmptyTray.files.width, height: EmptyTray.files.height)
        .accessibilityHidden(true)
    }

    private func file(_ type: UTType, size: CGFloat) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(for: type))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// One thing in the tray, with its name under it.
private struct ItemTile: View {
    let item: TrayItem
    @ObservedObject var tray: Tray
    let isVisible: Bool

    var body: some View {
        let chosen = tray.selection.contains(item.id)
        TileLayout(
            name: TrayItemPicture.title(of: item), keepsEnd: item.kind == .files || item.kind == .image, pinned: item.keptCopy, lit: chosen
        ) {
            TrayItemPicture(item: item, tray: tray, side: Shelf.icon)
        }
        .overlay {
            TileInteraction(item: item, tray: tray, live: isVisible)
        }
        .animation(.easeOut(duration: 0.12), value: chosen)
        .notchControl(enabled: isVisible, clip: TrayView.rowSpace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TrayItemPicture.title(of: item))
        .accessibilityValue(TrayItemPicture.detail(of: item, in: tray))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        // What a click and the item's menu do, for VoiceOver and Voice Control: as in the menu, only
        // what applies to the item.
        .accessibilityAction { tray.choose(item.id) }
        .accessibilityActions {
            if item.kind != .text {
                Button(item.kind == .link ? String(localized: "Open Link") : String(localized: "Open")) { tray.openable(item).forEach { NSWorkspace.shared.open($0) } }
            }
            if item.kind == .files {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(tray.urls(of: item)) }
            }
            if item.kind == .files || item.kind == .image {
                Button("Quick Look") { TrayQuickLook.shared.show(tray.files(of: tray.targets(of: item))) }
            }
            Button("Copy") { tray.copy(tray.targets(of: item)) }
            Button("Paste") { tray.paste(tray.targets(of: item)) }
            // What's dropped is always kept.
            if item.origin != .dropped {
                Button(item.keptCopy ? String(localized: "Don't Keep") : String(localized: "Keep")) { tray.keep(Set(tray.targets(of: item).map(\.id)), !item.keptCopy) }
            }
            Button("Remove from Tray") { tray.remove(Set(tray.targets(of: item).map(\.id))) }
        }
    }
}

/// An icon over its name, as Finder lays them out. Lit, as Finder shows a selected file: a gray
/// square behind the icon, and the name on the selection color, line by line.
private struct TileLayout<Icon: View>: View {
    let name: String
    /// A file's name is shortened in the middle, to keep its extension; a text's at its end.
    let keepsEnd: Bool
    /// A copy kept until it's removed: a pin before its name, as Finder sets a file's status by its
    /// name.
    var pinned = false
    let lit: Bool
    @ViewBuilder let icon: Icon

    /// The system's colors as Finder draws them in the dark: the gray square is the quaternary label
    /// color, a tenth of white; the name's highlight is the selected content color, which follows
    /// the accent color chosen in Appearance settings.
    private static func dark(_ color: NSColor) -> Color {
        var resolved = color
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { resolved = color.usingColorSpace(.sRGB) ?? color }
        return Color(nsColor: resolved)
    }

    var body: some View {
        ZStack(alignment: .top) {
            icon
                .frame(width: Shelf.icon, height: Shelf.icon)
                .padding(Shelf.boxInset)
                .background {
                    if lit {
                        RoundedRectangle(cornerRadius: Shelf.boxRadius).fill(Self.dark(.quaternaryLabelColor))
                    }
                }
            Text(pinned ? "\(Image(systemName: "pin.fill")) \(name)" : "\(name)")
                .font(.system(size: Shelf.nameSize))
                .lineSpacing(Shelf.lineSpacing)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(keepsEnd ? .middle : .tail)
                .frame(width: Shelf.nameWidth)
                .textRenderer(NameHighlight(color: lit ? Self.dark(.selectedContentBackgroundColor) : nil, shown: pinned ? "\u{FFFC} \(name)" : name))
                .modifier(TrayNameShadow(lit: lit))
                .alignmentGuide(.top) { $0[.firstTextBaseline] - Shelf.firstBaseline }
        }
        .frame(width: Shelf.tile.width, height: Shelf.tile.height, alignment: .top)
    }
}

/// A chosen file's name as Finder highlights it: each line on its own rounded patch of the
/// selection color, as wide as its words and a little more, the patches joined where one line meets
/// the next.
private struct NameHighlight: TextRenderer {
    let color: Color?
    /// The name's characters as the text has them, to find the space a line breaks at.
    let shown: String

    var displayPadding: EdgeInsets {
        EdgeInsets(top: Shelf.nameAbove, leading: Shelf.namePadding, bottom: Shelf.nameBelow, trailing: Shelf.namePadding)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        // Drawn where the text is laid out: room to draw past its sides would move it over by as much.
        context.translateBy(x: -displayPadding.leading, y: 0)
        if let color {
            let characters = Array(shown.utf16)
            let start = layout.first?.first?.first?.characterIndices.first
            let lines = layout.map { line in
                var bounds = line.typographicBounds
                // A line's width counts the space it breaks at, which isn't part of its words.
                if let start, let glyph = line.last?.last, let at = glyph.characterIndices.last,
                    case let offset = start.distance(to: at), characters.indices.contains(offset),
                    let scalar = Unicode.Scalar(characters[offset]), CharacterSet.whitespaces.contains(scalar) {
                    bounds.width -= glyph.typographicBounds.width
                }
                return bounds
            }
            let rects = lines.indices.map { index in
                let line = lines[index]
                let bottom = index + 1 < lines.count ? lines[index + 1].origin.y - Shelf.nameAbove : line.origin.y + Shelf.nameBelow
                return CGRect(
                    x: line.origin.x - Shelf.namePadding, y: line.origin.y - Shelf.nameAbove,
                    width: line.width + Shelf.namePadding * 2, height: bottom - (line.origin.y - Shelf.nameAbove))
            }
            context.fill(Self.outline(rects), with: .color(color))
        }
        for line in layout { context.draw(line) }
    }

    /// The lines' patches as one shape, its corners rounded: outward ones by the name's radius, and
    /// inward ones, where a line meets a wider one, by the join's.
    static func outline(_ rects: [CGRect]) -> Path {
        guard let first = rects.first, let last = rects.last else { return Path() }
        if rects.count == 1 { return Path(roundedRect: first, cornerRadius: Shelf.nameRadius) }
        let round = Shelf.nameRadius, join = Shelf.nameJoin
        // Clockwise from the top left: down the right side, then up the left.
        var corners: [(CGPoint, CGFloat)] = [(CGPoint(x: first.minX, y: first.minY), round), (CGPoint(x: first.maxX, y: first.minY), round)]
        for (upper, lower) in zip(rects, rects.dropFirst()) {
            let y = upper.maxY
            if lower.maxX > upper.maxX + 0.5 {
                corners += [(CGPoint(x: upper.maxX, y: y), join), (CGPoint(x: lower.maxX, y: y), round)]
            } else if lower.maxX < upper.maxX - 0.5 {
                corners += [(CGPoint(x: upper.maxX, y: y), round), (CGPoint(x: lower.maxX, y: y), join)]
            }
        }
        corners += [(CGPoint(x: last.maxX, y: last.maxY), round), (CGPoint(x: last.minX, y: last.maxY), round)]
        for (upper, lower) in zip(rects, rects.dropFirst()).reversed() {
            let y = upper.maxY
            if lower.minX < upper.minX - 0.5 {
                corners += [(CGPoint(x: lower.minX, y: y), round), (CGPoint(x: upper.minX, y: y), join)]
            } else if lower.minX > upper.minX + 0.5 {
                corners += [(CGPoint(x: lower.minX, y: y), join), (CGPoint(x: upper.minX, y: y), round)]
            }
        }
        // Each corner rounded by no more than half of either edge beside it.
        var path = Path()
        let count = corners.count
        let start = corners[count - 1].0, end = corners[0].0
        path.move(to: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2))
        for index in 0..<count {
            let previous = corners[(index + count - 1) % count].0, (point, radius) = corners[index], next = corners[(index + 1) % count].0
            let room = min(hypot(point.x - previous.x, point.y - previous.y), hypot(next.x - point.x, next.y - point.y)) / 2
            path.addArc(tangent1End: point, tangent2End: next, radius: min(radius, room))
        }
        path.closeSubpath()
        return path
    }
}

/// AirDrop's own symbol, as Finder's sidebar shows it, in the white the notch's symbols are, for
/// the place to drop things to send them, and in AirDrop's blue for what comes in (see
/// `AirDropWatch`). Its app icon, which macOS draws in the icon style chosen in Appearance settings
/// (a gray glass tile with Clear), sat apart from everything around it.
enum AirDropSymbol {
    /// The symbol, at a size and weight as a font's. Apple keeps it among its own symbols, out of the
    /// public list, so it's asked for by its private name; failing that, the app icon stands in.
    @ViewBuilder static func glyph(size: CGFloat, weight: NSFont.Weight = .regular) -> some View {
        if let symbol = symbol?.withSymbolConfiguration(.init(pointSize: size, weight: weight)) {
            Image(nsImage: symbol).renderingMode(.template)
        } else {
            Image(nsImage: icon).resizable().frame(width: size * 1.5, height: size * 1.5)
        }
    }

    /// macOS's own AirDrop symbol, when it can be had.
    static var image: NSImage? { symbol }

    private static let symbol: NSImage? = {
        let selector = NSSelectorFromString("imageWithPrivateSystemSymbolName:accessibilityDescription:")
        let images = NSImage.self as AnyObject
        guard images.responds(to: selector) else { return nil }
        return images.perform(selector, with: "airdrop", with: "AirDrop")?.takeUnretainedValue() as? NSImage
    }()

    private static let icon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app")
}

/// One of the two places something dragged in from another app can go, lit while it's over it, or the one
/// Glance itself is dragged to as it's installed.
struct DropZone<Glyph: View>: View {
    let title: String
    let lit: Bool
    let radius: CGFloat
    @ViewBuilder let glyph: Glyph

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The symbol and its name dim together while the drag is elsewhere.
        VStack(spacing: 8) {
            glyph
                .frame(height: 40)
                .scaleEffect(lit && !reduceMotion ? 1.08 : 1)
            Text(title)
                .font(NotchType.title)
        }
        .foregroundStyle(.white.opacity(lit ? 1 : 0.7))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(lit ? 0.16 : 0.06), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(lit ? .isSelected : [])
    }
}

/// The row's mask: solid, but for a soft fade at each end there's more past, so that what goes on
/// past the notch's edge fades into it, as content fades where it meets the glass, rather than being
/// cut there.
private struct EdgeFade: View {
    let start: Bool
    let end: Bool
    /// How far in from each end it fades: most of the half item the row shows past its fourth, which
    /// still shows the row goes on, and none of the fourth.
    static let width: CGFloat = 40

    var body: some View {
        ZStack {
            // Solid between the fades, and a point under each, where it's all but solid already:
            // side by side, their edges met between pixels wherever the row was drawn smaller, as
            // in Settings' picture, and neither covered the pixel, which showed as a thin line.
            Color.black
                .padding(.horizontal, Self.width - 1)
            HStack(spacing: 0) {
                ZStack {
                    Self.ramp(startPoint: .leading, endPoint: .trailing)
                    Color.black.opacity(start ? 0 : 1)
                }
                .frame(width: Self.width)
                Spacer(minLength: 0)
                ZStack {
                    Self.ramp(startPoint: .trailing, endPoint: .leading)
                    Color.black.opacity(end ? 0 : 1)
                }
                .frame(width: Self.width)
            }
        }
        .animation(.easeOut(duration: 0.18), value: start)
        .animation(.easeOut(duration: 0.18), value: end)
    }
}

extension EdgeFade {
    /// Clear at the edge to solid inward, eased at both ends, so the fade has no line where it starts.
    static func ramp(startPoint: UnitPoint, endPoint: UnitPoint) -> LinearGradient {
        let stops = (0...12).map { step in
            let t = Double(step) / 12
            return Gradient.Stop(color: .black.opacity(t * t * (3 - 2 * t)), location: t)
        }
        return LinearGradient(stops: stops, startPoint: startPoint, endPoint: endPoint)
    }
}

/// The places something dragged in from another app can go.
enum DropTarget: Equatable {
    case keep, airDrop
}

/// Where AirDrop is in the notch, for dropping on it.
struct AirDropFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// Where Keep in Tray is in the notch, for lighting it under a drag.
struct KeepFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

extension View {
    /// Says where a place to drop is, for drops on it.
    fileprivate func reportsFrame<Key: PreferenceKey>(_ key: Key.Type) -> some View where Key.Value == CGRect? {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: key, value: proxy.frame(in: .named(ControlFrames.space)))
            }
        }
    }
}

/// The open notch's two pages: the player, and the tray to its right.
enum NotchPage {
    case player, tray
}

/// A place in the open notch's row of pages, as swipes go along it: a live activity's own view,
/// which shows on the player's page in its place, the player, or the tray.
enum NotchSpot: Hashable {
    case activity(NotchModel.Activity), player, tray
}

/// A name legible on the glass, whatever's behind it, as names are on the desktop: a close dark edge
/// around its letters and a wider, softer one that holds over a light window. Chosen, it has its own
/// color behind it.
struct TrayNameShadow: ViewModifier {
    let lit: Bool

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(lit ? 0 : 0.8), radius: 1, y: 0.5)
            .shadow(color: .black.opacity(lit ? 0 : 0.5), radius: 3)
    }
}
