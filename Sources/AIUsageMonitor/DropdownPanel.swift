import AppKit
import SwiftUI

/// A white, rounded panel that hangs under the menu bar icon and closes on a click elsewhere or Escape.
final class DropdownPanel: NSPanel {
    private let content: NSHostingView<PanelView>
    private let scroller = NSScrollView()
    private weak var anchor: NSStatusBarButton?
    private var clickMonitor: Any?
    private var dismissedAt = Date.distantPast

    init(rootView: PanelView) {
        content = NSHostingView(rootView: rootView)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        appearance = NSAppearance(named: .aqua) // The design is white in dark mode too.

        // Scrolls only when the screen is too short to show every limit.
        content.translatesAutoresizingMaskIntoConstraints = false
        scroller.documentView = content
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        scroller.scrollerStyle = .overlay
        scroller.verticalScrollElasticity = .none
        scroller.backgroundColor = .white
        scroller.wantsLayer = true
        scroller.layer?.cornerRadius = 12
        scroller.layer?.cornerCurve = .continuous
        scroller.layer?.masksToBounds = true
        contentView = scroller
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroller.contentView.topAnchor),
            content.leadingAnchor.constraint(equalTo: scroller.contentView.leadingAnchor),
            content.widthAnchor.constraint(equalToConstant: PanelView.width),
        ])
        content.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(contentResized), name: NSView.frameDidChangeNotification, object: content
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(dismiss), name: NSApplication.didResignActiveNotification, object: nil
        )
    }

    override var canBecomeKey: Bool { true }

    /// A click on the icon can first count as a click elsewhere. Without this check it would close and reopen the panel.
    var wasJustDismissed: Bool { Date().timeIntervalSince(dismissedAt) < 0.3 }

    func open(below button: NSStatusBarButton) {
        anchor = button
        place()
        makeKeyAndOrderFront(nil)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
    }

    override func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        super.close()
    }

    override func cancelOperation(_ sender: Any?) { close() }

    @objc private func dismiss() {
        guard isVisible else { return }
        dismissedAt = Date()
        close()
    }

    @objc private func contentResized() {
        guard isVisible else { return }
        DispatchQueue.main.async { [weak self] in self?.place() }
    }

    private func place() {
        guard let button = anchor, let window = button.window, let screen = window.screen ?? NSScreen.main else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        let area = screen.visibleFrame
        let top = min(icon.minY, area.maxY) - 6
        let size = NSSize(width: PanelView.width, height: min(content.fittingSize.height, top - area.minY - 8))
        let x = min(max(icon.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        invalidateShadow()
    }

    func writeSnapshot(to url: URL) {
        let view = content
        setContentSize(view.fittingSize)
        scroller.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
