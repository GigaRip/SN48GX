// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

/// The Saturn processor: 64-bit registers worked on a nibble at a time, in fields, with
/// 20-bit addresses that each name a nibble.
final class Saturn {
    /// Everything the processor remembers, so it can be saved between launches.
    struct State: Codable, Equatable {
        /// A, B, C and D.
        var working: [UInt64] = [0, 0, 0, 0]
        /// R0 to R4.
        var scratch: [UInt64] = [0, 0, 0, 0, 0]
        var d0 = 0
        var d1 = 0
        var pc = 0
        var returnStack = [Int](repeating: 0, count: 8)
        var p = 0
        var status = 0
        /// XM, SB, SR and MP, from bit 0.
        var hardwareStatus = 0
        var carry = false
        var decimal = false
        var out = 0
        /// Cleared while an interrupt is being serviced, until RTI.
        var interruptsReady = true
        var keyboardInterrupts = true
        var keyInterruptPending = false
        var asleep = false

        /// False for what no processor could hold, as when read from a damaged file.
        var isPossible: Bool {
            let addresses = returnStack + [d0, d1, pc]
            return working.count == 4 && scratch.count == 5 && returnStack.count == 8
                && addresses.allSatisfy { 0...0xFFFFF ~= $0 } && 0...0xF ~= p && 0...0xFFFF ~= status
                && 0...0xF ~= hardwareStatus && 0...0xFFF ~= out
        }
    }

    /// A run of nibbles in a register.
    private struct Field {
        let start: Int
        let count: Int

        var shift: Int { start * 4 }
        var mask: UInt64 { count == 16 ? .max : (1 << UInt64(count * 4)) - 1 }

        static let address = Field(start: 0, count: 5)
        static let all = Field(start: 0, count: 16)
    }

    private static let a = 0, b = 1, c = 2, d = 3
    private static let stickyBit = 2
    /// How many times its limit of work a catch-up can hold altogether.
    private static let longestCatchUp = 240

    /// Destination and source for the sixteen forms of each two-register group.
    private static let sums = [(a, b), (b, c), (c, a), (d, c), (a, a), (b, b), (c, c), (d, d), (b, a), (c, b), (a, c), (c, d)]
    private static let copies = [(a, b), (b, c), (c, a), (d, c), (b, a), (c, b), (a, c), (c, d)]
    private static let exchanges = [(a, b), (b, c), (a, c), (c, d)]
    private static let equals = [(a, b), (b, c), (a, c), (c, d)]
    private static let orders = [(a, b), (b, c), (c, a), (d, c)]

    var state = State()
    let hardware: Hardware
    /// Clock cycles since the machine was made. Instruction timings are approximate.
    private(set) var cycles = 0
    /// The address and first nibbles of the last instruction that isn't one, for debugging.
    private(set) var unknownInstruction: (address: Int, nibble: Int)?

    init(hardware: Hardware, state: State = State()) {
        self.hardware = hardware
        self.state = state
    }

    // MARK: - Running

    /// Runs for a number of clock cycles, keeping the timers in step. Time asleep is free, so
    /// only a long catch-up that turns out to be real work needs a limit. After `awakeLimit`
    /// cycles without a sleep the work is held still, and time goes on without it to the next
    /// timer. A catch-up with too many of those in it is cut short in the same way.
    func run(cycles count: Int, awakeLimit: Int = .max) {
        let end = cycles + count
        var awake = 0, worked = 0
        while cycles < end {
            if awake >= awakeLimit {
                worked += awake
                awake = 0
                let isLast = worked / awakeLimit >= Self.longestCatchUp
                cycles = max(cycles, hardware.skip(until: end, pastTimer: isLast))
                if isLast { return }
            }
            if state.asleep {
                if hardware.timerWake || hardware.timerInterrupt || state.keyInterruptPending {
                    state.asleep = false
                } else {
                    cycles = hardware.sleep(until: end)
                    worked += awake
                    awake = 0
                    if worked / awakeLimit >= Self.longestCatchUp { awake = awakeLimit }
                }
            }
            if !state.asleep {
                let start = cycles
                step()
                awake += cycles - start
            }
            while cycles >= hardware.nextTick { hardware.tick() }
        }
    }

