// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Sparkle
import SwiftUI

/// Makes sure the calculator is on screen and stays running.
///
/// SwiftUI doesn't always open the app's one window: when the app starts without becoming
/// active (opened behind another app, or with Sparkle's update prompt taking the front),
/// no calculator appears. With no window of its own, closing any other window — such as
/// that prompt — then counted as closing the last one, and the app quit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let windowID = "main"

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // After SwiftUI has had its chance to open the window itself.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showCalculatorIfMissing() }
    }

    /// Clicking the Dock icon brings the calculator back if it isn't showing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showCalculatorIfMissing()
        return true
    }

    private func showCalculatorIfMissing() {
        let isShowing = NSApp.windows.contains { window in
            window.isVisible && window.identifier?.rawValue.hasPrefix(Self.windowID) == true
        }
        if !isShowing { EnvironmentValues().openWindow(id: Self.windowID) }
    }
}

/// The same program is both the calculator and, when an AI starts it with `--mcp`, the helper
/// that the AI talks to. The helper has no window, and passes on what it is asked to the
/// calculator on the screen.
@main
enum Launch {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--mcp" { MCPHelper.run() } else { SN48GXApp.main() }
    }
}

struct SN48GXApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// The tests run inside the app, which must then leave the real calculator's memory alone.
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    @State private var model: CalculatorModel
    @State private var control: AIControl

    /// Drives in-app updates via Sparkle. Held for the app's lifetime so the updater keeps
    /// running. It starts checking for updates at launch, except in the tests.
    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: !isTesting,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

    init() {
        let model = Self.isTesting ? CalculatorModel() : CalculatorModel.restored()
        let control = AIControl(model: model)
        if !Self.isTesting { control.resume() }
        _model = State(initialValue: model)
        _control = State(initialValue: control)
    }

    var body: some Scene {
        Window("SN-48GX", id: AppDelegate.windowID) {
            CalculatorView(model: model, control: control)
                .fixedSize()
                .background(WindowShadow())
        }
        // No title bar or window background: the calculator body is the window.
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesView(updater: updaterController.updater)
            }
        }
    }
}
