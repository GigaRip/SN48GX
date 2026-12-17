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

/// The whole machine running HP's ROMs. Only version R is in this repository, so the tests of
/// the others are skipped unless their archives are in `sn-48gx-documentation` beside it.
final class MachineTests: XCTestCase {
    private final class Machine {
        let processor: Saturn

        init(_ processor: Saturn) { self.processor = processor }

        func wait(_ seconds: Double) { processor.run(cycles: Int(seconds * Double(Hardware.clockRate))) }

        /// Presses keys a twentieth of a second apart, as the app does for quick clicks.
        func press(_ keys: [Key]) {
            for key in keys {
                processor.hardware.setKey(key, down: true)
                processor.keysChanged(pressed: true)
                wait(0.05)
                processor.hardware.setKey(key, down: false)
                processor.keysChanged(pressed: false)
                wait(0.05)
            }
            wait(2)
        }

        /// Holds ON while pressing another key, which the ROM looks for as a command.
        func pressWithON(_ key: Key) {
            for (key, down) in [(Key.on, true), (key, true), (key, false), (.on, false)] {
                processor.hardware.setKey(key, down: down)
                processor.keysChanged(pressed: down)
                wait(0.15)
            }
        }

        /// Level 1 of the stack, read back from its pixels.
        var levelOne: String { text(top: 46) }
        var topLine: String { text(top: 0) }

        private func text(top: Int) -> String {
            let screen = processor.hardware.screen
            return String((0..<22).map { cell in
                let shape = (0..<9).map { y in
                    String((0..<5).map { screen[cell * 6 + $0, top + y] ? "#" : "." })
                }
                let known = PixelFont.large.glyphs.first { $0.value == shape }?.key
                    ?? MachineTests.testGlyphs.first { $0.value == shape.joined(separator: "/") }?.key
                return known ?? (shape.joined().contains("#") ? "?" : " ")
            }).trimmingCharacters(in: .whitespaces)
        }
    }

