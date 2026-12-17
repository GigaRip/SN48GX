// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// Works out the keys that type a piece of text into a program. It has to be a program, opened
/// with "«", as outside one the keys for some functions carry them out instead.
enum Typing {
    enum Problem: LocalizedError, Equatable {
        case noKey(Character)
        case unbalanced(Character)

        var errorDescription: String? {
            switch self {
            case .noKey(let character): "There is no key for \"\(character)\" on the calculator."
            case .unbalanced(let character):
                "\(character) has no partner. Brackets, program marks and quotation marks are typed in pairs, "
                    + "even inside text. CHR makes a single one: 40 CHR is an opening bracket."
            }
        }
    }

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
        "α": [.alpha, .shiftRight, .a], "ß": [.alpha, .shiftRight, .b], "δ": [.alpha, .shiftRight, .d],
        "ε": [.alpha, .shiftRight, .e], "θ": [.alpha, .shiftRight, .f], "γ": [.alpha, .shiftRight, .mth],
        "η": [.alpha, .shiftRight, .prg], "λ": [.alpha, .shiftRight, .nxt], "µ": [.alpha, .shiftRight, .sto],
        "Ω": [.alpha, .shiftRight, .eval], "ρ": [.alpha, .shiftRight, .right], "σ": [.alpha, .shiftRight, .sin],
        "τ": [.alpha, .shiftRight, .cos], "ω": [.alpha, .shiftRight, .power], "~": [.alpha, .shiftRight, .squareRoot],
        "±": [.alpha, .shiftRight, .changeSign], "$": [.alpha, .shiftLeft, .d4], "£": [.alpha, .shiftLeft, .d5],
        "¥": [.alpha, .shiftRight, .d5], "¢": [.alpha, .shiftRight, .d4],
        "!": [.alpha, .shiftLeft, .del], "?": [.alpha, .shiftLeft, .back],
        "(": [.alpha, .shiftLeft, .divide], "[": [.alpha, .shiftLeft, .multiply], "{": [.alpha, .shiftLeft, .add],
        "«": [.alpha, .shiftLeft, .subtract], ")": [.right], "]": [.right], "}": [.right], "»": [.right],
    ]
    private static let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}", "«": "»"]

    /// HP's own spellings of its signs in plain text, and the obvious ones.
    private static let spellings = [
        ("\\<<", "«"), ("\\>>", "»"), ("\\->", "→"), ("\\<-", "←"), ("\\<=", "≤"), ("\\>=", "≥"), ("\\=/", "≠"),
        ("\\v/", "√"), ("\\.S", "∫"), ("\\GS", "Σ"), ("\\.d", "∂"), ("\\pi", "π"), ("\\oo", "∞"), ("\\GD", "Δ"),
        ("\\<)", "∡"), ("\\^o", "°"), ("<<", "«"), (">>", "»"), ("->", "→"), ("<=", "≤"), (">=", "≥"), ("!=", "≠"),
        ("∠", "∡"), ("−", "-"), ("×", "*"), ("÷", "/"),
    ]

    /// Text as the calculator writes it. Line breaks count as spaces, as they do between commands.
    static func tidy(_ text: String) -> String {
        let spelled = spellings.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        return String(spelled.map { $0.isWhitespace ? " " : $0 }).trimmingCharacters(in: .whitespaces)
    }

    static func keys(for text: String) throws -> [Key] {
        var quotes: Set<Character> = []
        var brackets: [Character] = []
        var last: Character = " "
        /// Whether what is being typed is a unit, from its "_" to the next space.
        var inUnit = false
        var keys: [Key] = []
        for character in text {
            keys += try self.keys(for: character, after: last, inUnit: inUnit, quotes: &quotes, brackets: &brackets)
            inUnit = character == "_" || inUnit && character != " "
            last = character
        }
        if let open = quotes.first { throw Problem.unbalanced(open) }
        // A program's own mark may be left open, as ENTER closes it.
        if let open = brackets.last(where: { $0 != "«" }) { throw Problem.unbalanced(open) }
        return keys
    }

    private static func keys(
        for character: Character, after last: Character, inUnit: Bool,
        quotes: inout Set<Character>, brackets: inout [Character]
    ) throws -> [Key] {
        if pairs[character] != nil {
            brackets.append(character)
        } else if pairs.values.contains(character) {
            guard let open = brackets.popLast(), pairs[open] == character else { throw Problem.unbalanced(character) }
        }
        if character == "Σ" || character == "∫" {
            let key: [Key] = [.shiftRight, character == "Σ" ? .tan : .cos]
            // In an expression these bring their own brackets. Elsewhere they bring spaces.
            if quotes.contains("'") { return key }
            return key + [.back] + (last.isLetter ? [.left, .back, .right] : [])
        }
        if character == "^", quotes.contains("\"") || inUnit && !quotes.contains("'") {
            // As for those, the spaces that it brings are taken out again.
            return [.power, .back] + (last == " " ? [] : [.left, .back, .right])
        }
        if character == "'", quotes.contains("\"") { return [.alpha, .shiftRight, .quote] }
        if character == "(", last == "Σ" || last == "∫", quotes.contains("'") { return [] }
        if let code = character.asciiValue {
            if 48...57 ~= code { return [digits[Int(code) - 48]] }
            if 65...90 ~= code { return [.alpha, letters[Int(code) - 65]] }
            if 97...122 ~= code { return [.alpha, .shiftLeft, letters[Int(code) - 97]] }
        }
        if character == "'" || character == "\"" {
            if quotes.remove(character) != nil { return [.right] }
            quotes.insert(character)
            return character == "'" ? [.quote] : [.shiftRight, .subtract]
        }
        guard let keys = others[character] else { throw Problem.noKey(character) }
        return keys
    }
}
