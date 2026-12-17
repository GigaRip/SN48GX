// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// What is on the stack, in full and without rounding. The display shows four levels at most
/// and cuts long objects short, so this has a copy of the calculator write it all out as text.
/// The calculator itself is left alone.
struct StackContents: Equatable {
    /// The most levels that are written out.
    static let mostLevels = 20

    let depth: Int
    /// Level 1 first.
    let levels: [String]
}

extension StackContents {
    private static let start = "SN48Q:", separator = "\u{1F}", end = "\u{1E}"
    /// The quotes are put round strings here, as →STR leaves them off.
    private static let program = """
        « STD DEPTH →LIST 'SNL' STO "\(start)" SNL SIZE →STR + 31 CHR + \
        IF SNL SIZE THEN SNL SIZE DUP \(mostLevels - 1) - 1 MAX FOR I \
        SNL I GET DUP TYPE IF 2 == THEN 34 CHR SWAP + 34 CHR + ELSE →STR END + 31 CHR + -1 STEP END 30 CHR +
        """

    /// Nothing if the calculator is busy, or hasn't the memory to write its stack out. `copy`
    /// must be a copy, as this works it by its keys.
    init?(ofCopy copy: Saturn) {
        guard copy.state.asleep, let keys = try? Typing.keys(for: Self.program) else { return nil }
        if !copy.hardware.isOn { copy.press([.on]) }
        // The second clears an error message, if there was one over something else.
        copy.press([.on, .on])
        guard copy.settle() else { return nil }
        if copy.hardware.annunciators.contains(.alpha) { copy.press([.alpha]) }
        copy.press(keys + [.enter])
        guard copy.settle() else { return nil }
        copy.press([.eval])
        guard copy.settle(limit: 300), let text = Self.written(in: copy.hardware) else { return nil }

        let parts = text.dropFirst(Self.start.count).dropLast().components(separatedBy: Self.separator)
        guard let depth = parts.first.flatMap({ Int($0) }) else { return nil }
        self.depth = depth
        levels = parts.dropFirst().dropLast().map(Self.tidy)
    }

    /// Takes the line breaks out of a program.
    private static func tidy(_ object: String) -> String {
        object.hasPrefix("\"") ? object : object.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The finished string, found by how it starts and ends. The ones it was built up from are
    /// still in memory too, but don't have the ending.
    private static func written(in hardware: Hardware) -> String? {
        // A string is the address 02A2C, then its length including this, then its characters.
        let prologue: [UInt8] = [0xC, 2, 0xA, 2, 0]
        let first = start.utf8.flatMap { [$0 & 15, $0 >> 4] }
        let memory = (0x80000..<0x100000).map { hardware.peek($0) }
        func matches(_ pattern: [UInt8], at index: Int) -> Bool {
            index + pattern.count <= memory.count && pattern.indices.allSatisfy { memory[index + $0] == pattern[$0] }
        }
        for index in memory.indices where memory[index] == prologue[0] && matches(prologue, at: index) {
            guard matches(first, at: index + 10) else { continue }
            let length = memory[(index + 5)..<(index + 10)].reversed().reduce(0) { $0 << 4 | Int($1) }
            guard length > 5, index + 5 + length <= memory.count else { continue }
            let nibbles = memory[(index + 10)..<(index + 5 + length)]
            let text = stride(from: nibbles.startIndex, to: nibbles.endIndex - 1, by: 2).map { place -> Character in
                let code = Int(nibbles[place]) | Int(nibbles[place + 1]) << 4
                // Control characters stay as they are, as the marks between objects are two of them.
                return code < 32 ? Character(UnicodeScalar(UInt8(code))) : ScreenReader.character(code)
            }
            if text.last == Character(end) { return String(text) }
        }
        return nil
    }
}

extension Saturn {
    private static let moment = Hardware.clockRate / 20

    func set(_ key: Key, down: Bool) {
        hardware.setKey(key, down: down)
        keysChanged(pressed: down)
    }

    /// Presses keys one after another, at once rather than in real time.
    func press(_ keys: [Key]) {
        for key in keys {
            for down in [true, false] {
                set(key, down: down)
                run(cycles: Self.moment)
            }
        }
    }

    /// Waits until there is nothing left to do, and says whether that happened. The limit is in
    /// the calculator's own seconds.
    func settle(limit: Int = 60) -> Bool {
        var idle = 0
        for _ in 0..<limit * 20 {
            run(cycles: Self.moment)
            idle = state.asleep && !hardware.annunciators.contains(.busy) ? idle + 1 : 0
            if idle == 5 { return true }
        }
        return false
    }
}
