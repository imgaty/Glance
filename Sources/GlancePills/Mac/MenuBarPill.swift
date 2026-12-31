//
//  MenuBarPill.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import AppKit

/// macOS's own pills round what the apps draw in them, and the cards they open to, as the menu bar's own code has them (see
/// `MenuBarAgent`): how black they are, their arrow and their light, a card's window, glass, size and place, what a click does,
/// and how all of it moves. What an app draws is in the layers of another helper. Glance has a menu bar item show a pill, says
/// where macOS has put it, and passes on the clicks; a card is a window of this program's. An app that uses the camera or the
/// microphone has macOS's own sign for that at its pill's end (see `Sign`). Nothing of how they look is known here.
@MainActor final class MenuBarPill: Show {
    /// All there is of one of them, whenever any of it changes (`ApplePill`).
    fileprivate struct Order: Decodable {
        struct Layer: Decodable, Equatable { var number: UInt32, size: CGSize }
        enum Click: String, Decodable { case pill, down, up, elsewhere }

        /// Which it is, and what it's called, for VoiceOver.
        var kind: String, name: String
        /// By macOS's names for what's drawn in them (see `Pills`): none before all of them are there.
        var layers: [String: Layer]
        /// What the app has the card's glass tinted with: red, green, blue and how much.
        var tint: [Double]?
        /// What of the Mac's the app uses, which macOS then says itself at the pill's end.
        var uses: Sign.Use?
        /// Where the pill is, from the top left corner of the first display, and as high as the menu bar. Until it's in one,
        /// whichever it will be in is enough.
        var place: CGRect
        /// The same in another menu bar.
        var copy: CGRect?
        var isDark: Bool, isMirrored: Bool
        /// What has just been pressed: the pill, or anything but it and its card. By the pointer, the pill as it goes down on it and
        /// up again, wherever that is.
        var click: Click?
        /// Its card is only to be tried, and not to be seen.
        var isHidden: Bool?
    }

    private let agent: MenuBarAgent
    /// One for each of them, and as macOS has one for each display, another for its copy there, which stays closed.
    private var bars: [String: MenuBar] = [:]

    init() throws { agent = try MenuBarAgent() }

    func take(_ line: Data) throws {
        var order = try JSONDecoder().decode(Order.self, from: line)
        try tell("pill", order)
        guard let place = order.copy else { return }
        (order.place, order.click) = (place, nil)
        try tell("copy", order)
    }

    private func tell(_ word: String, _ order: Order) throws {
        let name = "\(word).\(order.kind)", bar = try bars[name] ?? MenuBar(agent, says: word, order)
        bars[name] = bar
        try bar.take(order)
    }

    func end() -> UInt32 { 0 }
}

/// A display's menu bar, as far as the pill goes.
@MainActor private final class MenuBar {
    typealias Order = MenuBarPill.Order

    /// What it calls its pill, to Glance.
    private let word: String
    private let agent: MenuBarAgent, windows: MenuBarWindows
    private let places: MenuBarPart, sizes: MenuBarPart, activities: MenuBarPart
    private var order: Order
    /// What each part gives now.
    private var sized: Any = (), shown: Any = ()
    /// The scenes it's made of, by what each is for, and the group they're in: the app's own, until macOS has asked for its.
    private var scenes: [(role: String, id: Any)], group: Any
    private var pill: MenuBarWindow?, cards: [UUID: MenuBarWindow] = [:]
    /// macOS's own sign for what the app uses, and which scene macOS asks for it.
    private var sign: Sign?, signID: Any?
    /// Should a macOS have it another way, the app's own end is there.
    private var isUnsigned = false
    /// What the app draws in each.
    private var contents: [String: Contents] = [:]
    /// The press that's down on it.
    private var down: Any?
    private let ids: (pill: Any, activity: Any, drag: Any, bar: Any)
    private var said: [String: String] = [:]

