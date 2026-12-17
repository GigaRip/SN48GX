// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

// Renders an app's icon, as macOS draws it, into an .iconset that iconutil turns into an .icns.
//
// Usage: swift render-volume-icon.swift <path to .app> <path to .iconset to create>
//
// macOS masks an app icon's images into its rounded app icon shape and shades them wherever it shows
// an app. Nothing does that for a custom file or volume icon, which shows its images as they are.
// Asking NSWorkspace for the app's icon gets the rounded, shaded icon Finder and the Dock show, so the
// DMG's icons match the app's exactly.

import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
	FileHandle.standardError.write(Data("usage: swift render-volume-icon.swift <app> <iconset>\n".utf8))
	exit(2)
}
let appPath = arguments[1]
let iconsetPath = arguments[2]

guard FileManager.default.fileExists(atPath: appPath) else {
	FileHandle.standardError.write(Data("error: no app at \(appPath)\n".utf8))
	exit(1)
}
let images: [(name: String, pixels: Int)] = [
	("icon_16x16", 16), ("icon_16x16@2x", 32),
	("icon_32x32", 32), ("icon_32x32@2x", 64),
	("icon_128x128", 128), ("icon_128x128@2x", 256),
	("icon_256x256", 256), ("icon_256x256@2x", 512),
	("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

/// A bitmap of the given size with `draw` drawn into it.
func bitmap(pixels: Int, draw: (NSRect) -> Void) -> NSBitmapImageRep {
	guard
		let bitmap = NSBitmapImageRep(
			bitmapDataPlanes: nil,
			pixelsWide: pixels,
			pixelsHigh: pixels,
			bitsPerSample: 8,
			samplesPerPixel: 4,
			hasAlpha: true,
			isPlanar: false,
			colorSpaceName: .deviceRGB,
			bytesPerRow: 0,
			bitsPerPixel: 0
		)
	else {
		FileHandle.standardError.write(Data("error: could not make a \(pixels)-pixel bitmap\n".utf8))
		exit(1)
	}
	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
	draw(NSRect(x: 0, y: 0, width: pixels, height: pixels))
	NSGraphicsContext.restoreGraphicsState()
	return bitmap
}

/// How far apart two bitmaps are once both are shrunk to a thumbnail: the mean difference
/// of their bytes, from 0 for the same picture to 255.
func difference(_ first: NSBitmapImageRep, _ second: NSBitmapImageRep) -> Double {
	let side = 48
	let thumbnails = [first, second].map { source in
		bitmap(pixels: side) { rect in
			source.draw(
				in: rect, from: .zero, operation: .copy, fraction: 1, respectFlipped: false,
				hints: [.interpolation: NSImageInterpolation.high]
			)
		}
	}
	guard let a = thumbnails[0].bitmapData, let b = thumbnails[1].bitmapData else { return 255 }
	var total = 0
	for row in 0..<side {
		for byte in 0..<(side * 4) {
			let offset = row * thumbnails[0].bytesPerRow + byte
			total += abs(Int(a[offset]) - Int(b[offset]))
		}
	}
	return Double(total) / Double(side * side * 4)
}

// macOS draws an app's larger icons in the background, and for an app built moments ago
// it can hand back its blank placeholder at one size while the others are ready. Every
// size shows the same picture, so each is checked against the smallest, and the icon is
// asked for again until they all agree.
var rendered: [NSBitmapImageRep] = []
var worst = 0.0
let attempts = 20
for attempt in 1...attempts {
	let icon = NSWorkspace.shared.icon(forFile: appPath)
	// Drawing at each pixel size lets NSImage pick the representation macOS made for that size.
	rendered = images.map { image in
		bitmap(pixels: image.pixels) { rect in
			icon.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
		}
	}
	// The 128-pixel icon is the yardstick: big enough to compare, and always ready. Measured
	// this way the real icon's larger sizes differ from it by under 10, the placeholder by 80.
	let yardstick = rendered[4]
	worst = rendered.dropFirst(4).map { difference($0, yardstick) }.max() ?? 0
	if worst < 30 { break }
	if attempt == attempts {
		FileHandle.standardError.write(
			Data("error: macOS did not give every size of the app's icon (difference \(worst))\n".utf8)
		)
		exit(1)
	}
	FileHandle.standardError.write(Data("    the app's icon is not ready; asking again (\(attempt))\n".utf8))
	Thread.sleep(forTimeInterval: 1)
}

try FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)
for (image, bitmap) in zip(images, rendered) {
	guard let png = bitmap.representation(using: .png, properties: [:]) else {
		FileHandle.standardError.write(Data("error: could not encode \(image.name).png\n".utf8))
		exit(1)
	}
	try png.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(image.name).png"))
}
