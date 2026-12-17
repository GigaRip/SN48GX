// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import AppKit
import Observation

/// Runs the emulated machine in real time, and passes keys to it and its display to the face.
@Observable
final class CalculatorModel {
    private static let frameRate = 60.0
    /// How many frames a key stays down or up at least. A click can be over sooner than the
    /// ROM looks at the keyboard.
    private static let framesPerKeyEvent = 3
    private static let secondsBetweenSaves = 30.0
    private static let longestAway = 10.0 * 365 * 24 * 3600

    private(set) var screen: Bitmap
    private(set) var annunciators: Hardware.Annunciators = []
    /// Keys now down, whether by the mouse or on the Mac keyboard.
    private(set) var heldKeys: Set<Key> = []
    /// True while a memory card is doubling the calculator's 128K.
    private(set) var isExpanded = false
    /// True while there is a 4 MB card in port 2.
    private(set) var hasBigCard = false
    /// Why what was last asked for can't be done.
    var problem: (title: String, reason: String)?

    @ObservationIgnored private var processor: Saturn?
    @ObservationIgnored private var romVersion = ""
    @ObservationIgnored private var keyEvents: [(key: Key, down: Bool)] = []
    @ObservationIgnored private var framesSinceKeyEvent = 0
    /// Counts while the Mac sleeps, and takes no notice of its clock being set.
    @ObservationIgnored private var lastFrame = ContinuousClock.now
    @ObservationIgnored private var lastSave = Date()
    @ObservationIgnored private var timer: Timer?

    /// A face showing a given screen with nothing behind it, as for a screenshot.
    init(screen: Bitmap = Bitmap()) {
        self.screen = screen
    }

    /// The calculator as it was left, or a new one.
    static func restored() -> CalculatorModel {
        let model = CalculatorModel()
        if let rom = Storage.loadROM() { model.start(rom) }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in model.save() }
        return model
    }

    // MARK: - ROM

    func chooseROM() {
        let panel = NSOpenPanel()
        panel.message = "Choose an HP 48GX ROM image, or a zip archive of one."
        panel.prompt = "Use ROM"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // The memory belongs to the ROM now running, so it is saved before changing.
        save()
        do {
            start(try Storage.adoptROM(from: url))
        } catch {
            problem = ("The ROM can't be used", error.localizedDescription)
        }
    }

    // MARK: - Memory

    /// Gives the calculator 256K, or takes it back to 128K, keeping all that is in it.
    func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        changeMemory { try MemoryExpansion.change($0, toExpanded: expanded) }
    }

    /// Puts the 4 MB card in port 2, or takes it out. It keeps what is on it either way.
    func setBigCard(_ isIn: Bool) {
        guard isIn != hasBigCard else { return }
        changeMemory {
            // Saved first, as what is on the card leaves with it.
            save()
            guard !$0.hardware.bigCardIsUnsaved else { throw MemoryExpansion.Problem.unsaved }
            return try MemoryExpansion.change($0, bigCard: isIn ? Storage.loadBigCard() : nil)
        }
    }

    private func changeMemory(_ change: (Saturn) throws -> Saturn) {
        guard let processor else { return }
        do {
            self.processor = try change(processor)
            keyEvents = []
            save()
        } catch {
            problem = ("The memory can't be changed", error.localizedDescription)
        }
    }

    // MARK: - Starting

    /// Starts the machine. Its memory is kept unless it was left by a different ROM version.
    private func start(_ rom: ROM) {
        let memory = Storage.loadMemory(for: rom)
        let hardware = Hardware(rom: rom, state: memory?.hardware ?? Hardware.State())
        processor = Saturn(hardware: hardware, state: memory?.processor ?? Saturn.State())
        romVersion = rom.version
        keyEvents = []
        // The first frame makes up the time since it was saved, which keeps its clock right.
        // Beyond ten years the date is more likely wrong than the calculator neglected.
        let away = memory.map { Date().timeIntervalSince($0.date) } ?? 0
        lastFrame = .now - .seconds(0...Self.longestAway ~= away ? away : 0)
        lastSave = Date()

        timer?.invalidate()
        let timer = Timer(timeInterval: 1 / Self.frameRate, repeats: true) { [weak self] _ in self?.frame() }
        // Common modes, so that it runs on while a menu is open or the window is dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Restarts the processor, leaving the RAM for the ROM to recover if it can.
    func reset() {
        guard let processor else { return }
        processor.hardware.resetConfiguration()
        processor.state = Saturn.State()
    }

    private func save() {
        guard let processor else { return }
        Storage.save(processor, romVersion: romVersion)
        lastSave = Date()
    }

    // MARK: - Running

    private func frame() {
        guard let processor else { return }
        framesSinceKeyEvent += 1
        if framesSinceKeyEvent >= Self.framesPerKeyEvent, !keyEvents.isEmpty {
            let event = keyEvents.removeFirst()
            framesSinceKeyEvent = 0
            processor.hardware.setKey(event.key, down: event.down)
            processor.keysChanged(pressed: event.down)
        }

        let now = ContinuousClock.now
        let elapsed = (now - lastFrame) / .seconds(1)
        lastFrame = now
        // A long gap, as when the Mac has slept, is made up at once if the calculator slept
        // through it too. If it was busy, it carries on from where it was, with its clock right.
        processor.run(cycles: Int(elapsed * Double(Hardware.clockRate)), awakeLimit: Hardware.clockRate / 4)

        // Views are redrawn only when what they show has changed.
        let newScreen = processor.hardware.screen
        if newScreen != screen { screen = newScreen }
        let newAnnunciators = processor.hardware.annunciators
        if newAnnunciators != annunciators { annunciators = newAnnunciators }
        if processor.hardware.cardIsMerged != isExpanded { isExpanded.toggle() }
        if processor.hardware.hasBigCard != hasBigCard { hasBigCard.toggle() }

        if Date().timeIntervalSince(lastSave).magnitude > Self.secondsBetweenSaves { save() }
    }

    // MARK: - Keys

    func keyDown(_ key: Key) {
        guard heldKeys.insert(key).inserted else { return }
        KeySound.shared.play()
        if processor != nil { keyEvents.append((key, true)) }
    }

    func keyUp(_ key: Key) {
        guard heldKeys.remove(key) != nil, processor != nil else { return }
        keyEvents.append((key, false))
    }
}
