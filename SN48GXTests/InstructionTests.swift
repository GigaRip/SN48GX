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

/// Every instruction, in every field and in both arithmetic modes, checked against a plain
/// model written from the instruction's mnemonic that works one digit at a time.
final class InstructionTests: XCTestCase {
    private static let code = 0x90000
    private static let data = 0x80010
    private static let names: [Character] = ["A", "B", "C", "D"]

    private static let sums = [
        "A=A+B", "B=B+C", "C=C+A", "D=D+C", "A=A+A", "B=B+B", "C=C+C", "D=D+D",
        "B=B+A", "C=C+B", "A=A+C", "C=C+D", "A=A-1", "B=B-1", "C=C-1", "D=D-1",
    ]
    private static let copies = [
        "A=0", "B=0", "C=0", "D=0", "A=B", "B=C", "C=A", "D=C",
        "B=A", "C=B", "A=C", "C=D", "ABEX", "BCEX", "ACEX", "CDEX",
    ]
    private static let differences = [
        "A=A-B", "B=B-C", "C=C-A", "D=D-C", "A=A+1", "B=B+1", "C=C+1", "D=D+1",
        "B=B-A", "C=C-B", "A=A-C", "C=C-D", "A=B-A", "B=C-B", "C=A-C", "D=C-D",
    ]
    private static let shifts = [
        "ASL", "BSL", "CSL", "DSL", "ASR", "BSR", "CSR", "DSR",
        "A=-A", "B=-B", "C=-C", "D=-D", "A=-A-1", "B=-B-1", "C=-C-1", "D=-D-1",
    ]
    private static let equalities = [
        "A=B", "B=C", "A=C", "C=D", "A#B", "B#C", "A#C", "C#D",
        "A=0", "B=0", "C=0", "D=0", "A#0", "B#0", "C#0", "D#0",
    ]
    private static let orders = [
        "A>B", "B>C", "C>A", "D>C", "A<B", "B<C", "C<A", "D<C",
        "A≥B", "B≥C", "C≥A", "D≥C", "A≤B", "B≤C", "C≤A", "D≤C",
    ]
    private static let logic = ["A&B", "B&C", "C&A", "D&C", "B&A", "C&B", "A&C", "C&D"]

    private var random = SystemRandomNumberGenerator()
    private var processor: Saturn!
    private var hardware: Hardware { processor.hardware }

    /// A machine with a blank ROM, its registers at 0x100 and its RAM at 0x80000.
    override func setUpWithError() throws {
        var image = Data(count: ROM.size)
        image.replaceSubrange(0..<2, with: [0x32, 0x96])
        for (index, byte) in "Version HP48-T".utf8.enumerated() {
            let nibble = 0x7FFAF + index * 2
            image[nibble / 2] |= (byte & 0xF) << 4
            image[nibble / 2 + 1] |= byte >> 4
        }
        processor = Saturn(hardware: Hardware(rom: try ROM(data: image)))
        hardware.configure(0x00100)
        hardware.configure(0xC0000)
        hardware.configure(0x80000)
    }

    // MARK: - The model

    /// The digits of a field, as places in a register.
    private func places(_ field: Int, p: Int) -> [Int] {
        switch field {
        case 0: [p]
        case 1: Array(0...p)
        case 2: [2]
        case 3: [0, 1, 2]
        case 4: [15]
        case 5: Array(3...14)
        case 6: [0, 1]
        case 7: Array(0...15)
        default: [0, 1, 2, 3, 4]
        }
    }

    private func digits(_ value: UInt64) -> [Int] { (0..<16).map { Int(value >> UInt64($0 * 4) & 0xF) } }

    private func value(_ digits: [Int]) -> UInt64 {
        digits.enumerated().reduce(0) { $0 | UInt64($1.element) << UInt64($1.offset * 4) }
    }