    /// Tells the processor that the keys have changed.
    func keysChanged(pressed: Bool) {
        let lines = hardware.keyLines(out: state.out)
        guard pressed, lines != 0 else { return }
        state.asleep = false
        // ON always interrupts. The others do so only when they are allowed to.
        if lines & Hardware.onLine != 0 || state.keyboardInterrupts { state.keyInterruptPending = true }
    }

    func step() {
        if hardware.modulePulled {
            hardware.modulePulled = false
            state.hardwareStatus |= 8
        }
        // One that the ROM asks for while it is servicing another is lost, not kept.
        let softwareInterrupt = hardware.softwareInterrupt
        hardware.softwareInterrupt = false
        if state.interruptsReady, state.keyInterruptPending || hardware.timerInterrupt || softwareInterrupt {
            state.keyInterruptPending = false
            state.interruptsReady = false
            push(state.pc)
            state.pc = 0xF
        }
        cycles += 3
        execute()
    }

    // MARK: - Fetching

    private func fetch() -> Int {
        let nibble = hardware.peek(state.pc)
        state.pc = (state.pc + 1) & 0xFFFFF
        cycles += 1
        return Int(nibble)
    }

    private func fetch(_ count: Int) -> Int {
        var value = 0
        for index in 0..<count { value |= fetch() << (index * 4) }
        return value
    }

    private func signed(_ value: Int, nibbles: Int) -> Int {
        let sign = 1 << (nibbles * 4 - 1)
        return (value ^ sign) - sign
    }

    private func jump(from base: Int, by offset: Int) {
        state.pc = (base + offset) & 0xFFFFF
    }

    private func push(_ address: Int) {
        state.returnStack.removeFirst()
        state.returnStack.append(address)
    }

    private func pop() -> Int {
        state.returnStack.insert(0, at: 0)
        return state.returnStack.removeLast()
    }

    /// Finishes a test: go or return if it is true, and either way leave the answer in carry.
    private func branch(if condition: Bool) {
        state.carry = condition
        let base = state.pc
        let offset = fetch(2)
        guard condition else { return }
        if offset == 0 { state.pc = pop() } else { jump(from: base, by: signed(offset, nibbles: 2)) }
    }

    // MARK: - Fields

    private func field(_ code: Int) -> Field {
        switch code {
        case 0: Field(start: state.p, count: 1)
        case 1: Field(start: 0, count: state.p + 1)
        case 2: Field(start: 2, count: 1)
        case 3: Field(start: 0, count: 3)
        case 4: Field(start: 15, count: 1)
        case 5: Field(start: 3, count: 12)
        case 6: Field(start: 0, count: 2)
        case 7: .all
        default: .address
        }
    }

    private func get(_ register: Int, _ field: Field) -> UInt64 {
        (state.working[register] >> UInt64(field.shift)) & field.mask
    }

    private func set(_ register: Int, _ field: Field, _ value: UInt64) {
        state.working[register] = merged(state.working[register], field, value)
    }

    private func merged(_ old: UInt64, _ field: Field, _ value: UInt64) -> UInt64 {
        let mask = field.mask << UInt64(field.shift)
        return (old & ~mask) | ((value << UInt64(field.shift)) & mask)
    }

    private var addressC: Int {
        get { Int(state.working[Self.c] & 0xFFFFF) }
        set { set(Self.c, .address, UInt64(newValue)) }
    }

    private var addressA: Int {
        get { Int(state.working[Self.a] & 0xFFFFF) }
        set { set(Self.a, .address, UInt64(newValue)) }
    }

    // MARK: - Arithmetic

    private func add(_ x: UInt64, _ y: UInt64, carry: Bool, _ field: Field, decimal: Bool) -> UInt64 {
        cycles += field.count
        var carry: UInt64 = carry ? 1 : 0
        if decimal {
            var result: UInt64 = 0
            for shift in stride(from: UInt64(0), to: UInt64(field.count * 4), by: 4) {
                var digit = (x >> shift & 0xF) + (y >> shift & 0xF) + carry
                carry = digit >= 10 ? 1 : 0
                if carry == 1 { digit -= 10 }
                result |= (digit & 0xF) << shift
            }
            state.carry = carry == 1
            return result
        }
        let (partial, first) = x.addingReportingOverflow(y)
        let (sum, second) = partial.addingReportingOverflow(carry)
        state.carry = field.count == 16 ? first || second : sum > field.mask
        return sum & field.mask
    }