    init(_ agent: MenuBarAgent, says word: String, _ order: Order) throws {
        (self.agent, self.word, self.order) = (agent, word, order)
        windows = try MenuBarWindows(agent)
        places = MenuBarPart(agent.places, of: agent)
        sizes = MenuBarPart(agent.sizes, of: agent)
        activities = MenuBarPart(agent.activities, of: agent, in: windows.world)
        ids = try (
            agent.new("WindowDisplayItemID"), agent.new("ComponentLiveActivityElementID", ["rawValue": "tour"]), agent.new("DisplayItemGesture.ID"), agent.new("ViewDisplayItemID")
        )
        group = try agent.new("ComponentIntegratedSceneGroupID")
        scenes = try ["compactLeading", "compactTrailing", "minimal", "banner"].map { ($0, try agent.new("ComponentSceneID")) }
        _ = try tell()
        try ask()
    }

    // MARK: What macOS is told

    /// The display it's on.
    private var screen: NSScreen {
        let screens = NSScreen.screens, middle = CGPoint(x: order.place.midX, y: order.place.midY)
        return screens.first { CGDisplayBounds(Screens.number($0)).contains(middle) } ?? screens[0]
    }

    /// The Live Activity, as its app would have macOS know of it.
    private func activity() throws -> Any {
        let element = try agent.type("ComponentLiveActivityClientElement"), groups = try kind("integratedSceneGroups", of: element), group = try held(in: groups)
        let all = try kind("scenes", of: group), scene = try held(in: all), seen = try kind("desiredVisibilityMode", of: element)
        let settings = try kind("settings", of: scene), size = try kind("preferredSize", of: settings), roles = try kind("role", of: settings)
        let now = try made(kind("creationTime", of: element), ["rawValue": mach_absolute_time()])
        let own = try scenes.map { role, id in
            var given = ["role": try pick(roles, role)]
            // Alone or not, it's the same here. An end with nothing in it is none.
            let drawn = (order.layers[role] ?? (role == "minimal" ? order.layers["compactLeading"] : nil))?.size ?? .zero
            if !order.layers.isEmpty { given["preferredSize"] = try made(size, ["rawValue": SIMD2(Double(drawn.width), drawn.height)]) }
            if role == "banner", let tint = order.tint, tint.count == 4 {
                let color = try kind("bannerBackgroundTint", of: settings)
                given["bannerBackgroundTint"] = try made(color, ["_rgba": SIMD4(tint[0], tint[1], tint[2], tint[3]), "headroom": 1.0, "colorSpace": pick(kind("colorSpace", of: color), "sRGB")])
            }
            return (id, try made(scene, ["id": id, "isContentReady": true, "settings": made(settings, given), "auxiliaryWindows": agent.new("ComponentSceneAuxiliaryWindows")]))
        }
        let compact = try pick(
            agent.type("IntegratedVisibilityMode"), "visible",
            holding: pick(agent.type("IntegratedLayoutMode"), "standard", holding: pick(agent.type("IntegratedStandardLayoutMode"), "compact")))
        var given: [String: Any] = try [
            "id": ids.activity, "creationTime": now, "localizedName": order.name, "priority": agent.new("MenuBarLayoutPriority"),
            "desiredVisibilityMode": made(seen, ["value": compact, "timestamp": now]), "allowsUserHiding": true,
            "integratedSceneGroups": dictionary(groups, [(self.group, made(group, ["id": self.group, "scenes": dictionary(all, own)]))]),
            "foregroundAppSuppression": pick(agent.type("ForegroundAppSuppression"), "exempt"), "siblingStanding": pick(agent.type("SiblingStanding"), "unranked"),
        ]
        if order.uses != nil {
            let program = try agent.new("ProcessIdentity", ["bundleIdentifier": app()])
            (given["sceneTargetIdentity"], given["requesterIdentity"]) = (program, program)
        }
        return try made(element, given)
    }

    /// Whose the pill is, by which the menu bar knows whose the sign is.
    private func app() throws -> Any {
        let app = try agent.type("BundleIdentifier")
        return try made(app, ["symbol": pick(kind("symbol", of: app), "other", holding: "tour")])
    }

