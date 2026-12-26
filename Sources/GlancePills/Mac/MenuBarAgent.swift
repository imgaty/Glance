//
//  MenuBarAgent.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import Foundation

/// The code of macOS's own menu bar, as far as it's about Live Activities, to be called as `MenuBarAgent` calls it, which is
/// the program that has the real one. Its types go by their names, and its functions, which have none, by who calls them
/// (see `Code`). Nothing that reaches the real menu bar is among them.
@MainActor final class MenuBarAgent {
    /// A part of the menu bar: what makes one, tells it of a change, says what it comes to, and for the one that hears of
    /// clicks, tells it of one.
    struct Part {
        let type, input, output: Any.Type
        let start, change, give: UnsafeRawPointer, hear: UnsafeRawPointer?
    }

    /// Who has a place in it, how large each is, and the pills with what they open to.
    let places, sizes, activities: Part
    /// Has its springs go on, run for a change and be let go of after it, and says once they're over, for a group that's then
    /// complete.
    let springs: (start: UnsafeRawPointer, run: UnsafeRawPointer, free: UnsafeRawPointer, follow: UnsafeRawPointer, complete: UnsafeRawPointer)
    /// Has whatever draws a piece that's gone go too.
    let tidy: UnsafeRawPointer
    private let types: [String: Any.Type], library: UnsafePointer<mach_header_64>
    /// What makes those of its objects whose types don't say.
    private let makers: [String: UnsafeRawPointer]

    init() throws {
        let name = try Library.load("/System/Library/CoreServices/MenuBarAgent.app/Contents/MacOS/MenuBarAgent")
        guard let library = library_named(name) else { throw Missing(name: name) }
        let types = GlancePills.types(in: name, of: "MenuBarCore"), code = try Code(library)
        func giving(_ name: String) throws -> Int { try code.find(far(description(types.find(name)) + 12)) }
        /// Who works with all of these.
        func user(of names: [String]) throws -> Int {
            let users = try names.map { code.callers[try giving($0)] }
            guard let user = users.dropFirst().reduce(users[0], { $0.intersection($1) }).min() else { throw Missing(name: names[0]) }
            return user
        }

        // The menu bar makes each part, which begins with being told all there is, as later of every change. Many ask what it
        // comes to, and one tells it of a click.
        let names = ["MenuBarElementSlotArbiterComponent", "MenuBarLiveActivitySizingComponent", "MenuBarLiveActivitiesComponent"], bar = try user(of: names)
        let parts = try names.map { name in
            let own = try giving(name), start = try code.called(by: bar, after: own, -400 ... -1)
            func others(_ function: Int) -> Int { code.callers[function].filter { !(start...own).contains($0) }.count }
            guard let change = code.calls[start].first(where: { start < $0 && $0 < own && others($0) > 0 }), let give = (change + 1..<own).last(where: { others($0) > 1 })
            else { throw Missing(name: "\(name).Output") }
            let hear = (give + 1..<own).last { others($0) > 0 }
            return Part(
                type: try types.find(name), input: try types.find("\(name).Input"), output: try types.find("\(name).Output"), start: code.place(start), change: code.place(change),
                give: code.place(give), hear: hear.map(code.place))
        }
        (places, sizes, activities) = (parts[0], parts[1], parts[2])

        // What goes through a change, from what makes it all to what ends it, uses four functions of the springs' own.
        let registry = "ViewDisplayItemControllerRegistry", tracker = "ViewFrameTracker", group = "TrackedAnimationGroup", coordinator = "BackgroundAnimationCoordinator"
        let maker = try user(of: [registry, tracker]), change = try user(of: [group])
        let used = try methods(types.find(coordinator)).filter { method in code.callers[try code.find(method)].contains { maker <= $0 && $0 <= change } }
        guard used.count == 4 else { throw Missing(name: coordinator) }
        springs = (used[0], used[1], used[2], used[3], code.place(try code.called(by: change, after: code.find(used[3]))))
        let own = try giving(registry)
        guard let tidy = code.calls[change].lazy.flatMap({ code.calls[$0] }).first(where: { (own - 40..<own).contains($0) }) else { throw Missing(name: registry) }
        self.tidy = code.place(tidy)
        makers = try Dictionary(uniqueKeysWithValues: [registry, tracker].map { ($0, code.place(try code.called(by: maker, after: giving($0), -8...8))) })
        (self.types, self.library) = (types, library)
    }

