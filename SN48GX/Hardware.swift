// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

/// Everything on the HP 48GX's bus: the ROM, 128K of RAM, any memory cards, and
/// the chip that looks after the display, the timers and the keyboard. Every address names a nibble.
final class Hardware {
    struct State: Codable, Equatable {
        var ram = [UInt8](repeating: 0, count: Hardware.ramSize)
        /// The memory card in port 1, if there is one.
        fileprivate(set) var card: [UInt8]?
        /// The 4 MB card in port 2, if there is one.
        fileprivate(set) var bigCard: [UInt8]?
        /// Where the bank switch was last touched, which says what part of that card is showing.
        /// Missing from files saved before there was such a card.
        fileprivate var bankAddress: Int?
        var registers = [UInt8](repeating: 0, count: 64)
        var devices = Device.unconfigured
        var crc = 0
        var timer1 = 0
        var timer2: UInt32 = 0

        /// Puts back what was saved apart from the rest.
        mutating func restore(ram: [UInt8], card: [UInt8]?, bigCard: [UInt8]?) {
            self.ram = ram
            self.card = card
            self.bigCard = bigCard
        }

        /// The RAM and the cards are left out, as they are saved far more compactly by themselves.
        private enum CodingKeys: CodingKey { case registers, devices, crc, timer1, timer2, bankAddress }

        /// False for what no machine could hold, as when read from a damaged file.
        var isPossible: Bool {
            ram.count == Hardware.ramSize && (ram + registers).allSatisfy { $0 < 16 } && registers.count == 64
                && devices.map(\.identity) == Device.unconfigured.map(\.identity) && devices.allSatisfy(\.isPossible)
                && 0...0xFFFF ~= crc && 0...0xF ~= timer1
                && card.map { $0.count == Hardware.ramSize && $0.allSatisfy { $0 < 16 } } != false
                && bigCard.map { $0.count == Hardware.bigCardSize } != false
                && bankAddress.map { 0..<Hardware.pageSize ~= $0 } != false
        }
    }

    /// A chip that the ROM gives a place in memory as it starts.
    struct Device: Codable, Equatable {
        let identity: Int
        /// The chip of registers is told only where to go. The rest are told their size first.
        let steps: Int
        var stepsLeft: Int
        var mask = 0
        var base = 0

        var isPlaced: Bool { stepsLeft == 0 }
        fileprivate var isPossible: Bool {
            steps == (identity == 0x19 ? 1 : 2) && 0...steps ~= stepsLeft && 0...0xFFFFF ~= mask && 0...0xFFFFF ~= base
        }

        private init(identity: Int, steps: Int) {
            self.identity = identity
            self.steps = steps
            stepsLeft = steps
        }

        func contains(_ address: Int) -> Bool { isPlaced && address & mask == base }

        /// In the order they are configured: registers, RAM, bank switch, port 1 and port 2.
        static let unconfigured = [
            Device(identity: 0x19, steps: 1), Device(identity: 0x03, steps: 2),
            Device(identity: 0x05, steps: 2), Device(identity: 0x07, steps: 2),
            Device(identity: 0x01, steps: 2),
        ]
    }

    /// The indicators along the top of the display.
    struct Annunciators: OptionSet {
        let rawValue: Int

        static let leftShift = Annunciators(rawValue: 1)
        static let rightShift = Annunciators(rawValue: 2)
        static let alpha = Annunciators(rawValue: 4)
        static let alert = Annunciators(rawValue: 8)
        static let busy = Annunciators(rawValue: 16)
        static let transmitting = Annunciators(rawValue: 32)
    }

    private enum Register {
        static let bitOffset = 0x00, crc = 0x04, annunciators = 0x0B, cardControl = 0x0E, cardStatus = 0x0F
        static let requests = 0x19
        static let displayStart = 0x20, lineOffset = 0x25, lineCount = 0x28
        static let timer1Control = 0x2E, timer2Control = 0x2F, menuStart = 0x30
        static let timer1 = 0x37, timer2 = 0x38
    }

    static let ramSize = 0x40000
    /// Thirty-two banks of 128K, seen one at a time.
    static let bigCardSize = 32 * ramSize
    static let onLine = 0x8000
    /// The processor's clock, and how many of its cycles pass between counts of timer 2.
    static let clockRate = 3_932_160
    static let cyclesPerTick = clockRate / 8192