    /// What an arithmetic, copying or shifting instruction should do.
    private func model(_ mnemonic: String, _ places: [Int], _ state: inout Saturn.State) {
        var registers = state.working.map(digits)
        let text = Array(mnemonic)
        let index = { (name: Character) in Self.names.firstIndex(of: name)! }
        let to = index(text[0])
        let base = state.decimal ? 10 : 16

        /// Adds or subtracts digit by digit, with "0" and "1" as constants.
        func combine(_ x: Character, _ sign: Character, _ y: Character) {
            let old = registers
            var carry = 0
            for (position, place) in places.enumerated() {
                func digit(_ name: Character) -> Int {
                    name == "0" ? 0 : name == "1" ? (position == 0 ? 1 : 0) : old[index(name)][place]
                }
                var result = sign == "+" ? digit(x) + digit(y) + carry : digit(x) - digit(y) - carry
                carry = result < 0 || result >= base ? 1 : 0
                result += carry == 0 ? 0 : sign == "+" ? -base : base
                registers[to][place] = result
            }
            state.carry = carry == 1
        }

        if mnemonic.hasSuffix("EX") {
            let other = index(text[1])
            for place in places {
                (registers[to][place], registers[other][place]) = (registers[other][place], registers[to][place])
            }
        } else if mnemonic.hasSuffix("SL") {
            for place in places.reversed() {
                registers[to][place] = place == places.first ? 0 : registers[to][place - 1]
            }
        } else if mnemonic.hasSuffix("SR") {
            if registers[to][places.first!] != 0 { state.hardwareStatus |= 2 }
            for place in places { registers[to][place] = place == places.last ? 0 : registers[to][place + 1] }
        } else if mnemonic.hasSuffix("-1"), text[2] == "-" {
            for place in places { registers[to][place] = base - 1 - registers[to][place] }
            state.carry = false
        } else if text[2] == "-" {
            combine("0", "-", text[0])
        } else if text.count == 3 {
            for place in places { registers[to][place] = text[2] == "0" ? 0 : registers[index(text[2])][place] }
        } else {
            combine(text[2], text[3], text[4])
        }
        state.working = registers.map(value)
    }

    // MARK: - Running

    private func randomState(decimal: Bool = false) -> Saturn.State {
        var state = Saturn.State()
        let top = decimal ? 9 : 15
        // Runs of like digits are common, so that carries travel and registers sometimes match.
        func register() -> UInt64 {
            switch Int.random(in: 0..<4, using: &random) {
            case 0: value([Int](repeating: [0, top].randomElement(using: &random)!, count: 16))
            case 1: value((0..<16).map { _ in [0, 0, 0, 1, top].randomElement(using: &random)! })
            default: value((0..<16).map { _ in Int.random(in: 0...top, using: &random) })
            }
        }
        state.working = (0..<4).map { _ in register() }
        if Bool.random(using: &random) { state.working[1] = state.working[0] }
        if Bool.random(using: &random) { state.working[3] = state.working[2] }
        if Int.random(in: 0..<4, using: &random) == 0 { state.working[2] = state.working[0] }
        state.scratch = (0..<5).map { _ in register() }
        state.d0 = Self.data
        state.d1 = Self.data + 0x100
        state.p = Int.random(in: 0...15, using: &random)
        state.status = Int.random(in: 0...0xFFFF, using: &random)
        state.carry = Bool.random(using: &random)
        state.decimal = decimal
        state.returnStack = (0..<8).map { _ in Int.random(in: 0...0xFFFFF, using: &random) }
        state.pc = Self.code
        return state
    }

    /// Runs one instruction from a random state, and compares everything the processor holds
    /// with what `expect` makes of the same state. The program counter starts out just past it.
    private func check(
        _ opcode: String, _ name: String, decimal: Bool = false, times: Int = 40,
        prepare: (inout Saturn.State) -> Void = { _ in }, file: StaticString = #filePath, line: UInt = #line,
        expect: (inout Saturn.State) -> Void
    ) {
        for (offset, digit) in opcode.enumerated() {
            hardware.write(Self.code + offset, UInt8(digit.hexDigitValue!))
        }
        for _ in 0..<times {
            var start = randomState(decimal: decimal)
            prepare(&start)
            var expected = start
            expected.pc = start.pc + opcode.count
            expect(&expected)
            processor.state = start
            processor.step()
            XCTAssertNil(processor.unknownInstruction, name, file: file, line: line)
            guard processor.state == expected else {
                return XCTFail("\(opcode) \(name)\nfrom \(start)\nto   \(processor.state)\nnot  \(expected)", file: file, line: line)
            }
        }
    }

    private func hex(_ value: Int) -> String { String(value, radix: 16, uppercase: true) }

    // MARK: - Arithmetic

