// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// Reads the characters on the display, by comparing their shapes with the fonts in the ROM.
struct ScreenReader {
    private static let columns = 22

    /// The ROM's fonts for the stack and for messages, by the shape of each character.
    private let stackFont: [[UInt8]: Character]
    private let messageFont: [[UInt8]: Character]

    init?(rom: ROM) {
        // Each row is two nibbles, and "0" shows where the stack's font is. It has ten rows to a
        // character, and the messages' font straight after it has eight and starts at code 31.
        let zero = PixelFont.large.glyphs["0"]!.flatMap { row -> [UInt8] in
            let dots = row.enumerated().reduce(0) { $0 | ($1.element == "#" ? 1 << $1.offset : 0) }
            return [UInt8(dots & 15), UInt8(dots >> 4)]
        }
        guard let found = rom.nibbles.firstRange(of: zero)?.lowerBound else { return nil }
        let table = found - 48 * 20
        guard table >= 0, table + 256 * 36 - 31 * 16 <= rom.nibbles.count else { return nil }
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
    static func character(_ code: Int) -> Character {
        let signs: [Character] = Array("∡x∇√∫Σ▶π∂≤≥≠α→←↓↑γδεηθλρστωΔΠΩ■∞")
        if code == 31 { return "…" }
        return 128..<160 ~= code ? signs[code - 128] : Character(UnicodeScalar(UInt8(code)))
    }

    /// One line in the stack's font, with nothing for any shape that isn't a character.
    func stackLine(of screen: Bitmap, top: Int) -> [Character?] { line(of: screen, top: top, rows: 10, font: stackFont) }

    /// One line in the font for messages.
    func messageLine(of screen: Bitmap, top: Int) -> [Character?] { line(of: screen, top: top, rows: 8, font: messageFont) }

    /// The message at the top of the screen, if there is one. The directory and the clock that
    /// are usually there are in a smaller font, which doesn't count.
    func message(on screen: Bitmap) -> String? {
        let lines = [0, 8].map { messageLine(of: screen, top: $0) }
        guard !lines.joined().contains(nil) else { return nil }
        let text = lines.map { String($0.compactMap { $0 }).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    private func line(of screen: Bitmap, top: Int, rows: Int, font: [[UInt8]: Character]) -> [Character?] {
        (0..<Self.columns).map { cell in
            var shape = [UInt8](repeating: 0, count: rows * 2)
            for y in 0..<rows {
                for x in 0..<6 where cell * 6 + x < Bitmap.width && screen[cell * 6 + x, top + y] {
                    shape[y * 2 + x / 4] |= 1 << UInt8(x % 4)
                }
            }
            return font[shape]
        }
    }
}
