import SwiftUI
import UsageCore

struct PanelView: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(ProviderID.allCases.enumerated()), id: \.element) { index, provider in
                        if index > 0 { Divider().padding(.horizontal, 16) }
                        ProviderSection(provider: provider, entry: store.entries[provider] ?? .init(), now: context.date)
                    }
                }
            }
            if let error = store.settingsError {
                Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("AI Usage").font(.headline)
            Spacer()
            Button { store.refresh() } label: {
                if store.isLoading {
                    ProgressView().controlSize(.small).frame(width: 16, height: 16)
                } else {
                    Image(systemName: "arrow.clockwise").frame(width: 16, height: 16)
                }
            }
            .buttonStyle(.borderless)
            .disabled(store.isLoading)
            .help("Refresh now")
            .accessibilityLabel("Refresh now")
            Menu {
                Toggle("Launch at login", isOn: Binding(get: { store.launchAtLogin }, set: store.setLaunchAtLogin))
                Toggle("Show lowest % in menu bar", isOn: $store.showPercentInMenuBar)
                Divider()
                Button("Quit") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct ProviderSection: View {
    let provider: ProviderID
    let entry: UsageStore.Entry
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(provider.displayName).font(.system(size: 14, weight: .semibold))
                if let plan = entry.usage?.plan {
                    Text(plan.prefix(1).uppercased() + plan.dropFirst()).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let fetched = entry.usage?.fetchedAt {
                    Text(age(of: fetched)).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            if let usage = entry.usage {
                ForEach(usage.windows) { WindowRow(window: $0, now: now) }
                ResetsView(usage: usage, now: now)
            } else if entry.error == nil {
                Text("Loading…").font(.callout).foregroundStyle(.secondary)
            }
            if let error = entry.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func age(of date: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "just now" }
        return minutes < 60 ? "\(minutes)m ago" : "\(minutes / 60)h ago"
    }
}

private struct WindowRow: View {
    let window: UsageWindow
    let now: Date

    private var color: Color {
        window.remainingPercent < 10 ? .red : (window.remainingPercent < 30 ? .orange : .green)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.label).font(.callout)
                Spacer()
                Text("\(UsageFormat.percent(window.remainingPercent)) left")
                    .font(.callout.weight(.semibold)).monospacedDigit()
            }
            HealthBar(fraction: window.remainingPercent / 100, color: color)
            HStack {
                if let reset = window.resetsAt {
                    Text("Resets \(UsageFormat.moment(reset, now: now))")
                    Spacer()
                    Text(UsageFormat.timeLeft(until: reset, now: now).map { "in \($0)" } ?? "resetting…")
                } else {
                    Text("No reset time yet (usually means unused)")
                }
            }
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A game-style health bar: full means nothing used, and it drains one segment at a time.
private struct HealthBar: View {
    let fraction: Double
    let color: Color
    private let segments = 20

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                let fill = min(1, max(0, fraction * Double(segments) - Double(index)))
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.primary.opacity(0.1))
                        Rectangle()
                            .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .top, endPoint: .bottom))
                            .frame(width: geometry.size.width * fill)
                    }
                }
            }
        }
        .frame(height: 10)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.3)))
        .accessibilityHidden(true)
    }
}

private struct ResetsView: View {
    let usage: ProviderUsage
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Label("Resets left", systemImage: "arrow.counterclockwise.circle")
                Spacer()
                if usage.resetsLeft == nil, usage.provider == .claude {
                    // Claude Code does not list banked resets, so send people to the page that does.
                    Link("Check on claude.ai", destination: URL(string: "https://claude.ai/settings/usage")!)
                } else {
                    Text(UsageFormat.resetsLeft(usage)).fontWeight(.semibold).foregroundStyle(.primary)
                }
            }
            ForEach(Array(usage.resets.enumerated()), id: \.offset) { _, reset in
                HStack {
                    Text(reset.expiresAt.map { "\(reset.label) · expires \(UsageFormat.moment($0, now: now))" } ?? "\(reset.label) · no expiry given")
                    Spacer()
                    if let expiry = reset.expiresAt {
                        Text(UsageFormat.timeLeft(until: expiry, now: now).map { "in \($0)" } ?? "expired")
                    }
                }
                .padding(.leading, 20)
            }
        }
        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
    }
}