    func testArithmeticCopiesAndShifts() {
        let groups = [("A", 0, Self.sums), ("A", 8, Self.copies), ("B", 0, Self.differences), ("B", 8, Self.shifts)]
        for decimal in [false, true] {
            for (group, first, names) in groups {
                for (form, name) in names.enumerated() {
                    for field in 0..<8 {
                        check(group + hex(first + field) + hex(form), name, decimal: decimal) {
                            model(name, places(field, p: $0.p), &$0)
                        }
                    }
                }
            }
            for (group, names) in [("C", Self.sums), ("D", Self.copies), ("E", Self.differences), ("F", Self.shifts)] {
                for (form, name) in names.enumerated() {
                    check(group + hex(form), name, decimal: decimal) { model(name, places(15, p: 0), &$0) }
                }
            }
        }
    }

    func testLogic() {
        for field in [0, 1, 2, 3, 4, 5, 6, 7, 15] {
            for form in 0..<16 {
                let name = Array(Self.logic[form & 7])
                let to = Self.names.firstIndex(of: name[0])!, from = Self.names.firstIndex(of: name[2])!
                check("0E" + hex(field) + hex(form), String(name)) {
                    var result = digits($0.working[to])
                    let other = digits($0.working[from])
                    for place in places(field, p: $0.p) {
                        result[place] = form < 8 ? result[place] & other[place] : result[place] | other[place]
                    }
                    $0.working[to] = value(result)
                }
            }
        }
    }

    func testConstantsAddedToFields() {
        for field in [0, 1, 2, 3, 4, 5, 6, 7, 15] {
            for register in 0..<4 {
                for amount in 1...16 {
                    for adds in [true, false] {
                        let opcode = "818" + hex(field) + hex(register + (adds ? 0 : 8)) + hex(amount - 1)
                        check(opcode, "constant", times: 8) {
                            let places = places(field, p: $0.p)
                            var result = digits($0.working[register]), left = amount
                            // A digit at a time, carrying whatever doesn't fit.
                            for place in places {
                                let sum = result[place] + (adds ? left : -left)
                                result[place] = sum & 15
                                left = adds ? sum >> 4 : -(sum >> 4)
                            }
                            $0.carry = left != 0
                            $0.working[register] = value(result)
                        }
                    }
                }
            }
        }
    }

    func testWholeRegisterShifts() {
        for register in 0..<4 {
            check("81" + hex(register), "SLC") {
                let old = digits($0.working[register])
                $0.working[register] = value([old[15]] + old[0..<15])
            }
            check("81" + hex(register + 4), "SRC") {
                let old = digits($0.working[register])
                if old[0] != 0 { $0.hardwareStatus |= 2 }
                $0.working[register] = value(old[1...] + [old[0]])
            }
            check("81" + hex(register + 12), "SRB") {
                if $0.working[register] % 2 != 0 { $0.hardwareStatus |= 2 }
                $0.working[register] /= 2
            }
            for field in [0, 1, 2, 3, 4, 5, 6, 7, 15] {
                check("819" + hex(field) + hex(register), "SRB field") {
                    var result = digits($0.working[register]), bit = 0
                    for place in places(field, p: $0.p).reversed() {
                        let digit = result[place]
                        result[place] = digit / 2 + bit * 8
                        bit = digit % 2
                    }
                    if bit != 0 { $0.hardwareStatus |= 2 }
                    $0.working[register] = value(result)
                }
            }
        }
    }

    // MARK: - Tests

    /// Checks a test both going and returning.
    private func checkTest(_ opcode: String, _ name: String, _ condition: @escaping (Saturn.State) -> Bool) {
        check(opcode + "72", name) {
            $0.carry = condition($0)
            if $0.carry { $0.pc = Self.code + opcode.count + 0x27 }
        }
        check(opcode + "0F", name) {
            $0.carry = condition($0)
            if $0.carry { $0.pc = Self.code + opcode.count - 0x10 }
        }
        check(opcode + "00", name) {
            $0.carry = condition($0)
            if $0.carry {
                $0.pc = $0.returnStack.removeLast()
                $0.returnStack.insert(0, at: 0)
            }
        }
    }

