// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import AppKit
import Observation

/// Lets an AI work the calculator on the screen, while the user allows it. This carries out the
/// tools that `MCPHelper` offers.
@MainActor
@Observable
final class AIControl {
    static let defaultsKey = "allowAIControl"
    /// The longest a tool waits for the calculator, in seconds. AI apps give up after a while.
    nonisolated static let longestWait = 45.0

    struct Request: Codable {
        /// Stands for one run of the helper.
        var session: String
        var tool: String
        var arguments: Arguments
    }

    struct Arguments: Codable {
        var keys: [String]?
        var text: String?
        var wait: Double?
    }

    struct Answer: Codable {
        var text: String
        /// A picture of the display, as a PNG.
        var picture: Data?
        var isError = false
    }

    struct Refusal: LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
    }

    private(set) var isAllowed = false
    private(set) var keptMemories = Storage.keptMemories

    @ObservationIgnored private let model: CalculatorModel
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var listener: ControlListener?
    @ObservationIgnored private var isWorking = false
    @ObservationIgnored private var sessions: Set<String> = []
    @ObservationIgnored private var reader: (version: String, reader: ScreenReader)?

    init(model: CalculatorModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
    }

    // MARK: - Allowing it

    /// Carries on as it was left when the app last quit.
    func resume() {
        if defaults.bool(forKey: Self.defaultsKey) { allow(true) }
    }

    func allow(_ allowed: Bool) {
        guard allowed != isAllowed else { return }
        if allowed {
            do {
                listener = try ControlListener { [weak self] request in await self?.answer(request) ?? Data() }
            } catch {
                model.problem = ("AI control can't be turned on", error.localizedDescription)
                return
            }
        } else {
            listener?.stop()
            listener = nil
            model.stopTyping()
        }
        isAllowed = allowed
        defaults.set(allowed, forKey: Self.defaultsKey)
    }

    func goBack(to copy: Storage.KeptMemory) {
        model.goBack(to: copy)
        keptMemories = Storage.keptMemories
    }

    // MARK: - Answering

    private func answer(_ request: Data) async -> Data {
        let answer: Answer
        do {
            answer = try await carryOut(JSONDecoder().decode(Request.self, from: request))
        } catch {
            answer = Answer(text: error.localizedDescription, isError: true)
        }
        return (try? JSONEncoder().encode(answer)) ?? Data()
    }

    private func carryOut(_ request: Request) async throws -> Answer {
        guard !isWorking else { throw Refusal("The calculator is already doing something for an AI. Try again in a moment.") }
        isWorking = true
        defer { isWorking = false }
        guard model.rom != nil else { throw Refusal("The calculator has no ROM.") }

        let arguments = request.arguments
        switch request.tool {
        case "read_stack": return try await readStack()
        case "read_screen": return Answer(text: screenText(), picture: picture())
        case "press_keys":
            let keys = try (arguments.keys ?? []).map { name in
                guard let key = KeyNames.key(named: name) else {
                    throw Refusal("There is no key called \"\(name)\". The keys are: \(KeyNames.all.joined(separator: " ")).")
                }
                return key
            }
            guard 1...100 ~= keys.count else { throw Refusal("Give from 1 to 100 keys.") }
            try keepMemory(for: request.session)
            return try await press(keys, wait: arguments.wait ?? 5)
        case "run":
            let text = Typing.tidy(arguments.text ?? "")
            guard !text.isEmpty else { throw Refusal("There is nothing to run.") }
            guard text.count <= 4000 else { throw Refusal("That is too long. The most is 4000 characters. Store it in parts.") }
            let keys = try Typing.keys(for: "«" + text)
            try keepMemory(for: request.session)
            return try await run(keys, wait: arguments.wait ?? 30)
        case "reset":
            try keepMemory(for: request.session)
            return try await reset()
        default: throw Refusal("There is no tool called \(request.tool).")
        }
    }

    /// The first time that a helper is about to change anything, the memory is kept as it is.
    private func keepMemory(for session: String) throws {
        guard !sessions.contains(session) else { return }
        do { try model.keepForLater() } catch {
            throw Refusal("The calculator's memory couldn't be copied first, so nothing was done. \(error.localizedDescription)")
        }
        sessions.insert(session)
        keptMemories = Storage.keptMemories
    }

    // MARK: - The tools

    private func readStack() async throws -> Answer {
        guard try await settle(limit: 1), let copy = model.copyOfMachine() else {
            throw Refusal("The calculator is busy. Read the stack when it has finished, or press ON to stop it.")
        }
        return Answer(text: try await Self.describe(copy))
    }

    private nonisolated static func describe(_ copy: Saturn) async throws -> String {
        guard let stack = StackContents(ofCopy: copy) else {
            throw Refusal("The stack couldn't be written out, perhaps for lack of memory. read_screen shows what is on the display.")
        }
        if stack.depth == 0 { return "The stack is empty." }
        var lines = stack.levels.enumerated().map { "\($0.offset + 1): \(shortened($0.element))" }
        if stack.depth > stack.levels.count { lines.append("(\(stack.depth) levels in all)") }
        return lines.joined(separator: "\n")
    }

    private nonisolated static func shortened(_ object: String) -> String {
        object.count > 4000 ? object.prefix(4000) + "… (\(object.count) characters in all)" : object
    }

    /// At a speed that can be followed on the screen.
    private func press(_ keys: [Key], wait: Double) async throws -> Answer {
        for key in keys {
            try checkAllowed()
            model.keyDown(key)
            try? await Task.sleep(for: .seconds(0.12))
            model.keyUp(key)
            try? await Task.sleep(for: .seconds(0.1))
        }
        let finished = try await settle(limit: wait)
        return Answer(text: screenText() + (finished ? "" : "\n" + Self.stillBusy), picture: picture())
    }

    private func run(_ keys: [Key], wait: Double) async throws -> Answer {
        guard try await settle(limit: 1) else { throw Refusal("The calculator is busy. Wait for it to finish, or press ON to stop it.") }
        if !model.isOn { try await type([.on]) }
        // Leaves whatever was on the screen. The second is for an error message over something else.
        try await type([.on, .on])
        if model.annunciators.contains(.alpha) { try await type([.alpha]) }
        try await type(keys + [.enter])
        if let message = message() {
            // What can't be entered is left to be edited, so it is cleared away.
            try await type([.on, .on])
            throw Refusal("The calculator couldn't make sense of that: \(message)")
        }
        model.type([.eval])
        guard try await settle(limit: wait) else { return Answer(text: Self.stillBusy) }

        let message = message()
        var answer = Answer(text: message.map { "The display says: \($0)\n" } ?? "", isError: message?.contains("Error:") == true)
        if let copy = model.copyOfMachine() { answer.text += try await Self.describe(copy) }
        return answer
    }

    private func reset() async throws -> Answer {
        model.stopTyping()
        for (key, down) in [(Key.on, true), (.c, true), (.c, false), (.on, false)] {
            if down { model.keyDown(key) } else { model.keyUp(key) }
            try? await Task.sleep(for: .seconds(0.15))
        }
        let finished = try await settle(limit: 10)
        return Answer(text: finished ? "The stack is clear. Everything stored has been kept." : Self.stillBusy)
    }

    private static let stillBusy =
        "The calculator is still working. Use read_screen or read_stack to see whether it has finished, or press ON to stop it."

    // MARK: - Waiting

    private func checkAllowed() throws {
        guard isAllowed else { throw Refusal("AI control has been turned off.") }
    }

    private func type(_ keys: [Key]) async throws {
        model.type(keys)
        guard try await settle(limit: Self.longestWait) else { throw Refusal("The calculator is still working, so nothing was run.") }
    }

    /// Waits for the calculator to finish, and says whether it did.
    private func settle(limit: Double) async throws -> Bool {
        let end = ContinuousClock.now + .seconds(min(max(limit, 0.5), Self.longestWait))
        var idle = 0
        while idle < 6 {
            try checkAllowed()
            guard ContinuousClock.now < end else { return false }
            try? await Task.sleep(for: .seconds(0.04))
            idle = model.isBusy ? 0 : idle + 1
        }
        return true
    }

    // MARK: - The display

    private func screenReader() -> ScreenReader? {
        guard let rom = model.rom else { return nil }
        if let reader, reader.version == rom.version { return reader.reader }
        guard let new = ScreenReader(rom: rom) else { return nil }
        reader = (rom.version, new)
        return new
    }

    private func message() -> String? { screenReader()?.message(on: model.screen) }

    private func screenText() -> String {
        if !model.isOn { return "The calculator is off." }
        return message().map { "The display says: \($0)" } ?? "The display is in the picture."
    }

    /// Three dots of the picture to one of the display's.
    private func picture() -> Data? {
        let scale = 3, margin = 2
        let width = (Bitmap.width + margin * 2) * scale, height = (Bitmap.height + margin * 2) * scale
        guard
            let image = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 1,
                hasAlpha: false, isPlanar: false, colorSpaceName: .deviceWhite, bytesPerRow: 0, bitsPerPixel: 0),
            let pixels = image.bitmapData
        else { return nil }
        let screen = model.screen
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * image.bytesPerRow + x] = screen[x / scale - margin, y / scale - margin] ? 0 : 255
            }
        }
        return image.representation(using: .png, properties: [:])
    }
}

