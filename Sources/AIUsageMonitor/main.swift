import AppKit
import Combine
import SwiftUI
import UsageCore

signal(SIGPIPE, SIG_IGN) // A CLI that exits early must not take the app down with it.

if CommandLine.arguments.contains("--print") {
    // Prints the same data as the panel, for checking a machine from the terminal.
    Task.detached {
        var failed = false
        for provider in ProviderID.allCases {
            do {
                let usage = try await UsageFetcher.fetch(provider)
                print("\(provider.displayName)  \(usage.plan ?? "")")
                for window in usage.windows {
                    let reset = window.resetsAt.map { "resets \(UsageFormat.moment($0)) (\(UsageFormat.timeLeft(until: $0) ?? "now"))" } ?? "no reset time yet"
                    print("  \(window.label)  \(UsageFormat.percent(window.remainingPercent)) left  \(reset)")
                }
                print("  Resets left: \(UsageFormat.resetsLeft(usage))")
                for reset in usage.resets {
                    let expiry = reset.expiresAt.map { "expires \(UsageFormat.moment($0)) (\(UsageFormat.timeLeft(until: $0) ?? "now"))" } ?? "no expiry given"
                    print("    \(reset.label): \(expiry)")
                }
            } catch {
                failed = true
                print("\(provider.displayName)  error: \(error.localizedDescription)")
            }
        }
        exit(failed ? 1 : 0)
    }
    dispatchMain()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = UsageStore()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "AIUsageMonitor"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.imagePosition = .imageLeading

        let host = NSHostingController(rootView: PanelView(store: store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        subscription = store.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateIcon() }
        updateIcon()
        store.start()
    }

    /// Opening the app again (from Finder or Spotlight) shows the panel, in case the icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !popover.isShown { togglePanel() }
        return false
    }

    @objc private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = statusItem.button {
            store.refresh(olderThan: 60)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let lowest = store.lowestRemaining
        let level: Int
        switch lowest ?? 100 {
        case ..<10: level = 0
        case ..<42: level = 33
        case ..<59: level = 50
        case ..<84: level = 67
        default: level = 100
        }
        let image = NSImage(systemSymbolName: "gauge.with.dots.needle.\(level)percent", accessibilityDescription: "AI usage")
        image?.isTemplate = true
        button.image = image
        let text = lowest.map { UsageFormat.percent($0) }
        button.title = store.showPercentInMenuBar ? (text ?? "") : ""
        button.toolTip = text.map { "AI usage: lowest limit has \($0) left" } ?? "AI usage"
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