    /// The sign for what the app uses, as Control Center would have macOS know of it.
    private func signed() throws -> Any {
        let element = try agent.type("ComponentAVModuleClientElement"), scenes = try kind("menuBarScenes", of: element), all = try kind("attachedMinimal", of: scenes)
        let scene = try held(in: all), settings = try kind("settings", of: scene), size = try kind("preferredSize", of: settings)
        let own = try signID.map { id in
            let large = sign?.layer.size ?? .zero, given = try ["preferredSize": made(size, ["rawValue": SIMD2(Double(large.width), large.height)])]
            return (id, try made(scene, ["id": id, "isContentReady": true, "settings": made(settings, given), "auxiliaryWindows": agent.new("ComponentSceneAuxiliaryWindows")]) as Any)
        }
        return try made(
            element,
            [
                "id": agent.new("ComponentAVModuleElementID", ["rawValue": "sign"]), "creationTime": made(kind("creationTime", of: element), ["rawValue": mach_absolute_time()]),
                "associatedBundleIDs": list([app()], as: kind("associatedBundleIDs", of: element)),
                "menuBarScenes": made(scenes, ["attachedMinimal": dictionary(all, own.map { [$0] } ?? [])]),
            ])
    }

    /// Has each part take what there is now, one after another, as each goes by what the last gives.
    private func tell() throws -> [MenuBarPart.Change] {
        let model = try agent.type("MenuBarLiveActivityModel"), display = try Screens.display(screen, agent), settings = windows.settings
        let height = Double(order.place.height)
        var known: [String: Any] = try ["elements": dictionary(kind("elements", of: model), [(ids.activity, activity())]), "hidden": agent.new("HiddenLiveActivityStack")]
        if order.uses != nil { known["avModuleElement"] = try signed() }
        let live = try made(model, known)
        var changes = [try places.take(["liveActivities": live])]
        let assigned = try get(places.given(), "slotAssignment")
        changes.append(
            try sizes.take([
                "liveActivities": live, "slotAssignment": assigned, "display": display, "layoutHeight": height, "settings": settings,
                "fontInfo": agent.new("FontInfo", ["menuBarFontSize": Double(NSFont.menuBarFont(ofSize: 0).pointSize)]),
                "avModuleEffectiveAlertState": pick(kind("avModuleEffectiveAlertState", of: agent.sizes.input), "inactive"),
            ]))
        sized = try sizes.given()
        let space = try agent.type("Space"), bar = try kind("menuBarSettings", of: space), number = try kind("id", of: space)
        var input: [String: Any] = try [
            "resolvedSizings": get(sized, "resolvedSizings"), "retainedServerElements": get(sized, "retainedServerElements"), "slotAssignment": assigned, "display": display,
            "layoutHeight": height, "settings": settings, "menuBarDragGestureID": ids.drag, "menuBarContainerID": ids.bar,
            "space": made(
                space,
                [
                    "id": made(number, [fields(number)[0].name: Screens.space(screen)]), "behavior": pick(kind("behavior", of: space), "user"), "isActive": true, "isCurrent": true,
                    "menuBarSettings": made(bar, ["appearance": pick(kind("appearance", of: bar), order.isDark ? "dark" : "light"), "isActive": true, "height": height]),
                ]),
            "lockScreen": agent.new("LockScreenEnvironment", ["showsLiveActivities": true]),
            "systemLayoutDirection": pick(kind("systemLayoutDirection", of: agent.activities.input), order.isMirrored ? "rightToLeft" : "leftToRight"),
        ]
        if order.uses != nil { input["resolvedAVModuleSizing"] = try get(sized, "resolvedAVModuleSizing") }
        // Where its card goes by.
        if let id = try? get(item(), "id") {
            let view = try agent.type("ComponentClientView")
            input["views"] = try dictionary(kind("views", of: agent.activities.input), [(id, made(view, ["id": id, "clientFrame": frame(kind("clientFrame", of: view), order.place)]))])
        }
        changes.append(try activities.take(input))
        shown = try activities.given()
        return changes
    }