    private func subtract(_ x: UInt64, _ y: UInt64, borrow: Bool, _ field: Field, decimal: Bool) -> UInt64 {
        cycles += field.count
        if decimal {
            var borrow = borrow ? 1 : 0
            var result: UInt64 = 0
            for shift in stride(from: UInt64(0), to: UInt64(field.count * 4), by: 4) {
                var digit = Int(x >> shift & 0xF) - Int(y >> shift & 0xF) - borrow
                borrow = digit < 0 ? 1 : 0
                if borrow == 1 { digit += 10 }
                result |= UInt64(digit & 0xF) << shift
            }
            state.carry = borrow == 1
            return result
        }
        state.carry = x < y || (borrow && x == y)
        return (x &- y &- (borrow ? 1 : 0)) & field.mask
    }

    /// The `A` and `C` opcode groups: sums and decrements.
    private func sumGroup(_ form: Int, _ field: Field) {
        if form < 12 {
            let (to, from) = Self.sums[form]
            set(to, field, add(get(to, field), get(from, field), carry: false, field, decimal: state.decimal))
        } else {
            let register = form - 12
            set(register, field, subtract(get(register, field), 1, borrow: false, field, decimal: state.decimal))
        }
    }

    /// The second half of `A`, and `D`: clears, copies and exchanges.
    private func copyGroup(_ form: Int, _ field: Field) {
        cycles += field.count
        switch form {
        case 0..<4:
            set(form, field, 0)
        case 4..<12:
            let (to, from) = Self.copies[form - 4]
            set(to, field, get(from, field))
        default:
            let (first, second) = Self.exchanges[form - 12]
            let held = get(first, field)
            set(first, field, get(second, field))
            set(second, field, held)
        }
    }

    /// The `B` and `E` opcode groups: differences and increments.
    private func differenceGroup(_ form: Int, _ field: Field) {
        let decimal = state.decimal
        switch form {
        case 4..<8:
            let register = form - 4
            set(register, field, add(get(register, field), 1, carry: false, field, decimal: decimal))
        case 12..<16:
            // Reversed: the register is taken from its partner.
            let (to, from) = [(Self.a, Self.b), (Self.b, Self.c), (Self.c, Self.a), (Self.d, Self.c)][form - 12]
            set(to, field, subtract(get(from, field), get(to, field), borrow: false, field, decimal: decimal))
        default:
            let (to, from) = Self.sums[form]
            set(to, field, subtract(get(to, field), get(from, field), borrow: false, field, decimal: decimal))
        }
    }

    /// The second half of `B`, and `F`: shifts by a nibble, and complements.
    private func shiftGroup(_ form: Int, _ field: Field) {
        let register = form & 3
        let value = get(register, field)
        cycles += field.count
        switch form >> 2 {
        case 0:
            set(register, field, value << 4)
        case 1:
            if value & 0xF != 0 { state.hardwareStatus |= Self.stickyBit }
            set(register, field, value >> 4)
        case 2:
            let result = subtract(0, value, borrow: false, field, decimal: state.decimal)
            set(register, field, result)
            state.carry = value != 0
        default:
            // Nines' complement in decimal, ones' complement in hexadecimal.
            let nines: UInt64 = state.decimal ? 0x9999_9999_9999_9999 : .max
            set(register, field, subtract(nines & field.mask, value, borrow: false, field, decimal: state.decimal))
            state.carry = false
        }
    }

    private func test(_ form: Int, _ field: Field) {
        cycles += field.count
        let result: Bool
        switch form {
        case 0..<8:
            let (x, y) = Self.equals[form & 3]
            result = (get(x, field) == get(y, field)) == (form < 4)
        default:
            result = (get(form & 3, field) == 0) == (form < 12)
        }
        branch(if: result)
    }

    private func compare(_ form: Int, _ field: Field) {
        cycles += field.count
        let (first, second) = Self.orders[form & 3]
        let x = get(first, field), y = get(second, field)
        let result = switch form >> 2 {
        case 0: x > y
        case 1: x < y
        case 2: x >= y
        default: x <= y
        }
        branch(if: result)
    }

    // MARK: - Memory

