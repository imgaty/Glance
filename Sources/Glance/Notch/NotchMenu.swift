//
//  NotchMenu.swift
//  Glance
//
//  Created by Gaty on 01/01/2027.
//

import AppKit
import Combine

/// The menu macOS gives the Live Activities of its own island, on the notch and its circles: it hides the one clicked,
/// shows those hidden again and leads to the menu bar's settings (the user, 2027-01-01). What's in it, in what order and
/// when is as MenuBarAgent's code has it, which is an app's and can't be called, and its words are read from there.
@MainActor
enum NotchMenu {
    enum Choice: Equatable { case hide(NotchModel.Activity), show(NotchModel.Activity), settings }

    /// The menu bar's page in System Settings.
    static let settings = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!

    /// For one that can be hidden, or for none, with those hidden and their names.
    static func make(
        for activity: NotchModel.Activity?, hidden: [(activity: NotchModel.Activity, name: String)], chosen: @escaping @MainActor (Choice) -> Void
    ) -> NSMenu {
        let menu = NSMenu()
        menu.allowsContextMenuPlugIns = false
        func add(_ title: String, _ choice: Choice) { menu.addItem(Item(title) { chosen(choice) }) }
        if let activity { add(words("hideLiveActivity", else: String(localized: "Hide Live Activity")), .hide(activity)) }
        for one in hidden {
            // Japanese and Thai mark the name's place as %[tt]@.
            add(words("showLiveActivity", else: String(localized: "Show %@")).replacing(#/%(\[\w+\])?@/#, with: one.name), .show(one.activity))
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        add(words("menuBarSettings", else: String(localized: "Menu Bar Settings…")), .settings)
        return menu
    }

    /// Hidden, something that waits for an answer would wait for good.
    static func canHide(_ activity: NotchModel.Activity, in model: NotchModel) -> Bool {
        switch activity {
        case .alarm: false
        case .call: model.call?.isConnected ?? true
        default: true
        }
    }

    private static func words(_ key: String, else own: String) -> String {
        let agent = URL(filePath: "/System/Library/CoreServices/MenuBarAgent.app"), key = "liveActivity.\(key)MenuItem"
        let words = SystemNotices.words(key, table: "MenuBarCore", of: agent)
        return words == key ? own : words
    }

    private final class Item: NSMenuItem {
        private let act: @MainActor () -> Void

        init(_ title: String, _ act: @escaping @MainActor () -> Void) {
            self.act = act
            super.init(title: title, action: #selector(choose), keyEquivalent: "")
            target = self
        }

        required init(coder: NSCoder) { fatalError("Never made from a file") }

        @objc @MainActor private func choose() { act() }
    }
}

/// The Live Activities hidden from the notch's menu, the first one hidden first: out of every notch until they end, or are
/// shown again from there.
@MainActor
final class HiddenActivities: ObservableObject {
    static let shared = HiddenActivities()
    @Published private(set) var list: [NotchModel.Activity] = []

    func hide(_ activity: NotchModel.Activity) {
        if !list.contains(activity) { list.append(activity) }
    }

    func show(_ activity: NotchModel.Activity) {
        if list.contains(activity) { list.removeAll { $0 == activity } }
    }
}
