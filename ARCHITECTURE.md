# LumaEdge Technical Architecture

LumaEdge is engineered as a modular, highly performant macOS utility. It leverages native Apple frameworks (`AppKit`, `SwiftUI`, `CoreAnimation`, `CoreMediaIO`, and `Accessibility`) to achieve professional studio lighting simulation on any macOS 14+ system.

---

## High-Level System Architecture

```mermaid
graph TD
    subgraph UI & Control
        MB[MenuBar Controller & View]
        SW[Settings Window & Tabs]
        CLI[LumaEdgeCLI Terminal Utility]
        DL[Deep Link / URL Scheme Handler]
    end

    subgraph Core & Orchestration
        LE[LightingEngine Master State]
        DM[DisplayManager Multi-Monitor]
        PR[PluginRegistry & Automation]
    end

    subgraph Engine Layers
        RE[RenderingEngine CoreAnimation/Metal]
        OM[OverlayManager NSWindow Host]
        CD[CameraDetection & CoreMediaIO]
        AM[Accessibility & RegionCarver]
        WM[SmartWorkspace Manager]
    end

    MB --> LE
    SW --> LE
    CLI -->|Local IPC| PR
    DL -->|AppIntents / URL| LE
    PR --> LE

    LE --> DM
    LE --> RE
    DM --> OM
    CD -->|Camera Status| LE
    AM -->|Interval Avoidance| RE
    WM -->|Safe Area Insetting| OM
    RE -->|SDF CALayer Tree| OM
```

---

## Module Breakdown

### 1. `LumaEdgeCore`
- **Responsibilities**: Houses canonical domain entities (`EdgeSegment`, `GlowPreset`, `VirtualRingPosition`) and `LightingEngine.shared`.
- **Color Science (`KelvinToRGB`)**: Maps Planckian blackbody color temperatures from `2700K` (warm tungsten) to `6500K` (cool daylight) into calibrated sRGB / P3 values, balancing red and blue channels while maintaining true luminance parity.

### 2. `RenderingEngine`
- **Layer Architecture**: Avoids heavy SwiftUI view hierarchies inside high-refresh render loops. Instead, `OverlayHostView` hosts a zero-copy `CALayer` tree:
  - `GlowHostLayer`: Root host managing HDR headroom (`wantsExtendedDynamicRangeContent = true`).
  - `BorderGlowLayer`: Dedicated sublayers for each active screen edge (`.top`, `.bottom`, `.left`, `.right`).
- **Optical Diffusion & Bloom Engine (`CanvasEdgeView` & `SoftSegmentGlow`)**:
  - Employs 4 directional linear falloff gradients (`Bezel Rim`, `Inner Core Highlight Band`, `Studio Diffuser Body Light`, and `Diffuse Ambient Halo`).
  - Uses `smoothstep` end feathering (`3.5%` boundary span) and precise bezel edge anchoring (`0.12x` core scale) to simulate frosted optical glass.

### 3. `DisplayManager` & `OverlayManager`
- **Multi-Monitor Hot-Plugging**: Listens to `CGDisplayRegisterReconfigurationCallback` for display additions, removals, and resolution changes.
- **Window Attributes**: Creates one border overlay `NSWindow` per display with:
  - `.styleMask = [.borderless, .nonactivatingPanel]`
  - `.level = .statusBar + 1` (above normal applications, below system alerts).
  - `.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]`
  - `ignoresMouseEvents = true` (`100% click-through`).

### 4. `CameraDetection`
- **Active Video-Stream Gating**:
  Uses `AVCaptureDevice.isInUseByAnotherApplication` first, then CoreMediaIO's documented `kCMIODevicePropertyDeviceIsRunningSomewhere` flag for capture paths that do not expose a per-app state. The switch, camera state and optional ambient reading determine one illumination state for the overlay, tooltip and popover. The menu item draws its non-template symbol in black or white based on the status button's effective appearance.

### 5. `AccessibilityManager` & `RegionCarver`
- **Layered Avoidance**:
  - `AXUIInspector`: Queries `AXUIElement` hierarchy for active scrollbars, system menu bars, and full-screen media players.
  - `RegionCarver`: Given an initial `EdgeSegment` interval (`[startFraction, endFraction]`), subtracts overlapping UI cutout bounds (`CutoutInterval`) and emits temporary edge segments for rendering and cursor fading. Saved display layouts never contain those cutouts.

### 6. `PluginAPI` & Local IPC
- **Local IPC without Network Overhead**: Communicates over `DistributedNotificationCenter.default()` using custom payload keys (`LumaEdgeIPCCommand`). Zero TCP/UDP ports or loopback sockets are opened, keeping LumaEdge 100% sandboxed and firewall-friendly.
- **Built-in Plugins**:
  - `TimeOfDayPlugin`: Shifts color temperature smoothly across the day.
  - `AdaptiveBrightnessPlugin`: Dims edge lighting when MacBook switches from AC power to battery.

---

## Concurrency & Performance Guarantees
- Compiled under **Swift 6 Concurrency** mode.
- State mutation is serialized via `@MainActor` on UI controllers and isolated `Sendable` structs passed across module boundaries.
- Render pass CPU budget: `< 1%` CPU utilization during active video calls at `60FPS / 120FPS ProMotion`.
