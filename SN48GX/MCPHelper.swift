// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import Foundation

/// The helper that an AI app starts, which speaks the Model Context Protocol: one JSON message
/// to a line, in on standard input and out on standard output. It answers for itself what the
/// tools are, and asks the calculator on the screen to carry them out.
enum MCPHelper {
    /// The newest version of the protocol this follows, and the older ones it makes no difference to.
    private static let versions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    private static var executable: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    static var command: String {
        "claude mcp add --scope user sn48gx -- '\(executable.replacingOccurrences(of: "'", with: "'\\''"))' --mcp"
    }

    static var settings: String {
        let settings = ["mcpServers": ["sn48gx": ["command": executable, "args": ["--mcp"]] as [String: Any]]]
        let data = try? JSONSerialization.data(
            withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func run() {
        let session = UUID().uuidString
        while let line = readLine() {
            guard !line.allSatisfy(\.isWhitespace), let answer = answer(to: Data(line.utf8), session: session, ask: ControlSocket.ask)
            else { continue }
            FileHandle.standardOutput.write(answer + [10])
        }
    }

    // MARK: - Messages

    /// The answer to a message, or nothing if it doesn't want one.
    static func answer(to message: Data, session: String, ask: (Data) -> Data?) -> Data? {
        guard let json = try? JSONSerialization.jsonObject(with: message) else {
            return encoded(["id": NSNull(), "error": ["code": -32700, "message": "That isn't JSON."]])
        }
        guard let message = json as? [String: Any], let method = message["method"] as? String else {
            return encoded(["id": NSNull(), "error": ["code": -32600, "message": "That isn't a request."]])
        }
        // Without an ID it is a notification.
        guard let id = message["id"] else { return nil }
        let parameters = message["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let asked = parameters["protocolVersion"] as? String ?? ""
            return encoded([
                "id": id,
                "result": [
                    "protocolVersion": versions.contains(asked) ? asked : versions[0],
                    "capabilities": ["tools": [:] as [String: Any]],
                    "serverInfo": [
                        "name": "sn48gx", "title": "SN-48GX",
                        "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
                    ],
                    "instructions": instructions,
                ] as [String: Any],
            ])
        case "ping": return encoded(["id": id, "result": [:] as [String: Any]])
        case "tools/list": return encoded(["id": id, "result": ["tools": tools]])
        case "tools/call":
            guard let name = parameters["name"] as? String, tools.contains(where: { $0["name"] as? String == name }) else {
                return encoded(["id": id, "error": ["code": -32602, "message": "There is no such tool."]])
            }
            return encoded(["id": id, "result": call(name, parameters["arguments"] ?? [:], session: session, ask: ask)])
        default: return encoded(["id": id, "error": ["code": -32601, "message": "There is no method called \(method)."]])
        }
    }

    private static func call(_ tool: String, _ arguments: Any, session: String, ask: (Data) -> Data?) -> [String: Any] {
        let answer: AIControl.Answer
        let request = ["session": session, "tool": tool, "arguments": arguments]
        if let request = try? JSONSerialization.data(withJSONObject: request), request.count < ControlSocket.longestLine {
            answer = ask(request).flatMap { try? JSONDecoder().decode(AIControl.Answer.self, from: $0) }
                ?? AIControl.Answer(text: unreachable, isError: true)
        } else {
            answer = AIControl.Answer(text: "That is too long.", isError: true)
        }
        var content: [[String: Any]] = [["type": "text", "text": answer.text]]
        if let picture = answer.picture {
            content.append(["type": "image", "data": picture.base64EncodedString(), "mimeType": "image/png"])
        }
        return ["content": content, "isError": answer.isError]
    }

    private static func encoded(_ message: [String: Any]) -> Data? {
        // Written without line breaks, as each message has to be on one line.
        try? JSONSerialization.data(
            withJSONObject: message.merging(["jsonrpc": "2.0"]) { $1 }, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: - What it says

    private static let unreachable = """
        SN-48GX can't be reached. Ask the user to open SN-48GX, right-click the calculator, and turn on \
        AI Control > Allow an AI to Use the Calculator. Then try again.
        """

    private static let instructions = """
        SN-48GX is an HP 48GX graphing calculator on the user's screen, running HP's own ROM. It is the user's own \
        calculator, with whatever they have stored on it, so don't purge or overwrite variables that you didn't make \
        unless asked to. They can see what you do. It uses RPN and the RPL language, and runs at the speed of the real \
        one, so plots can take a minute. Use run for commands and programs, and press_keys to show how something is \
        done by hand or to use menus, forms and plots.
        """

    private static let wait: [String: Any] = [
        "type": "number", "minimum": 0.5, "maximum": AIControl.longestWait,
        "description": "The most seconds to wait for the calculator to finish. If it takes longer it carries on, and can be looked at later.",
    ]

    static let tools: [[String: Any]] = [
        [
            "name": "run", "title": "Run RPL",
            "description": """
                Types RPL on the calculator, runs it, and gives back the whole stack, as read_stack does, with any error \
                or other message. First it presses ON, which abandons anything half typed. Commands are in capitals, \
                separated by spaces, as in: 2 3 + or 'X^2' 'X' ∂ or « → N « N 2 * » » 'TWICE' STO. A program between « » is \
                put on the stack, and EVAL or its name runs it. The signs can also be written << >> -> <= >= != or the way \
                HP spells them, as \\<< \\>> \\-> \\GS \\.S \\.d \\pi \\v/. The angle mode, number format and base are the \
                user's, so set them if they matter, and put them back. There are no comments.
                """,
            "inputSchema": [
                "type": "object", "required": ["text"],
                "properties": ["text": ["type": "string", "description": "The commands, up to 4000 characters."], "wait": wait],
            ] as [String: Any],
        ],
        [
            "name": "read_stack", "title": "Read the stack",
            "description": """
                Gives what is on the stack as text, level 1 first, in full and without the rounding of the display. Up to \
                \(StackContents.mostLevels) levels are given. The calculator isn't disturbed.
                """,
            "inputSchema": ["type": "object", "properties": [:] as [String: Any]] as [String: Any],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "read_screen", "title": "See the display",
            "description": "Gives a picture of the display as it is now, for plots, menus, forms and the EquationWriter.",
            "inputSchema": ["type": "object", "properties": [:] as [String: Any]] as [String: Any],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "press_keys", "title": "Press keys",
            "description": """
                Presses keys one after another, slowly enough to be followed, and gives back a picture of the display. A \
                shift is a key of its own, pressed before the one it changes: RSHIFT 8 opens PLOT. A to F are the six \
                white keys under the display, which choose from the menu there. ALPHA before a key types its letter. The \
                keys, with their legends: \(KeyNames.guide).
                """,
            "inputSchema": [
                "type": "object", "required": ["keys"],
                "properties": [
                    "keys": [
                        "type": "array", "minItems": 1, "maxItems": 100, "items": ["type": "string"],
                        "description": "The names of the keys, as in [\"2\", \"ENTER\", \"SQRT\"].",
                    ] as [String: Any],
                    "wait": wait,
                ],
            ] as [String: Any],
        ],
        [
            "name": "reset", "title": "Stop and clear the stack",
            "description": """
                Holds ON and presses C, which stops a program that won't otherwise stop, and clears the stack. What is \
                stored in variables is kept. Pressing ON is enough to stop most things.
                """,
            "inputSchema": ["type": "object", "properties": [:] as [String: Any]] as [String: Any],
            "annotations": ["destructiveHint": true],
        ],
    ]
}
