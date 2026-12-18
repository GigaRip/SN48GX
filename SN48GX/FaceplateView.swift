// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

/// Everything behind the keys: the case, the panel and what is printed on it.
struct FaceplateView: View {
    var memory = "128K RAM"
    /// Whether the model number reads 48GX+AI, as it does while an AI is allowed to use it.
    var isAIAllowed = false

    static let bodyShape = UnevenRoundedRectangle(
        topLeadingRadius: 12, bottomLeadingRadius: 31, bottomTrailingRadius: 31, topTrailingRadius: 12,
        style: .continuous)
    private static let panelShape = UnevenRoundedRectangle(
        topLeadingRadius: 7, bottomLeadingRadius: 21, bottomTrailingRadius: 21, topTrailingRadius: 7,
        style: .continuous)

    var body: some View {
        ZStack(alignment: .topLeading) {
            caseRim
            panel
                .frame(width: Metrics.panel.width, height: Metrics.panel.height)
                .offset(x: Metrics.panel.minX, y: Metrics.panel.minY)
            displayRecess
            Nameplate(memory: memory, isAIAllowed: isAIAllowed)
            printing
        }
        .frame(width: Metrics.bodySize.width, height: Metrics.bodySize.height, alignment: .topLeading)
    }

    // MARK: - Case

