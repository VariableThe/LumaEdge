import AppKit
import XCTest
import DisplayManager
import LumaEdgeCore
import OverlayManager
@testable import LumaEdgeApp
@testable import MenuBar

final class HostedNativeAcceptanceTests: XCTestCase {
    @MainActor
    func testAccessoryLifecycleAndWindowServerBehaviorWithoutLiveMedia() async throws {
        guard ProcessInfo.processInfo.environment["LUMAEDGE_HOSTED_NATIVE_SMOKE"] == "1" else {
            throw XCTSkip("Opt-in native acceptance test. Requires a macOS graphical session.")
        }

        let app = NSApplication.shared
        let priorDelegate = app.delegate
        let priorPolicy = app.activationPolicy()
        let engine = LightingEngine.shared
        let priorConfig = engine.monitorConfigs
        let priorEnabled = engine.isMasterEnabled
        let priorCamera = engine.isCameraActive
        let priorAmbientGate = engine.isAmbientLightGatingEnabled
        let priorControls = engine.isControlsUIVisible
        // The AppDelegate below omits the live lux and video/mic inputs.
        engine.isAmbientLightGatingEnabled = false
        engine.isMasterEnabled = true
        engine.setCameraActive(false)
        engine.isControlsUIVisible = false

        let delegate = AppDelegate(startsLiveServices: false)
        app.delegate = delegate
        defer {
            engine.monitorConfigs = priorConfig
            engine.isMasterEnabled = priorEnabled
            engine.setCameraActive(priorCamera)
            engine.isAmbientLightGatingEnabled = priorAmbientGate
            engine.isControlsUIVisible = priorControls
            app.delegate = priorDelegate
            _ = app.setActivationPolicy(priorPolicy)
        }

        app.finishLaunching()
        // The XCTest plug-in host does not deliver LaunchServices' normal
        // launch callback. Exercise the production delegate entry point here.
        delegate.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification, object: app)
        )
        XCTAssertTrue(delegate.didFinishStartup)
        XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(app))

        let displays = DisplayController.shared
        let screen = try XCTUnwrap(displays.screens.first, "The hosted runner needs a WindowServer display.")
        let screenID = displays.screenID(for: screen)
        let panels = OverlayWindowManager.shared.allWindows()
        XCTAssertEqual(panels.count, displays.screens.count)
        let overlay = try XCTUnwrap(panels.first(where: { $0.screenID == screenID }))
        let menu = MenuBarController.shared
        let button = try XCTUnwrap(menu.statusButton)
        XCTAssertNotNil(button.image)
        XCTAssertFalse(overlay.styleMask.contains(.titled))
        XCTAssertTrue(overlay.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(overlay.ignoresMouseEvents)
        XCTAssertFalse(overlay.isOpaque)
        XCTAssertEqual(overlay.frame, screen.frame)

        try await eventually("armed state, hidden panels and matching menu tooltip") {
            panels.allSatisfy { !$0.isVisible } && button.toolTip == "LumaEdge: Waiting for camera"
        }

        // Put a synthetic window directly under the edge overlay. Ask AppKit
        // which window would receive a click; no global input is generated.
        let target = NSWindow(
            contentRect: NSRect(x: screen.frame.minX + 4, y: screen.visibleFrame.midY - 60, width: 230, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        target.isReleasedWhenClosed = false
        target.title = "Synthetic LumaEdge hit target"
        target.backgroundColor = .windowBackgroundColor
        target.isOpaque = true
        target.level = NSWindow.Level(rawValue: overlay.level.rawValue - 1)
        target.orderFrontRegardless()
        defer { target.close() }

        let probe = NSPoint(x: target.frame.minX + 15, y: target.frame.midY)
        try await eventually("synthetic target is visible and receives hit-testing before activation") {
            target.isVisible && NSWindow.windowNumber(at: probe, belowWindowWithWindowNumber: 0) == target.windowNumber
        }

        engine.setCameraActive(true)
        try await eventually("synthetic activity shows all panels and updates the tooltip") {
            panels.allSatisfy(\.isVisible) && button.toolTip == "LumaEdge: Camera on, light active"
        }
        XCTAssertGreaterThan(overlay.level.rawValue, target.level.rawValue)
        XCTAssertEqual(NSWindow.windowNumber(at: probe, belowWindowWithWindowNumber: 0), target.windowNumber)
        XCTAssertFalse(overlay.isKeyWindow)

        // Exercise the status button action, not the dimming boolean directly.
        button.performClick(nil)
        defer {
            if menu.isPopoverVisible { button.performClick(nil) }
        }
        try await eventually("native menu popover dims the overlay") {
            menu.isPopoverVisible && engine.controlsUIOpacityMultiplier < 1 && overlay.isVisible
        }
        button.performClick(nil)
        try await eventually("closing controls restores the normal overlay multiplier") {
            !menu.isPopoverVisible && engine.controlsUIOpacityMultiplier == 1 && overlay.isVisible
        }

        engine.setCameraActive(false)
        try await eventually("ending synthetic activity hides the panels and returns to armed") {
            panels.allSatisfy { !$0.isVisible } && button.toolTip == "LumaEdge: Waiting for camera"
        }
        // A still-live camera must not defeat a manual Off.
        engine.setCameraActive(true)
        try await eventually("synthetic activity resumes before manual Off") { overlay.isVisible }
        engine.isMasterEnabled = false
        try await eventually("manual Off hides all panels and updates the tool tip even while synthetic activity is true") {
            panels.allSatisfy { !$0.isVisible } && button.toolTip == "LumaEdge: Off"
        }
        XCTAssertTrue(engine.isCameraActive)
        XCTAssertTrue(target.isVisible)
    }

    @MainActor
    private func eventually(_ description: String, until predicate: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        repeat {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        } while clock.now < deadline
        throw NSError(
            domain: "LumaEdgeHostedAcceptance", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for \(description)"]
        )
    }
}
