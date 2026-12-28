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
                print([provider.displayName, usage.plan?.name, usage.plan?.price].compactMap { $0 }.joined(separator: "  "))
                for window in usage.windows {
                    let reset = [UsageFormat.countdown(window), UsageFormat.resetMoment(window)].compactMap { $0 }.joined(separator: ", ")
                    print("  \(window.fullLabel)  \(UsageFormat.percent(window.remainingPercent)) left  \(reset)")
                }
                if usage.resetsLeft != nil || !provider.isOptional { print("  \(UsageFormat.resetsLeft(usage))\(usage.resetsLeft == nil ? ": not reported by the CLI" : "")") }
                for reset in usage.resets {
                    let expiry = reset.expiresAt.map { "expires \(UsageFormat.moment($0)) (\(UsageFormat.timeLeft(until: $0) ?? "now"))" } ?? "no expiry given"
                    print("    \(reset.label): \(expiry)")
                }
            } catch UsageError.notInstalled where provider.isOptional {
                continue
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
    private var panel: DropdownPanel!
    private var statusItem: NSStatusItem!
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "AIUsageMonitor"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.sendAction(on: .leftMouseDown)

        panel = DropdownPanel(rootView: PanelView(store: store))

        subscription = store.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateIcon() }
        updateIcon()
        store.start()
        if let flag = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > flag + 1 {
            panel.writeSnapshot(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1])) // For the README, with --demo.
            NSApp.terminate(nil)
        }
    }

    /// Opening the app again (from Finder or Spotlight) shows the panel, in case the icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isVisible { togglePanel() }
        return false
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            panel.close()
        } else if let button = statusItem.button, !panel.wasJustDismissed {
            store.refresh(olderThan: 60)
            panel.open(below: button)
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
