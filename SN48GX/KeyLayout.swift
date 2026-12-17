// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import CoreGraphics

/// The 49 keys. The raw value is the key's place on the keyboard, row then column, counting
/// from 1, so it also matches the numbering the HP 48 uses for user key assignments.
enum Key: Int, CaseIterable {
    case a = 11, b, c, d, e, f
    case mth = 21, prg, cst, variables, up, nxt
    case quote = 31, sto, eval, left, down, right
    case sin = 41, cos, tan, squareRoot, power, reciprocal
    case enter = 51, changeSign, eex, del, back
    case alpha = 61, d7, d8, d9, divide
    case shiftLeft = 71, d4, d5, d6, multiply
    case shiftRight = 81, d1, d2, d3, subtract
    case on = 91, d0, dot, space, add

    var row: Int { rawValue / 10 - 1 }
    var column: Int { rawValue % 10 - 1 }
}

/// The legends belonging to one key. Symbols such as `√x` are drawn by `LegendArt`.
struct KeySpec: Identifiable {
    let key: Key
    let label: String
    /// Purple and teal legends above the key, for the left and right shifts.
    let left: String?
    let right: String?
    /// The letter printed at the key's lower right corner.
    let alpha: String?
    /// Space between the two shifted legends.
    let gap: CGFloat
    /// Moves the shifted legends sideways from the key's centre.
    let shift: CGFloat

    var id: Key { key }

    init(
        _ key: Key, _ label: String, left: String? = nil, right: String? = nil, alpha: String? = nil,
        gap: CGFloat = 5.5, shift: CGFloat = 0
    ) {
        self.key = key
        self.label = label
        self.left = left
        self.right = right
        self.alpha = alpha
        self.gap = gap
        self.shift = shift
    }
}

/// Positions in points, measured on a photograph of an HP 48GX corrected to a plan view.
/// The case is 81 × 180 mm, drawn at about 4.54 points to the millimetre.
enum Metrics {
    static let bodySize = CGSize(width: 368, height: 818)
    static let panel = CGRect(x: 15, y: 12, width: 338, height: 788)
    /// The crease below the display, and the step below the menu keys.
    static let creaseY: CGFloat = 296
    static let stepY: CGFloat = 352.5

    static let recess = CGRect(x: 27, y: 66, width: 314, height: 196)
    /// The emblem and the memory size printed under it, which are clicked as one.
    static let memoryLabel = CGRect(x: 283.5, y: 18, width: 52, height: 48)
    static let glass = CGRect(x: 37.5, y: 82, width: 293, height: 164)

    static let keyHeight: CGFloat = 30.5
    static let menuKeyHeight: CGFloat = 26.5
    static let rowPitch: CGFloat = 53.5
    /// Baseline of the shifted legends, above the top of the key.
    static let legendLift: CGFloat = 4.5
}

