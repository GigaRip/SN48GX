// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// An HP 48GX ROM image: 512K, held one nibble to a byte.
struct ROM {
    enum Problem: LocalizedError {
        case wrongSize
        case notAnHP48GX

        var errorDescription: String? {
            switch self {
            case .wrongSize: "An HP 48GX ROM is exactly 512K. This file isn't."
            case .notAnHP48GX: "This file isn't an HP 48GX ROM."
            }
        }
    }

    static let size = 0x80000

    let nibbles: [UInt8]
    /// The letter in the ROM's own version text, as in `HP48-R`.
    let version: String

    /// Takes an image with the nibbles of each byte in either order.
    init(data: Data) throws {
        guard data.count == Self.size else { throw Problem.wrongSize }
        let highFirst: Bool
        switch Array(data.prefix(2)) {
        case [0x32, 0x96]: highFirst = false
        case [0x23, 0x69]: highFirst = true
        default: throw Problem.notAnHP48GX
        }
        var nibbles = [UInt8]()
        nibbles.reserveCapacity(Self.size * 2)
        for byte in data {
            nibbles.append(highFirst ? byte >> 4 : byte & 0xF)
            nibbles.append(highFirst ? byte & 0xF : byte >> 4)
        }
        // Dumps are made with the registers in their usual place, and so hold what those happened
        // to contain instead of the ROM behind them. It is blank, going by the ROM's own checksum.
        nibbles.replaceSubrange(0x100..<0x140, with: repeatElement(0, count: 0x40))
        self.nibbles = nibbles

        // The text sits at the same place in every version.
        let start = 0x7FFAF + "Version HP48-".count * 2
        version = String(UnicodeScalar(nibbles[start] | nibbles[start + 1] << 4))
        guard ("A"..."Z").contains(version) else { throw Problem.notAnHP48GX }
    }
}
