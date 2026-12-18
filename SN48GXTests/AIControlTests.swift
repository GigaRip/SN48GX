// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import XCTest
@testable import SN48GX

/// What an AI uses to work the calculator: typing, reading the stack in full, and the rest.
final class AIControlTests: XCTestCase {
    private static var start: (Hardware.State, Saturn.State)?

    private func started() throws -> Machine {
        let rom = try XCTUnwrap(Storage.builtInROM)
        if let (hardware, processor) = Self.start {
            return Machine(Saturn(hardware: Hardware(rom: rom, state: hardware), state: processor), rom: rom)
        }
        let machine = Machine(Saturn(hardware: Hardware(rom: rom)), rom: rom)
        machine.wait(2)
        machine.press([.f])
        machine.settle()
        Self.start = (machine.processor.hardware.state, machine.processor.state)
        return machine
    }

    private func run(_ text: String, on machine: Machine) throws {
        machine.press(try Typing.keys(for: "«" + Typing.tidy(text)) + [.enter])
        machine.settle()
        machine.press([.eval])
        machine.settle()
    }

    private func stack(of machine: Machine) -> StackContents? {
        StackContents(ofCopy: Saturn(hardware: machine.processor.hardware.copy(), state: machine.processor.state))
    }

    private func stack(after text: String) throws -> [String]? {
        let machine = try started()
        try run(text, on: machine)
        return stack(of: machine)?.levels
    }

    // MARK: - The stack

    func testReadsTheStackInFull() throws {
        XCTAssertEqual(stack(of: try started()), StackContents(depth: 0, levels: []))
        XCTAssertEqual(try stack(after: "1 2 3"), ["3", "2", "1"])
        // Cut short or rounded on the display, but not here.
        XCTAssertEqual(try stack(after: "2 FIX 1 3 /"), [".333333333333"])
        XCTAssertEqual(
            try stack(after: "{ 1.23456789012 2.34567890123 3.45678901234 }"), ["{ 1.23456789012 2.34567890123 3.45678901234 }"])
        XCTAssertEqual(try stack(after: "« DUP * SWAP DROP 'X' STO »"), ["« DUP * SWAP DROP 'X' STO »"])
        XCTAssertEqual(try stack(after: "'X^2+Y' \"two words\" [1 2 3] (3,4)"), ["(3,4)", "[ 1 2 3 ]", "\"two words\"", "'X^2+Y'"])
        XCTAssertEqual(try stack(after: "9.8_m/s^2 #FFh"), ["# 255d", "'9.8_m/s^2'"])
    }

    /// In another base, what a binary integer is in decimal, cut to the word size as the calculator has it.
    func testGivesBinaryIntegersInDecimalToo() throws {
        XCTAssertEqual(try stack(after: "HEX 16 STWS #BEEFh #12345h"), ["# 2345h = # 9029d", "# BEEFh = # 48879d"])
        XCTAssertEqual(try stack(after: "BIN #5d \"#5d\""), ["\"#5d\"", "# 101b = # 5d"])
    }

    func testReadsADeepStackAsFarAsItGoes() throws {
        let machine = try started()
        try run("1 30 FOR I I NEXT", on: machine)
        XCTAssertEqual(stack(of: machine), StackContents(depth: 30, levels: (11...30).reversed().map(String.init)))
    }

    /// Reading is done on a copy, whatever the calculator is in the middle of.
    func testReadingChangesNothing() throws {
        let machine = try started()
        try run("42", on: machine)
        machine.press([.d1, .d2])
        machine.settle()
        let before = (machine.processor.hardware.state, machine.processor.state)
        XCTAssertEqual(stack(of: machine)?.levels, ["42"])
        XCTAssertEqual(machine.processor.hardware.state, before.0)
        XCTAssertEqual(machine.processor.state, before.1)
    }

    // MARK: - Typing

    func testTypesTextWithBracketsAndQuotes() throws {
        for text in ["\"A(B)C\"", "\"A [1] {2} B\"", "\"IT 'IS' SO\"", "\"a Bc\"", "\"DON'T\"", "\"A^2 B ^ C\"", "\"σ ~$5\"", "'1_kg*m^2/s^2'", "{ { 1 } [ 2 ] 'A(1)' }"] {
            XCTAssertEqual(try stack(after: text), [text])
        }
    }

