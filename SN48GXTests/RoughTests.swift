// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI
import XCTest
@testable import SN48GX

/// What should do no harm: damaged files, long sleeps, mashed keys and a full memory.
final class RoughTests: XCTestCase {
    private var folder: URL!
    private var memoryFile: URL { folder.appending(path: "memory.plist") }
    private var damagedFile: URL { folder.appending(path: "memory-damaged.plist") }
    /// The app's own limit on work in a single frame.
    private let awakeLimit = Hardware.clockRate / 4

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        Storage.folder = folder
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func started() throws -> Machine {
        let rom = try XCTUnwrap(Storage.builtInROM)
        let machine = Machine(Saturn(hardware: Hardware(rom: rom)), rom: rom)
        machine.wait(2)
        machine.press([.f])
        machine.wait(2)
        return machine
    }

    private func reopened() throws -> Machine? {
        let rom = try XCTUnwrap(Storage.builtInROM)
        guard let memory = Storage.loadMemory(for: rom) else { return nil }
        return Machine(Saturn(hardware: Hardware(rom: rom, state: memory.hardware), state: memory.processor), rom: rom)
    }

    private func run(_ text: String, on machine: Machine) {
        machine.press(Machine.keys(for: text) + [.enter])
        machine.settle()
    }

    // MARK: - Files

    func testDamagedMemoryIsMovedAside() throws {
        let machine = try started()
        Storage.save(machine.processor, romVersion: "R")
        let good = try Data(contentsOf: memoryFile)
        let tree = try XCTUnwrap(PropertyListSerialization.propertyList(from: good, format: nil) as? [String: Any])

        func changed(_ part: String, _ name: String, _ value: Any) throws -> Data {
            var tree = tree
            if part.isEmpty {
                tree[name] = value
            } else {
                var inner = try XCTUnwrap(tree[part] as? [String: Any])
                XCTAssertNotNil(inner[name], name)
                inner[name] = value
                tree[part] = inner
            }
            return try PropertyListSerialization.data(fromPropertyList: tree, format: .binary, options: 0)
        }

        var files = [Data(), good.prefix(good.count / 2), Data(count: good.count)]
        for (part, name, value) in [
            ("processor", "pc", 1 << 20), ("processor", "d0", -1), ("processor", "p", 16), ("processor", "status", -1),
            ("processor", "working", [1, 2, 3]), ("processor", "scratch", []), ("processor", "returnStack", []),
            ("hardware", "registers", [0]), ("hardware", "registers", [Int](repeating: 16, count: 64)),
            ("hardware", "devices", []), ("hardware", "timer1", -1), ("hardware", "crc", 1 << 16),
            ("", "ram", Data(count: 10)), ("", "ram", Data(repeating: 16, count: Hardware.ramSize)),
        ] as [(String, String, Any)] {
            files.append(try changed(part, name, value))
        }
        for (index, file) in files.enumerated() {
            try file.write(to: memoryFile)
            XCTAssertNil(try reopened(), "\(index)")
            XCTAssertFalse(FileManager.default.fileExists(atPath: memoryFile.path), "\(index)")
            XCTAssertEqual(try Data(contentsOf: damagedFile), file, "\(index)")
        }
        try good.write(to: memoryFile)
        XCTAssertNotNil(try reopened())
    }

    // MARK: - Time

    /// Time away is made up in one go. HP's clock must come out right whatever it was doing.
    func testClockIsRightAfterTimeAway() throws {
        let showClock = "40" // Then the sign and SF, for the flag that shows the clock.
        let cases: [(String, (Machine) -> Void)] = [
            ("idle", { _ in }),
            ("showing the clock", { $0.press(Machine.keys(for: showClock) + [.changeSign] + Machine.keys(for: " SF") + [.enter]) }),
            ("busy", { $0.press(Machine.keys(for: "« DO UNTIL 0 END » EVAL") + [.enter]) }),
            ("alarm", { $0.press(Machine.keys(for: "TIME .01 HMS+ STOALARM DROP") + [.enter]) }),
        ]
        for (name, prepare) in cases {
            for hours in [1, 100] {
                let machine = try started()
                run("TICKS 'T' STO", on: machine)
                prepare(machine)
                machine.wait(2)
                let began = Date()
                machine.processor.run(cycles: hours * 3600 * Hardware.clockRate, awakeLimit: awakeLimit)
                XCTAssertLessThan(Date().timeIntervalSince(began), 10, name)
                machine.press([.on])
                machine.wait(10)
                run("TICKS T - B→R 8192 /", on: machine)
                let clock = try XCTUnwrap(Double(machine.levelOne), "\(name) \(machine.levelOne)")
                // The keys take up to half a minute more.
                XCTAssertEqual(clock, Double(hours * 3600) + 15, accuracy: 15, "\(name) \(hours)")
            }
        }
    }

