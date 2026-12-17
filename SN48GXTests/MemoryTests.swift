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

/// The memory card that takes the calculator from 128K to 256K and back.
final class MemoryTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        Storage.folder = folder
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func started(_ rom: ROM? = nil) throws -> Machine {
        let rom = try rom ?? XCTUnwrap(Storage.builtInROM)
        let machine = Machine(Saturn(hardware: Hardware(rom: rom)), rom: rom)
        machine.wait(2)
        machine.press([.f])
        machine.wait(2)
        return machine
    }

    private func run(_ text: String, on machine: Machine) {
        machine.press(Machine.keys(for: text) + [.enter])
        machine.settle()
    }

    private func changed(_ machine: Machine, toExpanded expanded: Bool) throws -> Machine {
        let rom = try XCTUnwrap(Storage.builtInROM)
        return Machine(try MemoryExpansion.change(machine.processor, toExpanded: expanded), rom: rom)
    }

    private func memory(of machine: Machine) throws -> Double {
        run("MEM", on: machine)
        let free = try XCTUnwrap(Double(machine.levelOne), machine.levelOne)
        run("DROP", on: machine)
        return free
    }

    private func refusal(_ machine: Machine, toExpanded expanded: Bool) -> MemoryExpansion.Problem? {
        do {
            _ = try MemoryExpansion.change(machine.processor, toExpanded: expanded)
            return nil
        } catch {
            return error as? MemoryExpansion.Problem
        }
    }

    private func checkThereAndBack(_ rom: ROM) throws {
        var machine = try started(rom)
        run("77 'KEEP' STO 42", on: machine)
        XCTAssertFalse(machine.processor.hardware.cardIsMerged)
        let before = try memory(of: machine)

        machine = try changed(machine, toExpanded: true)
        XCTAssertTrue(machine.processor.hardware.cardIsMerged)
        XCTAssertEqual(machine.levelOne, "42")
        XCTAssertEqual(try memory(of: machine), before + 131072, accuracy: 100)

        // More than would fit without the card, and all of it must come back as it went in.
        run("\"ABCDEFGH\" 1 14 START DUP + NEXT 'BIG' STO", on: machine)
        machine.press([.on])
        machine.settle()
        XCTAssertTrue(machine.processor.hardware.cardIsMerged)
        XCTAssertEqual(refusal(machine, toExpanded: false), .tooFull)
        run("BIG SIZE", on: machine)
        XCTAssertEqual(machine.levelOne, "131072")
        run("DROP 'BIG' PURGE", on: machine)

        machine = try changed(machine, toExpanded: false)
        XCTAssertFalse(machine.processor.hardware.hasCard)
        XCTAssertEqual(machine.levelOne, "42")
        XCTAssertEqual(try memory(of: machine), before, accuracy: 100)
        run("KEEP +", on: machine)
        XCTAssertEqual(machine.levelOne, "119")
        XCTAssertNil(machine.processor.unknownInstruction)
    }

    func testThereAndBack() throws { try checkThereAndBack(XCTUnwrap(Storage.builtInROM)) }

    func testThereAndBackOnOtherVersions() throws {
        for version in ["k", "l", "m", "p"] {
            let archive = URL(filePath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "sn-48gx-documentation/gxrom-\(version).zip")
            try XCTSkipUnless(FileManager.default.fileExists(atPath: archive.path), "No ROM to test with.")
            try checkThereAndBack(Storage.adoptROM(from: archive))
        }
    }

    /// A long stack is the slowest thing to put away and bring back.
    func testMovesALongStack() throws {
        var machine = try started()
        run("« 1 3000 FOR I I NEXT »", on: machine)
        machine.press([.eval])
        machine.settle()
        for expanded in [true, false] {
            machine = try changed(machine, toExpanded: expanded)
            XCTAssertEqual(machine.processor.hardware.cardIsMerged, expanded)
            XCTAssertEqual(machine.levelOne, "3000")
        }
        run("DEPTH", on: machine)
        XCTAssertEqual(machine.levelOne, "3000")
        run("DROP 3000 ROLL", on: machine)
        XCTAssertEqual(machine.levelOne, "1")
        // With half of the memory taken up by the stack there is no room for a copy.
        machine = try started()
        run("« 1 8000 FOR I I NEXT »", on: machine)
        machine.press([.eval])
        machine.settle(limit: 600)
        XCTAssertEqual(refusal(machine, toExpanded: true), .stackTooBig)
        machine = try started()
        machine = try changed(machine, toExpanded: true)
        run("« 1 14000 FOR I I NEXT »", on: machine)
        machine.press([.eval])
        machine.settle(limit: 600)
        XCTAssertEqual(machine.levelOne, "14000")
        XCTAssertEqual(refusal(machine, toExpanded: false), .stackTooBig)
    }

    func testStaysOffIfItWasOff() throws {
        var machine = try started()
        run("42", on: machine)
        for expanded in [true, false] {
            machine.press([.shiftRight, .on])
            machine.wait(1)
            machine = try changed(machine, toExpanded: expanded)
            XCTAssertFalse(machine.processor.hardware.isOn)
            machine.press([.on])
            machine.wait(1)
            XCTAssertEqual(machine.levelOne, "42")
        }
    }

    func testClockIsUnmoved() throws {
        for isOn in [true, false] {
            var machine = try started()
            run("TICKS 'T' STO", on: machine)
            let start = machine.processor.cycles
            if !isOn { machine.press([.shiftRight, .on]) }
            machine.wait(1)
            var cycles = machine.processor.cycles - start
            machine = try changed(machine, toExpanded: true)
            let resumed = machine.processor.cycles
            if !isOn { machine.press([.on]) }
            machine.wait(1)
            run("TICKS", on: machine)
            cycles += machine.processor.cycles - resumed
            run("T - B→R 8192 /", on: machine)
            let clock = try XCTUnwrap(Double(machine.levelOne), machine.levelOne)
            XCTAssertEqual(clock, Double(cycles) / Double(Hardware.clockRate), accuracy: 1.5, "\(isOn)")
        }
    }

    /// A real one loses the first three of these when a card is put in.
    func testKeepsTheStackMenuDirectoryAndModes() throws {
        for isFull in [true, false] {
            var machine = try started()
            run("'DDD' CRDIR DDD 5 'INNER' STO 3 FIX", on: machine)
            if isFull { run("1 \"TEXT\" { 2 X } « 4 + » 'A+B' 1 2 3 / /", on: machine) }
            machine.press([.mth])
            machine.settle()
            let screen = machine.processor.hardware.screen
            for expanded in [true, false] {
                machine = try changed(machine, toExpanded: expanded)
                XCTAssertEqual(machine.processor.hardware.screen, screen)
            }
            run("DEPTH", on: machine)
            XCTAssertEqual(machine.levelOne, isFull ? "6.000" : "0.000")
            run("PATH", on: machine)
            XCTAssertEqual(machine.levelOne, "{ HOME DDD }")
            run("HOME VARS", on: machine)
            XCTAssertEqual(machine.levelOne, "{ DDD }")
        }
    }

    /// Anything that pressing ON would lose is left for its owner to finish.
    func testRefusesInTheMiddleOfSomething() throws {
        let machine = try started()
        machine.press([.d1, .d2])
        machine.settle()
        let state = machine.processor.state, hardware = machine.processor.hardware.state
        XCTAssertEqual(refusal(machine, toExpanded: true), .notAtTheStack)
        XCTAssertEqual(machine.processor.state, state)
        XCTAssertEqual(machine.processor.hardware.state, hardware)
        machine.press([.on])
        run("« DO UNTIL 0 END »", on: machine)
        machine.press([.eval])
        machine.wait(1)
        XCTAssertEqual(refusal(machine, toExpanded: true), .busy)
    }

    /// A card used as a port of its own is merged before it is taken out, so its contents stay.
    func testKeepsWhatIsStoredInThePort() throws {
        var machine = try changed(try started(), toExpanded: true)
        run("{ } FREE1", on: machine)
        XCTAssertTrue(machine.processor.hardware.hasCard)
        XCTAssertFalse(machine.processor.hardware.cardIsMerged)
        run("55 :1:SAVED STO", on: machine)
        machine = try changed(machine, toExpanded: true)
        machine = try changed(machine, toExpanded: false)
        run(":0:SAVED RCL", on: machine)
        XCTAssertEqual(machine.levelOne, "55")
    }

    func testCardIsSaved() throws {
        let machine = try changed(try started(), toExpanded: true)
        run("\"ABCDEFGH\" 1 14 START DUP + NEXT 'BIG' STO", on: machine)
        Storage.save(machine.processor, romVersion: "R")
        let rom = try XCTUnwrap(Storage.builtInROM)
        let memory = try XCTUnwrap(Storage.loadMemory(for: rom))
        XCTAssertEqual(memory.hardware, machine.processor.hardware.state)
        let restored = Machine(
            Saturn(hardware: Hardware(rom: rom, state: memory.hardware), state: memory.processor), rom: rom)
        run("BIG SIZE", on: restored)
        XCTAssertEqual(restored.levelOne, "131072")
    }

    /// HP's self-test also tries every nibble of a card.
    func testPassesHPsSelfTestWithACard() throws {
        let machine = try changed(try started(), toExpanded: true)
        for (key, down) in [(Key.on, true), (.e, true), (.e, false), (.on, false)] {
            machine.set(key, down: down)
            machine.wait(0.15)
        }
        var seen = Set<String>()
        for _ in 0..<200 {
            machine.wait(0.1)
            seen.insert(machine.message)
        }
        XCTAssertTrue(seen.contains("OK-48"), "\(seen)")
        XCTAssertFalse(seen.contains { $0.contains("FAIL") }, "\(seen)")
    }
}