    /// The characters that HP's tests show, which are shorter than those of the stack.
    private static let testGlyphs: [Character: String] = [
        "1": "..#../.##../..#../..#../..#../..#../.###./...../.....",
        "2": ".###./#...#/....#/..##./.#.../#..../#####/...../.....",
        "4": "...#./..##./.#.#./#..#./#####/...#./...#./...../.....",
        "8": ".###./#...#/#...#/.###./#...#/#...#/.###./...../.....",
        "-": "...../...../...../#####/...../...../...../...../.....",
        "A": ".###./#...#/#...#/#####/#...#/#...#/#...#/...../.....",
        "B": "####./#...#/#...#/####./#...#/#...#/####./...../.....",
        "D": "###../#..#./#...#/#...#/#...#/#..#./###../...../.....",
        "F": "#####/#..../#..../####./#..../#..../#..../...../.....",
        "I": ".###./..#../..#../..#../..#../..#../.###./...../.....",
        "K": "#...#/#..#./#.#../##.../#.#../#..#./#...#/...../.....",
        "L": "#..../#..../#..../#..../#..../#..../#####/...../.....",
        "M": "#...#/##.##/#.#.#/#.#.#/#...#/#...#/#...#/...../.....",
        "O": ".###./#...#/#...#/#...#/#...#/#...#/.###./...../.....",
        "R": "####./#...#/#...#/####./#.#../#..#./#...#/...../.....",
    ]
    private static let archives = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "sn-48gx-documentation")
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        Storage.folder = folder
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func rom(_ version: String) throws -> ROM {
        if version == "R" { return try XCTUnwrap(Storage.builtInROM) }
        let archive = Self.archives.appending(path: "gxrom-\(version.lowercased()).zip")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: archive.path), "No ROM to test with.")
        return try Storage.adoptROM(from: archive)
    }

    /// A machine that has started and been told not to recover its memory.
    private func started(_ version: String = "R") throws -> Machine {
        let machine = Machine(Saturn(hardware: Hardware(rom: try rom(version))))
        machine.wait(2)
        machine.press([.f])
        return machine
    }

    func testEveryVersionStartsAndCalculates() throws {
        for version in ["K", "L", "M", "P", "R"] {
            // Fetched outside the assertion, which would report a skip as a failure.
            let rom = try rom(version)
            XCTAssertEqual(rom.version, version)
            let machine = try started(version)
            machine.press([.d3, .d5, .d5, .enter, .d1, .d1, .d3, .divide])
            XCTAssertEqual(machine.levelOne, "1:       3.14159292035", version)
            XCTAssertNil(machine.processor.unknownInstruction)
        }
    }

    func testStartsWithTheBuiltInROMUnlessAnotherIsChosen() throws {
        XCTAssertEqual(Storage.loadROM()?.version, "R")
        _ = try rom("K")
        XCTAssertEqual(Storage.loadROM()?.version, "K")
    }

    func testArithmetic() throws {
        let cases: [([Key], String)] = [
            ([.d2, .squareRoot], "1.41421356237"),
            ([.d3, .d0, .sin], ".5"),
            ([.d4, .d5, .tan], "1"),
            ([.d1, .shiftLeft, .reciprocal], "2.71828182846"),
            ([.d2, .shiftRight, .reciprocal], ".69314718056"),
            ([.d2, .enter, .dot, .d5, .power], "1.41421356237"),
            ([.d7, .reciprocal], ".142857142857"),
            ([.d1, .d2, .enter, .d7, .subtract], "5"),
        ]
        for (keys, expected) in cases {
            let machine = try started()
            machine.press(keys)
            XCTAssertEqual(machine.levelOne, "1:" + String(repeating: " ", count: 20 - expected.count) + expected)
        }
    }

    /// Each ROM adds up its own contents, and tries every nibble of the RAM.
    func testPassesHPsSelfTest() throws { try checkSelfTest(["R"]) }
    func testOtherVersionsPassHPsSelfTest() throws { try checkSelfTest(["K", "L", "M", "P"]) }

    private func checkSelfTest(_ versions: [String]) throws {
        for version in versions {
            let machine = try started(version)
            machine.pressWithON(.e)
            var seen = Set<String>()
            for _ in 0..<100 {
                machine.wait(0.1)
                seen.insert(machine.topLine)
            }
            XCTAssertTrue(seen.contains("OK-48"), "\(version) \(seen)")
            XCTAssertFalse(seen.contains { $0.contains("FAIL") }, "\(version) \(seen)")
        }
    }

    /// HP's keyboard test, from the menu of tests that ON and D brings up, wants every key in order.
    func testPassesHPsKeyboardTest() throws {
        var wrongOrder = Key.allCases
        wrongOrder.swapAt(0, 1)
        for (keys, result) in [(Key.allCases, "KBD1 OK"), (wrongOrder, "KBD1 FAIL")] {
            let machine = try started()
            machine.pressWithON(.d)
            machine.wait(1.5)
            machine.press([.e])
            for key in keys {
                machine.press([key])
            }
            XCTAssertTrue(machine.topLine.hasPrefix(result), machine.topLine)
        }
    }

    func testONWithCClearsTheStack() throws {
        let machine = try started()
        machine.press([.d4, .d2, .enter])
        XCTAssertTrue(machine.levelOne.hasSuffix(" 42"), machine.levelOne)
        machine.pressWithON(.c)
        machine.wait(3)
        XCTAssertEqual(machine.levelOne, "1:")
    }

    func testMemorySurvivesARestart() throws {
        let machine = try started()
        machine.press([.d4, .d2, .enter])
        Storage.save(machine.processor, romVersion: "R")

        let rom = try XCTUnwrap(Storage.loadROM())
        let memory = try XCTUnwrap(Storage.loadMemory(for: rom))
        let restored = Machine(Saturn(hardware: Hardware(rom: rom, state: memory.hardware), state: memory.processor))
        restored.press([.d1, .add])
        XCTAssertTrue(restored.levelOne.hasSuffix(" 43"), restored.levelOne)
    }

    /// Time asleep is skipped, which must leave the clock where counting every tick would.
    func testClockKeepsTimeThroughALongSleep() throws {
        let machine = try started()
        let hardware = machine.processor.hardware
        let timer = hardware.state.timer2
        machine.processor.run(cycles: 10 * Hardware.cyclesPerTick)
        XCTAssertEqual(timer &- hardware.state.timer2, 10)

        let start = Date()
        machine.processor.run(cycles: 8 * 3600 * Hardware.clockRate)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
        machine.press([.on, .on, .d6, .enter, .d7, .multiply])
        XCTAssertTrue(machine.levelOne.hasSuffix(" 42"), machine.levelOne)
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try ROM(data: Data(count: 100)))
        XCTAssertThrowsError(try ROM(data: Data(count: ROM.size)))
    }
}