    // MARK: - Keys

    /// Random keys, several at once, with the calculator saved and reopened along the way.
    func testSurvivesMashedKeys() throws {
        var random = SeededGenerator(state: 48)
        for _ in 0..<5 {
            var machine = try started()
            var down: Set<Key> = []
            for count in 1...1000 {
                let key = Key.allCases.randomElement(using: &random)!
                if down.remove(key) != nil {
                    machine.set(key, down: false)
                } else {
                    machine.set(key, down: true)
                    down.insert(key)
                }
                machine.wait(Double.random(in: 0...0.2, using: &random))
                if count % 100 == 0 {
                    Storage.save(machine.processor, romVersion: "R")
                    let again = try XCTUnwrap(try reopened())
                    XCTAssertEqual(again.processor.state, machine.processor.state)
                    XCTAssertEqual(again.processor.hardware.state, machine.processor.hardware.state)
                    machine = again
                    down = []
                }
            }
            XCTAssertNil(machine.processor.unknownInstruction)
            // ON, A and F together clear everything, whatever state it is in.
            machine.press([.on])
            machine.wait(1)
            for (key, isDown) in [(Key.on, true), (.a, true), (.f, true), (.f, false), (.a, false), (.on, false)] {
                machine.set(key, down: isDown)
                machine.wait(0.15)
            }
            machine.wait(3)
            machine.press([.f])
            machine.wait(3)
            machine.press([.d3, .d5, .d5, .enter, .d1, .d1, .d3, .divide])
            machine.settle()
            XCTAssertEqual(machine.levelOne, "3.14159292035")
        }
    }

    /// Letting go of Shift before "=" makes a "+" come up as something else.
    @MainActor
    func testTypedKeysAreNeverLeftDown() throws {
        let model = CalculatorModel()
        let window = KeyTestWindow(
            contentRect: CGRect(origin: .zero, size: Metrics.bodySize), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: CalculatorView(model: model, control: AIControl(model: model)))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let pause = { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1)) }
        for _ in 0..<5 { pause() }

        func send(_ type: NSEvent.EventType, _ text: String, _ plain: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: plain,
                isARepeat: false, keyCode: code))
            window.sendEvent(event)
            pause()
        }

        try send(.keyDown, "5", "5", 23, [])
        XCTAssertEqual(model.heldKeys, [.d5])
        try send(.keyUp, "5", "5", 23, [])
        XCTAssertEqual(model.heldKeys, [])
        try send(.keyDown, "+", "+", 24, .shift)
        XCTAssertEqual(model.heldKeys, [.add])
        try send(.keyUp, "=", "=", 24, [])
        XCTAssertEqual(model.heldKeys, [])
        try send(.keyDown, "*", "*", 28, .shift)
        XCTAssertEqual(model.heldKeys, [.multiply])
        try send(.keyUp, "8", "8", 28, [])
        XCTAssertEqual(model.heldKeys, [])
        try send(.keyDown, "7", "7", 26, [])
        XCTAssertEqual(model.heldKeys, [.d7])
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        pause()
        XCTAssertEqual(model.heldKeys, [])
    }

    // MARK: - Memory

    func testRecoversFromAFullMemory() throws {
        let machine = try started()
        run("« \"ABCDEFGH\" DO DUP + UNTIL 0 END »", on: machine)
        machine.press([.eval])
        machine.settle()
        XCTAssertTrue(machine.secondMessage == "Insufficient Memory", machine.secondMessage)
        machine.press([.on])
        run("CLEAR", on: machine)
        run("6 7 *", on: machine)
        XCTAssertEqual(machine.levelOne, "42")
    }
}

/// A window without a title bar takes keys only if it says so.
private final class KeyTestWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// The same keys every time.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
