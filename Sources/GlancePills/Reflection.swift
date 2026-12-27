//
//  Reflection.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import Combine
import MachO
import Observation
import SwiftUI

// Apple's types, found by the names Apple gave them in the programs `Library` loads, and values of theirs made from
// fields by name. Whatever Apple adds gets something ordinary; what's gone or renamed can't be made, and that pill doesn't
// show (`MacActivitiesTests` tells which).

/// A program's types that aren't generic, by name, without the program's own: all of them, or those of one of its modules.
func types(in library: String, of module: String? = nil) -> [String: Any.Type] {
    var count = 0, types: [String: Any.Type] = [:]
    guard let header = library_named(library), let list = swift_types(header, &count) else { return [:] }
    for i in 0..<count {
        let place = UnsafeRawPointer(list + i), offset = place.load(as: Int32.self), description = place + Int(offset & ~3)
        guard offset & 3 == 0 else { continue }
        let flags = description.load(as: UInt32.self), accessor = description + 12
        // Classes, structs and enums.
        guard flags & 0x80 == 0, (16...18).contains(flags & 31), accessor.load(as: Int32.self) != 0, let found = type_from(far(accessor)) else { continue }
        let type = unsafeBitCast(found, to: Any.Type.self), name = _typeName(type, qualified: true).split(separator: ".")
        if module == nil || name[0] == module! { types[name.dropFirst().joined(separator: ".")] = type }
    }
    return types
}

struct Missing: Error { let name: String }

extension [String: Any.Type] {
    func find(_ name: String) throws -> Any.Type {
        // A private one's name has where it is in front, in parentheses.
        guard let type = self[name] ?? first(where: { $0.key.hasSuffix(").\(name)") })?.value ?? first(where: { $0.key.hasSuffix(".\(name)") })?.value else {
            throw Missing(name: name)
        }
        return type
    }
}

/// What an offset kept at a place leads to.
func far(_ place: UnsafeRawPointer) -> UnsafeRawPointer { place + Int(place.loadUnaligned(as: Int32.self)) }

// MARK: - Fields and cases

private struct FieldInfo {
    var name: UnsafePointer<CChar>?
    var free: (@convention(c) (UnsafePointer<CChar>?) -> Void)?
    var isStrong = false, isVar = false
}
@_silgen_name("swift_reflectionMirror_recursiveCount") private func fieldCount(_: Any.Type) -> Int
@_silgen_name("swift_reflectionMirror_recursiveChildMetadata") private func fieldType(_: Any.Type, index: Int, fieldMetadata: UnsafeMutablePointer<FieldInfo>) -> Any.Type
@_silgen_name("swift_reflectionMirror_recursiveChildOffset") private func fieldOffset(_: Any.Type, index: Int) -> Int

func fields(_ type: Any.Type) -> [(name: String, at: Int, type: Any.Type)] {
    (0..<fieldCount(type)).map { i in
        var info = FieldInfo()
        let type_ = fieldType(type, index: i, fieldMetadata: &info)
        return (info.name.map { String(cString: $0) } ?? "", fieldOffset(type, index: i), type_)
    }
}

func field(_ name: String, of type: Any.Type) throws -> (at: Int, type: Any.Type) {
    guard let field = fields(type).first(where: { $0.name == name }) else { throw Missing(name: "\(type).\(name)") }
    return (field.at, field.type)
}

func description(_ type: Any.Type) -> UnsafeRawPointer {
    unsigned_pointer(unsafeBitCast(type, to: UnsafeRawPointer.self).load(fromByteOffset: type is AnyClass ? 64 : 8, as: UnsafeRawPointer.self))!
}

/// An enum's cases, in the order of their tags.
private func cases(_ type: Any.Type) -> [(name: String, carries: Any.Type?, isBoxed: Bool)] {
    let about = description(type)
    guard (about + 16).load(as: Int32.self) != 0 else { return [] }
    let list = far(about + 16)
    return (0..<Int(list.load(fromByteOffset: 12, as: UInt32.self))).map { i in
        let record = list + 16 + 12 * i, name = String(cString: far(record + 8).assumingMemoryBound(to: CChar.self))
        guard (record + 4).load(as: Int32.self) != 0 else { return (name, nil, false) }
        let mangled = far(record + 4).assumingMemoryBound(to: UInt8.self)
        // Its own bytes among the letters are followed by an offset, or a pointer.
        var length = 0
        while mangled[length] != 0 { length += (1...0x17).contains(mangled[length]) ? 5 : (0x18...0x1f).contains(mangled[length]) ? 9 : 1 }
        return (name, type_named(mangled, length, about).map { unsafeBitCast($0, to: Any.Type.self) }, record.load(as: UInt32.self) & 1 != 0)
    }
}

