import XCTest
import Combine
import CoreGraphics
@testable import LumaEdgeCore
@testable import AnimationEngine
@testable import ApplicationProfiles

@MainActor
final class LumaEdgePhase2Tests: XCTestCase {
    func testCursorMonitorFarDistanceOpacity() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let mouseLocation = CGPoint(x: 960, y: 540) // Center of screen
        
        let segments = [
            EdgeSegment(edge: .top, isEnabled: true),
            EdgeSegment(edge: .bottom, isEnabled: true),
            EdgeSegment(edge: .left, isEnabled: true),
            EdgeSegment(edge: .right, isEnabled: true)
        ]
        
        let multiplier = CursorMonitor.calculateOpacityMultiplier(
            mouseLocation: mouseLocation,
            screenFrame: screenFrame,
            segments: segments,
            fadeDistance: 120.0,
            minOpacity: 0.18
        )
        
        XCTAssertEqual(multiplier, 1.0, accuracy: 0.001, "Cursor far from all borders should yield 1.0 multiplier")
    }
    
    func testCursorMonitorNearBorderOpacity() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let mouseLocation = CGPoint(x: 960, y: 1075) // 5px below top border
        
        let segments = [
            EdgeSegment(edge: .top, isEnabled: true)
        ]
        
        let multiplier = CursorMonitor.calculateOpacityMultiplier(
            mouseLocation: mouseLocation,
            screenFrame: screenFrame,
            segments: segments,
            fadeDistance: 120.0,
            minOpacity: 0.20
        )
        
        XCTAssertEqual(multiplier, 0.20, accuracy: 0.001, "Cursor near top border <= 24px should yield minOpacity")
    }
    
    func testCursorMonitorSmoothstepMidFade() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let mouseLocation = CGPoint(x: 960, y: 1008) // 72px below top border (halfway between 24 and 120)
        
        let segments = [
            EdgeSegment(edge: .top, isEnabled: true)
        ]
        
        let multiplier = CursorMonitor.calculateOpacityMultiplier(
            mouseLocation: mouseLocation,
            screenFrame: screenFrame,
            segments: segments,
            fadeDistance: 120.0,
            minOpacity: 0.20
        )
        
        XCTAssertGreaterThan(multiplier, 0.20)
        XCTAssertLessThan(multiplier, 1.0)
        XCTAssertEqual(multiplier, 0.60, accuracy: 0.05, "Halfway smoothstep should be approximately 0.60")
    }
    
    func testCursorMonitorIgnoresDisabledEdges() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        // Cursor near left border (10px from minX)
        let mouseLocation = CGPoint(x: 10, y: 540)
        
        // Left border disabled, only top enabled
        let segments = [
            EdgeSegment(edge: .top, isEnabled: true),
            EdgeSegment(edge: .left, isEnabled: false)
        ]
        
        let multiplier = CursorMonitor.calculateOpacityMultiplier(
            mouseLocation: mouseLocation,
            screenFrame: screenFrame,
            segments: segments,
            fadeDistance: 120.0,
            minOpacity: 0.18
        )
        
        XCTAssertEqual(multiplier, 1.0, accuracy: 0.001, "Cursor near disabled left border should not trigger opacity dimming")
    }
    
    func testCursorMonitorFadesAtRenderedSideSegmentInsteadOfItsMirror() {
        let frame = CGRect(x: -1600, y: -200, width: 1600, height: 1000)

        for edge in [ScreenEdge.left, .right] {
            let segment = EdgeSegment(edge: edge, startFraction: 0.1, endFraction: 0.3)
            let x = edge == .left ? frame.minX + 10 : frame.maxX - 10
            func opacity(at y: CGFloat) -> Double {
                CursorMonitor.calculateOpacityMultiplier(
                    mouseLocation: CGPoint(x: x, y: y),
                    screenFrame: frame,
                    segments: [segment],
                    fadeDistance: 120,
                    minOpacity: 0.2
                )
            }

            XCTAssertEqual(opacity(at: frame.maxY - 200), 0.2, accuracy: 0.001, "\(edge) near the top")
            XCTAssertEqual(opacity(at: frame.minY + 200), 1.0, accuracy: 0.001, "\(edge) near the bottom")
        }
    }

    func testCursorMonitorMeasuresDistancePastBothSideSegmentEnds() {
        let frame = CGRect(x: 100, y: 300, width: 1600, height: 1000)
        let segment = EdgeSegment(edge: .right, startFraction: 0.6, endFraction: 0.9)

        // The rendered segment spans y = 400...700 in AppKit coordinates.
        for y in [360, 740] {
            let distance = CursorMonitor.distanceToSegment(
                mouseLocation: CGPoint(x: frame.maxX - 30, y: CGFloat(y)),
                screenFrame: frame,
                segment: segment
            )
            XCTAssertEqual(distance, 50, accuracy: 0.001)
        }
    }

    func testAppProfilesDefaultAndApplication() {
        let manager = LightingProfilesManager()
        let engine = LightingEngine.shared
        
        XCTAssertGreaterThanOrEqual(manager.profiles.count, 4)
        guard let zoomProfile = manager.profiles.first(where: { $0.bundleID == "us.zoom.xos" }) else {
            XCTFail("Default Zoom profile not found")
            return
        }
        
        // Set initial preset to warm_lamp
        if let warm = GlowPreset.builtInPresets.first(where: { $0.id == "warm_lamp" }) {
            engine.applyPreset(warm)
        }
        
        // Apply Zoom profile
        manager.applyProfile(zoomProfile)
        XCTAssertEqual(engine.activePreset.id, "daylight", "Applying Zoom profile should switch preset to daylight")
        XCTAssertEqual(manager.activeTriggeredProfile?.id, zoomProfile.id)
        
        // Revert profile
        manager.revertProfile()
        XCTAssertEqual(engine.activePreset.id, "warm_lamp", "Reverting profile should restore previous warm_lamp preset")
        XCTAssertNil(manager.activeTriggeredProfile)
    }

    func testProfileChangesPreservePowerAndRestoreTheUserLayout() {
        let manager = LightingProfilesManager()
        let engine = LightingEngine.shared
        let original = engine.monitorConfigs
        let enabled = engine.isMasterEnabled
        let preset = engine.activePreset
        let automation = manager.isProfilesAutomationEnabled
        defer {
            manager.revertProfile()
            manager.isProfilesAutomationEnabled = automation
            engine.isMasterEnabled = enabled
            engine.applyPreset(preset)
            engine.monitorConfigs = original
        }
        let id = "profile-screen"
        let saved = MonitorConfig(id: id, segments: [EdgeSegment(edge: .left, brightness: 0.42)])
        engine.monitorConfigs[id] = saved
        engine.isMasterEnabled = false
        let ring = AppProfile(bundleID: "example.ring", appName: "Ring", presetID: "daylight")
        let edges = AppProfile(bundleID: "example.edges", appName: "Edges", presetID: "studio_white",
                               activatesVirtualRingMode: false)
        manager.applyProfile(ring)
        XCTAssertFalse(engine.isMasterEnabled)
        XCTAssertEqual(engine.monitorConfigs[id]?.isVirtualRingMode, true)
        manager.applyProfile(edges)
        XCTAssertEqual(engine.monitorConfigs[id]?.isVirtualRingMode, false)
        XCTAssertEqual(engine.monitorConfigs[id]?.segments.first?.edge, .left)
        manager.isProfilesAutomationEnabled = false
        XCTAssertNil(manager.activeTriggeredProfile)
        XCTAssertEqual(engine.monitorConfigs[id], saved)
        XCTAssertFalse(engine.isMasterEnabled)
    }
}
