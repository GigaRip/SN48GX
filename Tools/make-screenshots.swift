// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

// Renders the front to a PNG with a transparent background. An optional scale, 2 unless
// given, sets the pixels to a point.
//
// This file is compiled together with the app's own sources, all but the app entry point
// and the menu command that needs Sparkle:
//
//   swiftc -parse-as-library $(ls SN48GX/*.swift | grep -vE 'SN48GXApp|CheckForUpdates') \
//       Tools/make-screenshots.swift -o /tmp/make-screenshots && /tmp/make-screenshots Screenshots
import AppKit
import SwiftUI

@main
struct MakeScreenshots {
    @MainActor
    static func main() throws {
        let arguments = CommandLine.arguments
        guard (2...3).contains(arguments.count) else {
            print("usage: make-screenshots <output folder> [scale]")
            exit(1)
        }
        let folder = URL(fileURLWithPath: arguments[1])
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let model = CalculatorModel(screen: .sample)
        let renderer = ImageRenderer(content: CalculatorView(model: model, control: AIControl(model: model)).fixedSize())
        renderer.scale = arguments.count == 3 ? Double(arguments[2]) ?? 2 : 2
        renderer.isOpaque = false
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else {
            fatalError("Could not render the front")
        }
        try png.write(to: folder.appendingPathComponent("front.png"))
    }
}
