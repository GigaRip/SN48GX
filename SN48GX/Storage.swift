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
        var romVersion: String
        var date: Date
    }

    /// Changed only by tests, which must not touch the real calculator's memory.
    static var folder = URL.applicationSupportDirectory.appending(path: "SN-48GX")
    private static var romFile: URL { folder.appending(path: "rom") }
    private static var memoryFile: URL { folder.appending(path: "memory.plist") }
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
            memory.hardware.restore(ram: [UInt8](memory.ram), card: memory.card.map { [UInt8]($0) })
            if memory.hardware.isPossible, memory.processor.isPossible {
                return memory.romVersion == rom.version ? memory : nil
            }
        }
        NSLog("The calculator's saved memory is damaged, so it has been moved aside.")
        try? FileManager.default.removeItem(at: damagedFile)
        try? FileManager.default.moveItem(at: memoryFile, to: damagedFile)
        return nil
    }

    static func save(_ processor: Saturn, romVersion: String) {
        let hardware = processor.hardware.state
        let memory = Memory(
            processor: processor.state, hardware: hardware, ram: Data(hardware.ram),
            card: hardware.card.map { Data($0) }, romVersion: romVersion, date: Date())
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try encoder.encode(memory).write(to: memoryFile, options: .atomic)
        } catch {
            NSLog("The calculator's memory could not be saved: %@", error.localizedDescription)
        }
    }
}
