// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import AppKit

/// Makes what Claude's desktop app installs to find the calculator: a bundle of the kind it
/// opens, holding a description and a script that starts the helper.
@MainActor
enum ClaudeConnection {
    struct Failure: LocalizedError {
        var errorDescription: String? { "The file for Claude couldn't be written." }
    }

    /// The bundle, written into a folder.
    static func make(in folder: URL) throws -> URL {
        let files = FileManager.default
        let work = folder.appending(path: "for-claude")
        try? files.removeItem(at: work)
        try files.createDirectory(at: work.appending(path: "server"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        let manifest = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try manifest.write(to: work.appending(path: "manifest.json"))
        let script = work.appending(path: "server/connect.sh")
        try Data(self.script.utf8).write(to: script)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        var contents = ["manifest.json", "server"]
        if let icon {
            try icon.write(to: work.appending(path: "icon.png"))
            contents.append("icon.png")
        }

        let bundle = folder.appending(path: "SN-48GX.mcpb")
        try? files.removeItem(at: bundle)
        let zip = Process()
        zip.executableURL = URL(filePath: "/usr/bin/zip")
        zip.currentDirectoryURL = work
        zip.arguments = ["-q", "-r", "-X", bundle.path] + contents
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw Failure() }
        return bundle
    }

    private static var manifest: [String: Any] {
        [
            "manifest_version": "0.3",
            "name": "sn48gx",
            "display_name": "SN-48GX",
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0",
            "description": "Explore and use the HP 48GX calculator on your screen by talking to Claude.",
            "long_description": """
                Lets Claude work SN-48GX, the HP 48GX on your Mac: run calculations and programs, plot, look through \
                what is stored, and show how things are done on the keys. SN-48GX has to be open, with AI Control \
                allowed in its right-click menu. Nothing leaves your Mac except through Claude.
                """,
            "author": ["name": "GigaRip LLC", "url": "https://sn48gx.com"],
            "homepage": "https://sn48gx.com",
            "icon": "icon.png",
            "server": [
                "type": "binary",
                "entry_point": "server/connect.sh",
                // Run by the shell, so that it works whether or not installing keeps the script executable.
                "mcp_config": ["command": "/bin/sh", "args": ["${__dirname}/server/connect.sh"]] as [String: Any],
            ] as [String: Any],
            "tools": MCPHelper.tools.map { ["name": $0["name"] ?? "", "description": $0["title"] ?? ""] },
            "prompts_generated": true,
            "compatibility": ["platforms": ["darwin"]],
        ]
    }

    /// Finds the app again if it has been moved since.
    private static var script: String {
        func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let name = URL(filePath: MCPHelper.executable).lastPathComponent
        let app = Bundle.main.bundleURL
        return """
            #!/bin/sh
            # Starts the helper inside SN-48GX, wherever the app is now.
            inside=\(quoted("Contents/MacOS/" + name))
            for app in \(quoted(app.path)) \(quoted("/Applications/" + app.lastPathComponent)) "$HOME"/\(quoted("Applications/" + app.lastPathComponent)); do
                [ -x "$app/$inside" ] && exec "$app/$inside" --mcp
            done
            app=$(mdfind \(quoted("kMDItemCFBundleIdentifier == \"\(Bundle.main.bundleIdentifier ?? "")\"")) | head -n 1)
            [ -x "$app/$inside" ] && exec "$app/$inside" --mcp
            echo "SN-48GX can't be found. Open it and choose Connect to Claude again." >&2
            exit 1

            """
    }

    private static var icon: Data? {
        let side = 256
        guard let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: image)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return image.representation(using: .png, properties: [:])
    }
}