    /// What macOS asks an app for: a scene for each end and one for the card. It says how much room each has, which goes by the
    /// menu bar too.
    private func ask() throws {
        guard let element = try pairs(get(shown, "serverElements")).first?.value, let (_, group) = try pairs(get(element, "integratedSceneGroups")).first else { throw Missing(name: "scenes") }
        self.group = try get(group, "id")
        let asked = try pairs(get(group, "scenes")).map(\.value)
        scenes = try asked.map { ("\(try get($0, "settings.role"))", try get($0, "id")) }
        let rooms = try zip(scenes, asked).map { ($0.role, try room(get($1, "settings.metrics"))) }, encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        say("rooms", String(decoding: try encoder.encode(Dictionary(uniqueKeysWithValues: rooms)), as: UTF8.self))
    }

    /// Has the sign drawn in the room macOS has for it.
    private func sign(_ use: Sign.Use) throws {
        let asked = try pairs(get(sized, "resolvedAVModuleSizing.avModuleServerElement.menuBarScenes.attachedMinimal"))
        guard let (id, scene) = asked.first else { throw Missing(name: "sign") }
        let sign = try self.sign ?? Sign()
        try sign.say(use, in: room(get(scene, "settings.metrics")))
        (self.sign, signID) = (sign, id)
    }

    private func room(_ sizes: Any) throws -> Room {
        func number(_ path: String) throws -> Double {
            guard let number = try get(sizes, path) as? Double else { throw Missing(name: path) }
            return number
        }
        func size(_ path: String) throws -> CGSize {
            guard let size = try get(sizes, "\(path).rawValue") as? SIMD2<Double> else { throw Missing(name: path) }
            return CGSize(width: size.x, height: size.y)
        }
        let spring = try Mirror(reflecting: get(sizes, "resizeSpring.mode")).children.first.map { unwrapped($0.value) }
        return Room(
            least: try size("contentSizeRange.minimum"), most: try size("contentSizeRange.maximum"), corner: try number("cornerRadius"),
            margins: .init(
                top: try number("layoutMargins.top"), leading: try number("layoutMargins.leading"), bottom: try number("layoutMargins.bottom"), trailing: try number("layoutMargins.trailing")),
            baseline: try (get(sizes, "firstTextBaselineFromTop") as? Double).map { CGFloat($0) },
            growth: try spring.flatMap { spring in
                guard let response = try get(spring, "response") as? Double, let dampingRatio = try get(spring, "dampingRatio") as? Double else { return nil }
                return .init(response: response, dampingRatio: dampingRatio)
            })
    }

    /// A place of macOS's, of whichever kind: across, down, and how wide and high it is.
    private func frame(_ type: Any.Type, _ frame: CGRect) throws -> Any {
        guard size(of: type) == 4 * MemoryLayout<Double>.size else { throw Missing(name: "\(type)") }
        return value(type, at: kept(SIMD4(Double(frame.minX), frame.minY, frame.width, frame.height)))
    }

    // MARK: What comes of it

    /// The pill, once there is one.
    private func item() throws -> Any {
        guard let item = try pairs(get(shown, "displayItems")).first?.value else { throw Missing(name: "pill") }
        return item
    }

    func take(_ new: Order) throws {
        let old = order
        order = new
        if order.place != old.place {
            let changes = try tell()
            try ask()
            if pill != nil { try change { changes } }
        }
        guard !order.layers.isEmpty else { return }
        var isOther = pill == nil || order.layers != old.layers || order.tint != old.tint || order.isDark != old.isDark
        if isUnsigned { order.uses = nil }
        if let use = order.uses, signID == nil || use != old.uses {
            isOther = true
            do {
                // The menu bar's code has to have asked for it first.
                if signID == nil { _ = try tell() }
                try sign(use)
            } catch {
                (isUnsigned, order.uses) = (true, nil)
                say("unsigned", "\(error)")
            }
        }
        if isOther { try change(tell) }
        switch order.click {
        case .pill: try press(["began", "ended"])
        case .down: try press(["began"])
        case .up: try press(["ended"])
        case .elsewhere: try pressElsewhere()
        case nil: break
        }
    }

    /// Something changes, and so does what's seen. What macOS's code wants to hear of after that it's told.
    private func change(_ go: () throws -> [MenuBarPart.Change]) throws {
        let changes = try go()
        try draw(changes)
        for change in changes where change.tellsDrawn { try hear("layoutCompletion", ["rawValue": change.id]) }
    }

