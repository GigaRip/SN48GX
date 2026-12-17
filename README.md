# SN-48GX

A macOS emulator of the Hewlett-Packard HP 48GX graphing calculator, written in SwiftUI.

![The SN-48GX showing the MTH menu with three numbers on the stack](Screenshots/front.png)

It emulates the calculator's Saturn processor and the hardware around it, and runs HP's own ROM. The ROM is HP's copyright and is not included. SN-48GX is not a product of, or affiliated with, Hewlett-Packard.

## Using it

The first launch asks for an HP 48GX ROM: a 512K image, or a zip archive of one. Versions K, L, M, P and R all work. A copy is kept in `~/Library/Application Support/SN-48GX` with the calculator's memory, which is saved every 30 seconds and on quitting.

Right-click the case to choose another ROM, reset the calculator, turn on the key click, or quit. Changing to a different ROM version starts with empty memory.

| Mac key | Calculator key |
|---|---|
| `0`–`9`, `.`, `+` `-` `*` `/`, `'`, Space, arrows | the same |
| Return | ENTER |
| Delete | ⬅ |
| Forward Delete | DEL |
| Escape | ON |

## Building

```bash
xcodebuild -project SN48GX.xcodeproj -scheme SN48GX -derivedDataPath build build
```

```bash
xcodebuild -project SN48GX.xcodeproj -scheme SN48GX -derivedDataPath build test
```

The tests that run a ROM are skipped unless the archives `gxrom-k.zip` to `gxrom-r.zip` are in `../sn-48gx-documentation`.

## Not emulated or tested

- The beeper, the serial port, infrared and plug-in cards.
- Exact instruction timings. The speed is close to the original's, but not measured against one.
- Combinations with ON, such as ON and C together, have not been tested.

## Project layout

| Path | Contents |
|---|---|
| `SN48GX/Saturn.swift` | The processor |
| `SN48GX/Hardware.swift` | Memory, timers, keyboard and display registers |
| `SN48GX/ROM.swift`, `Storage.swift` | Reading a ROM, and what is kept between launches |
| `SN48GX/CalculatorModel.swift` | Runs the machine in real time and joins it to the face |
| `SN48GXTests/` | Processor tests, and whole-machine tests that run the ROMs |
| `SN48GX/KeyLayout.swift` | The keys, their legends and every position, measured on a photograph |
| `SN48GX/FaceplateView.swift` | The case, panel, display surround, nameplate and printed legends |
| `SN48GX/KeyView.swift` | Key caps and how they move |
| `SN48GX/LegendArt.swift` | Lettering and symbols as outlines |
| `SN48GX/LCDView.swift`, `Bitmap.swift` | The display, its pixels and the sample screen |
| `SN48GX/Grain.swift`, `Palette.swift` | The case texture and the colours |
| `SN48GX/CalculatorView.swift` | Puts the front together; menu, dragging and Mac keyboard |
| `Tools/make-screenshots.swift` | Regenerates the screenshot |
