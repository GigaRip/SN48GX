// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

/// A borderless window has no shadow by default. This turns the system shadow on;
/// macOS shapes it to the opaque content, so it follows the calculator's rounded corners.
struct WindowShadow: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.hasShadow = true
            KeyableWindow.adopt(window)
            // Recompute once the content has drawn, so the shadow matches its outline.
            DispatchQueue.main.async { window.invalidateShadow() }
        }
    }

    /// Keeps the shadow matched to the content while it changes shape, as during the flip.
    static func follow(for duration: TimeInterval) {
        let end = Date().addingTimeInterval(duration)
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
            NSApp.windows.forEach { $0.invalidateShadow() }
            if Date() >= end { timer.invalidate() }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ nsView: Probe, context: Context) {}
}
