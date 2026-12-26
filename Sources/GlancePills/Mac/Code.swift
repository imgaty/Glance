//
//  Code.swift
//  GlancePills
//
//  Created by Gaty on 26/12/2026.
//

import Foundation
import MachO

/// Which of a program's functions call which, by their place among them. Apple's have no names in it, but the one that gives
/// a type is known by the type's, and those that work with a type are written just before that one. So the others are found
/// from there, by who calls whom, wherever an update of macOS has put them (see `MenuBarAgent`).
struct Code {
    private let starts: [UInt]
    /// In the order they're called in, and as often.
    private(set) var calls: [[Int]]
    private(set) var callers: [Set<Int>]

    init(_ library: UnsafePointer<mach_header_64>) throws {
        let base = UnsafeRawPointer(library)
        var place = base + MemoryLayout<mach_header_64>.size, list = 0..<0, start: UInt64 = 0, links: UInt64 = 0
        for _ in 0..<library.pointee.ncmds {
            let command = place.load(as: load_command.self)
            switch Int32(bitPattern: command.cmd) {
            case LC_SEGMENT_64:
                let segment = place.load(as: segment_command_64.self)
                if segment.fileoff == 0, segment.filesize > 0 { start = segment.vmaddr }
                // The last one has what's only for finding things.
                links = segment.vmaddr &- segment.fileoff
            case LC_FUNCTION_STARTS:
                let data = place.load(as: linkedit_data_command.self)
                list = Int(data.dataoff)..<Int(data.dataoff + data.datasize)
            default: break
            }
            place += Int(command.cmdsize)
        }
        var size: UInt = 0
        guard !list.isEmpty, let text = getsectiondata(library, "__TEXT", "__text", &size) else { throw Missing(name: "functions") }
        let first = UInt(bitPattern: text), end = first + size, whole = UInt(bitPattern: base)

        // Each as far from the last as the list says, seven bits at a time.
        var starts: [UInt] = [], at = whole, far: UInt = 0, bits: UInt = 0
        for offset in list {
            let byte = (base + Int(links - start) + offset).load(as: UInt8.self)
            far |= UInt(byte & 0x7f) << bits
            bits += 7
            guard byte & 0x80 == 0 else { continue }
            at += far
            if far > 0, (first..<end).contains(at) { starts.append(at) }
            (far, bits) = (0, 0)
        }
        self.starts = starts
        (calls, callers) = (Array(repeating: [], count: starts.count), Array(repeating: [], count: starts.count))
        for (n, start) in starts.enumerated() {
            for place in stride(from: start, to: n + 1 < starts.count ? starts[n + 1] : end, by: 4) {
                let word = UnsafeRawPointer(bitPattern: place)!.load(as: UInt32.self)
                // One that comes back, and one that's the last thing done.
                guard word >> 26 == 0x25 || word >> 26 == 0x05, let called = self[place &+ UInt(bitPattern: Int(Int32(bitPattern: word << 6) >> 4))], called != n else { continue }
                calls[n].append(called)
                callers[called].insert(n)
            }
        }
    }

    /// The one that begins there.
    private subscript(place: UInt) -> Int? {
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] < place { low = middle + 1 } else { high = middle }
        }
        return low < starts.count && starts[low] == place ? low : nil
    }

    func find(_ function: UnsafeRawPointer) throws -> Int {
        guard let found = self[UInt(bitPattern: function)] else { throw Missing(name: "function") }
        return found
    }

    func place(_ function: Int) -> UnsafeRawPointer { UnsafeRawPointer(bitPattern: starts[function])! }

    /// The first that `caller` calls once it has called `known`, or of those that are so far from it.
    func called(by caller: Int, after known: Int, _ far: ClosedRange<Int>? = nil) throws -> Int {
        guard let found = calls[caller].drop(while: { $0 != known }).first(where: { $0 != known && far?.contains($0 - known) != false }) else { throw Missing(name: "function") }
        return found
    }
}
