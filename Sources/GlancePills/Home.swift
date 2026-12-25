//
//  Home.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import Foundation

/// Apple's views look for their drawings and words in the app they're part of: while they're drawn here, that's what they're told
/// they're in, and what the copy of their program is part of.
enum Home {
    nonisolated(unsafe) private static var bundle: Bundle?

    static func be(_ app: String) {
        if bundle == nil { answer() }
        bundle = Bundle(path: app)
    }

    private static func answer() {
        let real = Bundle.main, copies = Library.folder.path
        if let was = class_getClassMethod(Bundle.self, NSSelectorFromString("mainBundle")) {
            let block: @convention(block) (AnyObject) -> Bundle = { _ in bundle ?? real }
            method_setImplementation(was, imp_implementationWithBlock(block))
        }
        if let was = class_getClassMethod(Bundle.self, NSSelectorFromString("bundleForClass:")) {
            typealias Ask = @convention(c) (AnyObject, Selector, AnyClass) -> Bundle
            let before = unsafeBitCast(method_getImplementation(was), to: Ask.self), name = NSSelectorFromString("bundleForClass:")
            let block: @convention(block) (AnyObject, AnyClass) -> Bundle = { me, of in
                if let bundle, let image = class_getImageName(of), String(cString: image).hasPrefix(copies) { return bundle }
                return before(me, name, of)
            }
            method_setImplementation(was, imp_implementationWithBlock(block))
        }
    }
}
