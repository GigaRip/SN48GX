// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation
@testable import SN48GX

/// A calculator without a window, worked by pressing its keys and reading its screen.
final class Machine {
    let processor: Saturn
    /// The ROM's fonts for the stack and for messages, by the shape of each character.
    private let stackFont: [[UInt8]: Character]
    private let messageFont: [[UInt8]: Character]

    init(_ processor: Saturn, rom: ROM) {
        self.processor = processor
        // Each row is two nibbles, and "0" shows where the stack's font is. It has ten rows to a
        // character, and the messages' font straight after it has eight and starts at code 31.
        let zero = PixelFont.large.glyphs["0"]!.flatMap { row -> [UInt8] in
            let dots = row.enumerated().reduce(0) { $0 | ($1.element == "#" ? 1 << $1.offset : 0) }
            return [UInt8(dots & 15), UInt8(dots >> 4)]
        }
        let table = rom.nibbles.firstRange(of: zero)!.lowerBound - 48 * 20
        func font(at start: Int, size: Int) -> [[UInt8]: Character] {
            let shapes = (31..<256).reversed().map { code in
                (Array(rom.nibbles[(start + code * size)..<(start + (code + 1) * size)]), Self.character(code))
            }
            return Dictionary(shapes, uniquingKeysWith: { $1 })
        }
        stackFont = font(at: table, size: 20)
        messageFont = font(at: table + 256 * 20 - 31 * 16, size: 16)
    }

    /// HP's character set is Latin-1, apart from a block of mathematical signs.
    private static func character(_ code: Int) -> Character {
        let signs: [Character] = Array("∡x∇√∫Σ▶π∂≤≥≠α→←↓↑γδεηθλρστωΔΠΩ■∞")
        if code == 31 { return "…" }
        return 128..<160 ~= code ? signs[code - 128] : Character(UnicodeScalar(UInt8(code)))
    }

    // MARK: - Keys

    func wait(_ seconds: Double) { processor.run(cycles: Int(seconds * Double(Hardware.clockRate))) }

    /// Waits for the calculator to finish what it is doing, and says whether it did.
    @discardableResult
    func settle(limit: Double = 60) -> Bool {
        var idle = 0, waited = 0.0
        while idle < 4, waited < limit {
            wait(0.05)
            waited += 0.05
            idle = processor.state.asleep ? idle + 1 : 0
        }
        return idle >= 4
    }

    func set(_ key: Key, down: Bool) {
        processor.hardware.setKey(key, down: down)
        processor.keysChanged(pressed: down)
    }

    /// Presses keys a tenth of a second apart, as the app does for quick clicks.
    func press(_ keys: [Key]) {
        for key in keys {
            set(key, down: true)
            wait(0.05)
            set(key, down: false)
            wait(0.05)
        }
    }

    // MARK: - The screen

    /// One line of the stack, with "?" for any shape that isn't a character.
    func text(top: Int) -> String { text(top: top, rows: 10, font: stackFont) }

    /// The first line of a message at the top of the screen.
    var message: String { text(top: 0, rows: 8, font: messageFont).trimmingCharacters(in: .whitespaces) }

    /// The second, which for an error says what is wrong.
    var secondMessage: String { text(top: 8, rows: 8, font: messageFont).trimmingCharacters(in: .whitespaces) }

    private func text(top: Int, rows: Int, font: [[UInt8]: Character]) -> String {
        let screen = processor.hardware.screen
        return String((0..<22).map { cell -> Character in
            var shape = [UInt8](repeating: 0, count: rows * 2)
            for y in 0..<rows {
                for x in 0..<6 where cell * 6 + x < 131 && screen[cell * 6 + x, top + y] {
                    shape[y * 2 + x / 4] |= 1 << UInt8(x % 4)
                }
            }
            return font[shape] ?? "?"
        })
    }