    private static let pageSize = 0x1000
    private enum Page { case empty, rom(Int), ram(Int), card(Int), bigCard(Int) }
    /// Where HP's ROM keeps the address that its memory ends at, and what that is without a card.
    private static let memoryEnd = 0x7E8..<0x7ED
    private static let ownMemoryEnd = 0xC0000

    private(set) var state: State
    private let rom: [UInt8]
    private var pages = [Page](repeating: .empty, count: 256)
    private var registerBase = -1
    private var bankSwitchPage = -1
    /// Whether the card in port 2 has been written to since it was last saved.
    private(set) var bigCardIsUnsaved = false
    private var keyRows = [Int](repeating: 0, count: 9)
    private var onIsDown = false
    private var ticks = 0

    private(set) var nextTick = Hardware.cyclesPerTick
    private(set) var timerInterrupt = false
    private(set) var timerWake = false
    /// Raised when the ROM interrupts itself, and lowered by the processor once it has seen it.
    var softwareInterrupt = false
    /// Raised when the ROM asks for it to look as if a card has been pulled out.
    var modulePulled = false

    init(rom: ROM, state: State = State()) {
        self.rom = rom.nibbles
        self.state = state
        mapPages()
        updateTimerRequests()
    }

    func copy() -> Hardware {
        let copy = Hardware(rom: rom, state: state)
        copy.bigCardIsUnsaved = bigCardIsUnsaved
        return copy
    }

    private init(rom: [UInt8], state: State) {
        self.rom = rom
        self.state = state
        mapPages()
        updateTimerRequests()
    }

    // MARK: - The cards

    var hasCard: Bool { state.card != nil }
    var hasBigCard: Bool { state.bigCard != nil }
    /// Whether the card counts as ordinary memory, rather than as a port of its own.
    var cardIsMerged: Bool {
        hasCard && state.ram[Self.memoryEnd].reversed().reduce(0) { $0 << 4 | Int($1) } > Self.ownMemoryEnd
    }

    /// Puts a blank 128K card in port 1, or takes out the one there. HP says to do so only
    /// with the calculator off.
    func setCard(_ isIn: Bool) {
        state.card = isIn ? [UInt8](repeating: 0, count: Self.ramSize) : nil
        mapPages()
    }

    /// Puts a 4 MB card in port 2 with what it holds already, or takes out the one there.
    func setBigCard(_ contents: [UInt8]?) {
        precondition(contents.map { $0.count == Self.bigCardSize } != false)
        state.bigCard = contents
        bigCardIsUnsaved = false
        mapPages()
    }

    func bigCardWasSaved() { bigCardIsUnsaved = false }

    /// For a card put back from a copy, which may not be what was saved last.
    func bigCardMayHaveChanged() { bigCardIsUnsaved = state.bigCard != nil }

    /// The card's bank is chosen by the address the ROM touches here, whatever it reads or
    /// writes. Bit 6 is clear to put the card away, and show the ROM that shares its place.
    private func switchBank(_ address: Int) {
        // The lowest bit does nothing, and the ROM touches two nibbles at a time.
        let address = address & 0x7E
        guard address != state.bankAddress else { return }
        state.bankAddress = address
        if hasBigCard { mapPages() }
    }

    // MARK: - Memory

    /// Works out what each 4K page shows. The registers are smaller than a page, so they
    /// are looked for separately.
    private func mapPages() {
        registerBase = state.devices[0].isPlaced ? state.devices[0].base : -1
        // Without this bit the upper half of the ROM can't be seen, and the lower is repeated.
        let wholeROM = state.registers[Register.lineCount + 1] & 8 != 0
        bankSwitchPage = state.devices[2].isPlaced ? state.devices[2].base / Self.pageSize : -1
        let bankAddress = state.bankAddress ?? 0
        for index in pages.indices {
            let address = index * Self.pageSize
            if state.devices[1].contains(address) {
                pages[index] = .ram(address & (Self.ramSize - 1))
            } else if hasCard, state.devices[3].contains(address) {
                pages[index] = .card(address & (Self.ramSize - 1))
            } else if hasBigCard, state.devices[4].contains(address), !state.devices[2].contains(address) {
                let bank = bankAddress >> 1 & 31
                pages[index] = bankAddress & 0x40 != 0
                    ? .bigCard(bank * Self.ramSize | address & (Self.ramSize - 1))
                    : .rom(wholeROM ? address : address & 0x7FFFF)
            } else if state.devices[2...].contains(where: { $0.contains(address) }) {
                // An empty port, or the bank switch, which has nothing to read.
                pages[index] = .empty
            } else {
                pages[index] = .rom(wholeROM ? address : address & 0x7FFFF)
            }
        }
    }

