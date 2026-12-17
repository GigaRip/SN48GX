// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import AVFoundation

/// The key click. The sound is synthesised here rather than shipped as a
/// recording: a short burst of noise for the snap, over a quick low thud.
final class KeySound {
    static let shared = KeySound()
    static let defaultsKey = "keyClick"

    private var players: [AVAudioPlayer] = []
    private var next = 0

    /// Starting a sound blocks while an idle audio output wakes, which takes about half a
    /// second on some hardware. The players are therefore only ever touched on this queue:
    /// the key acts at once, and its click follows as soon as the output can play it.
    private let queue = DispatchQueue(label: "com.gigarip.sn48gx.keysound", qos: .userInteractive)

    private init() {
        // The click is off unless it is turned on: on an audio output that is slow to wake,
        // it arrives late, and a late click is a worse welcome than none.
        UserDefaults.standard.register(defaults: [Self.defaultsKey: false])
        let data = Self.clickWAV()
        // A few players in rotation, so fast typing doesn't cut a click short.
        players = (0..<4).compactMap { _ in
            let player = try? AVAudioPlayer(data: data)
            player?.volume = 0.6
            player?.prepareToPlay()
            return player
        }
    }

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.defaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.defaultsKey) }
    }

    func play() {
        guard isEnabled else { return }
        queue.async { [self] in
            guard !players.isEmpty else { return }
            let player = players[next]
            next = (next + 1) % players.count
            player.currentTime = 0
            player.play()
        }
    }

    /// A 40 ms mono 16-bit WAV file holding the click.
    static func clickWAV() -> Data {
        let sampleRate = 44_100.0
        let count = Int(sampleRate * 0.040)

        var seed: UInt64 = 0x48
        func noise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(1 << 30) - 1
        }

        var samples = [Int16]()
        samples.reserveCapacity(count)
        var previous = 0.0
        for index in 0..<count {
            let t = Double(index) / sampleRate
            // Differencing the noise takes out its low end, leaving a crisp tick.
            let raw = noise()
            let snap = (raw - previous) * 0.5 * exp(-t / 0.0022)
            previous = raw
            let thud = sin(2 * .pi * 950 * t) * 0.45 * exp(-t / 0.007)
            let value = max(-1, min(1, snap * 0.8 + thud))
            samples.append(Int16(value * 26_000))
        }

        func bytes<T: FixedWidthInteger>(_ value: T) -> Data {
            withUnsafeBytes(of: value.littleEndian) { Data($0) }
        }
        let dataSize = UInt32(samples.count * 2)
        var wav = Data("RIFF".utf8) + bytes(36 + dataSize) + Data("WAVEfmt ".utf8)
        wav += bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(1))
        wav += bytes(UInt32(sampleRate)) + bytes(UInt32(sampleRate) * 2) + bytes(UInt16(2)) + bytes(UInt16(16))
        wav += Data("data".utf8) + bytes(dataSize)
        for sample in samples { wav += bytes(sample) }
        return wav
    }
}
