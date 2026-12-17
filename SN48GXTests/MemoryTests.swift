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
        // The same with an error message over it, which the first ON only clears.
        machine.press([.on, .quote, .add, .enter])
        machine.settle()
        XCTAssertEqual(machine.message, "Invalid Syntax")
        XCTAssertEqual(refusal(machine, toExpanded: true), .notAtTheStack)
        machine.press([.on, .on, .on])
        machine.settle()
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

    // MARK: - The 4 MB card

    private func bigCard(_ isIn: Bool, in machine: Machine, rom: ROM? = nil) throws -> Machine {
        Storage.save(machine.processor, romVersion: "R")
        XCTAssertFalse(machine.processor.hardware.bigCardIsUnsaved)
        let rom = try rom ?? XCTUnwrap(Storage.builtInROM)
        return Machine(
            try MemoryExpansion.change(machine.processor, bigCard: isIn ? Storage.loadBigCard() : nil), rom: rom)
    }

    private func checkBigCard(_ rom: ROM) throws {
        var machine = try started(rom)
        run("77 'KEEP' STO 42", on: machine)
        let before = try memory(of: machine)
        machine = try bigCard(true, in: machine, rom: rom)
        XCTAssertEqual(machine.levelOne, "42")
        XCTAssertEqual(try memory(of: machine), before, accuracy: 100)

        // HP's ROM can't use the last of the 32 banks, on a real card either.
        for port in 2...32 {
            run("\(port) PVARS", on: machine)
            XCTAssertEqual(machine.levelOne, "131072", "\(port)")
            run("DROP2 \(port * 3) :\(port):N STO", on: machine)
        }
        run("33 PVARS", on: machine)
        XCTAssertEqual(machine.secondMessage, "Invalid Card Data")
        machine.press([.on])
        run("CLEAR", on: machine)
        // Half of a bank, next to others in use.
        run("\"ABCDEFGH\" 1 13 START DUP + NEXT :17:BIG STO", on: machine)
        for port in 2...32 {
            run(":\(port):N RCL", on: machine)
            XCTAssertEqual(machine.levelOne, "\(port * 3)")
            run("DROP", on: machine)
        }
        run("42", on: machine)

        // Out, and then back with everything still on it.
        machine = try bigCard(false, in: machine, rom: rom)
        XCTAssertFalse(machine.processor.hardware.hasBigCard)
        XCTAssertEqual(machine.levelOne, "42")
        run("2 PVARS", on: machine)
        XCTAssertEqual(machine.secondMessage, "Port Not Available")
        machine.press([.on])
        run("CLEAR KEEP", on: machine)
        XCTAssertEqual(machine.levelOne, "77")
        machine = try bigCard(true, in: machine, rom: rom)
        run(":17:BIG RCL SIZE", on: machine)
        XCTAssertEqual(machine.levelOne, "65536")
        run(":32:N RCL", on: machine)
        XCTAssertEqual(machine.levelOne, "96")
        XCTAssertNil(machine.processor.unknownInstruction)
        try? FileManager.default.removeItem(at: folder.appending(path: "port2"))
    }

    func testBigCard() throws { try checkBigCard(XCTUnwrap(Storage.builtInROM)) }

    func testBigCardOnOtherVersions() throws {
        for version in ["k", "l", "m", "p"] {
            let archive = URL(filePath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "sn-48gx-documentation/gxrom-\(version).zip")
            try XCTSkipUnless(FileManager.default.fileExists(atPath: archive.path), "No ROM to test with.")
            try checkBigCard(Storage.adoptROM(from: archive))
        }
    }

    /// The two share an address, so HP's ROM has to move them about to reach both.
    func testBothCards() throws {
        for mergedFirst in [true, false] {
            var machine = try started()
            run("42", on: machine)
            if mergedFirst { machine = try changed(machine, toExpanded: true) }
            machine = try bigCard(true, in: machine)
            if !mergedFirst { machine = try changed(machine, toExpanded: true) }
            XCTAssertGreaterThan(try memory(of: machine), 258_000)
            run("\"ABCDEFGH\" 1 13 START DUP + NEXT 'BIG' STO", on: machine)
            run("BIG :5:A STO BIG :30:B STO BIG 1 + 'BIG' STO", on: machine)
            run(":5:A RCL :30:B RCL SAME :5:A RCL SIZE BIG SIZE →LIST", on: machine)
            run("DROP 3 →LIST", on: machine)
            run("CLEAR :5:A RCL :30:B RCL SAME", on: machine)
            XCTAssertEqual(machine.levelOne, "1")
            run("CLEAR BIG SIZE", on: machine)
            XCTAssertEqual(machine.levelOne, "65537")
            run("CLEAR { :5:A :30:B BIG } PURGE CLEAR 42", on: machine)
            machine = try bigCard(false, in: machine)
            XCTAssertTrue(machine.processor.hardware.cardIsMerged)
            machine = try changed(machine, toExpanded: false)
            XCTAssertEqual(machine.levelOne, "42")
            XCTAssertNil(machine.processor.unknownInstruction)
            try? FileManager.default.removeItem(at: folder.appending(path: "port2"))
        }
    }

    func testBigCardIsSaved() throws {
        let rom = try XCTUnwrap(Storage.builtInROM), file = folder.appending(path: "port2")
        let machine = try bigCard(true, in: try started())
        run("55 :9:SAVED STO", on: machine)
        XCTAssertTrue(machine.processor.hardware.bigCardIsUnsaved)
        Storage.save(machine.processor, romVersion: "R")
        func reopened() throws -> Machine {
            let memory = try XCTUnwrap(Storage.loadMemory(for: rom))
            return Machine(Saturn(hardware: Hardware(rom: rom, state: memory.hardware), state: memory.processor), rom: rom)
        }
        var restored = try reopened()
        XCTAssertEqual(restored.processor.hardware.state, machine.processor.hardware.state)
        run(":9:SAVED RCL", on: restored)
        XCTAssertEqual(restored.levelOne, "55")

        // It isn't written again for nothing.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: file.path)
        Storage.save(restored.processor, romVersion: "R")
        let date = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        XCTAssertEqual(date, Date(timeIntervalSince1970: 0))

        // Cut short, it is as if those ports had been lost, and the rest of the calculator is well.
        try Data(contentsOf: file).prefix(0x20000 * 5).write(to: file)
        restored = try reopened()
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "port2-damaged").path))
        restored.press([.shiftRight, .on])
        restored.wait(1)
        restored.press([.on])
        restored.settle()
        run("CLEAR 9 PVARS", on: restored)
        XCTAssertEqual(restored.levelOne, "131072")
        // As is nonsense, which HP's ROM finds for itself.
        try Data((0..<Hardware.bigCardSize / 2).map { UInt8(truncatingIfNeeded: $0 &* 2_654_435_761 >> 9) }).write(to: file)
        restored = try reopened()
        restored.press([.shiftRight, .on])
        restored.wait(1)
        restored.press([.on])
        restored.settle(limit: 600)
        run("CLEAR 2 3 +", on: restored)
        XCTAssertEqual(restored.levelOne, "5")
        XCTAssertNil(restored.processor.unknownInstruction)
    }

    func testPassesHPsSelfTestWithTheBigCard() throws {
        let machine = try bigCard(true, in: try started())
        run("55 :9:SAVED STO", on: machine)
        for (key, down) in [(Key.on, true), (.e, true), (.e, false), (.on, false)] {
            machine.set(key, down: down)
            machine.wait(0.15)
        }
        var seen = Set<String>()
        for _ in 0..<600 {
            machine.wait(0.1)
            seen.insert(machine.message)
        }
        XCTAssertTrue(seen.contains("OK-48"), "\(seen)")
        XCTAssertFalse(seen.contains { $0.contains("FAIL") }, "\(seen)")
    }
}