/// What an AI calls the keys.
enum KeyNames {
    private static let special: [Key: String] = [
        .a: "A", .b: "B", .c: "C", .d: "D", .e: "E", .f: "F", .up: "UP", .down: "DOWN", .left: "LEFT", .right: "RIGHT",
        .squareRoot: "SQRT", .power: "Y^X", .reciprocal: "1/X", .changeSign: "+/-", .back: "BACKSPACE", .alpha: "ALPHA",
        .shiftLeft: "LSHIFT", .shiftRight: "RSHIFT", .divide: "/", .multiply: "*", .subtract: "-", .dot: ".",
    ]
    private static let names = Dictionary(uniqueKeysWithValues: KeyLayout.keys.map { ($0.key, special[$0.key] ?? $0.label) })
    private static let keys = Dictionary(uniqueKeysWithValues: names.map { ($0.value, $0.key) })

    static var all: [String] { KeyLayout.keys.map { names[$0.key]! } }
    static func key(named name: String) -> Key? { keys[name.uppercased()] }

    /// Every key with what the shifts and ALPHA make of it, taken from what is printed on the case.
    static var guide: String {
        KeyLayout.keys.map { spec in
            let others = [("LSHIFT", spec.left), ("RSHIFT", spec.right), ("ALPHA", spec.alpha)]
                .compactMap { shift, legend in legend.map { "\(shift) \($0)" } }
            return names[spec.key]! + (others.isEmpty ? "" : " (\(others.joined(separator: ", ")))")
        }.joined(separator: "; ")
    }
}
