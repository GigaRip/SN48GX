// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// The files kept between launches, in the user's Application Support folder: a private
/// copy of the ROM if they chose their own, and the calculator's memory.
enum Storage {
    /// Everything needed to carry on where the calculator left off.
    struct Memory: Codable {
        var processor: Saturn.State
        var hardware: Hardware.State
        var ram: Data
        /// Missing from files saved before there were cards.
        var card: Data?
        /// Whether the 4 MB card is in port 2. What it holds has a file of its own.
        var hasBigCard: Bool?
        var romVersion: String
        var date: Date
    }

    /// Changed only by tests, which must not touch the real calculator's memory.
    static var folder = URL.applicationSupportDirectory.appending(path: "SN-48GX")
    private static var romFile: URL { folder.appending(path: "rom") }
    private static var memoryFile: URL { folder.appending(path: "memory.plist") }
    private static var bigCardFile: URL { folder.appending(path: "port2") }
    private static var damagedFile: URL { folder.appending(path: "memory-damaged.plist") }

    /// The ROM the user chose, or else the one built into the app.
    static func loadROM() -> ROM? {
        (try? Data(contentsOf: romFile)).flatMap { try? ROM(data: $0) } ?? builtInROM
    }

    /// HP's version R, the last one made.
    static var builtInROM: ROM? {
        Bundle.main.url(forResource: "HP48GX-R", withExtension: "rom")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? ROM(data: $0) }
    }

    /// Reads a ROM image, or a zip archive holding one, and keeps a copy.
    static func adoptROM(from url: URL) throws -> ROM {
        var data = try Data(contentsOf: url)
        if data.starts(with: Data("PK\u{3}\u{4}".utf8)) { data = try unzip(url) }
        let rom = try ROM(data: data)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: romFile, options: .atomic)
        return rom
    }

    /// The contents of an archive's files, which for a ROM is just the one, read without
    /// writing anything to disk. Nothing beyond the size of a ROM is of any use.
    private static func unzip(_ url: URL) throws -> Data {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        var data = Data()
        while data.count <= ROM.size {
            let piece = output.fileHandleForReading.availableData
            if piece.isEmpty { break }
            data.append(piece)
        }
        process.terminate()
        return data
    }

    /// The memory as it was saved, unless there is none or it was left by another ROM version.
    /// A damaged file is moved aside, as the next save would replace it.
    static func loadMemory(for rom: ROM) -> Memory? {
        guard let data = try? Data(contentsOf: memoryFile) else { return nil }
        if var memory = try? PropertyListDecoder().decode(Memory.self, from: data) {
            memory.hardware.restore(
                ram: [UInt8](memory.ram), card: memory.card.map { [UInt8]($0) },
                bigCard: memory.hasBigCard == true ? loadBigCard() : nil)
            if memory.hardware.isPossible, memory.processor.isPossible {
                return memory.romVersion == rom.version ? memory : nil
            }
        }
        NSLog("The calculator's saved memory is damaged, so it has been moved aside.")
        try? FileManager.default.removeItem(at: damagedFile)
        try? FileManager.default.moveItem(at: memoryFile, to: damagedFile)
        return nil
    }

    /// What the 4 MB card holds, or a blank one. It is kept while the card is out, as the card's
    /// own battery would. Each byte of the file is two nibbles, the lower one first.
    static func loadBigCard() -> [UInt8] {
        let data = (try? Data(contentsOf: bigCardFile)) ?? Data()
        if data.count != Hardware.bigCardSize / 2 {
            // Moved aside if it is there at all, as the next save would replace it.
            let damaged = folder.appending(path: "port2-damaged")
            if FileManager.default.fileExists(atPath: bigCardFile.path) {
                try? FileManager.default.removeItem(at: damaged)
                try? FileManager.default.moveItem(at: bigCardFile, to: damaged)
            }
        }
        return [UInt8](unsafeUninitializedCapacity: Hardware.bigCardSize) { nibbles, count in
            nibbles.initialize(repeating: 0)
            // A file cut short is of use as far as it goes. HP's ROM checks each port itself.
            for (index, byte) in data.prefix(Hardware.bigCardSize / 2).enumerated() {
                nibbles[index * 2] = byte & 15
                nibbles[index * 2 + 1] = byte >> 4
            }
            count = Hardware.bigCardSize
        }
    }

    private static func saveBigCard(_ nibbles: [UInt8]) throws {
        let bytes = nibbles.withUnsafeBufferPointer { nibbles in
            [UInt8](unsafeUninitializedCapacity: nibbles.count / 2) { bytes, count in
                for index in 0..<nibbles.count / 2 {
                    bytes.initializeElement(at: index, to: nibbles[index * 2] | nibbles[index * 2 + 1] << 4)
                }
                count = nibbles.count / 2
            }
        }
        try Data(bytes).write(to: bigCardFile, options: .atomic)
    }

    static func save(_ processor: Saturn, romVersion: String) {
        let hardware = processor.hardware.state
        let memory = Memory(
            processor: processor.state, hardware: hardware, ram: Data(hardware.ram),
            card: hardware.card.map { Data($0) }, hasBigCard: hardware.bigCard != nil, romVersion: romVersion, date: Date())
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // The big card is written only when it has changed, as it is large.
            if processor.hardware.bigCardIsUnsaved, let card = hardware.bigCard {
                try saveBigCard(card)
                processor.hardware.bigCardWasSaved()
            }
            try encoder.encode(memory).write(to: memoryFile, options: .atomic)
        } catch {
            NSLog("The calculator's memory could not be saved: %@", error.localizedDescription)
        }
    }
}