    private func load(_ register: Int, _ field: Field, from address: Int) {
        var value: UInt64 = 0
        for index in 0..<field.count {
            value |= UInt64(hardware.read((address + index) & 0xFFFFF, cycles: cycles)) << UInt64(index * 4)
        }
        cycles += field.count * 2
        set(register, field, value)
    }

    private func store(_ register: Int, _ field: Field, to address: Int) {
        let value = get(register, field)
        for index in 0..<field.count {
            hardware.write((address + index) & 0xFFFFF, UInt8(value >> UInt64(index * 4) & 0xF))
        }
        cycles += field.count * 2
    }

    /// The forms of `14` and `15`: which way, which pointer and which register.
    private func transfer(_ form: Int, _ field: Field) {
        let address = form & 1 == 0 ? state.d0 : state.d1
        let register = form & 4 == 0 ? Self.a : Self.c
        if form & 2 == 0 { store(register, field, to: address) } else { load(register, field, from: address) }
    }

    /// Loads constants into nibbles from P upwards, wrapping at the top of the register.
    private func loadConstant(_ register: Int) {
        let count = fetch() + 1
        for index in 0..<count {
            set(register, Field(start: (state.p + index) & 15, count: 1), UInt64(fetch()))
        }
    }

    private func movePointer(_ pointer: WritableKeyPath<State, Int>, by amount: Int) {
        let moved = state[keyPath: pointer] + amount
        state.carry = !(0...0xFFFFF).contains(moved)
        state[keyPath: pointer] = moved & 0xFFFFF
    }

    private func loadPointer(_ pointer: WritableKeyPath<State, Int>, nibbles: Int) {
        let kept = state[keyPath: pointer] & ~((1 << (nibbles * 4)) - 1)
        state[keyPath: pointer] = kept | fetch(nibbles)
    }

    // MARK: - Decoding

    private func execute() {
        switch fetch() {
        case 0x0: returnsAndLogic()
        case 0x1: pointersAndMemory()
        case 0x2: state.p = fetch()
        case 0x3: loadConstant(Self.c)
        case 0x4: conditionalJump(when: state.carry)
        case 0x5: conditionalJump(when: !state.carry)
        case 0x6:
            let base = state.pc
            jump(from: base, by: signed(fetch(3), nibbles: 3))
        case 0x7:
            let offset = signed(fetch(3), nibbles: 3)
            push(state.pc)
            jump(from: state.pc, by: offset)
        case 0x8: controlGroup()
        case 0x9:
            let code = fetch(), form = fetch()
            if code < 8 { test(form, field(code)) } else { compare(form, field(code - 8)) }
        case 0xA:
            let code = fetch(), form = fetch()
            if code < 8 { sumGroup(form, field(code)) } else { copyGroup(form, field(code - 8)) }
        case 0xB:
            let code = fetch(), form = fetch()
            if code < 8 { differenceGroup(form, field(code)) } else { shiftGroup(form, field(code - 8)) }
        case 0xC: sumGroup(fetch(), .address)
        case 0xD: copyGroup(fetch(), .address)
        case 0xE: differenceGroup(fetch(), .address)
        default: shiftGroup(fetch(), .address)
        }
    }

    private func conditionalJump(when condition: Bool) {
        let base = state.pc
        let offset = fetch(2)
        guard condition else { return }
        if offset == 0 { state.pc = pop() } else { jump(from: base, by: signed(offset, nibbles: 2)) }
    }

    private func returnsAndLogic() {
        switch fetch() {
        case 0x0:
            state.hardwareStatus |= 1
            state.pc = pop()
        case 0x1: state.pc = pop()
        case 0x2:
            state.carry = true
            state.pc = pop()
        case 0x3:
            state.carry = false
            state.pc = pop()
        case 0x4: state.decimal = false
        case 0x5: state.decimal = true
        case 0x6: push(addressC)
        case 0x7: addressC = pop()
        case 0x8: state.status &= 0xF000
        case 0x9: set(Self.c, field(3), UInt64(state.status & 0xFFF))
        case 0xA: state.status = state.status & 0xF000 | Int(get(Self.c, field(3)))
        case 0xB:
            let held = state.status & 0xFFF
            state.status = state.status & 0xF000 | Int(get(Self.c, field(3)))
            set(Self.c, field(3), UInt64(held))
        case 0xC:
            state.p = (state.p + 1) & 15
            state.carry = state.p == 0
        case 0xD:
            state.p = (state.p - 1) & 15
            state.carry = state.p == 15
        case 0xE:
            let field = field(fetch()), form = fetch()
            let (to, from) = Self.copiesForLogic[form & 7]
            let x = get(to, field), y = get(from, field)
            set(to, field, form < 8 ? x & y : x | y)
            cycles += field.count
        default:
            state.interruptsReady = true
            state.pc = pop()
        }
    }

