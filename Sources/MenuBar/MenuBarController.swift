import AppKit
import Combine
import SwiftUI
import LumaEdgeCore
import Settings

@MainActor
public final class MenuBarController: NSObject, NSPopoverDelegate {
    public static let shared = MenuBarController()
    
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var settingsController: SettingsWindowController?
    private var cancellables = Set<AnyCancellable>()
    private var displayedState: IlluminationState?
    private var displayedAppearance: NSAppearance.Name?

    // The native acceptance test exercises the button's real action and presentation.
    var statusButton: NSStatusBarButton? { statusItem.button }
    var isPopoverVisible: Bool { popover.isShown }
    
    public override init() {
        super.init()
        setupStatusItem()
        setupPopover()
        LightingEngine.shared.onOverlayUpdateNeeded
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)
        updateStatusItem()
    }
    
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            // The menu bar may have a different appearance from the app or wallpaper.
            button.publisher(for: \.effectiveAppearance, options: [.new])
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.updateStatusItem() }
                .store(in: &cancellables)
            button.imagePosition = .imageOnly
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
    }
    
    private func setupPopover() {
        popover = NSPopover()
        popover.contentSize = NSSize(width: 280, height: 360)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        
        let menuBarView = MenuBarView(
            onOpenSettings: { [weak self] in
                self?.popover.performClose(nil)
                self?.showSettings()
            },
            onQuit: {
                NSApplication.shared.terminate(nil)
            }
        )
        
        popover.contentViewController = NSHostingController(rootView: menuBarView)
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let state = LightingEngine.shared.illuminationState
        let appearance = button.effectiveAppearance
        // Overlay updates also fire on cursor movement. Only redraw on a real status change.
        guard state != displayedState || appearance.name != displayedAppearance else { return }
        displayedState = state
        displayedAppearance = appearance.name
        button.image = Self.statusImage(for: state, appearance: appearance)
        button.toolTip = "LumaEdge: " + state.menuCaption
        button.setAccessibilityLabel("LumaEdge: " + state.menuCaption)
    }

    static func iconTint(for appearance: NSAppearance) -> NSColor {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
    }

    static func statusImage(for state: IlluminationState, appearance: NSAppearance) -> NSImage? {
        let tint = iconTint(for: appearance).cgColor
        let symbolName = state == .active ? "sun.max.fill" : "sun.max"
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        guard let symbol = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: "LumaEdge"
        )?.withSymbolConfiguration(configuration) else {
            return nil
        }

        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { bounds in
            symbol.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)

            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setBlendMode(.sourceIn)
            context.setFillColor(tint)
            context.fill(bounds)
            return true
        }
        image.isTemplate = false
        return image
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        if let button = statusItem.button {
            if popover.isShown {
                popover.performClose(sender)
            } else {
                // Dim edge light *before* the popover appears so controls aren't washed out
                LightingEngine.shared.isControlsUIVisible = true
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                if let popoverWindow = popover.contentViewController?.view.window {
                    // Ensure the control UI stacks above any residual overlay glow
                    popoverWindow.level = .popUpMenu
                    popoverWindow.makeKey()
                }
            }
        }
    }
    
    public func showSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController()
        }
        LightingEngine.shared.isControlsUIVisible = true
        settingsController?.showWindow()
    }
    
    // MARK: - NSPopoverDelegate
    
    public func popoverDidShow(_ notification: Notification) {
        LightingEngine.shared.isControlsUIVisible = true
        if let popoverWindow = popover.contentViewController?.view.window {
            popoverWindow.level = .popUpMenu
        }
    }
    
    public func popoverDidClose(_ notification: Notification) {
        // Keep dimmed if settings window is still open
        let settingsOpen = settingsController?.isWindowVisible == true
        LightingEngine.shared.isControlsUIVisible = settingsOpen
    }
}

extension IlluminationState {
    var menuCaption: String {
        switch self {
        case .off: return "Off"
        case .armed: return "Waiting for camera"
        case .pausedForBrightness: return "Paused: room too bright"
        case .active: return "Camera on, light active"
        }
    }
}