    func testTakesHPsSpellings() throws {
        // HP's ROM puts the quotes round a unit itself.
        XCTAssertEqual(try stack(after: "1_kg*m^2/s^2"), ["'1_kg*m^2/s^2'"])
        XCTAssertEqual(try stack(after: "\\<< 5 \\-> X \\<< X 2 * \\>> \\>>\nEVAL"), ["10"])
        XCTAssertEqual(try stack(after: "<< 5 -> X 'X*2' >> EVAL"), ["10"])
    }

    func testRefusesWhatCannotBeTyped() {
        XCTAssertThrowsError(try Typing.keys(for: "5 @ 3")) { XCTAssertEqual($0 as? Typing.Problem, .noKey("@")) }
        XCTAssertThrowsError(try Typing.keys(for: "«{ 1 2")) { XCTAssertEqual($0 as? Typing.Problem, .unbalanced("{")) }
        XCTAssertThrowsError(try Typing.keys(for: "«1 2 ]")) { XCTAssertEqual($0 as? Typing.Problem, .unbalanced("]")) }
        XCTAssertThrowsError(try Typing.keys(for: "«\"AB")) { XCTAssertEqual($0 as? Typing.Problem, .unbalanced("\"")) }
    }

    // MARK: - The helper

    private func reply(to message: String, ask: (Data) -> Data? = { _ in nil }) throws -> [String: Any] {
        let data = try XCTUnwrap(MCPHelper.answer(to: Data(message.utf8), session: "S", ask: ask))
        XCTAssertFalse(data.contains(10), "A message must be on one line.")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testIntroducesItself() throws {
        let hello = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#
        let result = try XCTUnwrap(reply(to: hello)["result"] as? [String: Any])
        XCTAssertEqual(result["protocolVersion"] as? String, "2025-03-26")
        let future = hello.replacingOccurrences(of: "2025-03-26", with: "2099-01-01")
        XCTAssertEqual((try reply(to: future)["result"] as? [String: Any])?["protocolVersion"] as? String, "2025-06-18")
        XCTAssertNil(MCPHelper.answer(to: Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8), session: "S") { _ in nil })

        let list = try XCTUnwrap(reply(to: #"{"jsonrpc":"2.0","id":"two","method":"tools/list"}"#)["result"] as? [String: Any])
        let names = try XCTUnwrap(list["tools"] as? [[String: Any]]).compactMap { $0["name"] as? String }
        XCTAssertEqual(
            names, ["run", "read_stack", "read_modes", "list_variables", "read_variable", "read_screen", "press_keys", "undo", "reset"])
    }

    func testReportsWhatItCannotDo() throws {
        func code(_ message: String) throws -> Int? { (try reply(to: message)["error"] as? [String: Any])?["code"] as? Int }
        XCTAssertEqual(try code("nonsense"), -32700)
        XCTAssertEqual(try code("[1]"), -32600)
        XCTAssertEqual(try code(#"{"id":1,"method":"resources/list"}"#), -32601)
        XCTAssertEqual(try code(#"{"id":1,"method":"tools/call","params":{"name":"launch"}}"#), -32602)
        // With no calculator there to ask, it says how to turn it on.
        let result = try reply(to: #"{"id":1,"method":"tools/call","params":{"name":"read_stack"}}"#)["result"] as? [String: Any]
        XCTAssertEqual(result?["isError"] as? Bool, true)
        XCTAssertTrue("\(result?["content"] ?? "")".contains("Allow an AI"))
    }

    func testOffersWaysToStart() throws {
        let list = try XCTUnwrap(reply(to: #"{"id":1,"method":"prompts/list"}"#)["result"] as? [String: Any])
        let prompts = try XCTUnwrap(list["prompts"] as? [[String: Any]])
        XCTAssertEqual(prompts.compactMap { $0["name"] as? String }, ["tour", "learn_rpn", "whats_stored", "plot", "write_program"])
        XCTAssertTrue(prompts.allSatisfy { $0["text"] == nil })

        func text(_ parameters: String) throws -> String {
            let result = try XCTUnwrap(reply(to: #"{"id":1,"method":"prompts/get","params":\#(parameters)}"#)["result"] as? [String: Any])
            let message = try XCTUnwrap((result["messages"] as? [[String: Any]])?.first)
            XCTAssertEqual(message["role"] as? String, "user")
            return try XCTUnwrap((message["content"] as? [String: Any])?["text"] as? String)
        }
        XCTAssertTrue(try text(#"{"name":"plot","arguments":{"function":"X^2"}}"#).hasPrefix("Plot X^2 on"))
        XCTAssertTrue(try text(#"{"name":"plot"}"#).hasPrefix("Plot an interesting function"))
        XCTAssertFalse(try text(#"{"name":"tour"}"#).contains("{"))
        XCTAssertNotNil(try reply(to: #"{"id":1,"method":"prompts/get","params":{"name":"none"}}"#)["error"])
    }

    /// What Claude's desktop app is given has to start the helper by itself.
    @MainActor func testMakesWhatClaudeInstalls() throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "sn48-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bundle = try ClaudeConnection.make(in: folder)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["SN-48GX.mcpb"])

        func output(_ tool: String, _ arguments: [String], input: String = "") throws -> Data {
            let process = Process(), pipe = Pipe(), stdin = Pipe()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            process.standardOutput = pipe
            process.standardInput = stdin
            try process.run()
            stdin.fileHandleForWriting.write(Data(input.utf8))
            try stdin.fileHandleForWriting.close()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return data
        }
        _ = try output("/usr/bin/unzip", ["-q", bundle.path, "-d", folder.appending(path: "out").path])
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "out/manifest.json"))) as? [String: Any])
        for key in ["manifest_version", "name", "version", "description", "author", "server"] { XCTAssertNotNil(manifest[key], key) }
        XCTAssertEqual((manifest["tools"] as? [Any])?.count, MCPHelper.tools.count)
        XCTAssertNotNil(NSImage(contentsOf: folder.appending(path: "out/icon.png")))

        let configuration = try XCTUnwrap((manifest["server"] as? [String: Any])?["mcp_config"] as? [String: Any])
        let arguments = try XCTUnwrap(configuration["args"] as? [String]).map {
            $0.replacingOccurrences(of: "${__dirname}", with: folder.appending(path: "out").path)
        }
        let answer = try output(try XCTUnwrap(configuration["command"] as? String), arguments, input: #"{"id":7,"method":"ping"}"# + "\n")
        XCTAssertEqual((try JSONSerialization.jsonObject(with: answer) as? [String: Any])?["id"] as? Int, 7)
    }

    func testEveryKeyHasAName() {
        XCTAssertEqual(KeyNames.all.count, 49)
        for key in KeyNames.all { XCTAssertNotNil(KeyNames.key(named: key.lowercased()), key) }
    }
}

/// The whole way from the helper to a running calculator and back.
@MainActor
final class AIControlWholeTests: XCTestCase {
    private var folder = URL(filePath: "/tmp/sn48-\(UUID().uuidString.prefix(8))")
    private var realFolder = Storage.folder
    private let defaults = UserDefaults(suiteName: "com.gigarip.sn48gx.tests.control")!
    private var model: CalculatorModel!
    private var control: AIControl!

    override func setUp() async throws {
        // The address of a socket has to be short.
        Storage.folder = folder
        model = CalculatorModel.restored()
        control = AIControl(model: model, defaults: defaults)
        control.allow(true)
        XCTAssertNil(model.problem)
        try await Task.sleep(for: .seconds(2))
        // Answers "Try To Recover Memory?", if a new calculator asks.
        model.keyDown(.f)
        try await Task.sleep(for: .seconds(0.2))
        model.keyUp(.f)
        try await Task.sleep(for: .seconds(1))
    }

    override func tearDown() async throws {
        control.allow(false)
        model.stop()
        Storage.folder = realFolder
        try? FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: "com.gigarip.sn48gx.tests.control")
    }

    private func call(_ tool: String, _ arguments: [String: Any] = [:], session: String = "one") async throws -> (text: String, failed: Bool, picture: Data?) {
        let message = try JSONSerialization.data(
            withJSONObject: ["id": 1, "method": "tools/call", "params": ["name": tool, "arguments": arguments]] as [String: Any])
        let data = await Task.detached { MCPHelper.answer(to: message, session: session, ask: ControlSocket.ask) }.value
        let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(data)) as? [String: Any])
        let result = try XCTUnwrap(reply["result"] as? [String: Any], "\(reply)")
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        return (
            content[0]["text"] as? String ?? "", result["isError"] as? Bool ?? false,
            content.count > 1 ? Data(base64Encoded: content[1]["data"] as? String ?? "") : nil
        )
    }

    func testRunsAndReads() async throws {
        var answer = try await call("run", ["text": "2 3 + 'A B' SIZE"])
        XCTAssertTrue(answer.failed, answer.text)
        answer = try await call("run", ["text": "2 3 + \"two words\""])
        XCTAssertEqual(answer.text, "1: \"two words\"\n2: 5")
        answer = try await call("run", ["text": "CLEAR <<  -> N << N 2 * >> >> 'TWICE' STO 72 TWICE"])
        XCTAssertEqual(answer.text, "1: 144")
        answer = try await call("run", ["text": "CLEAR +"])
        XCTAssertTrue(answer.failed)
        XCTAssertTrue(answer.text.contains("Too Few Arguments"), answer.text)
        // And carries on after the error.
        answer = try await call("run", ["text": "7"])
        XCTAssertEqual(answer.text, "1: 7")
        answer = try await call("press_keys", ["keys": ["8", "ENTER", "+"]])
        XCTAssertNotNil(answer.picture.flatMap { NSImage(data: $0) })
        answer = try await call("read_stack")
        XCTAssertEqual(answer.text, "1: 15")
        answer = try await call("press_keys", ["keys": ["BOGUS"]])
        XCTAssertTrue(answer.failed)
    }

    func testStopsWhatIsTakingTooLong() async throws {
        var answer = try await call("run", ["text": "5 DO UNTIL 0 END", "wait": 1])
        XCTAssertTrue(answer.text.contains("still working"), answer.text)
        answer = try await call("run", ["text": "1"])
        XCTAssertTrue(answer.failed)
        answer = try await call("press_keys", ["keys": ["ON"]])
        answer = try await call("read_stack")
        // ON may have stopped it with the 0 on the stack too.
        XCTAssertTrue(answer.text.hasSuffix(": 5"), answer.text)
        answer = try await call("reset")
        answer = try await call("read_stack")
        XCTAssertEqual(answer.text, "The stack is empty.")
        // A wait isn't the end of the program, though the processor sleeps through it.
        answer = try await call("run", ["text": "1 WAIT 9"])
        XCTAssertEqual(answer.text, "1: 9")
    }

    func testLooksAtWhatIsStored() async throws {
        var answer = try await call("list_variables")
        XCTAssertTrue(answer.text.contains("Directory: { HOME }"), answer.text)
        XCTAssertTrue(answer.text.contains("Nothing is stored here."), answer.text)
        _ = try await call("run", ["text": "<< DUP * >> 'SQ2' STO 9.5_m 'LEN' STO 'WORK' CRDIR WORK \"deep\" 'NOTE' STO 5 6"])
        XCTAssertEqual(control.keptMemories.count, 1)

        // The calculator is in WORK, and stays there with its stack however it is looked at.
        answer = try await call("list_variables")
        XCTAssertTrue(answer.text.contains("Directory: { HOME WORK }\n"), answer.text)
        XCTAssertTrue(answer.text.hasSuffix("1 stored here, in the order of the VAR menu:\nNOTE: string"), answer.text)
        answer = try await call("list_variables", ["directory": "HOME"])
        XCTAssertTrue(answer.text.hasSuffix("WORK: directory\nLEN: unit object\nSQ2: program"), answer.text)
        XCTAssertTrue(answer.text.contains("Free memory: "), answer.text)
        answer = try await call("read_variable", ["name": "SQ2"])
        XCTAssertEqual(answer.text, "« DUP * »")
        answer = try await call("read_variable", ["name": "NOTE", "directory": "{ HOME WORK }"])
        XCTAssertEqual(answer.text, "\"deep\"")
        answer = try await call("read_variable", ["name": "NOTE", "directory": "HOME"])
        XCTAssertTrue(answer.failed)
        answer = try await call("list_variables", ["directory": "HOME NONE"])
        XCTAssertTrue(answer.failed)
        answer = try await call("read_variable", ["name": "1 2 +"])
        XCTAssertTrue(answer.failed)
        answer = try await call("run", ["text": "PATH"])
        XCTAssertEqual(answer.text, "1: { HOME WORK }\n2: 6\n3: 5")
        // Only the one that changed things had the memory kept for it.
        XCTAssertEqual(control.keptMemories.count, 1)
    }

    func testPressesSlowlyToTeach() async throws {
        let start = Date()
        var answer = try await call("press_keys", ["keys": ["4", "ENTER", "5", "*"], "slow": true])
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 3)
        answer = try await call("read_stack")
        XCTAssertEqual(answer.text, "1: 20")
        answer = try await call("press_keys", ["keys": Array(repeating: "1", count: 41), "slow": true])
        XCTAssertTrue(answer.failed)
    }

    func testTurnsItselfOn() async throws {
        _ = try await call("run", ["text": "3"])
        _ = try await call("press_keys", ["keys": ["RSHIFT", "ON"]])
        XCTAssertFalse(model.isOn)
        let answer = try await call("run", ["text": "4"])
        XCTAssertEqual(answer.text, "1: 4\n2: 3")
    }

    func testGoesBack() async throws {
        _ = try await call("run", ["text": "77 'MINE' STO 42"], session: "one")
        XCTAssertEqual(control.keptMemories.count, 1)
        try await Task.sleep(for: .seconds(0.1))
        _ = try await call("run", ["text": "'MINE' PURGE CLEAR"], session: "two")
        XCTAssertEqual(control.keptMemories.count, 2)
        _ = try await call("run", ["text": "1 2 3"], session: "two")
        XCTAssertEqual(control.keptMemories.count, 2)
        control.goBack(to: control.keptMemories[0])
        XCTAssertNil(model.problem?.reason)
        // What was there before going back is kept as well.
        XCTAssertEqual(control.keptMemories.count, 3)
        var answer = try await call("read_stack")
        XCTAssertEqual(answer.text, "1: 42")
        answer = try await call("run", ["text": "MINE"], session: "two")
        XCTAssertEqual(answer.text, "1: 77\n2: 42")
    }

    func testLeavesWhatTheUserIsDoing() async throws {
        _ = try await call("run", ["text": "6"])
        _ = try await call("press_keys", ["keys": ["1", "2"]])
        var answer = try await call("run", ["text": "7"])
        XCTAssertTrue(answer.failed, answer.text)
        XCTAssertNotNil(answer.picture)
        answer = try await call("read_modes")
        XCTAssertTrue(answer.text.contains("in the middle of something"), answer.text)
        answer = try await call("run", ["text": "7", "force": true])
        XCTAssertEqual(answer.text, "1: 7\n2: 6")
        // An error message alone is cleared, as before.
        answer = try await call("run", ["text": "DROP2 DROP"])
        XCTAssertTrue(answer.failed, answer.text)
        answer = try await call("run", ["text": "8"])
        XCTAssertEqual(answer.text, "1: 8")
        // A form is something in the middle too.
        _ = try await call("press_keys", ["keys": ["RSHIFT", "8"]])
        answer = try await call("run", ["text": "9"])
        XCTAssertTrue(answer.failed, answer.text)
    }

    func testTheUserCanTakeOver() async throws {
        _ = try await call("run", ["text": "1"])
        async let pressing = call("press_keys", ["keys": ["2", "ENTER", "3", "ENTER", "4", "ENTER", "5", "ENTER"], "slow": true])
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertTrue(model.aiIsAtTheKeys)
        model.keyDown(.d9)
        try await Task.sleep(for: .seconds(0.2))
        model.keyUp(.d9)
        let answer = try await pressing
        XCTAssertTrue(answer.failed, answer.text)
        XCTAssertTrue(answer.text.contains("The user pressed a key"), answer.text)
        XCTAssertFalse(model.aiIsAtTheKeys)
        // The AI got no further than where the user came in, and the user's key is there.
        let stack = try await call("press_keys", ["keys": ["ENTER"]])
        XCTAssertFalse(stack.text.contains("1: 5"), stack.text)
        XCTAssertTrue(stack.text.contains(": 9") || stack.text.contains(": 29"), stack.text)
    }

    func testKeysGiveBackTheStackAndErrors() async throws {
        var answer = try await call("press_keys", ["keys": ["4", "ENTER", "5", "*"]])
        XCTAssertTrue(answer.text.hasSuffix("1: 20"), answer.text)
        answer = try await call("press_keys", ["keys": ["+"]])
        XCTAssertTrue(answer.failed, answer.text)
        XCTAssertTrue(answer.text.contains("Too Few Arguments"), answer.text)
    }

    func testReadsTheModes() async throws {
        var answer = try await call("read_modes")
        for line in ["Angles: degrees", "Binary integers: decimal, 64 bits", "Numbers: standard", "The display is at the stack."] {
            XCTAssertTrue(answer.text.contains(line), answer.text)
        }
        _ = try await call("run", ["text": "RAD CYLIN HEX 16 STWS 3 FIX"])
        answer = try await call("read_modes")
        for line in ["Angles: radians", "Coordinates: cylindrical", "Binary integers: hexadecimal, 16 bits", "Numbers: fixed with 3 digits"] {
            XCTAssertTrue(answer.text.contains(line), answer.text)
        }
    }

    func testUndoesWhatTheAIDid() async throws {
        _ = try await call("run", ["text": "1 2"])
        _ = try await call("run", ["text": "+ 'SUM' STO 9"])
        XCTAssertEqual(control.undoable.map(\.what), ["“1 2”", "“+ 'SUM' STO 9”"])
        var answer = try await call("undo")
        XCTAssertEqual(answer.text, "Put back as it was before your “+ 'SUM' STO 9”.\n1: 2\n2: 1")
        answer = try await call("list_variables")
        XCTAssertFalse(answer.text.contains("SUM"), answer.text)

        // Not once the user has pressed a key, as that would lose what they did.
        model.keyDown(.d5)
        try await Task.sleep(for: .seconds(0.2))
        model.keyUp(.d5)
        try await Task.sleep(for: .seconds(0.3))
        answer = try await call("undo")
        XCTAssertTrue(answer.failed, answer.text)
        // But the user can.
        control.undo()
        answer = try await call("read_stack")
        XCTAssertEqual(answer.text, "The stack is empty.")
        answer = try await call("undo")
        XCTAssertTrue(answer.failed, answer.text)
    }

    /// Putting the machine back mustn't put its clock back.
    func testUndoKeepsTheClockRight() async throws {
        _ = try await call("run", ["text": "TICKS 'T0' STO"])
        let start = Date()
        _ = try await call("run", ["text": "1"])
        try await Task.sleep(for: .seconds(2))
        _ = try await call("undo")
        let answer = try await call("run", ["text": "TICKS T0 - B→R 8192 /"])
        let calculator = try XCTUnwrap(Double(answer.text.dropFirst(3)), answer.text)
        XCTAssertEqual(calculator, Date().timeIntervalSince(start), accuracy: 1.5)
    }

    func testOffMeansOff() async throws {
        control.allow(false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ControlSocket.path))
        var answer = try await call("read_stack")
        XCTAssertTrue(answer.failed)
        control.allow(true)
        answer = try await call("read_stack")
        XCTAssertFalse(answer.failed, answer.text)
        let permissions = try FileManager.default.attributesOfItem(atPath: ControlSocket.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
    }

    /// Typing much faster than real time mustn't put the calculator's clock ahead.
    func testClockIsUnmovedByTyping() async throws {
        _ = try await call("run", ["text": "TICKS 'T0' STO"])
        let start = Date()
        _ = try await call("run", ["text": "\"" + String(repeating: "ABCDE", count: 60) + "\" DROP"])
        let answer = try await call("run", ["text": "TICKS T0 - B→R 8192 /"])
        let passed = Date().timeIntervalSince(start)
        let calculator = try XCTUnwrap(Double(answer.text.dropFirst(3)), answer.text)
        XCTAssertEqual(calculator, passed, accuracy: 1.5)
    }
}