    /// The textured rim rolls away from the panel, brightest along its crest.
    private var caseRim: some View {
        ZStack(alignment: .topLeading) {
            Self.bodyShape.fill(Color(white: 0.085))
            Self.bodyShape.inset(by: 6.5)
                .stroke(
                    LinearGradient(
                        colors: [Color(white: 0.27), Color(white: 0.19), Color(white: 0.23)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 6)
                .blur(radius: 3)
            Grain.tile.blendMode(.overlay).opacity(0.8)
            // The infrared port is marked on the top edge.
            Path { path in
                path.addLines([CGPoint(x: 131.5, y: 8.5), CGPoint(x: 135.5, y: 3), CGPoint(x: 139.5, y: 8.5)])
            }
            .fill(Color(white: 0.48))
        }
        .clipShape(Self.bodyShape)
        .overlay(
            Self.bodyShape.strokeBorder(
                LinearGradient(
                    colors: [Color(white: 0.34), Color(white: 0.12), Color(white: 0.03)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75))
    }

    // MARK: - Panel

    private var panel: some View {
        let crease = Metrics.creaseY - Metrics.panel.minY
        let step = Metrics.stepY - Metrics.panel.minY
        return ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Palette.panel.mix(with: .white, by: 0.035), Palette.panel, Palette.panel.mix(with: .black, by: 0.06)],
                startPoint: .top, endPoint: .bottom)
            // The area around the display slopes up to the crease and brightens on the way.
            LinearGradient(
                stops: [
                    .init(color: Palette.panelLight.mix(with: .black, by: 0.20), location: 0),
                    .init(color: Palette.panelLight.mix(with: .black, by: 0.08), location: 0.2),
                    .init(color: Palette.panelLight, location: 0.88),
                    .init(color: Palette.panelLight.mix(with: .white, by: 0.12), location: 0.985),
                    .init(color: Palette.panelLight, location: 1),
                ],
                startPoint: .top, endPoint: .bottom)
                .frame(height: crease)
            LinearGradient(
                colors: [Palette.panelLight.mix(with: .black, by: 0.10), Palette.panelLight.mix(with: .white, by: 0.02)],
                startPoint: .top, endPoint: .bottom)
                .frame(height: step - crease)
                .offset(y: crease)
            fold(dark: 0.50, light: 0.10).offset(y: crease - 1)
            fold(dark: 0.28, light: 0.03).offset(y: step - 1)
            // The panel is a fine matte, with only a trace of the case's texture.
            Grain.tile.blendMode(.overlay).opacity(0.07)
        }
        .clipShape(Self.panelShape)
        .overlay(
            Self.panelShape.strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.16), .white.opacity(0.05), .white.opacity(0.12)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 0.5))
        // The panel sits in a groove in the case.
        .background(Self.panelShape.stroke(Color.black, lineWidth: 3).blur(radius: 1))
    }

    /// A bend across the whole width: a soft shadow above a thin line of light.
    private func fold(dark: Double, light: Double) -> some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black.opacity(dark)], startPoint: .top, endPoint: .bottom)
                .frame(height: 1.5)
            LinearGradient(colors: [.black.opacity(dark), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 1.5)
            Color.white.opacity(light).frame(height: 0.75)
        }
    }

    /// The dished surround that slopes down to the glass.
    private var displayRecess: some View {
        let rect = Metrics.recess
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack {
            // The lip at the foot of the dish turns up towards the light.
            shape.fill(Color.white.opacity(0.20)).offset(y: 1.2).blur(radius: 1.2)
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Palette.recess.mix(with: .black, by: 0.30), location: 0),
                            .init(color: Palette.recess, location: 0.08),
                            .init(color: Palette.recess, location: 0.9),
                            .init(color: Palette.recess.mix(with: .white, by: 0.07), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom))
                .blur(radius: 1)
            HStack {
                LinearGradient(colors: [.black.opacity(0.25), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 9)
                Spacer()
                LinearGradient(colors: [.clear, .white.opacity(0.05)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 9)
            }
            .clipShape(shape)
            .blur(radius: 1)
        }
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
    }

    // MARK: - Printing

    private var printing: some View {
        Canvas { context, _ in
            for spec in KeyLayout.keys {
                let frame = KeyLayout.frame(of: spec.key)
                if let tile = KeyLayout.tile(behind: spec.key) {
                    context.fill(Path(tile), with: .color(Palette.panelLight.mix(with: .black, by: 0.04)))
                }

                let left = spec.left.map { LegendArt.glyph($0, cap: 7.9) } ?? Glyph()
                let right = spec.right.map { LegendArt.glyph($0, cap: 7.9) } ?? Glyph()
                let gap = spec.left == nil || spec.right == nil ? 0 : spec.gap
                let start = frame.midX + spec.shift - (left.width + gap + right.width) / 2
                let baseline = frame.minY - Metrics.legendLift
                context.fill(left.path.offsetBy(dx: start, dy: baseline), with: .color(Palette.purple))
                context.fill(
                    right.path.offsetBy(dx: start + left.width + gap, dy: baseline), with: .color(Palette.teal))

                if let alpha = spec.alpha {
                    let letter = LegendArt.glyph(alpha, cap: 8)
                    context.fill(
                        letter.path.offsetBy(dx: frame.maxX + 2, dy: frame.maxY + 2), with: .color(Palette.letter))
                }
                if spec.key == .on {
                    let cancel = LegendArt.glyph("CANCEL", cap: 7.9)
                    context.fill(
                        cancel.placed(centre: frame.midX - 2, baseline: frame.maxY + 12.5),
                        with: .color(Palette.letter))
                }
            }
        }
    }
}

/// The maker's badge, the model number and the G series emblem across the top.
private struct Nameplate: View {
    let memory: String
    let isAIAllowed: Bool

    var body: some View {
        Canvas { context, _ in
            let white = GraphicsContext.Shading.color(Palette.cream.mix(with: .white, by: 0.35))

            // The badge: a dark roundel knocked out of a white tablet.
            let badge = CGRect(x: 33.5, y: 23.5, width: 29.5, height: 19)
            context.fill(Path(roundedRect: badge, cornerRadius: 3), with: white)
            context.fill(
                Path(ellipseIn: CGRect(x: badge.midX - 8.25, y: badge.midY - 8.25, width: 16.5, height: 16.5)),
                with: .color(Palette.panel))
            let monogram = LegendArt.lettering("sn", font: "HelveticaNeue-BoldItalic", cap: 9.6, squeeze: 0.95)
            context.fill(monogram.centred(on: CGPoint(x: badge.midX - 0.3, y: badge.midY)), with: white)

            drawName(in: &context, with: white)

            let model = LegendArt.lettering(
                isAIAllowed ? "48GX+AI" : "48GX", font: "HelveticaNeue-BoldItalic", cap: 13.2, squeeze: 0.72, tracking: 0.7,
                weight: 0.8)
            context.fill(model.path.offsetBy(dx: 131.5, dy: 42), with: white)

            drawEmblem(in: &context)
            let memory = LegendArt.lettering(
                memory, font: "HelveticaNeue-BoldItalic", cap: 7, squeeze: 0.86, tracking: 0.6, weight: 0.2)
            context.fill(
                memory.placed(centre: 309.5, baseline: 62), with: .color(Palette.letter.mix(with: .black, by: 0.18)))
        }
    }

