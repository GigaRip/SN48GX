// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// The private connection between the helper an AI starts and the calculator on the screen. It
/// is a socket in the app's own folder, so nothing outside this Mac or this user can reach it.
/// Each request is one line of JSON, as is its answer, and then the connection closes.
enum ControlSocket {
    static let longestLine = 1 << 20

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ what: String) { errorDescription = "\(what): \(String(cString: strerror(errno)))" }
    }

    static var path: String { Storage.folder.appending(path: "control.sock").path }

    /// Calls `body` with the address, or fails if the path is too long for one.
    fileprivate static func withAddress<T>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            errno = ENAMETOOLONG
            throw Failure("The connection can't be made")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    fileprivate static func makeSocket() throws -> Int32 {
        let socket = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { throw Failure("The connection can't be made") }
        // Writing to a connection that has gone gives an error, instead of ending the app.
        var yes: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        return socket
    }

    /// Reads up to a line break, or gives nothing if the connection closes before one.
    fileprivate static func readLine(from socket: Int32) -> Data? {
        var line = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while line.count <= longestLine * 8 {
            let count = read(socket, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            line.append(contentsOf: buffer[..<count])
            if line.last == 10 { return line.dropLast() }
        }
        return nil
    }

    fileprivate static func write(_ line: Data, to socket: Int32) {
        let data = line + [10]
        data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.write(socket, bytes.baseAddress! + sent, bytes.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return }
                sent += count
            }
        }
    }

    /// Sends a request and waits for the answer. Used by the helper. Nothing means that no
    /// calculator is listening, or that it stopped before it answered.
    static func ask(_ request: Data) -> Data? {
        guard let socket = try? makeSocket() else { return nil }
        defer { close(socket) }
        guard let result = try? withAddress({ connect(socket, $0, $1) }), result == 0 else { return nil }
        write(request, to: socket)
        return readLine(from: socket)
    }
}

/// Listens for the helper's requests, while the user allows it.
final class ControlListener {
    private let socket: Int32
    private let source: DispatchSourceRead
    private static let queue = DispatchQueue(label: "com.gigarip.sn48gx.control", attributes: .concurrent)

    /// `answer` is given each request and whoever made it is sent what it returns.
    init(answer: @escaping @Sendable (Data) async -> Data) throws {
        try FileManager.default.createDirectory(at: Storage.folder, withIntermediateDirectories: true)
        let socket = try ControlSocket.makeSocket()
        // One left by an app that didn't quit properly would be in the way.
        unlink(ControlSocket.path)
        let isReady = (try? ControlSocket.withAddress { bind(socket, $0, $1) }) == 0
            && chmod(ControlSocket.path, 0o600) == 0 && listen(socket, 8) == 0
        guard isReady else {
            let failure = ControlSocket.Failure("The connection can't be made")
            close(socket)
            throw failure
        }
        self.socket = socket
        source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: Self.queue)
        source.setEventHandler {
            let connection = accept(socket, nil, nil)
            guard connection >= 0 else { return }
            var yes: Int32 = 1
            setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            Self.queue.async { Self.serve(connection, answer: answer) }
        }
        source.setCancelHandler { close(socket) }
        source.resume()
    }

    private static func serve(_ connection: Int32, answer: @escaping @Sendable (Data) async -> Data) {
        var user = uid_t.max, group = gid_t.max
        guard getpeereid(connection, &user, &group) == 0, user == getuid(),
            let request = ControlSocket.readLine(from: connection)
        else {
            close(connection)
            return
        }
        Task {
            ControlSocket.write(await answer(request), to: connection)
            close(connection)
        }
    }

    func stop() {
        unlink(ControlSocket.path)
        source.cancel()
    }
}
