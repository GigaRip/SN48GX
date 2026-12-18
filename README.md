# SN-48GX

A macOS emulator of the Hewlett-Packard HP 48GX graphing calculator, written in SwiftUI.

![The SN-48GX showing the MTH menu with three numbers on the stack](Screenshots/front.png)

It emulates the calculator's Saturn processor and the hardware around it, and runs HP's own ROM, which is built in. SN-48GX is not a product of, or affiliated with, Hewlett-Packard.

## Using it

The calculator's memory is saved every 30 seconds and on quitting, in `~/Library/Application Support/SN-48GX`.

Click "128K RAM" under the emblem to double the memory, as a 128K memory card merged with it did on the real one. What is stored and the stack are kept. Going back to 128K works if everything fits.

The same menu puts a 4 MB card in port 2. Like the real one it doesn't add to the main memory, but holds ports 2 to 32, each of 128K: `:2:NAME STO` stores there and `:2:NAME RCL` brings it back. Port 33 gives "Invalid Card Data", which is a fault in HP's ROM. The card keeps what is on it while it is out.

Right-click the case to choose another ROM, change the memory, reset the calculator, turn on the key click, or quit.

SN-48GX checks for updates by itself, and Check for Updates in the SN-48GX menu checks at once.

The built-in ROM is version R. To match a calculator with a different one, choose a 512K image of it, or a zip archive of one. Versions K, L, M and P also work. Changing to a different version starts with empty memory.

| Mac key | Calculator key |
|---|---|
| `0`–`9`, `.`, `+` `-` `*` `/`, `'`, Space, arrows | the same |
| Return | ENTER |
| Delete | ⬅ |
| Forward Delete | DEL |
| Escape | ON |

For the commands that need ON held down, hold Escape and click the other key:

| Keys | What it does |
|---|---|
| ON and C | Stops whatever is running and clears the stack |
| ON and D | HP's menu of hardware tests |
| ON and E | HP's self-test, over and over, showing `OK-48` after each pass |

ON and C ends either of the tests.

## Letting an AI use it

An AI app that speaks the Model Context Protocol can explore and work the calculator on your screen while you talk to it. Right-click the case and choose AI Control.

- **Claude's desktop app:** choose Connect to Claude, and confirm in Claude when it asks to install SN-48GX.
- **Claude Code, ChatGPT's desktop app, Codex and others:** Other AI Apps copies the command or settings each one needs. Copy them again if you move the app.

Then ask for what you want: "give me a tour of my 48GX", "what's stored on it?", "show me how to solve an equation", "plot a polar rose".

| Tool | What it does |
|---|---|
| `run` | Types RPL, runs it, and returns the stack and any message. It won't abandon what you are in the middle of |
| `read_stack` | Returns the stack in full, up to 20 levels, with binary integers in decimal too |
| `read_modes` | Returns the angle mode, base and word size, number format and other modes, and whether you are in the middle of something |
| `list_variables` | Lists what is stored in a directory, with the free memory |
| `read_variable` | Returns what is stored in a variable, such as a program's listing |
| `read_screen` | Returns a picture of the display |
| `press_keys` | Presses keys and returns a picture of the display, slowly if it is showing you how |
| `undo` | Puts back what the AI last changed, unless you have pressed keys since |
| `reset` | Holds ON and presses C, which clears the stack |

The ones that read work on a copy, so they leave the calculator exactly as it was. There are also ready-made ways to start, which AI apps that show prompts will offer: a tour, a lesson in RPN, a look at what is stored, a plot, and writing a program.

The AI works your own calculator alongside you: you can do part of something and ask it for help with the rest. If you are typing, or in a form or a plot, it leaves that alone unless you tell it to go ahead. Undo the AI's Last Change, in the same menu, puts the whole calculator back as it was before the AI's last step, which undoes anything you did since as well. It goes back up to 20 steps.

