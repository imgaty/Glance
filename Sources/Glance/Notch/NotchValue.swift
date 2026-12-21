//
//  NotchValue.swift
//  Glance
//
//  Created by Gaty on 21/12/2026.
//

import Combine
import SwiftUI

/// A value the notch is drawn from. As `@Published`, it has the notch drawn again when set, but only
/// if it changes: set to what it already was, `@Published` draws it all again, and one click set
/// enough of them to hold up the opening (2026-12-21). Read, it's only the value, where
/// `@Published` looks up how to read it each time, dozens of times a frame.
@MainActor
@propertyWrapper
struct NotchValue<Value: Equatable> {
    private var value: Value
    private var watched: CurrentValueSubject<Value, Never>?

    init(wrappedValue: Value) { value = wrappedValue }

    @available(*, unavailable, message: "Only in an observable object")
    var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }

    /// What it is now, then each change just before it's made, as `@Published` tells it.
    var projectedValue: CurrentValueSubject<Value, Never> {
        mutating get {
            if let watched { return watched }
            let subject = CurrentValueSubject<Value, Never>(value)
            watched = subject
            return subject
        }
    }

    static subscript<Owner: ObservableObject>(
        _enclosingInstance owner: Owner,
        wrapped _: ReferenceWritableKeyPath<Owner, Value>,
        storage storage: ReferenceWritableKeyPath<Owner, Self>
    ) -> Value where Owner.ObjectWillChangePublisher == ObservableObjectPublisher {
        get { owner[keyPath: storage].value }
        set {
            guard owner[keyPath: storage].value != newValue else { return }
            owner.objectWillChange.send()
            owner[keyPath: storage].watched?.send(newValue)
            owner[keyPath: storage].value = newValue
        }
    }
}