    /// SOFTWARE over N/E/R/D, both set to the same width.
    private func drawName(in context: inout GraphicsContext, with shading: GraphicsContext.Shading) {
        let font = "HelveticaNeue-Medium"
        let left: CGFloat = 66, width: CGFloat = 57, cap: CGFloat = 6.9

        let natural = LegendArt.lettering("SOFTWARE", font: font, cap: cap, squeeze: 1.05)
        let software = LegendArt.lettering(
            "SOFTWARE", font: font, cap: cap, squeeze: 1.05, tracking: (width - natural.width) / 7, weight: 0.35)
        context.fill(software.path.offsetBy(dx: left, dy: 31.6), with: shading)

        // The gaps between the letters are equal, with a slash in the middle of each.
        let baseline: CGFloat = 42
        let letters = ["N", "E", "R", "D"].map {
            LegendArt.lettering($0, font: font, cap: cap, squeeze: 1.05, weight: 0.35).path
        }
        let gap = (width - letters.reduce(0) { $0 + $1.boundingRect.width }) / 3
        var x = left
        var slashes = Path()
        for (index, letter) in letters.enumerated() {
            let bounds = letter.boundingRect
            context.fill(letter.offsetBy(dx: x - bounds.minX, dy: baseline), with: shading)
            x += bounds.width
            if index < 3 {
                slashes.move(to: CGPoint(x: x + gap / 2 - 1.7, y: baseline))
                slashes.addLine(to: CGPoint(x: x + gap / 2 + 1.7, y: baseline - cap))
            }
            x += gap
        }
        context.stroke(slashes, with: shading, lineWidth: 0.95)
    }

    /// A curve plotted on a tinted tile, with two teal sheets behind it.
    private func drawEmblem(in context: inout GraphicsContext) {
        var sheets = Path()
        sheets.addRect(CGRect(x: 297.5, y: 22.5, width: 33, height: 2.6))
        sheets.addRect(CGRect(x: 297.5, y: 26.3, width: 33, height: 2.6))
        sheets.addRect(CGRect(x: 323.5, y: 28.9, width: 7, height: 12.6))
        context.fill(sheets, with: .color(Palette.teal.mix(with: .black, by: 0.12)))

        let tile = CGRect(x: 290, y: 31, width: 32, height: 18)
        context.fill(Path(tile), with: .color(Color(red: 0.66, green: 0.57, blue: 0.55)))

        var plot = Path()
        plot.move(to: CGPoint(x: tile.minX, y: tile.midY + 1))
        plot.addLine(to: CGPoint(x: tile.maxX, y: tile.midY + 1))
        plot.move(to: CGPoint(x: 301.5, y: tile.minY))
        plot.addLine(to: CGPoint(x: 301.5, y: tile.maxY))
        context.stroke(plot, with: .color(Palette.cream), lineWidth: 1)
        var curve = Path()
        curve.move(to: CGPoint(x: 287.5, y: 44.5))
        curve.addCurve(
            to: CGPoint(x: 300.5, y: 41), control1: CGPoint(x: 289, y: 34), control2: CGPoint(x: 296.5, y: 34.5))
        curve.addCurve(
            to: CGPoint(x: 321.5, y: 36), control1: CGPoint(x: 306, y: 50), control2: CGPoint(x: 316, y: 49.5))
        context.stroke(curve, with: .color(Palette.cream), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
    }
}
