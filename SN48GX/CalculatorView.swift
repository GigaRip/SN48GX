// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

struct CalculatorView: View {
    let model: CalculatorModel
    let control: AIControl
    @FocusState private var focused: Bool
    /// Keys now held down on the Mac keyboard, as against with the mouse.
    @State private var typed: Set<Key> = []
    @State private var isTakingCardOut = false
    /// The same stored setting `KeySound` reads. Held as view state so the menu follows it.
    @AppStorage(KeySound.defaultsKey) private var keyClick = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            FaceplateView(memory: memory, isAIAllowed: control.isAllowed)
            memoryLabel
            display
            ForEach(KeyLayout.keys) { spec in
                let frame = KeyLayout.frame(of: spec.key)
                KeyView(
                    spec: spec,
                    isHeld: model.heldKeys.contains(spec.key),
                    onDown: { model.keyDown(spec.key) },
                    onUp: { model.keyUp(spec.key) })
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: Metrics.bodySize.width, height: Metrics.bodySize.height, alignment: .topLeading)
        .contentShape(FaceplateView.bodyShape)
        // With no title bar, the window controls live in a right-click menu on the case.
        .contextMenu {
            Button("About SN-48GX") {
                NSApp.activate()
                NSApp.orderFrontStandardAboutPanel(nil)
            }
            Button("Hide SN-48GX") { NSApp.hide(nil) }
            Divider()
            Toggle("Key Click", isOn: $keyClick)
            Divider()
            Menu("Memory") { memoryChoices }
            Menu("AI Control") { aiChoices }
            Button("Choose ROM…") { model.chooseROM() }
            Button("Reset Calculator") { model.reset() }
            Divider()
            Button("Quit SN-48GX") { NSApp.terminate(nil) }
        }
        // The case itself is the drag handle. Keys still take their own clicks.
        .gesture(WindowDragGesture())
        .allowsWindowActivationEvents(true)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(phases: [.down, .up]) { press in
            if press.modifiers.contains(.command) {
                // There is no window to close separately from the app, so Cmd-W quits.
                guard press.phase == .down, press.characters.lowercased() == "w" else { return .ignored }
                NSApp.terminate(nil)
                return .handled
            }
            let key = Self.key(for: press)
            if press.phase == .down {
                guard let key else { return .ignored }
                model.keyDown(key)
                typed.insert(key)
            } else if let key, typed.remove(key) != nil {
                model.keyUp(key)
            } else {
                // Letting go of Shift first makes "+" come up as "=", so what came up is unknown.
                releaseTypedKeys()
            }
            return .handled
        }
        // Keys let go of while Command is down, or in another app, are never reported.
        .onModifierKeysChanged(mask: .command) { _, _ in releaseTypedKeys() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            releaseTypedKeys()
        }
        .alert(
            model.problem?.title ?? "", isPresented: Binding(get: { model.problem != nil }, set: { _ in model.problem = nil }),
            actions: {}, message: { Text(model.problem?.reason ?? "") })
        .alert("Go back to 128K?", isPresented: $isTakingCardOut) {
            Button("Go Back to 128K") { model.setExpanded(false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything stored is kept if it fits in 128K. If it doesn't, nothing is changed.")
        }
        .onAppear { focused = true }
    }

    /// What is printed on the case.
    private var memory: String {
        let own = model.isExpanded ? "256K" : "128K"
        return model.hasBigCard ? own + " + 4M" : own + " RAM"
    }

    /// The memory size printed on the case doubles as a menu to change it.
    private var memoryLabel: some View {
        Menu { memoryChoices } label: { Color.clear.contentShape(Rectangle()) }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel(memory)
            .frame(width: Metrics.memoryLabel.width, height: Metrics.memoryLabel.height)
            .offset(x: Metrics.memoryLabel.minX, y: Metrics.memoryLabel.minY)
    }

    @ViewBuilder
    private var memoryChoices: some View {
        Picker("Memory", selection: Binding(get: { model.isExpanded }, set: { expanded in
            if expanded { model.setExpanded(true) } else if model.isExpanded { isTakingCardOut = true }
        })) {
            Text("128K").tag(false)
            Text("256K, with a Memory Card").tag(true)
        }
        .pickerStyle(.inline)
        .labelsHidden()
        Divider()
        Toggle("4 MB Card in Port 2", isOn: Binding(get: { model.hasBigCard }, set: { model.setBigCard($0) }))
    }

    @ViewBuilder
    private var aiChoices: some View {
        Toggle("Allow an AI to Use the Calculator", isOn: Binding(get: { control.isAllowed }, set: { control.allow($0) }))
        Divider()
        Button("Connect to Claude…") { control.connectToClaude() }
        Menu("Other AI Apps") {
            // What is copied names where the app is, so it is no use if that won't last.
            Button("Copy Command for Claude Code") { if control.placementLasts() { copy(MCPHelper.command) } }
            Button("Copy Settings for ChatGPT and Codex") { if control.placementLasts() { copy(MCPHelper.codexSettings) } }
            Button("Copy Settings as JSON") { if control.placementLasts() { copy(MCPHelper.settings) } }
        }
        Divider()
        Button(control.undoable.last.map { "Undo the AI's \($0.what)" } ?? "Undo the AI's Last Change") { control.undo() }
            .disabled(control.undoable.isEmpty)
        Menu("Go Back to Before an AI's Changes") {
            ForEach(control.keptMemories) { kept in
                Button(kept.date.formatted(date: .abbreviated, time: .shortened)) { control.goBack(to: kept) }
            }
        }
        .disabled(control.keptMemories.isEmpty)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// The glass, set below the recess so that its upper edge lies in shadow.
    private var display: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        // The transmit annunciator is the 48's own sign that something outside is driving it, as
        // in a transfer, so it is lit while an AI is at the keys.
        let annunciators = model.annunciators.union(model.aiIsAtTheKeys ? .transmitting : [])
        return LCDView(screen: model.screen, annunciators: annunciators)
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.42), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 8)
            }
            .overlay(alignment: .leading) {
                LinearGradient(colors: [.black.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 5)
            }
            // A faint sheen across the glass.
            .overlay(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.10), location: 0),
                        .init(color: .clear, location: 0.6),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(shape)
            .background(shape.stroke(Color.black, lineWidth: 2.5).blur(radius: 0.6).offset(y: -0.5))
            .frame(width: Metrics.glass.width, height: Metrics.glass.height)
            .offset(x: Metrics.glass.minX, y: Metrics.glass.minY)
    }

    private func releaseTypedKeys() {
        typed.forEach(model.keyUp)
        typed = []
    }

    /// Mac keyboard shortcuts for the unshifted keys.
    private static func key(for press: KeyPress) -> Key? {
        switch press.key {
        case .return: return .enter
        case .delete: return .back
        case .deleteForward: return .del
        case .escape: return .on
        case .upArrow: return .up
        case .downArrow: return .down
        case .leftArrow: return .left
        case .rightArrow: return .right
        case .space: return .space
        default: break
        }
        switch press.characters {
        case "0": return .d0
        case "1": return .d1
        case "2": return .d2
        case "3": return .d3
        case "4": return .d4
        case "5": return .d5
        case "6": return .d6
        case "7": return .d7
        case "8": return .d8
        case "9": return .d9
        case "+": return .add
        case "-": return .subtract
        case "*": return .multiply
        case "/": return .divide
        case ".": return .dot
        case "'": return .quote
        default: return nil
        }
    }
}