    private func hear(_ event: String, _ given: [String: Any] = [:], holding: Any? = nil) throws {
        try change {
            let change = try activities.hear(pick(agent.type("ComponentCoreEvent"), event, given, holding: holding))
            shown = try activities.given()
            return [change]
        }
    }

    private func draw(_ changes: [MenuBarPart.Change]) throws {
        // Where the menu bar has it, as its card goes by that, but behind the wallpaper: it's seen in Glance's item.
        let size = CGSize(width: try width(), height: order.place.height)
        var item = try item()
        for (part, value) in [
            ("size.width", size.width), ("size.height", size.height), ("position.x", size.width / 2), ("position.y", size.height / 2), ("anchorPoint.x", 0.5), ("anchorPoint.y", 0.5),
        ] {
            item = try set(item, "standard.geometry.\(part).value", to: value)
        }
        let window = try agent.type("WindowDisplayItem", of: type(of: item), asking: "ViewDisplayItemRepresentable"), space = Screens.space(screen),
            level = Int(CGWindowLevelForKey(.desktopWindow)) - 4
        let whole = try made(
            window,
            [
                "id": ids.pill, "windowFrame": frame(kind("windowFrame", of: window), CGRect(origin: order.place.origin, size: size)),
                "windowLevel": agent.new("WindowLevel", ["rawValue": level]), "content": item, "space": pick(kind("space", of: window), "managedSpace", holding: space),
                "appearance": pick(kind("appearance", of: window), order.isDark ? "dark" : "light"),
            ])
        let cards = try pairs(get(shown, "windows")).map { _, card in
            let card = try get(card, "storage.displayItem"), id = try get(card, "id.id")
            guard let id = id as? UUID else { throw Missing(name: "card") }
            return (id, order.isHidden == true ? try set(card, "windowLevel", to: agent.new("WindowLevel", ["rawValue": level])) : card)
        }
        let display = try Screens.display(screen, agent)
        try windows.change(
            { change in
                let pill = try self.pill ?? MenuBarWindow(whole, in: windows)
                self.pill = pill
                try pill.show(whole, on: display, space: space, in: change)
                for (id, card) in cards {
                    let window = try self.cards[id] ?? MenuBarWindow(card, in: windows)
                    self.cards[id] = window
                    try window.show(card, on: display, space: space, in: change)
                }
                for (id, card) in self.cards where !cards.contains(where: { $0.0 == id }) {
                    card.close(in: change)
                    self.cards[id] = nil
                }
                fill()
            },
            over: changes.filter(\.tellsOver).map { change in
                { [weak self] movesOn in
                    // It's told on a thread of the springs'.
                    DispatchQueue.main.async {
                        do { try MainActor.assumeIsolated { try self?.hear("animationCompletion", ["rawValue": change.id, "retargeted": movesOn]) } } catch { give(up: error) }
                    }
                }
            })
        try say(size)
    }

    // MARK: Clicks

    /// The pointer goes down on the pill, and up again, as macOS would tell of it: both by the same press.
    private func press(_ phases: [String]) throws {
        guard let drawn = pill?.content else { return }
        let press = try agent.type("GestureEvent.DisplayItemLongPressInfo"), pill = try item(), at = try kind("location", of: press), one = try down ?? made(kind("id", of: press))
        // The one of no time at all.
        let gestures = try pairs(get(pill, "standard.gestures.underlyingDictionary")).map(\.value)
        guard let gesture = try gestures.first(where: { "\(try get($0, "kind"))".hasPrefix("longPress") }) else { throw Missing(name: "longPress") }
        down = phases.last == "began" ? one : nil
        for phase in phases {
            try hear(
                "displayItemLongPressed",
                holding: made(
                    press,
                    [
                        "id": one, "phase": pick(kind("phase", of: press), phase), "targetPath": path(kind("targetPath", of: press), [get(pill, "id")]), "viewProxy": drawn,
                        "mouseButton": agent.new("PointerButton"), "location": value(at, at: kept(SIMD2(Double(order.place.midX), order.place.midY))), "gestureID": get(gesture, "id"),
                    ]))
        }
    }