    func testComparisons() {
        func condition(_ name: String, _ field: Int) -> (Saturn.State) -> Bool {
            let text = Array(name)
            return { state in
                let places = self.places(field, p: state.p).reversed()
                let x = places.map { self.digits(state.working[Self.names.firstIndex(of: text[0])!])[$0] }
                let y = text[2] == "0" ? [Int](repeating: 0, count: x.count)
                    : places.map { self.digits(state.working[Self.names.firstIndex(of: text[2])!])[$0] }
                let less = x.lexicographicallyPrecedes(y)
                return switch text[1] {
                case "=": x == y
                case "#": x != y
                case "<": less
                case "≥": !less
                case ">": !less && x != y
                default: less || x == y
                }
            }
        }
        for form in 0..<16 {
            for field in 0..<8 {
                checkTest("9" + hex(field) + hex(form), Self.equalities[form], condition(Self.equalities[form], field))
                checkTest("9" + hex(field + 8) + hex(form), Self.orders[form], condition(Self.orders[form], field))
            }
            checkTest("8A" + hex(form), Self.equalities[form], condition(Self.equalities[form], 15))
            checkTest("8B" + hex(form), Self.orders[form], condition(Self.orders[form], 15))
        }
    }

    func testBitsStatusAndP() {
        for number in 0..<16 {
            let digit = hex(number), bit = UInt64(1) << UInt64(number)
            for (register, first) in [(0, 4), (2, 8)] {
                check("808" + hex(first) + digit, "BIT=0") { $0.working[register] &= ~bit }
                check("808" + hex(first + 1) + digit, "BIT=1") { $0.working[register] |= bit }
                checkTest("808" + hex(first + 2) + digit, "?BIT=0") { $0.working[register] & bit == 0 }
                checkTest("808" + hex(first + 3) + digit, "?BIT=1") { $0.working[register] & bit != 0 }
            }
            check("84" + digit, "ST=0") { $0.status &= ~(1 << number) }
            check("85" + digit, "ST=1") { $0.status |= 1 << number }
            checkTest("86" + digit, "?ST=0") { $0.status & 1 << number == 0 }
            checkTest("87" + digit, "?ST=1") { $0.status & 1 << number != 0 }
            checkTest("88" + digit, "?P#") { $0.p != number }
            checkTest("89" + digit, "?P=") { $0.p == number }
            check("2" + digit, "P=") { $0.p = number }
            let status = { (state: inout Saturn.State) in state.hardwareStatus = Int.random(in: 0...15) }
            check("82" + digit, "HST=0", prepare: status) { $0.hardwareStatus &= ~number }
            check("83" + digit + "72", "?HST=0", prepare: status) {
                $0.carry = $0.hardwareStatus & number == 0
                if $0.carry { $0.pc = Self.code + 3 + 0x27 }
            }
            check("80C" + digit, "C=P") {
                var c = digits($0.working[2])
                c[number] = $0.p
                $0.working[2] = value(c)
            }
            check("80D" + digit, "P=C") { $0.p = digits($0.working[2])[number] }
            check("80F" + digit, "CPEX") {
                var c = digits($0.working[2])
                (c[number], $0.p) = ($0.p, c[number])
                $0.working[2] = value(c)
            }
        }
        check("0C", "P=P+1") { $0.carry = $0.p == 15; $0.p = ($0.p + 1) % 16 }
        check("0D", "P=P-1") { $0.carry = $0.p == 0; $0.p = ($0.p + 15) % 16 }
        check("809", "C+P+1") {
            let sum = $0.working[2] % 0x100000 + UInt64($0.p) + 1
            $0.carry = sum >= 0x100000
            $0.working[2] = $0.working[2] / 0x100000 * 0x100000 + sum % 0x100000
        }
        check("04", "SETHEX", decimal: true) { $0.decimal = false }
        check("05", "SETDEC") { $0.decimal = true }
        check("08", "CLRST") { $0.status = $0.status / 0x1000 * 0x1000 }
        check("09", "C=ST") { $0.working[2] = $0.working[2] & ~0xFFF | UInt64($0.status & 0xFFF) }
        check("0A", "ST=C") { $0.status = $0.status & 0xF000 | Int($0.working[2] & 0xFFF) }
        check("0B", "CSTEX") {
            let status = $0.status
            $0.status = status & 0xF000 | Int($0.working[2] & 0xFFF)
            $0.working[2] = $0.working[2] & ~0xFFF | UInt64(status & 0xFFF)
        }
    }

    // MARK: - Jumps

