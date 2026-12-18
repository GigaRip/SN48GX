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
        var slow: Bool?
        var name: String?
        var directory: String?
        var force: Bool?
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

    /// The user pressed a key while the AI was at the keys.
    private struct TookOver: Error {}

    /// The calculator as it was before something an AI did.
    struct Undoable {
        let before: CalculatorModel.Snapshot
        /// What it did, as the menu names it.
        let what: String
        /// The keys the user had pressed by the time it finished, to tell whether they have pressed one since.
        let userKeyPresses: Int
    }

    /// How many of an AI's changes can be undone, the latest last. Each holds a copy of the memory.
    nonisolated static let mostUndoable = 20

    private(set) var isAllowed = false
    private(set) var keptMemories = Storage.keptMemories
    private(set) var undoable: [Undoable] = []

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

    /// Hands Claude's desktop app what it needs to find the calculator, which it asks the user
    /// to confirm. Asking for this is taken as allowing it.
    func connectToClaude() {
        guard placementLasts() else { return }
        allow(true)
        guard isAllowed else { return }
        do {
            let bundle = try ClaudeConnection.make(in: Storage.folder)
            guard NSWorkspace.shared.urlForApplication(toOpen: bundle) != nil else {
                model.problem = ("Claude's desktop app isn't installed", "Get it from claude.com/download, then choose Connect to Claude again.")
                return
            }
            NSWorkspace.shared.open(bundle)
        } catch {
            model.problem = ("The connection to Claude couldn't be made", error.localizedDescription)
        }
    }

    /// Whether AI apps can be told where the app is. If not, the user is told why.
    func placementLasts() -> Bool {
        guard let problem = MCPHelper.placementProblem else { return true }
        model.problem = ("Move SN-48GX to Applications first", problem)
        return false
    }

    func goBack(to copy: Storage.KeptMemory) {
        model.goBack(to: copy)
        keptMemories = Storage.keptMemories
    }

    /// Puts the calculator back as it was before the AI's last change. Whatever the user did
    /// since goes too, which they are choosing when they ask for this.
    func undo() {
        guard !isWorking, let last = undoable.last else { return }
        do { try restore(last) } catch {
            model.problem = ("The AI's change can't be undone", error.localizedDescription)
        }
    }

    private func restore(_ entry: Undoable) throws {
        guard model.restore(entry.before) else {
            undoable = []
            throw Refusal("The calculator's memory or ROM has been changed since, so what the AI did can't be undone.")
        }
        undoable.removeLast()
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
        case "read_modes": return Answer(text: try await modes())
        case "list_variables": return Answer(text: try await Self.variables(in: Self.path(arguments.directory), of: idleCopy()))
        case "read_variable":
            let name = (arguments.name ?? "").trimmingCharacters(in: .whitespaces)
            guard Self.isName(name) else { throw Refusal("Give the name of one variable, as in X or PPAR.") }
            return Answer(text: try await Self.variable(name, in: Self.path(arguments.directory), of: idleCopy()))
        case "read_screen": return Answer(text: screenText(), picture: picture())
        case "press_keys":
            let keys = try (arguments.keys ?? []).map { name in
                guard let key = KeyNames.key(named: name) else {
                    throw Refusal("There is no key called \"\(name)\". The keys are: \(KeyNames.all.joined(separator: " ")).")
                }
                return key
            }
            let slow = arguments.slow ?? false
            guard 1...(slow ? Self.mostSlowKeys : 100) ~= keys.count else {
                throw Refusal(slow ? "Give from 1 to \(Self.mostSlowKeys) keys to press slowly. Show a longer lesson a step at a time." : "Give from 1 to 100 keys.")
            }
            try keepMemory(for: request.session)
            return try await changing("key presses") { try await press(keys, slowly: slow, wait: arguments.wait ?? 5) }
        case "run":
            let text = Typing.tidy(arguments.text ?? "")
            guard !text.isEmpty else { throw Refusal("There is nothing to run.") }
            guard text.count <= 4000 else { throw Refusal("That is too long. The most is 4000 characters. Store it in parts.") }
            let keys = try Typing.keys(for: "«" + text)
            guard try await settle(limit: 1) else { throw Refusal("The calculator is busy. Wait for it to finish, or press ON to stop it.") }
            if arguments.force != true, userIsInTheMiddle() {
                return Answer(text: Self.inTheMiddle, picture: picture(), isError: true)
            }
            try keepMemory(for: request.session)
            return try await changing(Self.summary(of: text)) { try await run(keys, wait: arguments.wait ?? 30) }
        case "undo": return try await undoLast()
        case "reset":
            try keepMemory(for: request.session)
            return try await changing("reset") { try await reset() }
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

    /// Does what an AI asked, keeping the calculator as it was first, so that it can be undone.
    /// The user can take over at any moment by pressing a key.
    private func changing(_ what: String, _ body: () async throws -> Answer) async throws -> Answer {
        guard let before = model.snapshot() else { return try await body() }
        model.aiBegins()
        defer {
            model.aiEnds()
            undoable.append(Undoable(before: before, what: what, userKeyPresses: model.userKeyPresses))
            if undoable.count > Self.mostUndoable { undoable.removeFirst() }
        }
        do {
            return try await body()
        } catch is TookOver {
            model.aiEnds()
            let stack = (try? await Self.describe(idleCopy())).map { "\n" + $0 } ?? ""
            return Answer(text: Self.tookOver + stack, picture: picture(), isError: true)
        }
    }

    private static let tookOver = """
        The user pressed a key, so you stopped and the calculator is theirs. The picture shows where it was left. Ask \
        them before doing more.
        """

    private nonisolated static func summary(of text: String) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return "“" + (line.count > 24 ? String(line.prefix(23)) + "…" : line) + "”"
    }

    // MARK: - The tools

    private func readStack() async throws -> Answer { Answer(text: try await Self.describe(idleCopy())) }

    /// Undoes only what the AI did. If the user has pressed keys since, it is theirs to decide.
    private func undoLast() async throws -> Answer {
        guard let last = undoable.last else { throw Refusal("There is nothing of yours left to undo.") }
        guard last.userKeyPresses == model.userKeyPresses else {
            throw Refusal("""
                Nothing was undone, as the user has pressed keys since and would lose what they did. Ask them: they can \
                undo it themselves with AI Control > Undo in the calculator's menu.
                """)
        }
        try restore(last)
        let stack = try await Self.describe(idleCopy())
        return Answer(text: "Put back as it was before your \(last.what).\n" + stack)
    }

    private func modes() async throws -> String {
        guard model.isOn else { return "The calculator is off." }
        var lines = try Self.modes(of: try await idleCopy())
        let names: [(Hardware.Annunciators, String)] = [
            (.leftShift, "left shift"), (.rightShift, "right shift"), (.alpha, "alpha"), (.alert, "alert"), (.busy, "busy"),
            (.transmitting, "transmitting"),
        ]
        let lit = names.filter { model.annunciators.contains($0.0) }.map { $0.1 }
        lines.append("Annunciators: " + (lit.isEmpty ? "none" : lit.joined(separator: ", ")))
        lines.append(userIsInTheMiddle() ? "The user is in the middle of something, which read_screen shows." : "The display is at the stack.")
        return lines.joined(separator: "\n")
    }

    // MARK: - What the user is doing

    private func userIsInTheMiddle() -> Bool {
        guard let copy = model.copyOfMachine(), let reader = screenReader() else { return false }
        return Self.isInTheMiddle(copy, reader: reader)
    }

    /// Whether the calculator is in the middle of something that ON would abandon: typing on the
    /// command line, a form or choose box, a plot, the EquationWriter or the interactive stack.
    /// ON is pressed on a copy, to see whether the display changes. A message over the stack
    /// doesn't count, as ON only clears it. `copy` must be a copy, as this works it.
    nonisolated static func isInTheMiddle(_ copy: Saturn, reader: ScreenReader) -> Bool {
        guard copy.hardware.isOn else { return false }
        if reader.message(on: copy.hardware.screen) != nil {
            copy.press([.on])
            guard copy.settle(limit: 5) else { return true }
        }
        // Both start afresh, so that their timers keep step.
        let left = Saturn(hardware: copy.hardware.copy(), state: copy.state)
        let pressed = Saturn(hardware: copy.hardware.copy(), state: copy.state)
        let start = pressed.cycles
        pressed.press([.on])
        _ = pressed.settle(limit: 5)
        left.run(cycles: pressed.cycles - start)
        return pressed.hardware.screen != left.hardware.screen
    }

    private static let inTheMiddle = """
        Nothing was run, as the user is in the middle of something on the calculator, shown in the picture, which run \
        would abandon. Ask them about it, or carry on with it using press_keys. Set force to abandon it and run anyway.
        """

    /// A copy to look into, which can only be taken between one thing and the next.
    private func idleCopy() async throws -> Saturn {
        guard try await settle(limit: 1), let copy = model.copyOfMachine() else {
            throw Refusal("The calculator is busy. Look when it has finished, or press ON to stop it.")
        }
        return copy
    }

    // MARK: - The modes

    private nonisolated static let modeFlags = [-17, -18, -16, -15, -11, -12, -49, -50, -45, -46, -47, -48, -51, -3, -2, -62, -55]

    /// The modes that change what commands do and how numbers look, from the system flags of a copy.
    nonisolated static func modes(of copy: Saturn) throws -> [String] {
        let flags = modeFlags.map(String.init).joined(separator: " ")
        guard let found = StackContents.results(of: "PATH RCWS MEM { \(flags) } 1 « FS? » DOLIST", onCopy: copy), found.count == 4
        else { throw Refusal("The modes couldn't be read.") }
        let values = found[0].split(whereSeparator: { $0.isWhitespace || "{}".contains($0) }).map { $0 == "1" }
        guard values.count == modeFlags.count else { throw Refusal("The modes couldn't be read.") }
        let flagIsSet = Dictionary(uniqueKeysWithValues: zip(modeFlags, values))
        func on(_ flag: Int) -> Bool { flagIsSet[flag] ?? false }

        // The number of digits is in four flags, -45 the lowest.
        let digits = [-45, -46, -47, -48].enumerated().reduce(0) { $0 + (on($1.element) ? 1 << $1.offset : 0) }
        let format = switch (on(-49), on(-50)) {
        case (false, false): "standard"
        case (true, false): "fixed with \(digits) digits"
        case (false, true): "scientific with \(digits) digits"
        case (true, true): "engineering with \(digits) digits"
        }
        let base = switch (on(-11), on(-12)) {
        case (false, false): "decimal"
        case (true, false): "octal"
        case (false, true): "binary"
        case (true, true): "hexadecimal"
        }
        let wordSize = Double(found[2]).map { String(Int($0)) } ?? found[2]
        var lines = [
            "Directory: \(found[3])",
            "Angles: \(on(-17) ? "radians" : on(-18) ? "grads" : "degrees")",
            "Coordinates: \(!on(-16) ? "rectangular" : on(-15) ? "spherical" : "cylindrical")",
            "Binary integers: \(base), \(wordSize) bits",
            "Numbers: \(format), with a \(on(-51) ? "comma" : "period") as the fraction mark",
            "Results: \(on(-3) ? "numeric" : "symbolic"), with constants \(on(-2) ? "as numbers" : "as symbols")",
            "User keyboard: \(on(-62) ? "on" : "off")",
            "Last arguments: \(on(-55) ? "not kept" : "kept")",
        ]
        if let free = Double(found[1]) { lines.append("Free memory: \(Int(free)) bytes") }
        return lines
    }

    // MARK: - What is stored

    /// The most keys that are pressed slowly at a time, as AI apps don't wait long for an answer.
    nonisolated static let mostSlowKeys = 40

    private nonisolated static func isName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 127 && !name.contains { $0.isWhitespace || "'\"«»{}[]()#:;,_".contains($0) }
    }

    /// The commands that go to a directory, which are the names on the way to it.
    private nonisolated static func path(_ directory: String?) throws -> String {
        let names = (directory ?? "").split(whereSeparator: { $0.isWhitespace || "{}/".contains($0) }).map(String.init)
        guard names.allSatisfy(isName), names.count <= 20 else {
            throw Refusal("Give a directory as the names on the way to it from HOME, as in HOME WORK.")
        }
        return names.joined(separator: " ")
    }

    private nonisolated static let kinds = [
        "real number", "complex number", "string", "real array", "complex array", "list", "name", "local name", "program",
        "algebraic", "binary integer", "graphics object", "tagged object", "unit object", "XLIB name", "directory",
        "library", "backup object", "built-in function", "built-in command",
    ]

    private nonisolated static func variables(in path: String, of copy: Saturn) async throws -> String {
        let commands = "\(path) PATH VARS DUP IF SIZE THEN DUP 1 « VTYPE » DOLIST ELSE { } END MEM"
        guard let found = StackContents.results(of: commands, onCopy: copy), found.count == 4 else {
            throw Refusal(path.isEmpty ? "What is stored couldn't be listed." : "There is no directory \(path). Give the names on the way to it from HOME, as in HOME WORK.")
        }
        func items(_ list: String) -> [String] { list.split(whereSeparator: { $0.isWhitespace || "{}".contains($0) }).map(String.init) }
        let names = items(found[2]), types = items(found[1])
        var lines = ["Directory: \(found[3])"]
        if let free = Double(found[0]) { lines.append("Free memory: \(Int(free)) bytes") }
        lines.append(names.isEmpty ? "Nothing is stored here." : "\(names.count) stored here, in the order of the VAR menu:")
        for (name, type) in zip(names, types) {
            let kind = Double(type).map { Int($0) }.flatMap { kinds.indices.contains($0) ? kinds[$0] : nil }
            lines.append("\(name): \(kind ?? "system object")")
        }
        return lines.joined(separator: "\n")
    }

    private nonisolated static func variable(_ name: String, in path: String, of copy: Saturn) async throws -> String {
        guard let found = StackContents.results(of: "\(path) '\(name)' RCL", onCopy: copy), found.count == 1 else {
            throw Refusal("There is no variable called \(name) \(path.isEmpty ? "in the current directory" : "in \(path)") or the ones above it. list_variables shows what there is.")
        }
        return shortened(found[0])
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

    /// At a speed that can be followed on the screen. What is on the stack comes back too, and
    /// any error.
    private func press(_ keys: [Key], slowly: Bool, wait: Double) async throws -> Answer {
        for key in keys {
            try checkAllowed()
            model.keyDown(key, byAI: true)
            try? await Task.sleep(for: .seconds(slowly ? 0.3 : 0.12))
            model.keyUp(key)
            try? await Task.sleep(for: .seconds(slowly ? 0.5 : 0.1))
        }
        guard try await settle(limit: wait) else { return Answer(text: screenText() + "\n" + Self.stillBusy, picture: picture()) }
        var text = screenText()
        if model.isOn, let copy = model.copyOfMachine(), let stack = try? await Self.describe(copy) {
            text += (userIsInTheMiddle() ? "\nThe stack under what is open or being typed:\n" : "\nThe stack:\n") + stack
        }
        return Answer(text: text, picture: picture(), isError: message()?.contains("Error:") == true)
    }

    private func run(_ keys: [Key], wait: Double) async throws -> Answer {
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
            if down { model.keyDown(key, byAI: true) } else { model.keyUp(key) }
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
        if model.userTookOver { throw TookOver() }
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
