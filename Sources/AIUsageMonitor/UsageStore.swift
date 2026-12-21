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
        var lastAttempt: Date?
    }

    @Published private(set) var entries: [ProviderID: Entry] = [:]
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var settingsError: String?
    @Published var showPercentInMenuBar = UserDefaults.standard.bool(forKey: "showPercentInMenuBar") {
        didSet { UserDefaults.standard.set(showPercentInMenuBar, forKey: "showPercentInMenuBar") }
    }

    /// Claude rate-limits its usage endpoint, so background checks stay well apart.
    private let backgroundInterval: TimeInterval = 300
    private var timer: Timer?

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
            refresh(provider, olderThan: justReset ? 60 : backgroundInterval)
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
            } catch {
                entry.error = error.localizedDescription // The last good numbers stay on screen, with their time.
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