// MARK: - Values

func size(of type: Any.Type) -> Int {
    func size<T>(_: T.Type) -> Int { MemoryLayout<T>.stride }
    return _openExistential(type, do: size)
}

func put(_ value: Any, at place: UnsafeMutableRawPointer) {
    func put<T>(_ value: T) { place.initializeMemory(as: T.self, to: value) }
    _openExistential(value, do: put)
}

/// For a field that takes any of several types, which keeps more than the value.
func put(_ value: Any, as type: Any.Type, at place: UnsafeMutableRawPointer) {
    func put<T>(_: T.Type) { if let value = value as? T { place.initializeMemory(as: T.self, to: value) } }
    unsafeBitCast(type, to: UnsafeRawPointer.self).load(as: Int.self) == 0x303 ? _openExistential(type, do: put) : GlancePills.put(value, at: place)
}

/// A place of its own for it.
func kept(_ value: Any) -> UnsafeMutableRawPointer {
    let room = room(for: type(of: value))
    put(value, at: room)
    return room
}

func value(_ type: Any.Type, at place: UnsafeRawPointer) -> Any {
    // One that may be of any of several types is only itself once it's out of what says which.
    func value<T>(_: T.Type) -> Any { unwrapped(place.assumingMemoryBound(to: T.self).pointee) }
    return _openExistential(type, do: value)
}

func unwrapped(_ value: Any) -> Any {
    func unwrapped<T>(_: T.Type) -> Any { (value as? T).map { $0 as Any } ?? value }
    return _openExistential(Swift.type(of: value), do: unwrapped)
}

func room(for type: Any.Type) -> UnsafeMutableRawPointer {
    let bytes = max(size(of: type), 16), room = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
    room.initializeMemory(as: UInt8.self, repeating: 0, count: bytes)
    return room
}

/// That case; what it carries is ordinary but for what's given.
func pick(_ type: Any.Type, _ name: String, _ given: [String: Any] = [:], holding held: Any? = nil) throws -> Any {
    let cases = cases(type)
    guard let tag = cases.firstIndex(where: { $0.name == name }) else { throw Missing(name: "\(type).\(name)") }
    let room = room(for: type)
    if let carries = cases[tag].carries, let value = held ?? ordinary(carries, given) {
        if cases[tag].isBoxed {
            let box = new_box(unsafeBitCast(carries, to: UnsafeRawPointer.self))
            put(value, as: carries, at: box.value)
            room.storeBytes(of: box.object, as: UnsafeMutableRawPointer.self)
        } else {
            put(value, as: carries, at: room)
        }
    }
    set_case(room, UInt32(tag), unsafeBitCast(type, to: UnsafeRawPointer.self))
    return value(type, at: room)
}

/// One of C's enums, which keep no names.
func number(_ type: Any.Type, _ number: Int) -> Any {
    let room = room(for: type)
    room.storeBytes(of: number, as: Int.self)
    return value(type, at: room)
}

/// Each of an enum's that carries nothing.
func all(_ type: Any.Type) throws -> [Any] { try cases(type).filter { $0.carries == nil }.map { try pick(type, $0.name) } }

/// Nothing, zero, empty or new, or a struct of such but for the fields given. Nil for a class that isn't one of these.
func ordinary(_ type: Any.Type, _ given: [String: Any] = [:]) -> Any? {
    func nothing<T: ExpressibleByNilLiteral>(_: T.Type) -> Any { T(nilLiteral: ()) }
    func empty<T: RangeReplaceableCollection>(_: T.Type) -> Any { T() }
    func none<T: ExpressibleByDictionaryLiteral>(_: T.Type) -> Any { T() }
    func bare<T: SetAlgebra>(_: T.Type) -> Any { T() }
    if let type = type as? any ExpressibleByNilLiteral.Type { return nothing(type) }
    if let type = type as? any RangeReplaceableCollection.Type { return empty(type) }
    if let type = type as? any ExpressibleByDictionaryLiteral.Type { return none(type) }
    if let type = type as? any SetAlgebra.Type { return bare(type) }
    switch type {
    case is Bool.Type: return false
    case is Date.Type: return Date.now
    case is Progress.Type: return Progress(totalUnitCount: 100)
    case is URL.Type: return URL(fileURLWithPath: "/")
    case is UUID.Type: return UUID()
    case is ObservationRegistrar.Type: return ObservationRegistrar()
    case is AnyClass: return nil
    default: break
    }
    if let keeps = type as? any Keeps.Type { return ordinary(keeps.value, given).flatMap(keeps.keeping) }
    if let publishes = type as? any Publishes.Type { return ordinary(publishes.value, given).map { published($0, as: publishes.value) } }
    let room = room(for: type)
    switch unsafeBitCast(type, to: UnsafeRawPointer.self).load(as: Int.self) {
    // Any of several types, which one not known.
    case 0x303: return nil
    // An enum, and a struct or a tuple.
    case 0x201:
        if let first = cases(type).first { return try? pick(type, first.name) }
    case 0x200, 0x301:
        for field in fields(type) { if let value = given[field.name] ?? ordinary(field.type, given) { put(value, as: field.type, at: room + field.at) } }
    default: break
    }
    return value(type, at: room)
}

