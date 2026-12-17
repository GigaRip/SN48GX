// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import CoreText
import SwiftUI

/// Outlines standing on a baseline at y = 0 and starting at x = 0.
struct Glyph {
    var path = Path()
    var width: CGFloat = 0

    mutating func add(_ other: Glyph, gap: CGFloat = 0, raise: CGFloat = 0) {
        path.addPath(other.path, transform: CGAffineTransform(translationX: width + gap, y: -raise))
        width += gap + other.width
    }

    /// The outlines moved so they are centred on `x` and stand on `baseline`.
    func placed(centre x: CGFloat, baseline: CGFloat) -> Path {
        path.applying(CGAffineTransform(translationX: x - width / 2, y: baseline))
    }

    /// The outlines moved so that what is drawn is centred on a point.
    func centred(on point: CGPoint) -> Path {
        let bounds = path.boundingRect
        return path.applying(
            CGAffineTransform(translationX: point.x - bounds.midX, y: point.y - bounds.midY))
    }
}

/// Draws the legends as outlines rather than text: the original's lettering is a narrower
/// Helvetica than the system has, and many of its symbols are in no font.
enum LegendArt {
    private static let sansFont = "HelveticaNeue-Bold"
    private static let italicFont = "TimesNewRomanPS-BoldItalicMT"
    private static let serifFont = "TimesNewRomanPS-BoldMT"