    func testJumps() {
        func pop(_ state: inout Saturn.State) -> Int {
            state.returnStack.insert(0, at: 0)
            return state.returnStack.removeLast()
        }
        func push(_ address: Int, _ state: inout Saturn.State) {
            state.returnStack.append(address)
            state.returnStack.removeFirst()
        }
        for (opcode, taken) in [("4", true), ("5", false)] {
            check(opcode + "32", "GOC") { if $0.carry == taken { $0.pc = Self.code + 1 + 0x23 } }
            check(opcode + "0E", "GOC") { if $0.carry == taken { $0.pc = Self.code + 1 - 0x20 } }
            check(opcode + "00", "RTNC") { if $0.carry == taken { $0.pc = pop(&$0) } }
        }
        check("6321", "GOTO") { $0.pc = Self.code + 1 + 0x123 }
        check("60FF", "GOTO") { $0.pc = Self.code + 1 - 0x10 }
        check("7321", "GOSUB") { push(Self.code + 4, &$0); $0.pc = Self.code + 4 + 0x123 }
        check("70FF", "GOSUB") { push(Self.code + 4, &$0); $0.pc = Self.code + 4 - 0x10 }
        check("8C4321", "GOLONG") { $0.pc = Self.code + 2 + 0x1234 }
        check("8C00FF", "GOLONG") { $0.pc = Self.code + 2 - 0x100 }
        check("8D54321", "GOVLNG") { $0.pc = 0x12345 }
        check("8E4321", "GOSUBL") { push(Self.code + 6, &$0); $0.pc = Self.code + 6 + 0x1234 }
        check("8E00FF", "GOSUBL") { push(Self.code + 6, &$0); $0.pc = Self.code + 6 - 0x100 }
        check("8F54321", "GOSBVL") { push(Self.code + 7, &$0); $0.pc = 0x12345 }

        check("00", "RTNSXM") { $0.hardwareStatus |= 1; $0.pc = pop(&$0) }
        check("01", "RTN") { $0.pc = pop(&$0) }
        check("02", "RTNSC") { $0.carry = true; $0.pc = pop(&$0) }
        check("03", "RTNCC") { $0.carry = false; $0.pc = pop(&$0) }
        check("0F", "RTI", prepare: { $0.interruptsReady = false }) { $0.interruptsReady = true; $0.pc = pop(&$0) }
        check("06", "RSTK=C") { push(Int($0.working[2] & 0xFFFFF), &$0) }
        check("07", "C=RSTK") { $0.working[2] = $0.working[2] & ~0xFFFFF | UInt64(pop(&$0)) }

        for (register, odd) in [(0, 0), (2, 1)] {
            let address = { (state: Saturn.State) in Int(state.working[register] & 0xFFFFF) }
            let setAddress = { (state: inout Saturn.State, value: Int) in
                state.working[register] = state.working[register] & ~0xFFFFF | UInt64(value)
            }
            check("81B" + hex(2 + odd), "PC=r") { $0.pc = address($0) }
            check("81B" + hex(4 + odd), "r=PC") { setAddress(&$0, Self.code + 4) }
            check("81B" + hex(6 + odd), "rPCEX") { $0.pc = address($0); setAddress(&$0, Self.code + 4) }
            hardware.write(Self.data, 5)
            for offset in 1..<5 { hardware.write(Self.data + offset, UInt8(5 - offset)) }
            check(register == 0 ? "808C" : "808E", "PC=(r)", prepare: { setAddress(&$0, Self.data) }) { $0.pc = 0x12345 }
        }
    }

    // MARK: - Registers and memory

    func testScratchRegisters() {
        for (register, first) in [(0, 0), (2, 8)] {
            for scratch in 0..<5 {
                let last = hex(first + scratch)
                check("10" + last, "R=r") { $0.scratch[scratch] = $0.working[register] }
                check("11" + last, "r=R") { $0.working[register] = $0.scratch[scratch] }
                check("12" + last, "rREX") {
                    (state: inout Saturn.State) in
                    let held = state.scratch[scratch]
                    state.scratch[scratch] = state.working[register]
                    state.working[register] = held
                }
                for field in [0, 1, 2, 3, 4, 5, 6, 7, 15] {
                    for operation in 0..<3 {
                        check("81A" + hex(field) + hex(operation) + last, "R.f", times: 10) {
                            var x = digits($0.working[register]), y = digits($0.scratch[scratch])
                            for place in places(field, p: $0.p) {
                                let (old, kept) = (x[place], y[place])
                                if operation != 0 { x[place] = kept }
                                if operation != 1 { y[place] = old }
                            }
                            $0.working[register] = value(x)
                            $0.scratch[scratch] = value(y)
                        }
                    }
                }
            }
        }
    }