/// A struct with those fields, and the rest ordinary.
func filled(_ type: Any.Type, _ given: [String: Any]) throws -> Any {
    guard let value = ordinary(type, given) else { throw Missing(name: "\(type)") }
    return value
}

/// One with exactly those fields, each as its own type, and the rest ordinary. Where a field is gone, or of another type
/// now, there's none. In an object, or if so said, one that can't be ordinary has nothing at all in it.
func made(_ type: Any.Type, _ given: [String: Any] = [:], unsure: Bool = false) throws -> Any {
    let fields = fields(type)
    if let gone = given.keys.first(where: { name in !fields.contains { $0.name == name } }) { throw Missing(name: "\(type).\(gone)") }
    let given = try Dictionary(uniqueKeysWithValues: fields.compactMap { field in try given[field.name].map { (field.name, try fit($0, field.type)) } })
    if type is AnyClass { return try object(type, given) }
    let room = room(for: type)
    for field in fields {
        guard let value = given[field.name] ?? ordinary(field.type) else {
            if unsure { continue }
            throw Missing(name: "\(type).\(field.name)")
        }
        put(value, as: field.type, at: room + field.at)
    }
    return value(type, at: room)
}

/// It as that type, such as in an optional, or as the other of Swift's two for the same number.
private func fit(_ value: Any, _ type: Any.Type) throws -> Any {
    func fit<T>(_: T.Type) -> Any? { (value as? T ?? (value as? Double).flatMap { CGFloat($0) as? T } ?? (value as? CGFloat).flatMap { Double($0) as? T }).map { $0 as Any } }
    guard let fitting = _openExistential(type, do: fit) else { throw Missing(name: "\(type) of \(Swift.type(of: value))") }
    return fitting
}

/// What's in it, through its fields by their names, such as "content.standard", and out of any optional.
func get(_ value: Any, _ path: String) throws -> Any {
    try path.split(separator: ".").reduce(value) { value, name in
        let type = type(of: value), place = room(for: type), field = try field(String(name), of: type)
        put(value, at: place)
        let inside = type is AnyClass ? place.load(as: UnsafeMutableRawPointer.self) : place
        let found = GlancePills.value(field.type, at: inside + field.at), mirror = Mirror(reflecting: found)
        return mirror.displayStyle == .optional ? mirror.children.first.map { unwrapped($0.value) } ?? found : found
    }
}

/// It as it is, but for one of its fields, however deep.
func set(_ value: Any, _ path: String, to new: Any) throws -> Any {
    let whole = type(of: value), room = room(for: whole)
    put(value, at: room)
    let place = try path.split(separator: ".").reduce((at: 0, type: whole as Any.Type)) {
        let next = try field(String($1), of: $0.type)
        return ($0.at + next.at, next.type)
    }
    put(try fit(new, place.type), as: place.type, at: room + place.at)
    return GlancePills.value(whole, at: room)
}

/// The type of a field, through those of others, and out of any optional.
func kind(_ path: String, of type: Any.Type) throws -> Any.Type {
    try path.split(separator: ".").reduce(type) {
        let found = try field(String($1), of: $0).type
        return (found as? any Holds.Type)?.held ?? found
    }
}
/// The type of what's in a list or a dictionary of that type.
func held(in type: Any.Type) throws -> Any.Type {
    guard let type = type as? any Lists.Type else { throw Missing(name: "\(type)") }
    return type.listed
}
private protocol Lists { static var listed: Any.Type { get } }
extension Array: Lists { static var listed: Any.Type { Element.self } }
extension Dictionary: Lists { static var listed: Any.Type { Value.self } }
private protocol Holds { static var held: Any.Type { get } }
extension Optional: Holds { static var held: Any.Type { Wrapped.self } }