enum KeyLayout {
    static let keys: [KeySpec] = [
        KeySpec(.a, "", alpha: "A"),
        KeySpec(.b, "", alpha: "B"),
        KeySpec(.c, "", alpha: "C"),
        KeySpec(.d, "", alpha: "D"),
        KeySpec(.e, "", alpha: "E"),
        KeySpec(.f, "", alpha: "F"),

        KeySpec(.mth, "MTH", left: "RAD", right: "POLAR", alpha: "G"),
        KeySpec(.prg, "PRG", right: "CHARS", alpha: "H"),
        KeySpec(.cst, "CST", right: "MODES", alpha: "I"),
        KeySpec(.variables, "VAR", right: "MEMORY", alpha: "J"),
        KeySpec(.up, "▲", right: "STACK", alpha: "K"),
        KeySpec(.nxt, "NXT", left: "PREV", right: "MENU", alpha: "L"),

        KeySpec(.quote, "'", left: "UP", right: "HOME", alpha: "M"),
        KeySpec(.sto, "STO", left: "DEF", right: "RCL", alpha: "N"),
        KeySpec(.eval, "EVAL", left: "→NUM", right: "UNDO", alpha: "O"),
        KeySpec(.left, "◀", left: "PICTURE", alpha: "P"),
        KeySpec(.down, "▼", left: "VIEW", alpha: "Q"),
        KeySpec(.right, "▶", left: "SWAP", alpha: "R"),

        KeySpec(.sin, "SIN", left: "ASIN", right: "∂", alpha: "S", gap: 8.5),
        KeySpec(.cos, "COS", left: "ACOS", right: "∫", alpha: "T", gap: 6.5),
        KeySpec(.tan, "TAN", left: "ATAN", right: "Σ", alpha: "U", gap: 6),
        KeySpec(.squareRoot, "√x", left: "x²", right: "ˣ√y", alpha: "V", gap: 8),
        KeySpec(.power, "yˣ", left: "10ˣ", right: "LOG", alpha: "W"),
        KeySpec(.reciprocal, "1/x", left: "eˣ", right: "LN", alpha: "X"),

        KeySpec(.enter, "ENTER", left: "EQUATION", right: "MATRIX", gap: 7.5),
        KeySpec(.changeSign, "+/−", left: "EDIT", right: "CMD", alpha: "Y"),
        KeySpec(.eex, "EEX", left: "PURG", right: "ARG", alpha: "Z"),
        KeySpec(.del, "DEL", left: "CLEAR"),
        KeySpec(.back, "←", left: "DROP"),

        KeySpec(.alpha, "α", left: "USER", right: "ENTRY", shift: 1.5),
        KeySpec(.d7, "7", right: "SOLVE"),
        KeySpec(.d8, "8", right: "PLOT"),
        KeySpec(.d9, "9", right: "SYMBOLIC"),
        KeySpec(.divide, "÷", left: "( )", right: "#", gap: 8.5),

        KeySpec(.shiftLeft, "↰"),
        KeySpec(.d4, "4", right: "TIME"),
        KeySpec(.d5, "5", right: "STAT"),
        KeySpec(.d6, "6", right: "UNITS"),
        KeySpec(.multiply, "×", left: "[ ]", right: "_", gap: 10),

        KeySpec(.shiftRight, "↱"),
        KeySpec(.d1, "1", right: "I/O"),
        KeySpec(.d2, "2", right: "LIBRARY"),
        KeySpec(.d3, "3", right: "EQ LIB"),
        KeySpec(.subtract, "−", left: "« »", right: "\" \"", gap: 7),

        KeySpec(.on, "ON", left: "CONT", right: "OFF"),
        KeySpec(.d0, "0", left: "=", right: "⟶", gap: 8),
        KeySpec(.dot, "•", left: ",", right: "↵", gap: 11),
        KeySpec(.space, "SPC", left: "π", right: "∠", gap: 10),
        KeySpec(.add, "+", left: "{ }", right: ": :", gap: 8),
    ]

    /// The opening in the panel that a key sits in. Six columns above and including the
    /// ENTER row, then one narrow and four wide ones.
    static func frame(of key: Key) -> CGRect {
        let row = key.row, column = CGFloat(key.column)
        if row == 0 {
            return CGRect(x: 29 + 54 * column, y: 317.5, width: 40, height: Metrics.menuKeyHeight)
        }
        let y = 372 + Metrics.rowPitch * CGFloat(row - 1)
        let x, width: CGFloat
        switch row {
        case 4:
            // ENTER takes the first two of the six columns.
            x = key == .enter ? 29 : 83 + 54 * column
            width = key == .enter ? 94 : 40
        case 5...:
            x = column == 0 ? 29 : 89.5 + 66 * (column - 1)
            width = column == 0 ? 40 : 51.5
        default:
            x = 29 + 54 * column
            width = 40
        }
        return CGRect(x: x, y: y, width: width, height: Metrics.keyHeight)
    }

    /// The lighter printed tile behind a digit from 1 to 9 and behind the right shift key.
    static func tile(behind key: Key) -> CGRect? {
        let frame = frame(of: key)
        switch key {
        case .d1, .d2, .d3, .d4, .d5, .d6, .d7, .d8, .d9:
            return CGRect(x: frame.midX - 32, y: frame.minY - 15.5, width: 64, height: 51.5)
        case .shiftRight:
            return CGRect(x: 19.5, y: frame.minY - 15.5, width: 61.75, height: 51.5)
        default:
            return nil
        }
    }
}