    private static let copiesForLogic = [(a, b), (b, c), (c, a), (d, c), (b, a), (c, b), (a, c), (c, d)]

    private func pointersAndMemory() {
        let group = fetch()
        switch group {
        case 0x0, 0x1, 0x2:
            let form = fetch()
            let register = form < 8 ? Self.a : Self.c
            exchangeScratch(group, register, form & 7, .all)
        case 0x3:
            let form = fetch()
            let pointer: WritableKeyPath<State, Int> = form & 1 == 0 ? \.d0 : \.d1
            let register = form & 4 == 0 ? Self.a : Self.c
            let field = form < 8 ? Field.address : Field(start: 0, count: 4)
            let held = state[keyPath: pointer]
            state[keyPath: pointer] = held & ~Int(field.mask) | Int(get(register, field))
            if form & 2 != 0 { set(register, field, UInt64(held)) }
        case 0x4:
            let form = fetch()
            transfer(form & 7, form < 8 ? .address : field(6))
        case 0x5:
            let form = fetch(), size = fetch()
            transfer(form & 7, form < 8 ? field(size) : Field(start: 0, count: size + 1))
        case 0x6: movePointer(\.d0, by: fetch() + 1)
        case 0x7: movePointer(\.d1, by: fetch() + 1)
        case 0x8: movePointer(\.d0, by: -(fetch() + 1))
        case 0x9: loadPointer(\.d0, nibbles: 2)
        case 0xA: loadPointer(\.d0, nibbles: 4)
        case 0xB: loadPointer(\.d0, nibbles: 5)
        case 0xC: movePointer(\.d1, by: -(fetch() + 1))
        case 0xD: loadPointer(\.d1, nibbles: 2)
        case 0xE: loadPointer(\.d1, nibbles: 4)
        default: loadPointer(\.d1, nibbles: 5)
        }
    }

    /// Stores to, recalls from, or exchanges with a scratch register.
    private func exchangeScratch(_ operation: Int, _ register: Int, _ scratch: Int, _ field: Field) {
        // The codes after R4 reach R1 to R3 again.
        let scratch = scratch < 5 ? scratch : scratch - 4
        cycles += field.count
        let held = get(register, field)
        if operation != 0 { set(register, field, state.scratch[scratch] >> UInt64(field.shift)) }
        if operation != 1 { state.scratch[scratch] = merged(state.scratch[scratch], field, held) }
    }

    private func controlGroup() {
        let group = fetch()
        switch group {
        case 0x0: busGroup()
        case 0x1: registerGroup()
        case 0x2: state.hardwareStatus &= ~fetch()
        case 0x3: branch(if: state.hardwareStatus & fetch() == 0)
        case 0x4: state.status &= ~(1 << fetch())
        case 0x5: state.status |= 1 << fetch()
        case 0x6: branch(if: state.status & 1 << fetch() == 0)
        case 0x7: branch(if: state.status & 1 << fetch() != 0)
        case 0x8: branch(if: state.p != fetch())
        case 0x9: branch(if: state.p == fetch())
        case 0xA: test(fetch(), .address)
        case 0xB: compare(fetch(), .address)
        case 0xC:
            let base = state.pc
            jump(from: base, by: signed(fetch(4), nibbles: 4))
        case 0xD: state.pc = fetch(5)
        case 0xE:
            let offset = signed(fetch(4), nibbles: 4)
            push(state.pc)
            jump(from: state.pc, by: offset)
        default:
            let target = fetch(5)
            push(state.pc)
            state.pc = target
        }
    }

