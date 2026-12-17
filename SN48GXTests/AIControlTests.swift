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
        XCTAssertEqual(names, ["run", "read_stack", "read_screen", "press_keys", "reset"])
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
