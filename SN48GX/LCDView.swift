// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

/// The dot-matrix display under its glass, seen in reflected light.
struct LCDView: View {
    let screen: Bitmap
    var annunciators: Hardware.Annunciators = []

    /// Two points to a pixel, so each is a whole number of device pixels.
    private static let pitch: CGFloat = 2
    /// The strip above the pixels is where the annunciators go.
    private static let origin = CGPoint(x: 15.5, y: 22.5)

    private static let ink = Color(red: 0.135, green: 0.140, blue: 0.120)
    private static let glass = LinearGradient(
        colors: [
            Color(red: 0.565, green: 0.615, blue: 0.470),
            Color(red: 0.610, green: 0.660, blue: 0.505),
            Color(red: 0.630, green: 0.675, blue: 0.525),
        ],
        startPoint: .top, endPoint: .bottom)

    private static let symbols: [(annunciator: Hardware.Annunciators, glyph: Glyph)] = [
        (.leftShift, AnnunciatorArt.shift(mirrored: false)),
        (.rightShift, AnnunciatorArt.shift(mirrored: true)),
        (.alpha, LegendArt.glyph("α", cap: 8)),
        (.alert, AnnunciatorArt.alert),
        (.busy, AnnunciatorArt.hourglass),
        (.transmitting, AnnunciatorArt.transmitting),
    ]

    var body: some View {
        Canvas { context, _ in
            var dots = Path()
            for y in 0..<Bitmap.height {
                for x in 0..<Bitmap.width where screen[x, y] {
                    // A hairline is left between neighbours, as the electrodes leave it.
                    dots.addRect(CGRect(
                        x: Self.origin.x + CGFloat(x) * Self.pitch,
                        y: Self.origin.y + CGFloat(y) * Self.pitch,
                        width: Self.pitch - 0.2, height: Self.pitch - 0.2))
                }
            }
            // The ink floats above the reflector and casts a faint shadow on it.
            context.fill(dots.offsetBy(dx: 0.8, dy: 0.9), with: .color(Self.ink.opacity(0.16)))
            context.fill(dots, with: .color(Self.ink.opacity(0.93)))

            for (index, symbol) in Self.symbols.enumerated() where annunciators.contains(symbol.annunciator) {
                let centre = CGPoint(x: Self.origin.x + 12 + CGFloat(index) * 45, y: 13.5)
                context.fill(symbol.glyph.centred(on: centre), with: .color(Self.ink.opacity(0.93)))
            }
        }
        .background(Self.glass)
    }
}

/// The indicators above the pixels. Their shapes and places are from memory of the real
/// machine rather than measured, as the reference photographs show none of them lit.
private enum AnnunciatorArt {
    static func shift(mirrored: Bool) -> Glyph {
        var path = ShiftArrow().path(in: CGRect(x: 0, y: 0, width: 13, height: 9))
            .strokedPath(StrokeStyle(lineWidth: 1.6, lineJoin: .miter))
        if mirrored { path = path.applying(CGAffineTransform(scaleX: -1, y: 1)) }
        return Glyph(path: path)
    }

    static let alert: Glyph = {
        var path = Path(ellipseIn: CGRect(x: -1.4, y: -1.4, width: 2.8, height: 2.8))
        var waves = Path()
        for radius in [3.6, 6.2] {
            for middle in [0.0, 180.0] {
                waves.move(to: CGPoint(x: radius * cos((middle - 40) * .pi / 180), y: radius * sin((middle - 40) * .pi / 180)))
                waves.addArc(
                    center: .zero, radius: radius, startAngle: .degrees(middle - 40), endAngle: .degrees(middle + 40),
                    clockwise: false)
            }
        }
        path.addPath(waves.strokedPath(StrokeStyle(lineWidth: 1.1)))
        return Glyph(path: path)
    }()

    static let hourglass: Glyph = {
        var path = Path()
        path.addRect(CGRect(x: 0, y: 0, width: 8, height: 1.2))
        path.addRect(CGRect(x: 0, y: 9.8, width: 8, height: 1.2))
        path.addLines([CGPoint(x: 1, y: 1.2), CGPoint(x: 7, y: 1.2), CGPoint(x: 4, y: 5.7)])
        path.closeSubpath()
        path.addLines([CGPoint(x: 1, y: 9.8), CGPoint(x: 7, y: 9.8), CGPoint(x: 4, y: 5.3)])
        path.closeSubpath()
        return Glyph(path: path)
    }()

    static let transmitting: Glyph = {
        let arrow = LegendArt.glyph("⟶", cap: 5.2).path
        var path = arrow.offsetBy(dx: 0, dy: -5)
        path.addPath(arrow.applying(CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -13, y: 1)))
        return Glyph(path: path)
    }()
}
