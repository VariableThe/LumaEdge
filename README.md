# LumaEdge 💡✨

**The definitive open-source edge lighting and virtual ring light utility for macOS.**  
Designed from the ground up for Apple Silicon and macOS 14+ Sonoma / macOS 15 Sequoia, LumaEdge transforms the perimeter of your displays into a soft, diffused, professional studio light source during video calls.

---

## Why LumaEdge?

Unlike basic overlays or web-based/Electron/Qt utilities that consume heavy CPU resources or block display interactions, LumaEdge is built purely in **modern Swift 6**, **SwiftUI**, and **CoreAnimation/Metal**. It feels and operates like a first-party tool built directly into macOS:

- **Diffusion and bloom**: Shape a soft edge with separate diffuser and halo gradients. Choose a color temperature or custom color for each segment.
- **Click-through overlays**: The light doesn't intercept clicks. Opening the menu or settings dims it so the controls remain readable.
- **Global Border Width / Thickness Adjustment**: Easily adjust border thickness from `16px` up to `400px` via menu bar slider, `Settings -> Edges`, CLI (`lumaedge width 180`), or deep links (`lumaedge://width?px=180`).
- **Virtual ring mode**: Try a narrow light by the webcam, then switch back to the previous layout. Temporary call-control cutouts affect rendering, not your saved segments.
- **Camera gating**: Arm the light from the menu bar. It waits for camera activity and can pause in a bright room. Without a usable ambient reading, only the switch and camera gate apply. Automatic profiles never turn the switch back on for you.
- **Menu status**: The sun icon follows the menu bar's appearance. Its tooltip and the popover distinguish off, waiting for camera, paused for brightness and active.
- **Circadian & Battery Saver Automation**: Automatically shifts color temperature from crisp `5600K` daylight at noon down to a warm amber `2700K` glow at night (`TimeOfDayPlugin`), while automatically dimming on battery power (`AdaptiveBrightnessPlugin`) to conserve MacBook energy.
- **Automation CLI & Deep Links**: Fully scriptable via the `lumaedge` terminal command (`lumaedge preset sunset`) and deep links (`lumaedge://toggle`).

---

## Inspirations & Clean-Room Implementation