    private func busGroup() {
        switch fetch() {
        case 0x0: state.out = state.out & 0xFF0 | Int(state.working[Self.c] & 0xF)
        case 0x1: state.out = Int(state.working[Self.c] & 0xFFF)
        case 0x2: set(Self.a, Field(start: 0, count: 4), UInt64(hardware.keyLines(out: state.out)))
        case 0x3: set(Self.c, Field(start: 0, count: 4), UInt64(hardware.keyLines(out: state.out)))
        case 0x4: hardware.unconfigure(addressC)
        case 0x5: hardware.configure(addressC)
        case 0x6: addressC = hardware.identify()
        case 0x7: state.asleep = true
        case 0x8: bitGroup()
        case 0x9:
            set(Self.c, .address, add(get(Self.c, .address), UInt64(state.p), carry: true, .address, decimal: false))
        case 0xA: hardware.resetConfiguration()
        case 0xB: break
        case 0xC: set(Self.c, Field(start: fetch(), count: 1), UInt64(state.p))
        case 0xD: state.p = Int(get(Self.c, Field(start: fetch(), count: 1)))
        case 0xE:
            // Nothing on the bus asks for service.
            set(Self.c, Field(start: 0, count: 1), 0)
            state.hardwareStatus &= ~4
        default:
            let nibble = Field(start: fetch(), count: 1)
            let held = state.p
            state.p = Int(get(Self.c, nibble))
            set(Self.c, nibble, UInt64(held))
        }
    }

    private func bitGroup() {
        let form = fetch()
        switch form {
        case 0x0: state.keyboardInterrupts = true
        case 0x1:
            // Asks again for a key that is still down.
            _ = fetch()
            if hardware.keyLines(out: state.out) & 0x1FF != 0 { state.keyInterruptPending = true }
        case 0x2: loadConstant(Self.a)
        case 0x3, 0xD: break
        case 0x4...0xB:
            let register = form < 8 ? Self.a : Self.c
            let bit = UInt64(1) << UInt64(fetch())
            switch form & 3 {
            case 0: state.working[register] &= ~bit
            case 1: state.working[register] |= bit
            case 2: branch(if: state.working[register] & bit == 0)
            default: branch(if: state.working[register] & bit != 0)
            }
        case 0xC, 0xE:
            let address = form == 0xC ? addressA : addressC
            var target = 0
            for index in 0..<5 {
                target |= Int(hardware.read((address + index) & 0xFFFFF, cycles: cycles)) << (index * 4)
            }
            cycles += 10
            state.pc = target
        default: state.keyboardInterrupts = false
        }
    }

    private func registerGroup() {
        let form = fetch()
        switch form {
        case 0x0...0x3:
            let value = state.working[form]
            state.working[form] = value << 4 | value >> 60
        case 0x4...0x7:
            let value = state.working[form & 3]
            if value & 0xF != 0 { state.hardwareStatus |= Self.stickyBit }
            state.working[form & 3] = value >> 4 | value << 60
        case 0x8:
            let field = field(fetch()), operation = fetch(), amount = UInt64(fetch() + 1)
            let register = operation & 3, value = get(register, field)
            // The amount can be wider than a one-nibble field, so it is added in two steps.
            let result = operation < 8
                ? add(value, amount - 1, carry: true, field, decimal: false)
                : subtract(value, amount - 1, borrow: true, field, decimal: false)
            set(register, field, result)
        case 0x9:
            let field = field(fetch())
            shiftBit(fetch() & 3, field)
        case 0xA:
            let field = field(fetch()), operation = fetch(), scratch = fetch()
            guard operation < 3 else { return unknown(operation) }
            exchangeScratch(operation, scratch < 8 ? Self.a : Self.c, scratch & 7, field)
        case 0xB:
            let held = state.pc + 1
            switch fetch() {
            case 0x2: state.pc = addressA
            case 0x3: state.pc = addressC
            case 0x4: addressA = held
            case 0x5: addressC = held
            case 0x6:
                state.pc = addressA
                addressA = held
            case 0x7:
                state.pc = addressC
                addressC = held
            case let other: unknown(other)
            }
        default: shiftBit(form & 3, .all)
        }
    }

    private func shiftBit(_ register: Int, _ field: Field) {
        let value = get(register, field)
        if value & 1 != 0 { state.hardwareStatus |= Self.stickyBit }
        set(register, field, value >> 1)
        cycles += field.count
    }

    private func unknown(_ nibble: Int) {
        unknownInstruction = (state.pc, nibble)
    }
}
