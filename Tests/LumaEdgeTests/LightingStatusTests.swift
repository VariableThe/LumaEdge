import AppKit
import XCTest
@testable import LumaEdgeCore
@testable import MenuBar

final class LightingStatusTests: XCTestCase {
    func testCameraAndAmbientStateShareOneDecision() {
        func state(_ enabled: Bool, _ active: Bool, _ ambient: Bool, _ lux: Double?) -> IlluminationState {
            IlluminationState(enabled: enabled, cameraActive: active, ambientGate: ambient, lux: lux, threshold: 120)
        }

        XCTAssertEqual(state(false, true, false, 20), .off)
        XCTAssertEqual(state(true, false, true, 140), .armed)
        XCTAssertEqual(state(true, true, true, 119), .active)
        XCTAssertEqual(state(true, true, true, 120), .pausedForBrightness)
        XCTAssertEqual(state(true, true, false, 800), .active)
        let missingSamples: [Double?] = [nil, -1, .nan, .infinity]
        for lux in missingSamples {
            XCTAssertEqual(state(true, true, true, lux), .active)
        }
        XCTAssertEqual(state(true, true, true, 800).menuCaption, "Paused: room too bright")
    }

    @MainActor
    func testMenuSymbolActuallyRendersWithContrast() throws {
        // Check the rendered symbol, not just the chosen foreground color.
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            for state in [IlluminationState.armed, .active] {
                let image = try XCTUnwrap(MenuBarController.statusImage(for: state, appearance: appearance))
                XCTAssertFalse(image.isTemplate)
                let data = try XCTUnwrap(image.tiffRepresentation)
                let pixels = try XCTUnwrap(NSBitmapImageRep(data: data))
                var solidPixels = 0
                for y in 0..<pixels.pixelsHigh {
                    for x in 0..<pixels.pixelsWide {
                        guard let color = pixels.colorAt(x: x, y: y)?.usingColorSpace(.deviceWhite),
                              color.alphaComponent > 0.7 else { continue }
                        solidPixels += 1
                        if name == .darkAqua {
                            XCTAssertGreaterThan(color.whiteComponent, 0.9)
                        } else {
                            XCTAssertLessThan(color.whiteComponent, 0.1)
                        }
                    }
                }
                XCTAssertGreaterThan(solidPixels, 5, "Empty menu symbol in \(name) for \(state)")
            }
        }
    }
}