    /// HP's codes for the scratch registers leave three over, which repeat R1 to R3.
    func testSpareScratchCodes() {
        for (code, scratch) in [(5, 1), (6, 2), (7, 3)] {
            check("10" + hex(code), "R=A") { $0.scratch[scratch] = $0.working[0] }
            check("11" + hex(code + 8), "C=R") { $0.working[2] = $0.scratch[scratch] }
        }
    }

    /// The ROM can interrupt itself, or make it look as if a card has been pulled out, by writing
    /// to the card control register.
    func testInterruptsItself() {
        let card = 0x10E
        func write(_ nibble: UInt64, ready: Bool) -> Saturn.State {
            for (offset, digit) in "15C0".enumerated() { hardware.write(Self.code + offset, UInt8(digit.hexDigitValue!)) }
            var state = Saturn.State()
            state.working[2] = nibble
            state.d0 = card
            state.pc = Self.code
            state.interruptsReady = ready
            processor.state = state
            processor.step()
            // What follows is a run of RTNSXM, at both addresses.
            processor.step()
            return processor.state
        }
        XCTAssertFalse(write(1, ready: true).interruptsReady)
        XCTAssertFalse(write(1, ready: false).interruptsReady)
        XCTAssertTrue(write(0, ready: true).interruptsReady)
        XCTAssertEqual(write(2, ready: true).hardwareStatus & 8, 8)
        XCTAssertEqual(write(0, ready: true).hardwareStatus & 8, 0)
    }

    func testConstantsLoadedFromP() {
        for count in 1...16 {
            let constant = (0..<count).map { _ in Int.random(in: 0...15) }
            let text = constant.map(hex).joined()
            for (opcode, register) in [("3", 2), ("8082", 0)] {
                check(opcode + hex(count - 1) + text, "constant") {
                    var result = digits($0.working[register])
                    for (offset, digit) in constant.enumerated() { result[($0.p + offset) % 16] = digit }
                    $0.working[register] = value(result)
                }
            }
        }
    }

    func testPointers() {
        let anywhere = { (state: inout Saturn.State) in
            state.d0 = [0, 5, 0xFFFFF, 0xFFFF8, 0x12345].randomElement()!
            state.d1 = [0, 5, 0xFFFFF, 0xFFFF8, 0x54321].randomElement()!
        }
        for (form, name) in ["D0=A", "D1=A", "AD0EX", "AD1EX", "D0=C", "D1=C", "CD0EX", "CD1EX"].enumerated() {
            for (first, nibbles) in [(0, 5), (8, 4)] {
                let pointer = form % 2 == 0 ? \Saturn.State.d0 : \Saturn.State.d1
                let register = form < 4 ? 0 : 2, mask = 1 << (nibbles * 4) - 1
                check("13" + hex(first + form), name, prepare: anywhere) {
                    let old = $0[keyPath: pointer]
                    $0[keyPath: pointer] = old & ~mask | Int($0.working[register] & UInt64(mask))
                    if name.hasSuffix("EX") {
                        $0.working[register] = $0.working[register] & ~UInt64(mask) | UInt64(old & mask)
                    }
                }
            }
        }
        for (group, pointer, sign) in [
            ("6", \Saturn.State.d0, 1), ("7", \Saturn.State.d1, 1), ("8", \Saturn.State.d0, -1), ("C", \Saturn.State.d1, -1),
        ] {
            for amount in 1...16 {
                check("1" + group + hex(amount - 1), "pointer", prepare: anywhere) {
                    let moved = $0[keyPath: pointer] + sign * amount
                    $0.carry = moved < 0 || moved > 0xFFFFF
                    $0[keyPath: pointer] = (moved + 0x100000) % 0x100000
                }
            }
        }
        for (first, pointer) in [(0x9, \Saturn.State.d0), (0xD, \Saturn.State.d1)] {
            check("1" + hex(first) + "21", "(2)", prepare: anywhere) {
                $0[keyPath: pointer] = $0[keyPath: pointer] & ~0xFF | 0x12
            }
            check("1" + hex(first + 1) + "4321", "(4)", prepare: anywhere) {
                $0[keyPath: pointer] = $0[keyPath: pointer] & ~0xFFFF | 0x1234
            }
            check("1" + hex(first + 2) + "54321", "(5)", prepare: anywhere) { $0[keyPath: pointer] = 0x12345 }
        }
    }