It can change or delete what is stored. The first time each AI session changes anything, a copy of the memory is kept, and Go Back to Before an AI's Changes in the same menu puts one back. The last ten are kept.

Whatever the AI reads from the calculator, such as the stack and what is stored, goes to the AI app you are using and its provider, and nowhere else.

It is off until you turn it on, or choose Connect to Claude. The AI app starts the calculator's own program as a helper, and the two talk through a file in the calculator's folder that only you can open. Nothing listens on the network.

## Building

```bash
xcodebuild -project SN48GX.xcodeproj -scheme SN48GX -derivedDataPath build build
```

```bash
xcodebuild -project SN48GX.xcodeproj -scheme SN48GX -derivedDataPath build SWIFT_OPTIMIZATION_LEVEL=-O test
```

The tests of the other ROM versions are skipped unless the archives `gxrom-k.zip` to `gxrom-p.zip` are in `../sn-48gx-documentation`.

## Not emulated

- The beeper, the serial port, infrared, and cards other than those two memory cards.
- Exact instruction timings. The speed is close to the original's, but not measured against one.

## Project layout

| Path | Contents |
|---|---|
| `SN48GX/Saturn.swift` | The processor |
| `SN48GX/Hardware.swift` | Memory, timers, keyboard and display registers |
| `SN48GX/HP48GX-R.rom` | HP's ROM, version R |
| `SN48GX/MemoryExpansion.swift` | Fitting and removing the memory cards |
| `SN48GX/ROM.swift`, `Storage.swift` | Reading a ROM, and what is kept between launches |
| `SN48GX/CalculatorModel.swift` | Runs the machine in real time and joins it to the face |
| `SN48GXTests/` | Every processor instruction checked against a model, whole-machine tests that include HP's own self-test, a tour of the features, the memory cards, and rough treatment |
| `SN48GX/KeyLayout.swift` | The keys, their legends and every position, measured on a photograph |
| `SN48GX/FaceplateView.swift` | The case, panel, display surround, nameplate and printed legends |
| `SN48GX/KeyView.swift` | Key caps and how they move |
| `SN48GX/LegendArt.swift` | Lettering and symbols as outlines |
| `SN48GX/LCDView.swift`, `Bitmap.swift` | The display, its pixels and the sample screen |
| `SN48GX/Grain.swift`, `Palette.swift` | The case texture and the colours |
| `SN48GX/CalculatorView.swift` | Puts the front together; menu, dragging and Mac keyboard |
| `SN48GX/MCPHelper.swift`, `ControlSocket.swift`, `AIControl.swift` | What an AI talks to, its connection to the calculator, and the tools |
| `SN48GX/ClaudeConnection.swift` | The file that Claude's desktop app installs to find the calculator |
| `SN48GX/ScreenReader.swift`, `StackContents.swift`, `Typing.swift` | Reading the display and the stack as text, and typing text on the keys |
| `SN48GX/CheckForUpdatesView.swift`, `Info.plist` | Updates, through Sparkle |
| `release.sh` | Builds, signs, notarizes and publishes a release |
| `build-release.sh` | Builds a signed copy for testing on another Mac without publishing |
| `packaging/` | The disk image background, volume icon renderer and release-notes stylesheet |
| `ReleaseNotes/` | One file of release notes per version |
| `Tools/make-screenshots.swift` | Regenerates the screenshot |
| `Tools/make-icon.swift` | Regenerates the app icon |

## License

Licensed under either of:

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE) or
  <http://www.apache.org/licenses/LICENSE-2.0>)
- MIT license ([LICENSE-MIT](LICENSE-MIT) or
  <http://opensource.org/licenses/MIT>)

at your option.

These licenses do not cover `SN48GX/HP48GX-R.rom`, which is copyright Hewlett-Packard. [hpcalc.org](https://www.hpcalc.org/details/4368) reports that HP began allowing it to be downloaded in 2000.
