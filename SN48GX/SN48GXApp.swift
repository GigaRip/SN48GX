// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

@main
struct SN48GXApp: App {
    /// The tests run inside the app, where asking for a ROM would hold them up for ever.
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    @State private var model = isTesting ? CalculatorModel() : CalculatorModel.restored()

    var body: some Scene {
        Window("SN-48GX", id: "main") {
            CalculatorView(model: model)
                .fixedSize()
                .background(WindowShadow())
                .task { if !model.hasROM, !Self.isTesting { model.chooseROM() } }
        }
        // No title bar or window background: the calculator body is the window.
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
    }
}
