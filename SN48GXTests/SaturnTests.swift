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

/// Single instructions, run from RAM on a machine whose ROM is blank.
final class SaturnTests: XCTestCase {
    /// Runs one instruction written as its nibbles, with the registers as given.
    private func run(_ code: String, _ prepare: (inout Saturn.State) -> Void = { _ in }) throws -> Saturn.State {
        var image = Data(count: ROM.size)
        image.replaceSubrange(0..<2, with: [0x32, 0x96])
        for (index, byte) in "Version HP48-T".utf8.enumerated() {
            let nibble = 0x7FFAF + index * 2
            image[nibble / 2] |= (byte & 0xF) << 4
            image[nibble / 2 + 1] |= byte >> 4
        }
        for (index, digit) in code.enumerated() {
            image[0x800 + index / 2] |= UInt8(digit.hexDigitValue!) << (index % 2 * 4)
        }
        let processor = Saturn(hardware: Hardware(rom: try ROM(data: image)))
        processor.state.pc = 0x1000
        prepare(&processor.state)
        processor.step()
        XCTAssertNil(processor.unknownInstruction)
        return processor.state
    }

    func testHexadecimalAndDecimalSums() throws {
        var state = try run("C0") { $0.working = [0xFFFFF, 1, 0, 0] }
        XCTAssertEqual(state.working[0], 0)
        XCTAssertTrue(state.carry)

        state = try run("A70") { $0.working = [0x0999_9999_9999_9999, 1, 0, 0]; $0.decimal = true }
        XCTAssertEqual(state.working[0], 0x1000_0000_0000_0000)
        XCTAssertFalse(state.carry)
    }

    func testFieldLeavesTheRestAlone() throws {
        // A=A-1 in the exponent field, borrowing no further than its end.
        let state = try run("A3C") { $0.working[0] = 0x1234_0000_0000_5000 }
        XCTAssertEqual(state.working[0], 0x1234_0000_0000_5FFF)
        XCTAssertTrue(state.carry)
    }

    func testDecimalDifferencesAndComplements() throws {
        var state = try run("B30") { $0.working = [0x012, 0x034, 0, 0]; $0.decimal = true }
        XCTAssertEqual(state.working[0], 0x978)
        XCTAssertTrue(state.carry)

        state = try run("BBA") { $0.working[2] = 0x001; $0.decimal = true }
        XCTAssertEqual(state.working[2], 0x999)
        state = try run("BBE") { $0.working[2] = 0x123; $0.decimal = true }
        XCTAssertEqual(state.working[2], 0x876)
        XCTAssertFalse(state.carry)
    }

    func testShiftsSetTheStickyBit() throws {
        XCTAssertEqual(try run("F4") { $0.working[0] = 0x12345 }.hardwareStatus, 2)
        XCTAssertEqual(try run("F4") { $0.working[0] = 0x12340 }.hardwareStatus, 0)
        XCTAssertEqual(try run("810") { $0.working[0] = 0xF000_0000_0000_0001 }.working[0], 0x1F)
    }

    func testConstantsWrapRoundFromP() throws {
        let state = try run("3321AB") { $0.p = 14 }
        XCTAssertEqual(state.working[2], 0x1200_0000_0000_00BA)
    }

    func testJumpsAndReturns() throws {
        XCTAssertEqual(try run("6210").pc, 0x1013)
        XCTAssertEqual(try run("6FFF").pc, 0x1000)
        let called = try run("8F54321")
        XCTAssertEqual(called.pc, 0x12345)
        XCTAssertEqual(called.returnStack.last, 0x1007)
        XCTAssertEqual(try run("01") { $0.returnStack[7] = 0xABCDE }.pc, 0xABCDE)
        // A true test with no distance to go returns.
        XCTAssertEqual(try run("8A800") { $0.returnStack[7] = 0x777 }.pc, 0x777)
    }

    func testPointers() throws {
        let state = try run("180") { $0.d0 = 0 }
        XCTAssertEqual(state.d0, 0xFFFFF)
        XCTAssertTrue(state.carry)
        XCTAssertEqual(try run("1921") { $0.d0 = 0xABCDE }.d0, 0xABC12)
    }
}
