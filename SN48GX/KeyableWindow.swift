// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import AppKit
import ObjectiveC

/// A borderless window refuses to become the key window, so it never receives key presses.
/// SwiftUI creates the window, so it cannot be subclassed; instead the two methods that
/// refuse key and main status are overridden on the window's own class.
enum KeyableWindow {
    static func adopt(_ window: NSWindow) {
        guard !window.canBecomeKey, let windowClass = object_getClass(window) else { return }
        for selector in [#selector(getter: NSWindow.canBecomeKey), #selector(getter: NSWindow.canBecomeMain)] {
            guard let method = class_getInstanceMethod(windowClass, selector) else { continue }
            let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
            class_replaceMethod(windowClass, selector, imp_implementationWithBlock(yes), method_getTypeEncoding(method))
        }
        window.makeKey()
    }
}
