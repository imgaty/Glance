//
//  Reflection.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import Combine
import Observation
import SwiftUI

// Apple's types, found by the names Apple gave them in the programs `Library` loads, and values of theirs made from
// fields by name. Whatever Apple adds gets something ordinary; what's gone or renamed can't be made, and Glance then
// draws that pill itself.

/// A program's types that aren't generic, by name, without the program's own.
func types(in library: String) -> [String: Any.Type] {
    var count = 0, types: [String: Any.Type] = [:]
    guard let header = library_named(library), let list = swift_types(header, &count) else { return [:] }
    for i in 0..<count {
        let place = UnsafeRawPointer(list + i), offset = place.load(as: Int32.self), description = place + Int(offset & ~3)
        guard offset & 3 == 0 else { continue }
        let flags = description.load(as: UInt32.self), accessor = description + 12
        // Classes, structs and enums.
        guard flags & 0x80 == 0, (16...18).contains(flags & 31), accessor.load(as: Int32.self) != 0, let found = type_from(far(accessor)) else { continue }
        let type = unsafeBitCast(found, to: Any.Type.self)
        types[_typeName(type, qualified: true).split(separator: ".").dropFirst().joined(separator: ".")] = type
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
private func far(_ place: UnsafeRawPointer) -> UnsafeRawPointer { place + Int(place.loadUnaligned(as: Int32.self)) }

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

private func description(_ type: Any.Type) -> UnsafeRawPointer {
    unsigned_pointer(unsafeBitCast(type, to: UnsafeRawPointer.self).load(fromByteOffset: 8, as: UnsafeRawPointer.self))!
}

/// An enum's cases, in the order of their tags.
private func cases(_ type: Any.Type) -> [(name: String, carries: Any.Type?)] {
    let about = description(type)
    guard (about + 16).load(as: Int32.self) != 0 else { return [] }
    let list = far(about + 16)
    return (0..<Int(list.load(fromByteOffset: 12, as: UInt32.self))).map { i in
        let record = list + 16 + 12 * i, name = String(cString: far(record + 8).assumingMemoryBound(to: CChar.self))
        guard (record + 4).load(as: Int32.self) != 0 else { return (name, nil) }
        let mangled = far(record + 4).assumingMemoryBound(to: UInt8.self)
        // Its own bytes among the letters are followed by an offset, or a pointer.
        var length = 0
        while mangled[length] != 0 { length += (1...0x17).contains(mangled[length]) ? 5 : (0x18...0x1f).contains(mangled[length]) ? 9 : 1 }
        return (name, type_named(mangled, length, about).map { unsafeBitCast($0, to: Any.Type.self) })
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

private func value(_ type: Any.Type, at place: UnsafeRawPointer) -> Any {
    func value<T>(_: T.Type) -> Any { place.assumingMemoryBound(to: T.self).pointee }
    return _openExistential(type, do: value)
}

private func room(for type: Any.Type) -> UnsafeMutableRawPointer {
    let bytes = max(size(of: type), 16), room = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
    room.initializeMemory(as: UInt8.self, repeating: 0, count: bytes)
    return room
}

/// That case; what it carries is ordinary but for what's given.
func pick(_ type: Any.Type, _ name: String, _ given: [String: Any] = [:]) throws -> Any {
    let cases = cases(type)
    guard let tag = cases.firstIndex(where: { $0.name == name }) else { throw Missing(name: "\(type).\(name)") }
    let room = room(for: type)
    if let carries = cases[tag].carries, let value = ordinary(carries, given) { put(value, at: room) }
    set_case(room, UInt32(tag), unsafeBitCast(type, to: UnsafeRawPointer.self))
    return value(type, at: room)
}

/// One of C's enums, which keep no names.
func number(_ type: Any.Type, _ number: Int) -> Any {
    let room = room(for: type)
    room.storeBytes(of: number, as: Int.self)
    return value(type, at: room)
}

/// Nothing, zero, empty or new, or a struct of such but for the fields given. Nil for a class that isn't one of these.
func ordinary(_ type: Any.Type, _ given: [String: Any] = [:]) -> Any? {
    func nothing<T: ExpressibleByNilLiteral>(_: T.Type) -> Any { T(nilLiteral: ()) }
    func empty<T: RangeReplaceableCollection>(_: T.Type) -> Any { T() }
    func none<T: ExpressibleByDictionaryLiteral>(_: T.Type) -> Any { T() }
    if let type = type as? any ExpressibleByNilLiteral.Type { return nothing(type) }
    if let type = type as? any RangeReplaceableCollection.Type { return empty(type) }
    if let type = type as? any ExpressibleByDictionaryLiteral.Type { return none(type) }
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
    if let publishes = type as? any Publishes.Type { return ordinary(publishes.value, given).map { published($0, as: publishes.value) } }
    let room = room(for: type)
    switch unsafeBitCast(type, to: UnsafeRawPointer.self).load(as: Int.self) {
    // An enum, and a struct or a tuple.
    case 0x201:
        if let first = cases(type).first { return try? pick(type, first.name) }
    case 0x200, 0x301:
        for field in fields(type) { if let value = given[field.name] ?? ordinary(field.type, given) { put(value, at: room + field.at) } }
    default: break
    }
    return value(type, at: room)
}

/// A struct with those fields, and the rest ordinary.
func filled(_ type: Any.Type, _ given: [String: Any]) throws -> Any {
    guard let value = ordinary(type, given) else { throw Missing(name: "\(type)") }
    return value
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
        put(value, at: room + field.at)
    }
    guard let view = value(type, at: room) as? any View else { throw Missing(name: "\(type)") }
    return erased(view)
}

/// An object with those fields and the rest ordinary, never through its own initializer, nor ever let go.
func object(_ type: Any.Type, _ given: [String: Any] = [:]) throws -> AnyObject {
    guard let kind = type as? AnyClass else { throw Missing(name: "\(type)") }
    let bytes = class_getInstanceSize(kind), object = new_object(unsafeBitCast(type, to: UnsafeRawPointer.self), bytes, 15)!
    (object + 16).initializeMemory(as: UInt8.self, repeating: 0, count: bytes - 16)
    for field in fields(type) {
        if let publishes = field.type as? any Publishes.Type, let value = given[field.name] {
            put(published(value, as: publishes.value), at: object + field.at)
        } else if let value = given[field.name] ?? ordinary(field.type) {
            put(value, at: object + field.at)
        }
    }
    return Unmanaged<AnyObject>.fromOpaque(object).retain().takeUnretainedValue()
}

/// A class of Objective-C's, by name.
func object(named name: String) throws -> NSObject {
    guard let kind = NSClassFromString(name) as? NSObject.Type else { throw Missing(name: name) }
    return kind.init()
}

// MARK: - What views keep

protocol Publishes { static var value: Any.Type { get } }
extension Published: Publishes { static var value: Any.Type { Value.self } }

func published(_ value: Any, as type: Any.Type) -> Any {
    func published<T>(_: T.Type) -> Any { Published<T>(initialValue: value as! T) }
    return _openExistential(type, do: published)
}

func state<T>(_ value: T) -> Any { LazyState<T>(_initialValue: value) }

func followed(_ object: AnyObject) throws -> Any {
    func followed<T: ObservableObject>(_ object: T) -> Any { ObservedObject<T>(wrappedValue: object) }
    guard let object = object as? any ObservableObject else { throw Missing(name: "\(type(of: object))") }
    return followed(object)
}

/// Tells who follows it that it changed.
func changed(_ object: AnyObject) {
    func tell<T: ObservableObject>(_ object: T) { (object.objectWillChange as? ObservableObjectPublisher)?.send() }
    if let object = object as? any ObservableObject { tell(object) }
}

/// A view's own way to an object that's round it, and the object put there, whichever of the two kinds it is.
func around(_ type: Any.Type) throws -> Any {
    func observed<T: Observable & AnyObject>(_ type: T.Type) -> Any { Environment<T>(type) }
    func followed<T: ObservableObject>(_: T.Type) -> Any { EnvironmentObject<T>() }
    if let type = type as? any (Observable & AnyObject).Type { return observed(type) }
    guard let type = type as? any ObservableObject.Type else { throw Missing(name: "\(type)") }
    return followed(type)
}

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