    /// Reads without the side effects of a data read, as for instructions and the display.
    func peek(_ address: Int) -> UInt8 {
        if address & ~63 == registerBase { return state.registers[address & 63] }
        switch pages[address >> 12] {
        case .rom(let start): return rom[start | address & 0xFFF]
        case .ram(let start): return state.ram[start | address & 0xFFF]
        case .card(let start): return state.card![start | address & 0xFFF]
        case .bigCard(let start): return state.bigCard![start | address & 0xFFF]
        case .empty: return 0
        }
    }

    func read(_ address: Int, cycles: Int) -> UInt8 {
        if address & ~63 == registerBase { return readRegister(address & 63, cycles: cycles) }
        if address >> 12 == bankSwitchPage { switchBank(address) }
        let nibble = peek(address)
        // The chip keeps a running check of everything read, which the ROM uses to test itself.
        state.crc = state.crc >> 4 ^ ((state.crc ^ Int(nibble)) & 0xF) * 0x1081
        return nibble
    }

    func write(_ address: Int, _ nibble: UInt8) {
        if address & ~63 == registerBase { return writeRegister(address & 63, nibble) }
        if address >> 12 == bankSwitchPage { switchBank(address) }
        switch pages[address >> 12] {
        case .ram(let start): state.ram[start | address & 0xFFF] = nibble
        case .card(let start): state.card![start | address & 0xFFF] = nibble
        case .bigCard(let start):
            state.bigCard![start | address & 0xFFF] = nibble
            bigCardIsUnsaved = true
        case .rom, .empty: break
        }
    }

    // MARK: - Configuration

    func configure(_ value: Int) {
        guard let index = state.devices.firstIndex(where: { !$0.isPlaced }) else { return }
        if state.devices[index].steps == 1 {
            state.devices[index].mask = 0xFFFC0
            state.devices[index].base = value & 0xFFFC0
        } else if state.devices[index].stepsLeft == 2 {
            state.devices[index].mask = value & 0xFF000
        } else {
            state.devices[index].base = value & state.devices[index].mask
        }
        state.devices[index].stepsLeft -= 1
        mapPages()
    }

    func unconfigure(_ address: Int) {
        guard let index = state.devices.firstIndex(where: { $0.contains(address) }) else { return }
        state.devices[index].stepsLeft = state.devices[index].steps
        mapPages()
    }

    func resetConfiguration() {
        state.devices = Device.unconfigured
        mapPages()
    }

    /// What the next chip to be configured says it is, or zero once all have a place.
    func identify() -> Int {
        guard let device = state.devices.first(where: { !$0.isPlaced }) else { return 0 }
        // Once told its size, a chip answers with the second half of its identity.
        return device.stepsLeft == device.steps ? device.identity : 0xF0 | device.identity + 1
    }

    // MARK: - Registers

    private func register(_ start: Int, nibbles: Int) -> Int {
        (0..<nibbles).reduce(0) { $0 | Int(state.registers[start + $1]) << ($1 * 4) }
    }

    private func readRegister(_ index: Int, cycles: Int) -> UInt8 {
        switch index {
        case Register.crc..<Register.crc + 4:
            return UInt8(state.crc >> ((index - Register.crc) * 4) & 0xF)
        case Register.cardStatus:
            // For each port, one bit for a card in it, and one for its being writable.
            return (hasCard ? 0b1010 : 0) | (hasBigCard ? 0b0101 : 0)
        case 0x08, 0x11, 0x12, 0x14, 0x15, 0x18:
            // Good batteries, and nothing on the serial port.
            return 0
        case Register.requests:
            return anyKeyDown ? 8 : 0
        case Register.lineCount, Register.lineCount + 1:
            // The line being drawn, counting down from 63 sixty-four times a second.
            let line = 63 - cycles / (Self.clockRate / 4096) % 64
            return index == Register.lineCount
                ? UInt8(line & 0xF) : UInt8(line >> 4) | state.registers[index] & 0xC
        case Register.timer1Control:
            return state.registers[index] & 7 | (timer1Asks ? 8 : 0)
        case Register.timer2Control:
            return state.registers[index] & 7 | (timer2Asks ? 8 : 0)
        case Register.timer1:
            return UInt8(state.timer1)
        case Register.timer2...:
            return UInt8(state.timer2 >> UInt32((index - Register.timer2) * 4) & 0xF)
        default:
            return state.registers[index]
        }
    }

