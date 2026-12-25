//
//  Library.swift
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

import CommonCrypto
import Foundation

/// Apple's own pill apps, loaded as libraries so what draws their pills can be called. A program can't be loaded as it is, so
/// a copy is made of the one this macOS has, again with every new macOS, and nothing of Apple's comes with Glance.
enum Library {
    enum Failure: Error { case unreadable, refused(String) }

    static let folder: URL = {
        // "Version 27.4 (Build 26D5036l)"
        let build = ProcessInfo.processInfo.operatingSystemVersionString.components(separatedBy: "Build ").last!.filter { $0.isLetter || $0.isNumber }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "dev.vibe.Glance/Pills/\(build)", directoryHint: .isDirectory)
    }()

    /// Loads the program at `path`; its types are then found by its name.
    static func load(_ path: String) throws -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent + ".dylib", file = folder.appending(path: name)
        if !FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try copy(of: path).write(to: file, options: .atomic)
        }
        guard dlopen(file.path, RTLD_NOW) != nil else { throw Failure.refused(String(cString: dlerror())) }
        return "/" + name
    }

    private static func copy(of path: String) throws -> Data {
        guard let whole = try? Data(contentsOf: URL(fileURLWithPath: path)), whole.count > 4096 else { throw Failure.unreadable }
        var bytes = [UInt8](whole)
        func big(_ o: Int) -> Int { bytes[o..<o + 4].reduce(0) { $0 << 8 | Int($1) } }
        if big(0) == 0xcafe_babe {
            guard let slice = (0..<big(4)).map({ 8 + 20 * $0 }).first(where: { big($0) == 0x0100_000c && big($0 + 4) & 0xff_ffff == 2 }) else { throw Failure.unreadable }
            bytes = Array(bytes[big(slice + 8)..<big(slice + 8) + big(slice + 12)])
        }
        func at<T: FixedWidthInteger>(_ o: Int, _: T.Type) -> Int { bytes.withUnsafeBytes { Int(truncatingIfNeeded: $0.loadUnaligned(fromByteOffset: o, as: T.self)) } }
        func put<T: FixedWidthInteger>(_ value: Int, _ o: Int, _: T.Type) { bytes.withUnsafeMutableBytes { $0.storeBytes(of: T(truncatingIfNeeded: value), toByteOffset: o, as: T.self) } }
        guard at(0, UInt32.self) == 0xfeed_facf else { throw Failure.unreadable }

        var place = 32, signature = 0, links = 0, text = 0
        let count = at(16, UInt32.self), size = at(20, UInt32.self)
        for _ in 0..<count {
            let kind = at(place, UInt32.self)
            if kind == 0x19 {
                switch String(decoding: bytes[place + 8..<place + 24].prefix { $0 != 0 }, as: UTF8.self) {
                case "__PAGEZERO":
                    put(0x1_0000_0000 - 0x4000, place + 24, UInt64.self)
                    put(0x4000, place + 32, UInt64.self)
                case "__LINKEDIT": links = place
                case "__TEXT": text = at(place + 48, UInt64.self)
                default: break
                }
            } else if kind == 0x1d {
                signature = place
            }
            place += at(place + 4, UInt32.self)
        }
        guard signature > 0, links > 0, bytes[32 + size..<32 + size + 40].allSatisfy({ $0 == 0 }) else { throw Failure.unreadable }
        // A library, with the name one must have.
        let name = Array("/lib.dylib".utf8) + [UInt8](repeating: 0, count: 6)
        for (n, word) in [0xd, 24 + name.count, 24, 2, 0x10000, 0x10000].enumerated() { put(word, 32 + size + 4 * n, UInt32.self) }
        bytes.replaceSubrange(56 + size..<56 + size + name.count, with: name)
        put(6, 12, UInt32.self)
        put(count + 1, 16, UInt32.self)
        put(size + 24 + name.count, 20, UInt32.self)
        put(at(24, UInt32.self) & ~0x20_0000 | 0x10_0000, 24, UInt32.self)

        // Signed as `codesign --sign -` does it: a hash of every page, by nobody in particular.
        let end = at(signature + 8, UInt32.self), page = 4096, pages = (end + page - 1) / page, id = Array("dev.vibe.Glance.pill\0".utf8)
        let hashes = 88 + id.count, directory = hashes + pages * 32, total = 20 + directory, room = (total + 15) / 16 * 16, start = at(links + 40, UInt64.self)
        put(room, signature + 12, UInt32.self)
        put(end - start + room, links + 48, UInt64.self)
        put((end - start + room + 0x3fff) / 0x4000 * 0x4000, links + 32, UInt64.self)
        func words(_ list: [Int]) -> [UInt8] { list.flatMap { v in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: v >> $0) } } }
        var tail = words([0xfade_0cc0, total, 1, 0, 20, 0xfade_0c02, directory, 0x20400, 2, hashes, 88, 0, pages, end])
        tail += [32, 2, 0, 12] + [UInt8](repeating: 0, count: 32) + words([text >> 32, text]) + [UInt8](repeating: 0, count: 8) + id
        bytes.removeSubrange(end...)
        bytes.withUnsafeBytes { all in
            for n in 0..<pages {
                var hash = [UInt8](repeating: 0, count: 32)
                CC_SHA256(all.baseAddress! + n * page, CC_LONG(min(page, end - n * page)), &hash)
                tail += hash
            }
        }
        return Data(bytes + tail + [UInt8](repeating: 0, count: room - total))
    }
}