    /// Whatever level 1 of the stack shows, with a long object's lines run together.
    var levelOne: String {
        let lines = [16, 26, 36, 46].map { text(top: $0) }
        guard let first = lines.lastIndex(where: { $0.hasPrefix("1:") }) else { return lines.joined(separator: "|") }
        return lines[first...].map { $0.dropFirst(2).trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }
}

// MARK: - Typing

extension Machine {
    private static let letters: [Key] = [
        .a, .b, .c, .d, .e, .f, .mth, .prg, .cst, .variables, .up, .nxt, .quote, .sto, .eval, .left, .down, .right,
        .sin, .cos, .tan, .squareRoot, .power, .reciprocal, .changeSign, .eex,
    ]
    private static let digits: [Key] = [.d0, .d1, .d2, .d3, .d4, .d5, .d6, .d7, .d8, .d9]
    /// Keys for the other characters. The brackets come in pairs, with the cursor left between
    /// them, so the closing ones step over what is there already.
    private static let others: [Character: [Key]] = [
        " ": [.space], ".": [.dot], "^": [.power],
        "+": [.alpha, .add], "-": [.alpha, .subtract], "*": [.alpha, .multiply], "/": [.alpha, .divide],
        "=": [.alpha, .shiftLeft, .d0], "<": [.alpha, .shiftLeft, .d2], "≤": [.alpha, .shiftLeft, .d3],
        "≠": [.alpha, .shiftRight, .d1], ">": [.alpha, .shiftRight, .d2], "≥": [.alpha, .shiftRight, .d3],
        "→": [.alpha, .shiftRight, .d0], "π": [.alpha, .shiftLeft, .space], "#": [.alpha, .shiftRight, .divide],
        "_": [.alpha, .shiftRight, .multiply], ":": [.alpha, .shiftRight, .add], "∡": [.alpha, .shiftRight, .space],
        "%": [.alpha, .shiftRight, .tan], "|": [.alpha, .shiftRight, .variables], "Δ": [.alpha, .shiftRight, .c],
        "°": [.alpha, .shiftRight, .d6], "∞": [.alpha, .shiftRight, .cst], "Π": [.alpha, .shiftRight, .eex], "↑": [.alpha, .shiftRight, .up],
        "↓": [.alpha, .shiftRight, .down], "←": [.alpha, .shiftRight, .left], ",": [.shiftLeft, .dot],
        "∂": [.shiftRight, .sin], "√": [.squareRoot],
        "!": [.alpha, .shiftLeft, .del], "?": [.alpha, .shiftLeft, .back],
        "(": [.alpha, .shiftLeft, .divide], "[": [.alpha, .shiftLeft, .multiply], "{": [.alpha, .shiftLeft, .add],
        "«": [.alpha, .shiftLeft, .subtract], ")": [.right], "]": [.right], "}": [.right], "»": [.right],
    ]

    static func keys(for text: String) -> [Key] {
        var open: Set<Character> = []
        var last: Character = " "
        return text.flatMap { character -> [Key] in
            defer { last = character }
            if character == "Σ" || character == "∫" {
                let key: [Key] = [.shiftRight, character == "Σ" ? .tan : .cos]
                // In an expression these bring their own brackets. Elsewhere they bring spaces.
                if open.contains("'") { return key }
                return key + [.back] + (last.isLetter ? [.left, .back, .right] : [])
            }
            if character == "(", last == "Σ" || last == "∫" { return [] }
            if let digit = character.wholeNumberValue { return [digits[digit]] }
            if let code = character.asciiValue {
                if 65...90 ~= code { return [.alpha, letters[Int(code) - 65]] }
                if 97...122 ~= code { return [.alpha, .shiftLeft, letters[Int(code) - 97]] }
            }
            if character == "'" || character == "\"" {
                if open.remove(character) != nil { return [.right] }
                open.insert(character)
                return character == "'" ? [.quote] : [.shiftRight, .subtract]
            }
            guard let keys = others[character] else { fatalError("No key for \(character).") }
            return keys
        }
    }
}