    /// A legend whose capitals are `cap` tall.
    static func glyph(
        _ legend: String, cap: CGFloat, squeeze: CGFloat = 0.76, tracking: CGFloat = 0.35
    ) -> Glyph {
        func sans(_ text: String, _ scale: CGFloat = 1) -> Glyph {
            lettering(text, font: sansFont, cap: cap * scale, squeeze: squeeze, tracking: tracking, weight: cap * 0.035)
        }
        /// A variable whose lowercase letters stand `scale` capitals tall.
        func variable(_ text: String, _ scale: CGFloat = 1) -> Glyph {
            lettering(text, font: italicFont, cap: cap * scale * 1.45, squeeze: 0.96, weight: cap * 0.05)
        }
        func serif(_ text: String, _ scale: CGFloat = 1) -> Glyph {
            lettering(text, font: serifFont, cap: cap * scale)
        }
        func stroked(_ width: CGFloat, weight: CGFloat, _ draw: (inout Path) -> Void) -> Glyph {
            var line = Path()
            draw(&line)
            return Glyph(
                path: line.strokedPath(StrokeStyle(lineWidth: weight, lineJoin: .miter)), width: width)
        }
        /// Two marks with room for something between them.
        func pair(_ first: Glyph, _ second: Glyph, gap: CGFloat) -> Glyph {
            var result = first
            result.add(second, gap: gap)
            return result
        }

        switch legend {
        case "√x":
            return radical(over: variable("x", 0.8), cap: cap)
        case "ˣ√y":
            var result = variable("x", 0.62)
            result.path = result.path.offsetBy(dx: 0, dy: -cap * 0.72)
            result.add(radical(over: variable("y", 0.66), cap: cap * 0.92), gap: -cap * 0.18)
            return result
        case "x²":
            var result = variable("x", 0.9)
            result.add(sans("2", 0.72), gap: cap * 0.12, raise: cap * 0.72)
            return result
        case "10ˣ":
            var result = sans("10")
            result.add(variable("x", 0.66), gap: cap * 0.1, raise: cap * 0.72)
            return result
        case "eˣ":
            var result = variable("e", 0.95)
            result.add(variable("x", 0.66), gap: cap * 0.08, raise: cap * 0.72)
            return result
        case "yˣ":
            var result = variable("y", 0.76)
            result.add(variable("x", 0.74), gap: cap * 0.02, raise: cap * 0.36)
            return result
        case "1/x":
            var result = sans("1", 0.82)
            result.path = result.path.offsetBy(dx: 0, dy: -cap * 0.36)
            result.add(
                stroked(cap * 0.42, weight: cap * 0.13) { line in
                    line.move(to: CGPoint(x: 0, y: cap * 0.12))
                    line.addLine(to: CGPoint(x: cap * 0.42, y: -cap * 1.15))
                }, gap: cap * 0.04)
            result.add(variable("x", 0.74), gap: -cap * 0.02)
            return result
        case "∂", "∫":
            return lettering(legend, font: italicFont, cap: cap * 1.05, weight: cap * (legend == "∫" ? 0.11 : 0.07))
        case "Σ":
            return serif(legend, 1.05)
        case "π":
            return lettering(legend, font: sansFont, cap: cap * 1.22, squeeze: 0.9, weight: cap * 0.03)
        case "#":
            return lettering(legend, font: sansFont, cap: cap * 1.06, squeeze: 1.1)
        case ",":
            return lettering(legend, font: sansFont, cap: cap * 1.5)
        case "α":
            return serif(legend, 1.4)
        case "( )", "{ }":
            let marks = legend.split(separator: " ").map { sans(String($0), 1.08) }
            return pair(marks[0], marks[1], gap: cap * (legend == "( )" ? 1.75 : 1.1))
        case "[ ]":
            return pair(sans("["), sans("]"), gap: cap * 0.85)
        case "_":
            return bar(width: cap * 1.5, height: cap * 0.19, lift: 0)
        case "« »":
            func chevrons(opening: Bool) -> Glyph {
                stroked(cap * 1.4, weight: cap * 0.18) { line in
                    for start in [0, cap * 0.75] {
                        let open = start + (opening ? cap * 0.62 : 0), point = start + (opening ? 0 : cap * 0.62)
                        line.move(to: CGPoint(x: open, y: -cap * 0.78))
                        line.addLine(to: CGPoint(x: point, y: -cap * 0.44))
                        line.addLine(to: CGPoint(x: open, y: -cap * 0.10))
                    }
                }
            }
            return pair(chevrons(opening: true), chevrons(opening: false), gap: cap * 0.5)
        case "\" \"":
            var mark = bar(width: cap * 0.22, height: cap * 0.5, lift: cap * 0.62)
            mark.add(mark, gap: cap * 0.2)
            return pair(mark, mark, gap: cap * 0.6)
        case ": :":
            var mark = bar(width: cap * 0.24, height: cap * 0.24, lift: cap * 0.04)
            mark.path.addPath(bar(width: cap * 0.24, height: cap * 0.24, lift: cap * 0.66).path)
            return pair(mark, mark, gap: cap * 1.05)
        case "=":
            var result = bar(width: cap, height: cap * 0.18, lift: cap * 0.18)
            result.path.addPath(bar(width: cap, height: cap * 0.18, lift: cap * 0.56).path)
            return result
        case "⟶":
            return polygon(width: cap * 2.5, [
                (0, 0.39), (1.4, 0.39), (1.4, 0.0), (2.5, 0.48), (1.4, 0.96), (1.4, 0.57), (0, 0.57),
            ], cap: cap)
        case "↵":
            return polygon(width: cap * 2.5, [
                (0, 0.40), (1.05, 0.86), (1.05, 0.49), (2.32, 0.49), (2.32, 1.12), (2.5, 1.12),
                (2.5, 0.31), (1.05, 0.31), (1.05, -0.06),
            ], cap: cap)
        case "∠":
            // A measured angle: two sides joined by an arc.
            return stroked(cap * 1.6, weight: cap * 0.17) { line in
                line.move(to: CGPoint(x: cap * 1.18, y: -cap * 1.1))
                line.addLine(to: CGPoint(x: cap * 0.14, y: -cap * 0.08))
                line.addLine(to: CGPoint(x: cap * 1.6, y: -cap * 0.08))
                line.move(to: CGPoint(x: cap * 0.98, y: -cap * 0.98))
                line.addQuadCurve(
                    to: CGPoint(x: cap * 1.38, y: -cap * 0.08), control: CGPoint(x: cap * 1.38, y: -cap * 0.62))
            }
        case "→NUM":
            var result = polygon(width: cap * 0.92, [
                (0, 0.36), (0.38, 0.36), (0.38, 0.06), (0.92, 0.5), (0.38, 0.94), (0.38, 0.64), (0, 0.64),
            ], cap: cap)
            result.add(sans("NUM"), gap: cap * 0.06)
            return result
        case "▲":
            return polygon(width: cap * 1.3, [(0, 0), (0.65, 1.36), (1.3, 0)], cap: cap)
        case "▼":
            return polygon(width: cap * 1.3, [(0, 1.36), (1.3, 1.36), (0.65, 0)], cap: cap)
        case "◀":
            return polygon(width: cap * 1.36, [(0, 0.65), (1.36, 1.3), (1.36, 0)], cap: cap)
        case "▶":
            return polygon(width: cap * 1.36, [(0, 0), (0, 1.3), (1.36, 0.65)], cap: cap)
        case "←":
            return polygon(width: cap * 1.25, [
                (0, 0.52), (0.64, 1.04), (0.64, 0.78), (1.25, 0.78), (1.25, 0.26), (0.64, 0.26), (0.64, 0),
            ], cap: cap)
        case "'":
            return bar(width: cap * 0.2, height: cap * 0.58, lift: 0)
        case "÷":
            var result = bar(width: cap * 1.16, height: cap * 0.2, lift: cap * 0.48)
            for lift in [0, cap * 0.86] {
                result.path.addEllipse(in: CGRect(
                    x: cap * 0.43, y: -lift - cap * 0.3, width: cap * 0.3, height: cap * 0.3))
            }
            return result
        case "×":
            return stroked(cap, weight: cap * 0.28) { line in
                line.move(to: .zero)
                line.addLine(to: CGPoint(x: cap * 0.84, y: -cap * 0.84))
                line.move(to: CGPoint(x: cap * 0.84, y: 0))
                line.addLine(to: CGPoint(x: 0, y: -cap * 0.84))
            }
        case "−":
            return bar(width: cap * 1.2, height: cap * 0.24, lift: cap * 0.4)
        case "+":
            var result = bar(width: cap * 1.24, height: cap * 0.26, lift: cap * 0.49)
            result.path = result.path.union(
                Path(CGRect(x: cap * 0.49, y: -cap * 1.24, width: cap * 0.26, height: cap * 1.24)))
            return result
        case "+/−":
            var result = Glyph()
            result.path.addRect(CGRect(x: 0, y: -cap * 0.82, width: cap * 0.62, height: cap * 0.17))
            result.path = result.path.union(
                Path(CGRect(x: cap * 0.225, y: -cap * 1.045, width: cap * 0.17, height: cap * 0.62)))
            result.width = cap * 0.62
            result.add(
                stroked(cap * 0.5, weight: cap * 0.15) { line in
                    line.move(to: .zero)
                    line.addLine(to: CGPoint(x: cap * 0.5, y: -cap))
                }, gap: cap * 0.1)
            result.add(bar(width: cap * 0.66, height: cap * 0.17, lift: cap * 0.2), gap: cap * 0.06)
            return result
        case "•":
            let size = cap * 0.46
            return Glyph(path: Path(ellipseIn: CGRect(x: 0, y: -size, width: size, height: size)), width: size)
        default:
            return sans(legend)
        }
    }

