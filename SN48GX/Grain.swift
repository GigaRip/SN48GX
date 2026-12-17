// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

/// The leathery texture moulded into the case: smoothed noise lit from the upper left.
/// It is computed once as a tile whose edges meet, mid-grey where the surface is flat.
enum Grain {
    static let tile: Image = {
        let side = 256
        // A fixed seed keeps the texture the same on every launch.
        var seed: UInt64 = 0x48
        var height = (0..<side * side).map { _ -> Float in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float(seed >> 33) / Float(1 << 31)
        }
        func at(_ x: Int, _ y: Int) -> Int { ((y + side) % side) * side + (x + side) % side }
        for _ in 0..<2 {
            let source = height
            for y in 0..<side {
                for x in 0..<side {
                    var sum: Float = 0
                    for dy in -1...1 { for dx in -1...1 { sum += source[at(x + dx, y + dy)] } }
                    height[at(x, y)] = sum / 9
                }
            }
        }
        var pixels = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                let slope = height[at(x + 1, y + 1)] - height[at(x - 1, y - 1)]
                pixels[at(x, y)] = UInt8(max(0, min(255, 128 + slope * 420)))
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)!
        return Image(decorative: image, scale: 4).resizable(resizingMode: .tile)
    }()
}