    func type(_ name: String) throws -> Any.Type { try types.find(name) }

    /// One that's for others, such as a window for a pill, which then has to be able to do what's asked of it.
    func type(_ name: String, of others: Any.Type..., asking asked: String? = nil) throws -> Any.Type {
        var count = 0
        let list = swift_types(library, &count), told = try others.map { unsafeBitCast($0, to: UnsafeRawPointer.self) } + (asked.map { [try does($0, others[0]).table] } ?? [])
        for place in (0..<count).lazy.map({ UnsafeRawPointer(list! + $0) }) {
            let offset = place.load(as: Int32.self), about = place + Int(offset & ~3)
            guard offset & 3 == 0, about.load(as: UInt32.self) & 0x80 != 0, String(cString: far(about + 8).assumingMemoryBound(to: CChar.self)) == name else { continue }
            guard let type = swift_call(far(about + 12), nil, nil, nil, told[0], told.count > 1 ? told[1] : nil, nil) else { break }
            return unsafeBitCast(type, to: Any.Type.self)
        }
        throw Missing(name: name)
    }

    func does(_ asked: String, _ type: Any.Type) throws -> Conformance { try Conformance(type, asked, in: library) }

    /// With exactly these fields.
    func new(_ name: String, _ given: [String: Any] = [:]) throws -> Any { try made(types.find(name), given) }

    /// An object as it makes it itself.
    func start(_ name: String, with told: NSObject? = nil) throws -> AnyObject {
        let type = try types.find(name), told = told.map { UnsafeRawPointer(Unmanaged.passRetained($0).toOpaque()) }
        if let maker = makers[name] {
            let object = try blank(type)
            swift_call(maker, object, nil, told, nil, nil, nil)
            return Unmanaged<AnyObject>.fromOpaque(object).takeUnretainedValue()
        }
        guard let maker = methods(type).first, let object = swift_call(maker, unsafeBitCast(type, to: UnsafeRawPointer.self), nil, told, nil, nil, nil) else { throw Missing(name: name) }
        return Unmanaged<AnyObject>.fromOpaque(object).takeUnretainedValue()
    }
}

/// One of the menu bar's parts at work.
@MainActor final class MenuBarPart {
    /// What it wants to be told of a change it has taken: that it's drawn, and that its springs are over.
    struct Change { let id: Any, tellsDrawn, tellsOver: Bool }

    private let agent: MenuBarAgent, part: MenuBarAgent.Part, world: AnyObject?
    private var object: UnsafeMutableRawPointer?

    init(_ part: MenuBarAgent.Part, of agent: MenuBarAgent, in world: AnyObject? = nil) { (self.agent, self.part, self.world) = (agent, part, world) }

    /// All there is now. It begins with the first.
    func take(_ input: [String: Any]) throws -> Change {
        let input = kept(try made(part.input, input))
        return try change { change in
            if let object { return _ = swift_call(part.change, object, nil, input, change, nil, nil) }
            let object = try blank(part.type)
            self.object = object
            guard let world else { return _ = swift_call(part.start, object, nil, input, change, nil, nil) }
            _ = swift_call(part.start, object, nil, Unmanaged.passRetained(world).toOpaque(), input, change, nil)
        }
    }

    func hear(_ event: Any) throws -> Change {
        guard let hear = part.hear, let object else { throw Missing(name: "\(part.type).hear") }
        return try change { _ = swift_call(hear, object, nil, kept(event), $0, nil, nil) }
    }

    /// What's to be seen of it.
    func given() throws -> Any {
        let output = room(for: part.output)
        swift_call(part.give, object, output, nil, nil, nil, nil)
        return value(part.output, at: output)
    }

    private func change(_ go: (UnsafeMutableRawPointer) throws -> Void) throws -> Change {
        // What it would have done besides is of no matter, so it may be of any type.
        let type = try agent.type("ComponentActionUpdateTransaction", of: Int.self, Int.self), change = kept(try made(type))
        try go(change)
        let taken = value(type, at: change)
        return Change(
            id: try get(taken, "id.rawValue"), tellsDrawn: try get(taken, "needsLayoutCompletionEvent") as? Bool == true, tellsOver: try get(taken, "needsAnimationCompletionEvent") as? Bool == true)
    }
}
