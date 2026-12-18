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

    static var executable: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    /// Why AI apps can't be told where the app is, if they can't. An app opened where it was
    /// downloaded runs from a temporary copy that macOS makes (App Translocation), and one on a
    /// disk image is gone once the image is ejected.
    static var placementProblem: String? {
        let app = Bundle.main.bundleURL
        if app.path.contains("/AppTranslocation/") {
            return "macOS is running it from a temporary copy, as it was opened where it was downloaded. Move it to Applications, open it from there, and connect again."
        }
        if app.path.hasPrefix("/Volumes/"), (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true {
            return "It is running from its disk image. Drag it to Applications, open it from there, and connect again."
        }
        return nil
    }

    static var command: String {
        "claude mcp add --scope user sn48gx -- '\(executable.replacingOccurrences(of: "'", with: "'\\''"))' --mcp"
    }

    static var settings: String {
        let settings = ["mcpServers": ["sn48gx": ["command": executable, "args": ["--mcp"]] as [String: Any]]]
        let data = try? JSONSerialization.data(
            withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// For `~/.codex/config.toml`, which ChatGPT's desktop app shares with Codex.
    static var codexSettings: String {
        let path = executable.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "[mcp_servers.sn48gx]\ncommand = \"\(path)\"\nargs = [\"--mcp\"]\n"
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
                    "capabilities": ["tools": [:] as [String: Any], "prompts": [:] as [String: Any]],
                    "serverInfo": [
                        "name": "sn48gx", "title": "SN-48GX",
                        "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
                    ],
                    "instructions": instructions,
                ] as [String: Any],
            ])
        case "ping": return encoded(["id": id, "result": [:] as [String: Any]])
        case "tools/list": return encoded(["id": id, "result": ["tools": tools]])
        case "prompts/list":
            return encoded(["id": id, "result": ["prompts": prompts.map { $0.filter { $0.key != "text" } }]])
        case "prompts/get":
            guard let prompt = prompts.first(where: { $0["name"] as? String == parameters["name"] as? String }),
                  var text = prompt["text"] as? String
            else { return encoded(["id": id, "error": ["code": -32602, "message": "There is no such prompt."]]) }
            let given = parameters["arguments"] as? [String: Any] ?? [:]
            for argument in prompt["arguments"] as? [[String: Any]] ?? [] {
                guard let name = argument["name"] as? String else { continue }
                let value = (given[name] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                text = text.replacingOccurrences(of: "{\(name)}", with: value.isEmpty ? argument["otherwise"] as? String ?? "" : value)
            }
            let message: [String: Any] = ["role": "user", "content": ["type": "text", "text": text]]
            return encoded(["id": id, "result": ["description": prompt["description"] ?? "", "messages": [message]] as [String: Any]])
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
        one, so plots can take a minute: say so before starting something slow. Use run for commands and programs, \
        and press_keys to use menus, forms and plots.

        Many users are exploring a calculator they don't know well. When they want to learn how something is done, \
        rather than only have the answer, show it on the keys with press_keys and slow set, a step at a time, and \
        say what each step does and what to look for on the display. Say which keys you pressed as they are printed \
        on the calculator, where the left shift is purple and the right shift is green. list_variables and \
        read_variable look at what is stored without changing anything. After an error, say what it means.

        The user works the calculator too, and often asks for help part way through something. read_stack, \
        read_modes and read_screen show where they are, without disturbing it. run won't abandon what they are in \
        the middle of. They can take over at any moment by pressing a key, which stops you. If something you did \
        was a mistake, undo puts the calculator back as it was before it.
        """

    /// Conversations that an AI app can offer to start. The text is what the user is taken to have said.
    static let prompts: [[String: Any]] = [
        [
            "name": "tour", "title": "Give me a tour",
            "description": "A short guided tour of the calculator, shown on its own keys.",
            "text": """
                Give me a short tour of my HP 48GX, on the calculator itself. First look at the stack and at what I have \
                stored, without changing them. Then show me, pressing the keys slowly and one idea at a time: how the \
                stack and RPN work, a calculation with units, a little algebra or calculus, and a plot. Tell me what \
                each step does, and after each idea ask whether to go on or to look closer. Put right anything you change.
                """,
        ],
        [
            "name": "learn_rpn", "title": "Teach me RPN",
            "description": "A hands-on lesson in entering calculations the HP way.",
            "text": """
                Teach me RPN on my HP 48GX. Start with why there is no equals key, then work through a few sums of \
                growing difficulty, pressing the keys slowly so that I can watch the stack. After each, give me one to \
                try myself, and read the stack to see how I did.
                """,
        ],
        [
            "name": "whats_stored", "title": "What's on my calculator?",
            "description": "A look through the stack and everything stored, changing nothing.",
            "text": """
                Look through my HP 48GX without changing anything: the stack, and what is stored in HOME and the \
                directories inside it. Tell me what is there, what each thing seems to be for, and how much memory is free.
                """,
        ],
        [
            "name": "plot", "title": "Plot something",
            "description": "Plots a function and explains how to explore it.",
            "arguments": [["name": "function", "description": "What to plot, such as SIN(X)/X. Left out, one is chosen.", "required": false]],
            "text": """
                Plot {function} on my HP 48GX with a sensible scale, and look at the display to check that it came \
                out well. Then tell me how to trace it and find its roots and areas myself from the plot's menu.
                """,
        ],
        [
            "name": "write_program", "title": "Write a program",
            "description": "Writes, stores and tests an RPL program, and explains it.",
            "arguments": [["name": "task", "description": "What the program should do.", "required": true]],
            "text": """
                Write an RPL program on my HP 48GX to do this: {task}. Store it under a short name that I'm not already \
                using, test it, and then explain it to me a line at a time and tell me how to run it from the VAR menu.
                """,
        ],
    ].map { prompt in
        var prompt = prompt
        if prompt["name"] as? String == "plot", var arguments = prompt["arguments"] as? [[String: Any]] {
            arguments[0]["otherwise"] = "an interesting function of your choosing"
            prompt["arguments"] = arguments
        }
        return prompt
    }

    private static let wait: [String: Any] = [
        "type": "number", "minimum": 0.5, "maximum": AIControl.longestWait,
        "description": "The most seconds to wait for the calculator to finish. If it takes longer it carries on, and can be looked at later.",
    ]

    private static let directory: [String: Any] = [
        "type": "string",
        "description": "The names on the way to a directory from HOME, as in HOME WORK. Left out, it is the one the calculator is in.",
    ]

    static let tools: [[String: Any]] = [
        [
            "name": "run", "title": "Run RPL",
            "description": """
                Types RPL on the calculator, runs it, and gives back the whole stack, as read_stack does, with any error \
                or other message. If the user is in the middle of something that this would abandon, such as typing, a \
                form or a plot, it runs nothing and says so with a picture of the display, unless force is set. Commands are in capitals, \
                separated by spaces, as in: 2 3 + or 'X^2' 'X' ∂ or « → N « N 2 * » » 'TWICE' STO. A program between « » is \
                put on the stack, and EVAL or its name runs it. The signs can also be written << >> -> <= >= != or the way \
                HP spells them, as \\<< \\>> \\-> \\GS \\.S \\.d \\pi \\v/. The angle mode, number format and base are the \
                user's, as read_modes shows, so set them if they matter, and put them back. There are no comments.
                """,
            "inputSchema": [
                "type": "object", "required": ["text"],
                "properties": [
                    "text": ["type": "string", "description": "The commands, up to 4000 characters."],
                    "force": [
                        "type": "boolean",
                        "description": "Presses ON to abandon whatever the user is in the middle of, and runs anyway. Only when they agree.",
                    ] as [String: Any],
                    "wait": wait,
                ],
            ] as [String: Any],
        ],
        [
            "name": "read_stack", "title": "Read the stack",
            "description": """
                Gives what is on the stack as text, level 1 first, in full and without the rounding of the display. Up to \
                \(StackContents.mostLevels) levels are given. A binary integer in another base is given in decimal too, \
                as in # BEEFh = # 48879d. The calculator isn't disturbed.
                """,
            "inputSchema": ["type": "object", "properties": [:] as [String: Any]] as [String: Any],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "read_modes", "title": "Read the modes",
            "description": """
                Gives the modes that change what commands do and how numbers look: the angle mode, the coordinates, the \
                base and word size of binary integers, the number format and fraction mark, symbolic or numeric \
                results, the user keyboard, whether last arguments are kept, and the directory. Also which annunciators \
                are lit, and whether the user is in the middle of something. The calculator isn't disturbed.
                """,
            "inputSchema": ["type": "object", "properties": [:] as [String: Any]] as [String: Any],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "list_variables", "title": "List what is stored",
            "description": """
                Lists the variables in a directory with what kind of object each is, and gives the free memory. Without \
                a directory it lists the one the calculator is in. The calculator isn't disturbed, and stays in the \
                directory it was in.
                """,
            "inputSchema": ["type": "object", "properties": ["directory": directory]] as [String: Any],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "read_variable", "title": "Read a variable",
            "description": """
                Gives what is stored in a variable as text, in full, such as the listing of a program. The calculator \
                isn't disturbed. A directory is given with everything in it.
                """,
            "inputSchema": [
                "type": "object", "required": ["name"],
                "properties": ["name": ["type": "string", "description": "The variable's name, as in PPAR."], "directory": directory],
            ] as [String: Any],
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
                Presses keys one after another, slowly enough to be followed, and gives back a picture of the display, \
                what is on the stack, and any error. If the user presses a key meanwhile, you stop and the calculator is theirs. A \
                shift is a key of its own, pressed before the one it changes: RSHIFT 8 opens PLOT. A to F are the six \
                white keys under the display, which choose from the menu there. ALPHA before a key types its letter. Set \
                slow to teach: each key is then held long enough to be seen, about a second apiece. The keys, with their legends: \(KeyNames.guide).
                """,
            "inputSchema": [
                "type": "object", "required": ["keys"],
                "properties": [
                    "keys": [
                        "type": "array", "minItems": 1, "maxItems": 100, "items": ["type": "string"],
                        "description": "The names of the keys, as in [\"2\", \"ENTER\", \"SQRT\"].",
                    ] as [String: Any],
                    "slow": [
                        "type": "boolean",
                        "description": "Presses at a pace for someone learning to watch. Up to \(AIControl.mostSlowKeys) keys at a time.",
                    ] as [String: Any],
                    "wait": wait,
                ],
            ] as [String: Any],
        ],
        [
            "name": "undo", "title": "Undo your last change",
            "description": """
                Puts the calculator back exactly as it was before your last run, press_keys or reset: the stack, what is \
                stored, the modes and the display. Each call goes one further back, up to \(AIControl.mostUndoable). If the \
                user has pressed keys since, it does nothing, as they would lose what they did. They can undo it \
                themselves from the calculator's AI Control menu.
                """,
            "inputSchema": ["type": "object", "properties": [:] as [String: Any]] as [String: Any],
            "annotations": ["destructiveHint": true],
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
