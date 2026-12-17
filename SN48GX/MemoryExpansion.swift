// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// Fits or removes a 128K memory card in port 1, and has HP's own commands merge it with the
/// memory already there. It is all done on a copy, with keys pressed as a person would, so
/// the calculator itself is never left half changed.
///
/// A real 48GX starts afresh when it finds a card put in or taken out, which clears the stack.
/// So the stack is stored first, with the menu and the current directory, and put back after.
enum MemoryExpansion {
    /// Where the stack is kept meanwhile.
    private static let store = "PATH RCLMENU DEPTH →LIST HOME 'SNSTACK' STO"
    private static let recall = "HOME SNSTACK 'SNSTACK' PURGE OBJ→ DROP MENU EVAL"

    enum Problem: LocalizedError {
        case busy
        case notAtTheStack
        case stackTooBig
        case tooFull
        case refused

        var errorDescription: String? {
            switch self {
            case .busy: "The calculator is busy. Wait for it to finish, or press ON to stop it."
            case .notAtTheStack: "Press ON until only the stack is showing, then try again."
            case .stackTooBig:
                "The stack takes up so much memory that there is no room to keep it safe. Drop or store some of it first."
            case .tooFull: "What is stored doesn't fit in 128K. Nothing has been changed."
            case .refused:
                "The calculator didn't accept the command. Nothing has been changed. Check that User mode and the alpha lock are off."
            }
        }
    }

    /// The calculator with its memory changed, or a reason why it can't be.
    static func change(_ original: Saturn, toExpanded expanded: Bool) throws -> Saturn {
        guard original.state.asleep else { throw Problem.busy }
        let processor = Saturn(hardware: original.hardware.copy(), state: original.state)
        let hardware = processor.hardware
        let wasOn = hardware.isOn

        if !wasOn { try press([.on], on: processor) }
        // ON stops whatever is going on, so if it changes anything there is work to be lost.
        let before = hardware.screen
        try press([.on], on: processor)
        guard showSameStack(before, hardware.screen) else { throw Problem.notAtTheStack }

        // This needs room for a copy of the stack. Without it the stack stays where it is.
        do { try type(store, on: processor) } catch { throw Problem.stackTooBig }
        guard showsEmptyStack(hardware.screen) else { throw Problem.stackTooBig }
        if expanded, !hardware.hasCard { try swapCard(in: true, on: processor) }
        if !hardware.cardIsMerged {
            // What a card holds of its own is brought into memory by this, so it is done even
            // before removing one.
            try type("MERGE1", on: processor)
            guard hardware.cardIsMerged else { throw Problem.refused }
        }
        if !expanded {
            // The list is of what to leave on the card, which is nothing.
            try type("{}FREE1", on: processor)
            guard !hardware.cardIsMerged else { throw Problem.tooFull }
            try swapCard(in: false, on: processor)
        }
        try type(recall, on: processor)
        guard showSameStack(before, hardware.screen) else { throw Problem.refused }

        // None of that time has really passed. The clock is put back while the calculator is on,
        // as it then sets its timer for minutes ahead, and when off for as far as it will go.
        hardware.rewindClock(cycles: processor.cycles)
        if !wasOn { try press([.shiftRight, .on], on: processor) }
        return processor
    }

    private static func swapCard(in isIn: Bool, on processor: Saturn) throws {
        try press([.shiftRight, .on], on: processor)
        guard !processor.hardware.isOn else { throw Problem.refused }
        processor.hardware.setCard(isIn)
        try press([.on], on: processor)
    }

    /// Whether two screens show the same stack and menu. The two lines above them are left out,
    /// as the clock may be showing there.
    private static func showSameStack(_ one: Bitmap, _ other: Bitmap) -> Bool {
        (16..<Bitmap.height).allSatisfy { y in (0..<Bitmap.width).allSatisfy { one[$0, y] == other[$0, y] } }
    }

    /// Whether there is nothing to the right of the level numbers.
    private static func showsEmptyStack(_ screen: Bitmap) -> Bool {
        !(16..<56).contains { y in (18..<Bitmap.width).contains { screen[$0, y] } }
    }

    private static func type(_ commands: String, on processor: Saturn) throws {
        var isQuoted = false
        let keys = commands.flatMap { character -> [Key] in
            switch character {
            case " ": return [.space]
            case "→": return [.alpha, .shiftRight, .d0]
            case "{": return [.shiftLeft, .add]
            case "}": return [.right]
            case "'":
                // The closing one comes with the first.
                isQuoted.toggle()
                return isQuoted ? [.quote] : [.right]
            default:
                let name = String(character)
                if let letter = KeyLayout.keys.first(where: { $0.alpha == name }) { return [.alpha, letter.key] }
                return KeyLayout.keys.filter { $0.label == name }.map(\.key)
            }
        }
        try press(keys + [.enter], on: processor)
    }

    /// Presses keys one after another, then waits until the calculator has nothing left to do.
    private static func press(_ keys: [Key], on processor: Saturn) throws {
        let moment = Hardware.clockRate / 20
        for key in keys {
            for down in [true, false] {
                processor.hardware.setKey(key, down: down)
                processor.keysChanged(pressed: down)
                processor.run(cycles: moment)
            }
        }
        var idle = 0
        // A full memory can take HP's ROM some minutes to move, which is a second or two here.
        for _ in 0..<12_000 {
            processor.run(cycles: moment)
            idle = processor.state.asleep ? idle + 1 : 0
            if idle == 10 { return }
        }
        throw Problem.refused
    }
}
