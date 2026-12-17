// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

/// The display's 131 × 64 pixels. This is all the face needs from an emulator: whatever
/// is set here is what the LCD shows.
struct Bitmap: Equatable {
    static let width = 131
    static let height = 64

    private var pixels = [Bool](repeating: false, count: width * height)

    /// Reading outside the display gives a clear pixel, and writing there does nothing.
    subscript(x: Int, y: Int) -> Bool {
        get { Self.contains(x, y) && pixels[y * Self.width + x] }
        set { if Self.contains(x, y) { pixels[y * Self.width + x] = newValue } }
    }

    private static func contains(_ x: Int, _ y: Int) -> Bool {
        (0..<width).contains(x) && (0..<height).contains(y)
    }

    mutating func fill(x: Int, y: Int, width: Int, height: Int, with value: Bool = true) {
        for row in y..<y + height { for column in x..<x + width { self[column, row] = value } }
    }

    mutating func draw(_ text: String, x: Int, y: Int, font: PixelFont, value: Bool = true) {
        for (index, character) in text.enumerated() {
            for (row, line) in (font.glyphs[character] ?? []).enumerated() {
                for (column, mark) in line.enumerated() where mark == "#" {
                    self[x + index * font.advance + column, y + row] = value
                }
            }
        }
    }
}

/// The few characters the sample screen needs, as the ROM draws them.
struct PixelFont {
    let advance: Int
    let glyphs: [Character: [String]]

    private init(advance: Int, _ glyphs: [Character: String]) {
        self.advance = advance
        self.glyphs = glyphs.mapValues { $0.split(separator: "/").map(String.init) }
    }

    /// The stack's font, five pixels by nine.
    static let large = PixelFont(advance: 6, [
        "0": ".###./#...#/#...#/#..##/#.#.#/##..#/#...#/#...#/.###.",
        "1": "..#../.##../..#../..#../..#../..#../..#../..#../.###.",
        "2": ".###./#...#/#...#/...#./..#../.#.../#..../#..../#####",
        "3": ".###./#...#/....#/....#/.###./....#/....#/#...#/.###.",
        "4": "...#./..##./.#.#./#..#./#####/...#./...#./...#./...#.",
        "5": "#####/#..../#..../####./....#/....#/....#/#...#/.###.",
        "6": "..##./.#.../#..../#..../####./#...#/#...#/#...#/.###.",
        "7": "#####/....#/....#/...#./..#../.#.../.#.../.#.../.#...",
        "8": ".###./#...#/#...#/#...#/.###./#...#/#...#/#...#/.###.",
        "9": ".###./#...#/#...#/#...#/.####/....#/....#/...#./.##..",
        ".": "...../...../...../...../...../...../...../.##../.##..",
        ":": "...../...../.##../.##../...../.##../.##../...../.....",
    ])

    /// The header's and the menu's font, three pixels by five.
    static let small = PixelFont(advance: 4, [
        "0": ".#./#.#/#.#/#.#/.#.", "1": "##./.#./.#./.#./###", "2": "###/..#/###/#../###",
        "3": "###/..#/.##/..#/###", "4": "#.#/#.#/###/..#/..#", "5": "###/#../###/..#/###",
        "6": "###/#../###/#.#/###", "7": "###/..#/..#/.#./.#.", "8": "###/#.#/###/#.#/###",
        "9": "###/#.#/###/..#/###", "/": "..#/..#/.#./#../#..", ":": ".../.#./.../.#./...",
        "{": ".##/.#./#../.#./.##", "}": "##./.#./..#/.#./##.",
        "A": ".#./#.#/###/#.#/#.#", "B": "##./#.#/##./#.#/##.", "C": ".##/#../#../#../.##",
        "E": "###/#../##./#../###", "H": "#.#/#.#/###/#.#/#.#", "I": "###/.#./.#./.#./###",
        "L": "#../#../#../#../###", "M": "#.#/###/###/#.#/#.#", "O": "###/#.#/#.#/#.#/###",
        "P": "###/#.#/###/#../#..", "R": "##./#.#/##./#.#/#.#", "S": ".##/#../.#./..#/##.",
        "T": "###/.#./.#./.#./.#.", "V": "#.#/#.#/#.#/#.#/.#.", "X": "#.#/#.#/.#./#.#/#.#",
        "Y": "#.#/#.#/.#./.#./.#.",
    ])
}

extension Bitmap {
    /// What the README's screenshot shows, so that it needs no ROM: the MTH menu with π, e
    /// and √2 on the stack, as in the reference photograph.
    static let sample: Bitmap = {
        var screen = Bitmap()
        screen.draw("{ HOME }", x: 0, y: 7, font: .small)
        let clock = "12/15/26 02:29:55P"
        screen.draw(clock, x: width - clock.count * 4, y: 7, font: .small)
        screen.fill(x: 0, y: 14, width: width, height: 1)

        let stack = ["", "3.14159265359", "2.71828182846", "1.41421356237"]
        for (index, value) in stack.enumerated() {
            let y = 16 + index * 10
            screen.draw("\(4 - index):", x: 0, y: y, font: .large)
            // The blank column after the last character falls off the display's edge.
            screen.draw(value, x: 132 - value.count * 6, y: y, font: .large)
        }
        for (index, label) in ["VECTR", "MATR", "LIST", "HYP", "REAL", "BASE"].enumerated() {
            let x = index * 22
            screen.fill(x: x, y: 57, width: 21, height: 7)
            // The tab marks a label that opens another menu.
            screen.fill(x: x + 1, y: 56, width: 5, height: 1)
            screen.draw(label, x: x + (22 - label.count * 4) / 2, y: 58, font: .small, value: false)
        }
        return screen
    }()
}
