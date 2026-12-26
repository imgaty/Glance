//
//  Provider.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import ActivityKit
import ActivityUIServices
import SwiftUI

/// What one of Apple's apps gives macOS for a Live Activity of its own: a function for what's in its pill, and one for the
/// card that opens from it. They're called here as macOS calls them, for an activity that's made up, and again whenever
/// something they read has changed, so everything in both, and the room round it, is as this Mac's macOS has it.
@MainActor struct Provider {
    /// macOS's side of it, which all its apps have in common.
    static let registry: [String: Any.Type] = {
        let library = "ElementRegistryClient"
        guard dlopen("/System/Library/PrivateFrameworks/\(library).framework/\(library)", RTLD_NOW) != nil else { return [:] }
        return types(in: "/\(library)")
    }()
    private let functions: UnsafeMutableRawPointer, type: Any.Type

    /// The one in the body of an app, a scene or a view of its own.
    init(of owner: Any) throws {
        guard let found = Found("ElementRegistryViewProvider_V1", in: body(of: owner)) else { throw Missing(name: "\(Swift.type(of: owner)).provider") }
        type = Swift.type(of: found.view)
        functions = room(for: type)
        put(found.view, at: functions)
    }

    /// Both ends of the pill. `round` gives them what they'd have of their app's, and `told` what their app would have told
    /// a view, by the name of its type, of what's really going on.
    func pill(_ activity: AnyObject?, told: [String: [String: Any]] = [:], round: @escaping (AnyView) -> AnyView = { $0 }) throws -> (start: AnyView, end: AnyView) {
        func end(_ name: String) throws -> AnyView { AnyView(try Answer { try half(name, activity, told, round) }) }
        return (try end("compactLeading"), try end("compactTrailing"))
    }

    private func half(_ name: String, _ activity: AnyObject?, _ told: [String: [String: Any]], _ round: (AnyView) -> AnyView) throws -> AnyView {
        let height = Pills.height - 2 * Pills.margin
        let sizes = try filled(
            Self.registry.find("IntegratedMetrics_V1"),
            [
                "cornerRadius": height / 2, "minimumSize": CGSize(width: 0, height: height), "maximumSize": CGSize(width: Pills.widest, height: height),
                "resizeAnimation": Spring(),
            ])
        let group = try Found("IntegratedViewGroup_V1<", in: ask("integratedViewGroup", with: "ElementRegistryIntegratedContext_V1", activity, ["_integratedMetrics": sizes]))
        guard let group, let view = Mirror(reflecting: group.view).descendant(name) as? any View else { throw Missing(name: "\(type).\(name)") }
        for (name, fields) in told {
            guard let inside = Found(name, in: view), let changed = try changed(inside.view, fields) as? any View else { continue }
            return round(group.surrounding(inside.modifiers.reduce(AnyView(changed), wrapped)))
        }
        return round(group.surrounding(AnyView(view)))
    }

    /// The card, or what's in it by that name, for one whose app would show what's really going on.
    func card(_ activity: AnyObject?, only name: String? = nil, round: @escaping (AnyView) -> AnyView = { $0 }) throws -> AnyView {
        AnyView(try Answer { try whole(activity, name, round) })
    }

    private func whole(_ activity: AnyObject?, _ name: String?, _ round: (AnyView) -> AnyView) throws -> AnyView {
        let sizes = try filled(
            Self.registry.find("BannerMetrics_V1"),
            [
                "cornerRadius": Pills.card.corner, "layoutMargins": EdgeInsets(all: Pills.card.margin), "minimumSize": CGSize(width: Pills.card.width.lowerBound, height: Pills.card.height),
                "maximumSize": CGSize(width: Pills.card.width.upperBound, height: 160), "resizeAnimation": Spring(),
            ])
        let card = try ask("bannerView", with: "ElementRegistryBannerContext_V1", activity, ["_bannerMetrics": sizes])
        guard let name else { return round(card) }
        guard let inside = Found(name, in: card), let view = inside.view as? any View else { throw Missing(name: "\(type).\(name)") }
        return inside.modifiers.reduce(round(AnyView(view)), wrapped)
    }