LumaEdge was inspired by and built to improve upon two pioneering open-source projects:
1. **[MacOSEdgeLight](https://github.com/chrisdoc/MacOSEdgeLight)** by @chrisdoc
2. **[GlowEdge](https://github.com/cataWalter/GlowEdge)** by @cataWalter

For a detailed breakdown of architectural comparison and credits, see [`INSPIRATIONS.md`](INSPIRATIONS.md).

---

## Installation & Quick Start

### Install with Homebrew

```bash
brew install --cask variablethe/tap/lumaedge
```

The [release ZIP](https://github.com/VariableThe/LumaEdge/releases/latest) supports
Apple silicon and Intel Macs running macOS 14 or later. It is ad-hoc signed,
not notarized by Apple. macOS may block the downloaded app on first launch.
This installs the menu bar app and the `lumaedge` command.

To build and verify the same universal archive locally, run
`bash Scripts/archive-release.sh` on a Mac with Xcode. The result is
`build/LumaEdge.zip`. CI uploads this ZIP for manual release; it does not publish it.

### Run locally with Swift Package Manager
1. Clone this repository:
   ```bash
   git clone https://github.com/VariableThe/LumaEdge.git
   cd LumaEdge
   ```
2. Launch the app from the current sources:
   ```bash
   swift run LumaEdgeApp
   ```

---

## Architecture & Module Overview

LumaEdge is organized into cleanly isolated Swift Package modules:

| Module | Responsibility |
| :--- | :--- |
| **`LumaEdgeCore`** | Core data models (`GlowPreset`, `EdgeSegment`), `LightingEngine` master state, exact Kelvin-to-RGB color science. |
| **`RenderingEngine`** | Draws segment colors, diffusion and bloom (`CanvasEdgeView`). |
| **`DisplayManager`** | Multi-monitor orchestration, display hot-plugging (`CGDisplayRegisterReconfigurationCallback`), notch & safe area calculations. |
| **`OverlayManager`** | Invisible border `NSWindow` management (`.canJoinAllSpaces`, `.ignoresMouseEvents`), space transitions. |
| **`MenuBar`** | AppKit status item and SwiftUI popover, quick toggle, Brightness / Width (`Thickness`) sliders, instant preset picker. |
| **`Settings`** | Comprehensive preferences UI across General, Edges & Ring Light, Profiles & Automation, Smart Workspace, and Plugins. |
| **`ApplicationProfiles`** | App focus monitoring (`NSWorkspace.didActivateApplicationNotification`), automatic profile switching (e.g., *Zoom -> Daylight*). |
| **`CameraDetection`** | Checks AVFoundation camera use and the CoreMediaIO device-running flag. This detects active devices, not the identity of a caller. |
| **`WindowManager`** | Optional `SmartWorkspaceManager` window insetting (`CGWindowListCopyWindowInfo`, `AXUIElement`). |
| **`AccessibilityManager`** | `RegionCarver` & `AXUIInspector` multi-layer avoidance strategy. Carves edge intervals around window scrollbars/toolbars. |
| **`PluginAPI`** | Automation plugin registry (`TimeOfDayPlugin`, `AdaptiveBrightnessPlugin`), local `DistributedNotificationCenter` IPC. |
| **`LumaEdgeCLI`** | Command-line utility (`lumaedge toggle | on | off | preset <id> | brightness <val> | width <px> | kelvin <val>`). |

For full system diagrams and technical specifications, see [`ARCHITECTURE.md`](ARCHITECTURE.md).

---

## Command Line & Deep Link Reference

### `lumaedge` CLI
```bash
lumaedge toggle                  # Toggles master light on/off
lumaedge on                      # Turns edge light master switch ON
lumaedge off                     # Turns edge light master switch OFF
lumaedge preset daylight         # Applies a built-in or custom preset (`studio_white`, `daylight`, `sunset`, `ring_light`)
lumaedge brightness 0.8          # Sets overall brightness (0.0 to 1.0)
lumaedge width 180               # Sets border thickness in pixels (16 to 400)
lumaedge kelvin 3200             # Sets color temperature in Kelvin (2000K to 10000K)
lumaedge status                  # Lists available presets
```

### Deep Links (`lumaedge://`)
Use `lumaedge://` URLs inside Apple Shortcuts, Raycast, Alfred, or browser automations:
- `lumaedge://toggle`
- `lumaedge://on`
- `lumaedge://off`
- `lumaedge://preset?id=studio_white`
- `lumaedge://brightness?value=0.75`
- `lumaedge://width?px=180`
- `lumaedge://kelvin?value=4200`

---

## Testing & Verification

The tests cover camera and ambient gates, rendered menu-bar icon contrast, layout restoration and clipped edge geometry.

To run the full unit test suite:
```bash
swift test --parallel
```

On a Mac with a logged-in graphical session, run the same native acceptance check
used by hosted CI:

```bash
LUMAEDGE_HOSTED_NATIVE_SMOKE=1 swift test --filter HostedNativeAcceptanceTests
```

The check calls the production AppKit delegate's launch callback from XCTest
and creates local windows. It feeds
synthetic camera activity to the lighting engine, verifies panel visibility
and the menu status, confirms AppKit hit-testing still reaches the window
underneath the overlay, and exercises menu popover dimming. It does not start
the camera/microphone detector, ambient sensor polling, external integrations,
or a video call. The XCTest host's activation policy is not the app bundle's
policy; this is not a test of the downloaded app's first launch or physical
display brightness.

Before release, test a Mac with its camera idle, then start and end a video call. Check activation, a bright-room pause with ambient gating enabled if a sensor is available, return to idle, and an explicit Off state during a profile change. Verify the menu icon against light and dark menu bars. These live checks are separate from unit tests.

---

## Contributing & License

We welcome contributions! Please review [`CONTRIBUTING.md`](CONTRIBUTING.md) for coding standards and PR workflows.

Licensed under the [MIT License](LICENSE).