/// A dictionary, or whatever else is written as one.
func dictionary(_ type: Any.Type, _ pairs: [(Any, Any)]) throws -> Any {
    func dictionary<T: ExpressibleByDictionaryLiteral>(_: T.Type) throws -> Any {
        let pairs = try pairs.map { (try fit($0, T.Key.self) as! T.Key, try fit($1, T.Value.self) as! T.Value) }
        // Swift has no way to write one of as many as there are.
        return unsafeBitCast(T.init(dictionaryLiteral:), to: (([(T.Key, T.Value)]) -> T).self)(pairs)
    }
    guard let type = type as? any ExpressibleByDictionaryLiteral.Type else { throw Missing(name: "\(type)") }
    return try dictionary(type)
}

/// What's in one, in its order.
func pairs(_ dictionary: Any) -> [(key: Any, value: Any)] {
    Mirror(reflecting: dictionary).children.compactMap {
        let pair = Mirror(reflecting: $0.value).children.map { unwrapped($0.value) }
        return pair.count == 2 ? (pair[0], pair[1]) : nil
    }
}

/// It, as an optional of its own type.
func optional(_ value: Any) -> Any {
    func optional<T>(_ value: T) -> Any { Optional(value) as Any }
    return _openExistential(value, do: optional)
}

/// A view with those fields, which has to have them.
func view(_ type: Any.Type, _ given: [String: Any]) throws -> AnyView {
    func erased<V: View>(_ view: V) -> AnyView { AnyView(erasing: view) }
    let room = room(for: type)
    for field in fields(type) {
        guard let value = given[field.name] ?? ordinary(field.type) else { throw Missing(name: "\(type).\(field.name)") }
        put(value, as: field.type, at: room + field.at)
    }
    guard let view = value(type, at: room) as? any View else { throw Missing(name: "\(type)") }
    return erased(view)
}

/// Room for an object, with nothing in it.
func blank(_ type: Any.Type) throws -> UnsafeMutableRawPointer {
    guard let kind = type as? AnyClass else { throw Missing(name: "\(type)") }
    let bytes = class_getInstanceSize(kind), object = new_object(unsafeBitCast(type, to: UnsafeRawPointer.self), bytes, 15)!
    (object + 16).initializeMemory(as: UInt8.self, repeating: 0, count: bytes - 16)
    return object
}

/// An object with those fields and the rest ordinary, never through its own initializer, nor ever let go.
func object(_ type: Any.Type, _ given: [String: Any] = [:]) throws -> AnyObject {
    let object = try blank(type)
    for field in fields(type) {
        if let publishes = field.type as? any Publishes.Type, let value = given[field.name] {
            put(published(value, as: publishes.value), at: object + field.at)
        } else if let value = given[field.name] ?? ordinary(field.type) {
            put(value, as: field.type, at: object + field.at)
        }
    }
    return Unmanaged<AnyObject>.fromOpaque(object).retain().takeUnretainedValue()
}

/// A class of Objective-C's, by name.
func object(named name: String) throws -> NSObject {
    guard let kind = NSClassFromString(name) as? NSObject.Type else { throw Missing(name: name) }
    return kind.init()
}

/// The same, made of something by a way of its own for that.
func object(named name: String, _ make: String, _ given: Any) throws -> NSObject {
    let new = (NSClassFromString(name) as? NSObject.Type)?.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject, make = NSSelectorFromString(make)
    guard let new, new.responds(to: make), let made = new.perform(make, with: given)?.takeUnretainedValue() as? NSObject else { throw Missing(name: name) }
    return made
}

// MARK: - Functions

/// A class's own, as its description lists them. Those the program has no use for are missing.
func methods(_ type: Any.Type) -> [UnsafeRawPointer] {
    let about = description(type), flags = about.load(as: UInt32.self) >> 16
    // One that's of its own program only, and has nothing in front of the list.
    guard flags == 0x8000 else { return [] }
    return (0..<Int(about.load(fromByteOffset: 48, as: UInt32.self))).compactMap {
        let offset = about + 52 + 8 * $0 + 4
        return offset.load(as: Int32.self) == 0 ? nil : far(offset)
    }
}

/// What a type does of what a protocol asks for: the functions, in its order.
struct Conformance {
    let type: UnsafeRawPointer, table: UnsafeRawPointer
    private let methods: [UnsafeRawPointer]

