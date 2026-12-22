import SwiftUI
import UsageCore

/// Fixed colors: the panel is white in light and dark mode.
private enum Palette {
    static let ink = Color(white: 0.07)
    static let text = Color(white: 0.23)
    static let heading = Color(white: 0.42)
    static let quiet = Color(white: 0.52)
    static let line = Color(white: 0.93)
    static let warning = Color(red: 0.76, green: 0.36, blue: 0.02)

    static func bar(_ remaining: Double) -> Color {
        if remaining < 10 { return Color(red: 0.90, green: 0.25, blue: 0.22) }
        if remaining < 30 { return Color(red: 0.96, green: 0.60, blue: 0.14) }
        return Color(red: 0.20, green: 0.70, blue: 0.42)
    }
}

struct PanelView: View {
    static let width: CGFloat = 360
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            sections
        }
        .padding(.horizontal, 20)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(.white)
        .environment(\.colorScheme, .light)
    }

    private var sections: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    Rectangle().fill(Palette.line).frame(height: 1)
                    ProviderSection(provider: provider, entry: store.entries[provider] ?? .init(), now: context.date)
                }
                if let error = store.settingsError { Warning(error).padding(.bottom, 14) }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("AI Usage").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.ink)
                if let updated = store.lastUpdated {
                    Text("Updated \(UsageFormat.clock(updated))").font(.system(size: 11)).foregroundStyle(Palette.quiet)
                }
            }
            Spacer()
            Button { store.refresh() } label: {
                ZStack {
                    if store.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .semibold))
                    }
                }
                .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .disabled(store.isLoading)
            .help("Refresh now")
            .accessibilityLabel("Refresh now")
            Menu {
                Toggle("Launch at login", isOn: Binding(get: { store.launchAtLogin }, set: store.setLaunchAtLogin))
                Toggle("Show lowest % in menu bar", isOn: $store.showPercentInMenuBar)
                Divider()
                Button("Quit") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 14)).frame(width: 18, height: 18)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Settings")
        }
        .foregroundStyle(Palette.quiet)
        .frame(height: 52)
    }
}

private struct ProviderSection: View {
    let provider: ProviderID
    let entry: UsageStore.Entry
    let now: Date

    private struct Block { let title: String?; var windows: [UsageWindow] }

    private var blocks: [Block] {
        (entry.usage?.windows ?? []).reduce(into: []) { result, window in
            if let last = result.indices.last, result[last].title == window.group {
                result[last].windows.append(window)
            } else {
                result.append(Block(title: window.group, windows: [window]))
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(provider.displayName).fontWeight(.bold)
                if let plan = entry.usage?.plan {
                    Text(plan.name)
                    Spacer(minLength: 8)
                    if let price = plan.price {
                        Text(price).font(.system(size: 12)).foregroundStyle(Palette.quiet)
                            .help("US list price for monthly billing. Your own price can differ.")
                    }
                }
            }
            .font(.system(size: 14)).foregroundStyle(Palette.ink)
            .padding(.bottom, 10)

            if let usage = entry.usage {
                ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                    BlockView(title: block.title, windows: block.windows, now: now).padding(.top, index == 0 ? 0 : 18)
                }
                ResetsView(usage: usage, now: now).padding(.top, 14)
            } else if entry.error == nil {
                Text("Loading…").font(.system(size: 12)).foregroundStyle(Palette.quiet)
            }
            if let error = entry.error {
                // Old numbers stay visible, but never pass for current ones.
                Warning(entry.usage.map { "Update failed, showing \(UsageFormat.clock($0.fetchedAt)) data. \(error)" } ?? error)
                    .padding(.top, entry.usage == nil ? 0 : 10)
            }
        }
        .padding(.vertical, 16)
    }
}

private struct Warning: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 11)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
    }
}

private struct BlockView: View {
    let title: String?
    let windows: [UsageWindow]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.heading)
            }
            // Two to a row. A limit without a neighbor takes the full width.
            VStack(spacing: 14) {
                ForEach(Array(stride(from: 0, to: windows.count, by: 2)), id: \.self) { start in
                    let row = windows[start..<min(start + 2, windows.count)]
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(row) { WindowCell(window: $0, wide: row.count == 1, now: now) }
                    }
                }
            }
        }
    }
}

private struct WindowCell: View {
    let window: UsageWindow
    let wide: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(window.label).font(.system(size: 13)).foregroundStyle(Palette.text).lineLimit(1)
                Spacer(minLength: 4)
                Text(UsageFormat.percent(window.remainingPercent).dropLast())
                    .font(.system(size: 20, weight: .semibold)).monospacedDigit()
                Text("% left").font(.system(size: 12, weight: .medium)).fixedSize()
            }
            .foregroundStyle(Palette.ink)
            HealthBar(remaining: window.remainingPercent).padding(.top, 4).padding(.bottom, 7)
            let layout = wide ? AnyLayout(HStackLayout(alignment: .firstTextBaseline)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            layout {
                Text(countdown).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.text)
                if wide { Spacer() }
                Text(window.resetsAt.map { UsageFormat.moment($0, now: now) } ?? "No reset scheduled")
                    .font(.system(size: 11)).foregroundStyle(Palette.quiet)
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var countdown: String {
        guard let reset = window.resetsAt else { return window.remainingPercent == 100 ? "Not used yet" : "No reset time" }
        return UsageFormat.timeLeft(until: reset, now: now).map { "Resets in \($0)" } ?? "Resetting…"
    }
}

/// Full means nothing used. It drains to the left, then turns orange below 30% and red below 10%.
private struct HealthBar: View {
    let remaining: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                if remaining > 0 {
                    Capsule().fill(Palette.bar(remaining)).frame(width: max(6, geometry.size.width * remaining / 100))
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct ResetsView: View {
    let usage: ProviderUsage
    let now: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(UsageFormat.resetsLeft(usage)).font(.system(size: 12)).foregroundStyle(Palette.text)
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                if usage.resetsLeft == nil {
                    if usage.provider == .claude {
                        // Claude Code does not list banked resets, so send people to the page that does.
                        Link("Not in CLI, view on claude.ai ↗", destination: URL(string: "https://claude.ai/settings/usage")!)
                    } else {
                        Text("Not reported by CLI")
                    }
                }
                ForEach(Array(usage.resets.enumerated()), id: \.offset) { _, reset in Text(expiry(reset)).monospacedDigit() }
            }
            .font(.system(size: 11)).foregroundStyle(Palette.quiet)
        }
    }

    private func expiry(_ reset: BankedReset) -> String {
        let name = Set(usage.resets.map(\.label)).count > 1 ? "\(reset.label): " : ""
        guard let date = reset.expiresAt else { return name + "No expiry given" }
        guard let left = UsageFormat.timeLeft(until: date, now: now) else { return name + "Expired" }
        return "\(name)Expires \(UsageFormat.moment(date, now: now)) · \(left)"
    }
}
