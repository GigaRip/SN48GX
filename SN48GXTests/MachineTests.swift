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

    /// Holds ON while pressing another key, which the ROM looks for as a command.
    private func pressWithON(_ key: Key, on machine: Machine) {
        for (key, down) in [(Key.on, true), (key, true), (key, false), (.on, false)] {
            machine.set(key, down: down)
            machine.wait(0.15)
        }
    }

    private func rom(_ version: String) throws -> ROM {
        if version == "R" { return try XCTUnwrap(Storage.builtInROM) }
        let archive = Self.archives.appending(path: "gxrom-\(version.lowercased()).zip")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: archive.path), "No ROM to test with.")
        return try Storage.adoptROM(from: archive)
    }

    /// A machine that has started and been told not to recover its memory.
    private func started(_ version: String = "R") throws -> Machine {
        let rom = try rom(version)
        let machine = Machine(Saturn(hardware: Hardware(rom: rom)), rom: rom)
        machine.wait(2)
        machine.press([.f])
        machine.wait(2)
        return machine
    }

    func testEveryVersionStartsAndCalculates() throws {
        for version in ["K", "L", "M", "P", "R"] {
            // Fetched outside the assertion, which would report a skip as a failure.
            let rom = try rom(version)
            XCTAssertEqual(rom.version, version)
            let machine = try started(version)
            machine.press([.d3, .d5, .d5, .enter, .d1, .d1, .d3, .divide])
            machine.wait(2)
            XCTAssertEqual(machine.levelOne, "3.14159292035", version)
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
            machine.wait(2)
            XCTAssertEqual(machine.levelOne, expected)
        }
    }

    /// Each ROM adds up its own contents, and tries every nibble of the RAM.
    func testPassesHPsSelfTest() throws { try checkSelfTest(["R"]) }
    func testOtherVersionsPassHPsSelfTest() throws { try checkSelfTest(["K", "L", "M", "P"]) }

    private func checkSelfTest(_ versions: [String]) throws {
        for version in versions {
            let machine = try started(version)
            pressWithON(.e, on: machine)
            var seen = Set<String>()
            for _ in 0..<100 {
                machine.wait(0.1)
                seen.insert(machine.message)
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
            pressWithON(.d, on: machine)
            machine.wait(1.5)
            machine.press([.e])
            machine.wait(2)
            for key in keys {
                machine.press([key])
                machine.wait(2)
            }
            XCTAssertTrue(machine.message.hasPrefix(result), machine.message)
        }
    }

    func testONWithCClearsTheStack() throws {
        let machine = try started()
        machine.press([.d4, .d2, .enter])
        machine.wait(2)
        XCTAssertEqual(machine.levelOne, "42")
        pressWithON(.c, on: machine)
        machine.wait(3)
        XCTAssertEqual(machine.levelOne, "")
    }

    func testMemorySurvivesARestart() throws {
        let machine = try started()
        machine.press([.d4, .d2, .enter])
        machine.wait(2)
        Storage.save(machine.processor, romVersion: "R")

        let rom = try XCTUnwrap(Storage.loadROM())
        let memory = try XCTUnwrap(Storage.loadMemory(for: rom))
        let restored = Machine(Saturn(hardware: Hardware(rom: rom, state: memory.hardware), state: memory.processor), rom: rom)
        restored.press([.d1, .add])
        restored.wait(2)
        XCTAssertEqual(restored.levelOne, "43")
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
        machine.wait(2)
        XCTAssertEqual(machine.levelOne, "42")
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try ROM(data: Data(count: 100)))
        XCTAssertThrowsError(try ROM(data: Data(count: ROM.size)))
    }
}