    private func writeRegister(_ index: Int, _ nibble: UInt8) {
        state.registers[index] = nibble
        switch index {
        case Register.crc..<Register.crc + 4:
            let shift = (index - Register.crc) * 4
            state.crc = state.crc & ~(0xF << shift) | Int(nibble) << shift
        case Register.cardControl:
            if nibble & 1 != 0 { softwareInterrupt = true }
            if nibble & 2 != 0 { modulePulled = true }
        case Register.lineCount + 1:
            mapPages()
        case Register.timer1:
            state.timer1 = Int(nibble)
            updateTimerRequests()
        case Register.timer2...:
            let shift = UInt32((index - Register.timer2) * 4)
            state.timer2 = state.timer2 & ~(0xF << shift) | UInt32(nibble) << shift
            updateTimerRequests()
        case Register.timer1Control, Register.timer2Control:
            updateTimerRequests()
        default:
            break
        }
    }

    // MARK: - Timers

    private var timer1Asks: Bool {
        state.timer1 & 8 != 0 && state.registers[Register.timer1Control] & 6 != 0
    }

    private var timer2Asks: Bool {
        state.timer2 >> 31 != 0 && state.registers[Register.timer2Control] & 6 != 0
    }

    /// A timer asks for attention for as long as its top bit is set.
    private func updateTimerRequests() {
        let first = timer1Asks ? state.registers[Register.timer1Control] : 0
        let second = timer2Asks ? state.registers[Register.timer2Control] : 0
        timerInterrupt = (first | second) & 2 != 0
        timerWake = (first | second) & 4 != 0
    }

    /// One count of timer 2, at 8192 Hz. Timer 1 counts at 16 Hz.
    func tick() {
        nextTick += Self.cyclesPerTick
        ticks += 1
        if state.registers[Register.timer2Control] & 1 != 0 { state.timer2 &-= 1 }
        if ticks % 512 == 0 { state.timer1 = (state.timer1 - 1) & 0xF }
        updateTimerRequests()
    }

    /// Lets time pass up to the next tick that could matter to a sleeping processor, but
    /// not beyond `end`, and returns the time reached.
    func sleep(until end: Int) -> Int {
        let tick2 = state.registers[Register.timer2Control] & 1 != 0 && state.timer2 >> 31 == 0
        var count = (end - nextTick) / Self.cyclesPerTick
        if tick2 { count = min(count, Int(state.timer2)) }
        // Timer 1 is only ever a sixteenth of a second from its next count.
        if state.registers[Register.timer1Control] & 6 != 0 { count = min(count, 511 - ticks % 512) }
        advance(ticks: count)
        return min(end, nextTick)
    }

    /// Lets time pass for a busy processor that is being held still, up to the next time that
    /// timer 2 runs out, and returns the time reached. If it already has, as while an alarm
    /// sounds, the ROM must be left to deal with it. Going past the timer leaves it negative,
    /// which the ROM reads as late. It can be told of just under three days like that.
    func skip(until end: Int, pastTimer: Bool) -> Int {
        var count = (end - nextTick) / Self.cyclesPerTick
        if state.registers[Register.timer2Control] & 1 != 0 {
            let left = Int(Int32(bitPattern: state.timer2))
            let latest = Int(Int32.min) + 3600 * 8192
            count = min(count, pastTimer ? left - latest : left)
        }
        advance(ticks: count)
        return min(end, nextTick)
    }

    /// Puts the clock back, after time has been let run that was not really there.
    func rewindClock(cycles: Int) { state.timer2 &+= UInt32(cycles / Self.cyclesPerTick) }