    func testMemoryTransfers() {
        // The opcode, and the digits it moves for a given P.
        var sizes: [(String, (Int) -> [Int])] = [("14", { _ in Array(0..<5) }), ("14+", { _ in [0, 1] })]
        for field in 0..<8 { sizes.append(("15" + hex(field), { self.places(field, p: $0) })) }
        for count in 1...16 { sizes.append(("15+" + hex(count - 1), { _ in Array(0..<count) })) }

        for (size, moved) in sizes {
            for form in 0..<8 {
                let high = size.contains("+")
                let digits = Array(size.replacingOccurrences(of: "+", with: ""))
                let opcode = String(digits[0..<2]) + hex(form + (high ? 8 : 0)) + String(digits[2...])
                let register = form < 4 ? 0 : 2
                for _ in 0..<10 {
                    let before = (0..<0x200).map { _ in UInt8.random(in: 0...15) }
                    for (offset, nibble) in before.enumerated() { hardware.write(Self.data - 0x10 + offset, nibble) }
                    var after = before
                    let start = 0x10 + (form % 2 == 0 ? 0 : 0x100)
                    check(opcode, "DAT", times: 1) {
                        var result = self.digits($0.working[register])
                        for (offset, place) in moved($0.p).enumerated() {
                            if form & 2 != 0 { result[place] = Int(before[start + offset]) } else {
                                after[start + offset] = UInt8(result[place])
                            }
                        }
                        $0.working[register] = value(result)
                    }
                    XCTAssertEqual((0..<0x200).map { hardware.peek(Self.data - 0x10 + $0) }, after, opcode)
                }
            }
        }
    }

    // MARK: - The bus

    func testKeyboardAndSleep() {
        check("800", "OUT=CS") { $0.out = $0.out & 0xFF0 | Int($0.working[2] & 0xF) }
        check("801", "OUT=C") { $0.out = Int($0.working[2] & 0xFFF) }
        check("8080", "INTON", prepare: { $0.keyboardInterrupts = false }) { $0.keyboardInterrupts = true }
        check("808F", "INTOFF") { $0.keyboardInterrupts = false }
        check("807", "SHUTDN") { $0.asleep = true }
        check("80E", "SREQ?") { $0.working[2] &= ~0xF }
        for opcode in ["80B", "8083", "808D"] { check(opcode, "BUSC") { _ in } }

        // Enter is on row 4, line 4, and ON answers whatever is driven.
        hardware.setKey(.enter, down: true)
        hardware.setKey(.on, down: true)
        for (opcode, register) in [("802", 0), ("803", 2)] {
            check(opcode, "r=IN", prepare: { $0.out = 0x010 }) { $0.working[register] = $0.working[register] & ~0xFFFF | 0x8010 }
            check(opcode, "r=IN", prepare: { $0.out = 0x1EF }) { $0.working[register] = $0.working[register] & ~0xFFFF | 0x8000 }
        }
        check("80810", "RSI", prepare: { $0.out = 0x1FF }) { $0.keyInterruptPending = true }
        hardware.setKey(.enter, down: false)
        hardware.setKey(.on, down: false)
        check("80810", "RSI", prepare: { $0.out = 0x1FF }) { _ in }
    }

    func testChipsAreConfiguredInTurn() {
        // The registers and RAM are placed already, so the bus answers for the next chip.
        check("806", "C=ID", times: 1) { $0.working[2] = $0.working[2] & ~0xFFFFF | 0x05 }
        check("805", "CONFIG", times: 1, prepare: { $0.working[2] = 0xFF000 }) { _ in }
        check("806", "C=ID", times: 1) { $0.working[2] = $0.working[2] & ~0xFFFFF | 0xF6 }
        check("805", "CONFIG", times: 1, prepare: { $0.working[2] = 0x7F000 }) { _ in }
        check("806", "C=ID", times: 1) { $0.working[2] = $0.working[2] & ~0xFFFFF | 0x07 }
        check("804", "UNCNFG", times: 1, prepare: { $0.working[2] = 0x7F000 }) { _ in }
        check("806", "C=ID", times: 1) { $0.working[2] = $0.working[2] & ~0xFFFFF | 0x05 }

        hardware.write(0x80000, 7)
        check("80A", "RESET", times: 1) { _ in }
        XCTAssertEqual(hardware.peek(0x80000), 2, "The ROM shows through until the RAM is configured again.")
        hardware.configure(0x00100)
        hardware.configure(0xC0000)
        hardware.configure(0x80000)
        XCTAssertEqual(hardware.peek(0x80000), 7)
    }
}