    init(_ type: Any.Type, _ name: String, in library: UnsafePointer<mach_header_64>) throws {
        var count = 0
        let list = swift_protocols(library, &count)
        let found = (0..<count).lazy.map { UnsafeRawPointer(list! + $0) }.map { $0 + Int($0.load(as: Int32.self) & ~1) }
        self.type = unsafeBitCast(type, to: UnsafeRawPointer.self)
        guard let about = found.first(where: { String(cString: far($0 + 8).assumingMemoryBound(to: CChar.self)) == name }), let table = swift_does(self.type, about) else {
            throw Missing(name: "\(type): \(name)")
        }
        self.table = table
        // After what it says of itself, three words for each thing it asks of its types.
        let asked = about + 24 + 12 * Int(about.load(fromByteOffset: 12, as: UInt32.self))
        methods = (0..<Int(about.load(fromByteOffset: 16, as: UInt32.self))).filter { (asked + 8 * $0).load(as: UInt32.self) & 15 == 1 }.map {
            (table + 8 * ($0 + 1)).load(as: UnsafeRawPointer.self)
        }
    }

    func call(_ method: Int, of value: UnsafeRawPointer, _ one: UnsafeRawPointer, _ two: UnsafeRawPointer? = nil, giving result: UnsafeMutableRawPointer? = nil) {
        // A function that's told one thing has the type and the table right after that.
        if let two { swift_call(methods[method], value, result, one, two, type, table) } else { swift_call(methods[method], value, result, one, type, table, nil) }
    }
}

// MARK: - What views keep

protocol Publishes { static var value: Any.Type { get } }
extension Published: Publishes { static var value: Any.Type { Value.self } }

/// What a view keeps for itself.
protocol Keeps {
    static var value: Any.Type { get }
    static func keeping(_ value: Any) -> Any?
}
extension State: Keeps {
    static var value: Any.Type { Value.self }
    static func keeping(_ value: Any) -> Any? { (value as? Value).map { State(initialValue: $0) } }
}
extension LazyState: Keeps {
    static var value: Any.Type { Value.self }
    static func keeping(_ value: Any) -> Any? { (value as? Value).map { LazyState(_initialValue: $0) } }
}

func published(_ value: Any, as type: Any.Type) -> Any {
    func published<T>(_: T.Type) -> Any { Published<T>(initialValue: value as! T) }
    return _openExistential(type, do: published)
}

func state<T>(_ value: T) -> Any { LazyState<T>(_initialValue: value) }

/// An object as a view, a scene or an app keeps one of its own: of the older kind, and of the newer.
func owned(_ object: AnyObject) throws -> Any {
    func owned<T: ObservableObject>(_ object: T) -> Any { StateObject<T>(wrappedValue: object) }
    guard let object = object as? any ObservableObject else { throw Missing(name: "\(type(of: object))") }
    return owned(object)
}

func lazily(_ object: AnyObject) throws -> Any {
    func lazily<T: Observable & AnyObject>(_ object: T) -> Any { state(object) }
    guard let object = object as? any (Observable & AnyObject) else { throw Missing(name: "\(type(of: object))") }
    return lazily(object)
}

/// These as a list of their own type, or as a set.
func list(_ all: [Any], as type: Any.Type) throws -> Any {
    func set<T: SetAlgebra>(_: T.Type) -> Any? { (all as? [T.Element]).map { T($0) } }
    if let type = type as? any SetAlgebra.Type, let set = set(type) { return set }
    func list<T>(_: T.Type) -> Any? { (all as? T).map { $0 as Any } }
    guard let list = _openExistential(type, do: list) else { throw Missing(name: "\(type)") }
    return list
}

/// Tells who follows it that it changed.
func changed(_ object: AnyObject) {
    func tell<T: ObservableObject>(_ object: T) { (object.objectWillChange as? ObservableObjectPublisher)?.send() }
    if let object = object as? any ObservableObject { tell(object) }
}

/// With an object round it for a view that asks for one, of either kind.
extension AnyView {
    func around(_ object: AnyObject) -> AnyView {
        func observed<T: Observable & AnyObject>(_ object: T) -> AnyView { AnyView(erasing: environment(object)) }
        func followed<T: ObservableObject>(_ object: T) -> AnyView { AnyView(erasing: environmentObject(object)) }
        if let object = object as? any (Observable & AnyObject) { return observed(object) }
        return (object as? any ObservableObject).map { followed($0) } ?? self
    }
}

/// A value as if it came from what's round the view.
func surroundings(_ value: Any) -> Any {
    func surroundings<T>(_ value: T) -> Any {
        given[ObjectIdentifier(T.self)] = value
        return Environment<T>(\.[Given<T>()])
    }
    return _openExistential(value, do: surroundings)
}
private struct Given<T>: Hashable {}
nonisolated(unsafe) private var given: [ObjectIdentifier: Any] = [:]
extension EnvironmentValues { fileprivate subscript<T>(_: Given<T>) -> T { given[ObjectIdentifier(T.self)] as! T } }
