import AppKit
import ServiceManagement
import SwiftUI
import UsageCore

@MainActor
final class UsageStore: ObservableObject {
    struct Entry {
        var usage: ProviderUsage?
        var error: String?
        var loading = false
        var notInstalled = false
        var lastAttempt: Date?
    }

    @Published private(set) var entries: [ProviderID: Entry] = [:]
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var settingsError: String?
    @Published var showPercentInMenuBar = UserDefaults.standard.bool(forKey: "showPercentInMenuBar") {
        didSet { UserDefaults.standard.set(showPercentInMenuBar, forKey: "showPercentInMenuBar") }
    }

    /// Claude rate-limits its usage endpoint, so background checks stay well apart.
    /// Reading Cursor starts its whole interface and its limits are monthly, so it is checked less often.
    private func backgroundInterval(_ provider: ProviderID) -> TimeInterval { provider == .cursor ? 1800 : 300 }
    private var timer: Timer?

    /// Grok and Cursor appear once their CLI is known to be there.
    var shownProviders: [ProviderID] {
        ProviderID.allCases.filter { provider in
            guard provider.isOptional else { return true }
            guard let entry = entries[provider] else { return false }
            return entry.usage != nil || (entry.error != nil && !entry.notInstalled)
        }
    }

    var isLoading: Bool { entries.values.contains(where: \.loading) }

    /// When every number without a warning next to it was read, going by the oldest of them.
    var lastUpdated: Date? {
        entries.values.filter { $0.error == nil }.compactMap(\.usage?.fetchedAt).min()
    }

    var lowestRemaining: Double? {
        entries.values.compactMap(\.usage).flatMap(\.windows).map(\.remainingPercent).min()
    }

    func start() {
        if CommandLine.arguments.contains("--demo") {
            for usage in DemoData.usages() { entries[usage.provider] = Entry(usage: usage) }
            return
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshIfDue() }
        }
        timer?.tolerance = 5
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh(olderThan: 30) } }
    }

    func refresh(olderThan age: TimeInterval = 0) {
        if CommandLine.arguments.contains("--demo") { return }
        for provider in ProviderID.allCases { refresh(provider, olderThan: age) }
    }

    private func refreshIfDue() {
        let now = Date()
        for provider in ProviderID.allCases {
            let usage = entries[provider]?.usage
            let justReset = usage?.windows.contains { window in
                guard let reset = window.resetsAt, let fetched = usage?.fetchedAt else { return false }
                return reset <= now && fetched < reset
            } ?? false
            refresh(provider, olderThan: justReset ? 60 : backgroundInterval(provider))
        }
    }

    private func refresh(_ provider: ProviderID, olderThan age: TimeInterval) {
        var entry = entries[provider] ?? Entry()
        guard !entry.loading else { return }
        if let last = entry.lastAttempt, Date().timeIntervalSince(last) < age { return }
        entry.loading = true
        entry.lastAttempt = Date()
        entries[provider] = entry
        Task {
            var entry = entries[provider] ?? Entry()
            do {
                entry.usage = try await UsageFetcher.fetch(provider)
                entry.error = nil
                entry.notInstalled = false
            } catch {
                entry.error = error.localizedDescription // The last good numbers stay on screen, with their time.
                if case UsageError.notInstalled = error { entry.notInstalled = true } else { entry.notInstalled = false }
            }
            entry.loading = false
            entries[provider] = entry
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settingsError = nil
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            settingsError = "Could not change launch at login: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