    private func ask(_ function: String, with context: String, _ activity: AnyObject?, _ more: [String: Any] = [:]) throws -> AnyView {
        let about = try object(Self.registry.find("ElementRegistryElementInfo_V1"), ["_clientIdentifier": "tour", "_elementRepresentedData": Optional(Data()) as Any])
        var given = more.merging(["_elementRegistryElementInfo": about, "_allowsContinuousAnimation": true]) { $1 }
        if let activity { given["_activityContext"] = Optional(activity) as Any }
        let context = try object(Self.registry.find(context), given)
        return (functions + (try field(function, of: type).at)).assumingMemoryBound(to: Function.self).pointee.call(context)
    }

    /// A closure kept as a field is signed by its own type. Read bare through a pointer, it's taken for one of any type.
    private struct Function { let call: (AnyObject) -> AnyView }
}

/// What a function gives, asked again whenever something it read has changed.
@MainActor private struct Answer: View {
    private let ask: () throws -> AnyView, first: AnyView

    init(_ ask: @escaping () throws -> AnyView) throws { (self.ask, first) = (ask, try ask()) }

    var body: some View { (try? ask()) ?? first }
}

/// A struct as it is, but for these fields.
private func changed(_ value: Any, _ fields: [String: Any]) throws -> Any {
    let type = type(of: value), place = room(for: type)
    put(value, at: place)
    for (name, field) in fields { put(field, at: place + (try GlancePills.field(name, of: type).at)) }
    return GlancePills.value(type, at: place)
}

/// What macOS tells an app of a Live Activity that's on: what it's of, and where it stands.
@MainActor func activity(of attributes: Any, _ state: Any) throws -> AnyObject {
    func kind<A: ActivityAttributes>(_: A.Type) -> Any.Type { ElementLiveActivityContext<A>.self }
    guard let type = type(of: attributes) as? any ActivityAttributes.Type else { throw Missing(name: "\(type(of: attributes))") }
    return try object(kind(type), ["_attributes": attributes, "_contentState": state, "_identifier": "tour"])
}

/// A view by the start of its type's name, down through what only wraps it, and what's wrapped round it, from the inside
/// out.
@MainActor private struct Found {
    let view: Any
    private(set) var modifiers: [any ViewModifier] = []

    init?(_ name: String, in value: Any, depth: Int = 0) {
        let kind = Swift.type(of: value)
        if _typeName(kind, qualified: false).hasPrefix(name) {
            view = value
            return
        }
        guard depth < 24 else { return nil }
        // Any of its other fields may be of something that isn't there.
        let parts = Mirror(reflecting: value).children.filter { ["storage", "view", "content", "some", "value", "trueContent", "falseContent"].contains($0.label) }
        for part in parts {
            guard var found = Found(name, in: part.value, depth: depth + 1) else { continue }
            if let modifier = Mirror(reflecting: value).descendant("modifier") as? any ViewModifier { found.modifiers.append(modifier) }
            self = found
            return
        }
        guard !_typeName(kind, qualified: true).hasPrefix("Swift"), value is any View, let found = Found(name, in: body(of: value), depth: depth + 1) else { return nil }
        self = found
    }

    /// With only what's told to all that's in it, not what's done to it.
    func surrounding(_ part: AnyView) -> AnyView {
        modifiers.filter { "\(Swift.type(of: $0))".hasPrefix("_EnvironmentKeyWritingModifier") }.reduce(part, wrapped)
    }
}

@MainActor private func wrapped(_ view: AnyView, in modifier: any ViewModifier) -> AnyView {
    func wrapped<M: ViewModifier>(_ modifier: M) -> AnyView { AnyView(view.modifier(modifier)) }
    return wrapped(modifier)
}

@MainActor private func body(of owner: Any) -> Any {
    func of<V: View>(_ view: V) -> Any { view.body }
    func of<S: Scene>(scene: S) -> Any { scene.body }
    func of<A: App>(app: A) -> Any { app.body }
    if let view = owner as? any View { return of(view) }
    if let scene = owner as? any Scene { return of(scene: scene) }
    return (owner as? any App).map { of(app: $0) } ?? owner
}

extension EdgeInsets {
    fileprivate init(all margin: CGFloat) { self.init(top: margin, leading: margin, bottom: margin, trailing: margin) }
}