    /// The same anywhere but there and on its card.
    private func pressElsewhere() throws {
        guard let card = try pairs(get(shown, "windows")).first?.key else { return }
        let press = try agent.type("GestureEvent.WindowClickedOutsideInfo"), one = try made(kind("id", of: press))
        for phase in ["began", "ended"] {
            try hear(
                "windowClickedOutside",
                holding: made(
                    press,
                    [
                        "id": one, "phase": pick(kind("phase", of: press), phase), "targetPath": path(kind("targetPath", of: press), [card]),
                        "clickedTargetPath": path(kind("clickedTargetPath", of: press), []),
                    ]))
        }
    }

    /// What's pressed, by its id.
    private func path(_ type: Any.Type, _ ids: [Any]) throws -> Any {
        let targets = try kind("targets", of: type), target = try held(in: targets)
        return try made(type, ["targets": list(ids.map { try made(target, ["id": $0]) }, as: targets)])
    }

    // MARK: What the app draws, and Glance

    /// In the places left for it, which are cleared with every change.
    private func fill() {
        guard let slot = try? agent.type("SceneHostDisplayItemContainerView") as? AnyClass else { return }
        func slots(_ view: NSView) -> [NSView] { view.isKind(of: slot) ? [view] : view.subviews.flatMap(slots) }
        func fill(_ window: NSWindow?, _ parts: [String]) {
            let slots = window?.contentView.map(slots) ?? [], across = slots.sorted { $0.convert(NSPoint.zero, to: nil).x < $1.convert(NSPoint.zero, to: nil).x }
            for (slot, name) in zip(order.isMirrored ? across.reversed() : across, parts) {
                guard let layer = name == "sign" ? sign.map({ .init(number: $0.layer.number, size: $0.layer.size) }) : order.layers[name] else { continue }
                let one = contents[name] ?? Contents()
                contents[name] = one
                one.show(layer.number, layer.size)
                if one.superview !== slot { slot.addSubview(one) }
            }
        }
        fill(pill?.window, ["compactLeading", order.uses == nil ? "compactTrailing" : "sign"])
        cards.values.forEach { fill($0.window, ["banner"]) }
    }

    /// The number of the pill's layer, and how large it is, and where its card is, from the bottom left corner of the first
    /// display, as AppKit counts, and at which level, once it's open.
    private func say(_ size: CGSize) throws {
        let layer = pill?.window?.contentView?.layer
        if let number = ((layer?.value(forKey: "context") as? NSObject)?.value(forKey: "contextId") as? NSNumber)?.uint32Value { say(word, "\(number) \(size.width) \(size.height)") }
        // Not once it only still fades.
        let isOpen = try type(of: get(shown, "userExpandedLiveActivityID")) == type(of: ids.activity)
        let card = isOpen ? contents["banner"].flatMap { card in card.window.map { ($0.convertToScreen(card.convert(card.bounds, to: nil)), $0.level.rawValue) } } : nil
        say("card", card.map { "\($0.minX) \($0.minY) \($0.width) \($0.height) \($1)" } ?? "")
    }

    /// Once, until it's another. Of a copy there's no more to say than how it's seen.
    private func say(_ word: String, _ rest: String) {
        guard said[word] != rest, self.word == "pill" || word == self.word else { return }
        said[word] = rest
        print("\(word == "rooms" ? word : "\(order.kind) \(word)") \(rest)")
    }

    private func width() throws -> Double {
        guard let sizing = try pairs(get(sized, "resolvedSizings.underlyingDictionary")).first?.value, let width = try get(sizing, "width") as? Double else { throw Missing(name: "width") }
        return width
    }
}

/// What another program draws, as it goes on there.
private final class Contents: NSView {
    /// Private: a layer that shows another program's.
    private let host = (NSClassFromString("CALayerHost") as? CALayer.Type)?.init()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        guard let host else { return }
        host.anchorPoint = .zero
        layer?.addSublayer(host)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func show(_ number: UInt32, _ size: CGSize) {
        frame = CGRect(origin: .zero, size: size)
        if host?.value(forKey: "contextId") as? UInt32 != number { host?.setValue(number, forKey: "contextId") }
    }
}