    /// Text as outlines, narrowed by `squeeze`, with `tracking` points between letters and
    /// strokes made `weight` points thicker.
    static func lettering(
        _ text: String, font name: String, cap: CGFloat, squeeze: CGFloat = 1, tracking: CGFloat = 0,
        weight: CGFloat = 0
    ) -> Glyph {
        let reference = CTFontCreateWithName(name as CFString, 100, nil)
        let font = CTFontCreateWithName(name as CFString, cap * 100 / CTFontGetCapHeight(reference), nil)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))

        var result = Glyph()
        var index = 0
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            // A symbol the font lacks is laid out in a substitute, so each run is asked for its own.
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName as String] as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                var place = CGAffineTransform(
                    a: squeeze, b: 0, c: 0, d: -1, tx: position.x * squeeze + tracking * CGFloat(index), ty: 0)
                if let outline = CTFontCreatePathForGlyph(runFont, glyph, &place) {
                    result.path.addPath(Path(outline))
                }
                index += 1
            }
        }
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        result.width = width * squeeze + tracking * CGFloat(max(0, index - 1))
        if weight > 0 {
            result.path = result.path.union(
                result.path.strokedPath(StrokeStyle(lineWidth: weight, lineJoin: .round)))
        }
        return result
    }

    private static func bar(width: CGFloat, height: CGFloat, lift: CGFloat) -> Glyph {
        Glyph(path: Path(CGRect(x: 0, y: -lift - height, width: width, height: height)), width: width)
    }

    /// A closed outline from points in capitals, measured up from the baseline.
    private static func polygon(width: CGFloat, _ points: [(CGFloat, CGFloat)], cap: CGFloat) -> Glyph {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0 * cap, y: -$0.1 * cap) })
        path.closeSubpath()
        return Glyph(path: path, width: width)
    }

    /// A radical sign with its bar running over `content` and ending in a short tick.
    private static func radical(over content: Glyph, cap: CGFloat) -> Glyph {
        let top = -cap * 1.12
        let end = cap * 0.56 + content.width + cap * 0.22
        var sign = Path()
        sign.move(to: CGPoint(x: 0, y: -cap * 0.50))
        sign.addLine(to: CGPoint(x: cap * 0.22, y: -cap * 0.04))
        sign.addLine(to: CGPoint(x: cap * 0.46, y: top))
        sign.addLine(to: CGPoint(x: end, y: top))
        sign.addLine(to: CGPoint(x: end, y: top + cap * 0.24))
        var result = Glyph(
            path: sign.strokedPath(StrokeStyle(lineWidth: cap * 0.14, lineJoin: .miter)), width: cap * 0.56)
        result.add(content)
        result.width = end
        return result
    }
}
