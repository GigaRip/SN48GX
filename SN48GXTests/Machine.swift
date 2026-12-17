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
    private let reader: ScreenReader

    init(_ processor: Saturn, rom: ROM) {
        self.processor = processor
        reader = ScreenReader(rom: rom)!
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
    func text(top: Int) -> String { Self.text(reader.stackLine(of: processor.hardware.screen, top: top)) }

    /// The first line of a message at the top of the screen.
    var message: String { messageLine(top: 0) }

    /// The second, which for an error says what is wrong.
    var secondMessage: String { messageLine(top: 8) }

    private func messageLine(top: Int) -> String {
        Self.text(reader.messageLine(of: processor.hardware.screen, top: top)).trimmingCharacters(in: .whitespaces)
    }

    private static func text(_ line: [Character?]) -> String { String(line.map { $0 ?? "?" }) }

    /// Whatever level 1 of the stack shows, with a long object's lines run together.
    var levelOne: String {
        let lines = [16, 26, 36, 46].map { text(top: $0) }
        guard let first = lines.lastIndex(where: { $0.hasPrefix("1:") }) else { return lines.joined(separator: "|") }
        return lines[first...].map { $0.dropFirst(2).trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }
}

// MARK: - Typing

extension Machine {
    static func keys(for text: String) -> [Key] { try! Typing.keys(for: text) }
}
