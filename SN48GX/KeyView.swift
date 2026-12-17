// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

/// A key in its opening. It reports going down and coming up separately, because an
/// emulated keyboard needs to know how long a key is held.
struct KeyView: View {
    let spec: KeySpec
    /// True while the key is held down on the Mac keyboard.
    let isHeld: Bool
    let onDown: () -> Void
    let onUp: () -> Void

    var body: some View {
        // Accessibility clients activate a button without pressing it.
        Button {} label: { Color.clear }
            .buttonStyle(KeyCapStyle(spec: spec, isHeld: isHeld, onDown: onDown, onUp: onUp))
            .accessibilityLabel(spec.label.isEmpty ? spec.alpha ?? "" : spec.label)
            .accessibilityAction {
                onDown()
                onUp()
            }
    }
}

private struct KeyCapStyle: ButtonStyle {
    let spec: KeySpec
    let isHeld: Bool
    let onDown: () -> Void
    let onUp: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed || isHeld
        return ZStack {
            well
            KeyCap(spec: spec)
                .padding(EdgeInsets(top: 1.5, leading: 1.5, bottom: 1.5, trailing: 1.5))
                .scaleEffect(pressed ? 0.975 : 1)
                .offset(y: pressed ? 1 : 0)
                .brightness(pressed ? -0.05 : 0)
        }
        .contentShape(Rectangle())
        .onChange(of: configuration.isPressed) { _, isDown in
            if isDown { onDown() } else { onUp() }
        }
    }

    /// The opening in the panel: black, with its lower lip catching the light.
    private var well: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return shape
            .fill(Color(white: 0.02))
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: [.black.opacity(0.75), .black.opacity(0.35), .white.opacity(0.20)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75))
    }
}

/// The moulded cap: satin black, its top face tilted towards the user above a darker front.
private struct KeyCap: View {
    let spec: KeySpec

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        GeometryReader { geometry in
            let size = geometry.size
            // The front of the cap shows below its top face.
            let face = CGRect(x: 2.5, y: 1, width: size.width - 5, height: size.height - 6.5)
            ZStack(alignment: .topLeading) {
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(white: 0.20), location: 0),
                            .init(color: Color(white: 0.11), location: 0.55),
                            .init(color: Color(white: 0.045), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.36, green: 0.36, blue: 0.375), location: 0),
                                .init(color: Color(red: 0.235, green: 0.235, blue: 0.245), location: 0.16),
                                .init(color: Color(red: 0.165, green: 0.165, blue: 0.172), location: 0.6),
                                .init(color: Color(red: 0.125, green: 0.125, blue: 0.13), location: 1),
                            ],
                            startPoint: .top, endPoint: .bottom))
                    .frame(width: face.width, height: face.height)
                    .blur(radius: 0.9)
                    .offset(x: face.minX, y: face.minY)
                // A line of light along the shoulder nearest the display.
                Capsule()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .white.opacity(0.34), location: 0.25),
                                .init(color: .white.opacity(0.34), location: 0.75),
                                .init(color: .clear, location: 1),
                            ],
                            startPoint: .leading, endPoint: .trailing))
                    .frame(width: size.width - 13, height: 1)
                    .blur(radius: 0.6)
                    .offset(x: 6.5, y: 1.3)
                legend(on: face)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipShape(shape)
        }
    }

    @ViewBuilder private func legend(on face: CGRect) -> some View {
        switch spec.key.row {
        case 0:
            inlay(Palette.cream, size: CGSize(width: 28.5, height: 14.5), on: face)
        default:
            switch spec.key {
            case .shiftLeft, .shiftRight:
                let mirrored = spec.key == .shiftRight
                inlay(mirrored ? Palette.teal : Palette.purple, size: CGSize(width: 28, height: 20), on: face)
                ShiftArrow()
                    .stroke(Color(white: 0.09), style: StrokeStyle(lineWidth: 2.9, lineJoin: .miter))
                    .frame(width: 28, height: 20)
                    .scaleEffect(x: mirrored ? -1 : 1)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .offset(x: face.midX - 14, y: face.midY - 10 + 0.5)
            default:
                glyph.centred(on: CGPoint(x: face.midX, y: face.midY + 0.5)).fill(Palette.cream)
            }
        }
    }

    /// A coloured panel set into the cap.
    private func inlay(_ color: Color, size: CGSize, on face: CGRect) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [color.mix(with: .white, by: 0.14), color, color.mix(with: .black, by: 0.10)],
                    startPoint: .top, endPoint: .bottom))
            .frame(width: size.width, height: size.height)
            .offset(x: face.midX - size.width / 2, y: face.midY - size.height / 2 + 0.5)
    }

    private var glyph: Glyph {
        switch spec.key {
        case .d0, .d1, .d2, .d3, .d4, .d5, .d6, .d7, .d8, .d9:
            LegendArt.glyph(spec.label, cap: 13.5, squeeze: 0.92)
        case .enter:
            LegendArt.glyph(spec.label, cap: 11.5, squeeze: 0.96, tracking: 0.8)
        case .on:
            LegendArt.glyph(spec.label, cap: 10.5, squeeze: 0.74, tracking: 1.8)
        case .alpha:
            LegendArt.glyph(spec.label, cap: 10)
        default:
            LegendArt.glyph(spec.label, cap: 10.5, squeeze: 0.74, tracking: 0.5)
        }
    }
}

/// The left shift key's arrow: up from the lower right edge, round a bend and out to the left.
struct ShiftArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let shaft = rect.minY + rect.height * 0.42
        let tip = rect.minX + rect.width * 0.14
        let stem = rect.minX + rect.width * 0.82
        let head = rect.height * 0.27
        var path = Path()
        path.move(to: CGPoint(x: stem, y: rect.maxY + 1))
        path.addLine(to: CGPoint(x: stem, y: shaft + 3.5))
        path.addQuadCurve(to: CGPoint(x: stem - 3.5, y: shaft), control: CGPoint(x: stem, y: shaft))
        path.addLine(to: CGPoint(x: tip, y: shaft))
        path.move(to: CGPoint(x: tip + head * 1.25, y: shaft - head))
        path.addLine(to: CGPoint(x: tip, y: shaft))
        path.addLine(to: CGPoint(x: tip + head * 1.25, y: shaft + head))
        return path
    }
}