    private func advance(ticks count: Int) {
        guard count > 0 else { return }
        nextTick += count * Self.cyclesPerTick
        let counts = (ticks + count) / 512 - ticks / 512
        ticks += count
        state.timer1 = (state.timer1 - counts) & 0xF
        if state.registers[Register.timer2Control] & 1 != 0 { state.timer2 &-= UInt32(truncatingIfNeeded: count) }
        updateTimerRequests()
    }

    // MARK: - Keyboard

    private var anyKeyDown: Bool { onIsDown || keyRows.contains { $0 != 0 } }

    func setKey(_ key: Key, down: Bool) {
        guard let wire = key.wire else {
            onIsDown = down
            return
        }
        if down { keyRows[wire.row] |= 1 << wire.line } else { keyRows[wire.row] &= ~(1 << wire.line) }
    }

    /// What the keyboard answers when the given rows are driven. ON has a line of its own.
    func keyLines(out: Int) -> Int {
        var lines = onIsDown ? Self.onLine : 0
        for (row, keys) in keyRows.enumerated() where out & 1 << row != 0 { lines |= keys }
        return lines
    }

    // MARK: - Display

    var isOn: Bool { register(Register.bitOffset, nibbles: 1) & 8 != 0 }

    var annunciators: Annunciators {
        let value = register(Register.annunciators, nibbles: 2)
        return value & 0x80 == 0 ? [] : Annunciators(rawValue: value & 0x3F)
    }

    /// The pixels now showing: the main area, then the menu, each read from its own address.
    var screen: Bitmap {
        var bitmap = Bitmap()
        let control = register(Register.bitOffset, nibbles: 1)
        guard isOn else { return bitmap }
        let offset = control & 7
        let menuLine = register(Register.lineCount, nibbles: 2) & 0x3F + 1
        // Signed, twelve bits.
        let extra = (register(Register.lineOffset, nibbles: 3) ^ 0x800) - 0x800
        let stride = 34 + (extra & ~1) + (offset & 4 != 0 ? 2 : 0)
        let main = register(Register.displayStart, nibbles: 5) & ~1
        let menu = register(Register.menuStart, nibbles: 5) & ~1
        for y in 0..<Bitmap.height {
            let inMain = y < menuLine || menuLine == 1
            let start = inMain ? main + y * stride : menu + (y - menuLine) * 34
            let shift = inMain ? offset : 0
            for x in 0..<Bitmap.width {
                let bit = x + shift
                if peek((start + bit / 4) & 0xFFFFF) >> UInt8(bit % 4) & 1 != 0 { bitmap[x, y] = true }
            }
        }
        return bitmap
    }
}

extension Key {
    /// The row that is driven and the line that answers. ON has neither.
    var wire: (row: Int, line: Int)? {
        let code: Int? = switch self {
        case .a: 0x14
        case .b: 0x84
        case .c: 0x83
        case .d: 0x82
        case .e: 0x81
        case .f: 0x80
        case .mth: 0x24
        case .prg: 0x74
        case .cst: 0x73
        case .variables: 0x72
        case .up: 0x71
        case .nxt: 0x70
        case .quote: 0x04
        case .sto: 0x64
        case .eval: 0x63
        case .left: 0x62
        case .down: 0x61
        case .right: 0x60
        case .sin: 0x34
        case .cos: 0x54
        case .tan: 0x53
        case .squareRoot: 0x52
        case .power: 0x51
        case .reciprocal: 0x50
        case .enter: 0x44
        case .changeSign: 0x43
        case .eex: 0x42
        case .del: 0x41
        case .back: 0x40
        case .alpha: 0x35
        case .d7: 0x33
        case .d8: 0x32
        case .d9: 0x31
        case .divide: 0x30
        case .shiftLeft: 0x25
        case .d4: 0x23
        case .d5: 0x22
        case .d6: 0x21
        case .multiply: 0x20
        case .shiftRight: 0x15
        case .d1: 0x13
        case .d2: 0x12
        case .d3: 0x11
        case .subtract: 0x10
        case .d0: 0x03
        case .dot: 0x02
        case .space: 0x01
        case .add: 0x00
        case .on: nil
        }
        return code.map { ($0 >> 4, $0 & 0xF) }
    }
}
