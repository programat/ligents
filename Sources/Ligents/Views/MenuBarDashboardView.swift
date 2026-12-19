import AppKit
import SwiftUI

struct MenuBarDashboardView: View {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @AppStorage(MenuBarState.preference) private var metric = MenuMetric.automatic

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let state = model.desktop.menuSnapshot(model.codexProfiles, model.usageWindows, preference: metric, at: .now)
            AccountMenu(
                snapshot: state,
                session: model.desktop, pins: model.pinnedProfileIDs, refreshing: model.refreshingAll,
                refresh: model.refreshAll, pin: model.toggleProfilePinned
            ) { section in
                if let section {
                    UserDefaults.standard.set(section.rawValue, forKey: "settings.selection")
                }
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
        }
        .onAppear { model.desktop.check() }
    }
}

struct AccountMenu: View {
    let snapshot: MenuBarState
    let session: DesktopSession
    let pins: [UUID]
    var refreshing = false
    let refresh: () -> Void
    let pin: (ProviderProfile) -> Void
    let settings: (SettingsSection?) -> Void
    @AppStorage("menu.pinnedOnly") private var pinnedOnly = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @FocusState private var focusedProfile: UUID?
    enum Page: Equatable {
        case overview
        case details(UUID)
        case chooser
    }
    @State var page: Page = .overview
    @State private var offered: [UUID] = []

    private var rows: [ProviderProfile] {
        snapshot.menuProfiles(pins: pins, pinnedOnly: pinnedOnly)
    }

    private var pinCount: Int {
        snapshot.profiles.filter { pins.contains($0.id) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if session.request != nil || session.phase != nil {
                SwitchPanel(session: session, profiles: snapshot.profiles)
                    .frame(minHeight: 195, alignment: .topLeading)
                    .transition(.opacity)
            } else {
                switch page {
                case .details(let id):
                    if let profile = snapshot.profiles.first(where: { $0.id == id }) {
                        details(profile).transition(drillDown)
                    } else {
                        overview
                    }
                case .chooser:
                    VStack(alignment: .leading, spacing: 6) {
                        back("Choose an account")
                        list(snapshot.profiles.filter { offered.contains($0.id) }, selecting: true)
                    }
                    .transition(drillDown)
                case .overview:
                    overview.transition(.opacity)
                }
            }
        }
        .animation(reduced ? nil : LigentsMotion.reveal, value: page)
        .animation(reduced ? nil : LigentsMotion.hover, value: session.request?.id)
        .animation(reduced ? nil : LigentsMotion.hover, value: session.message)
        .padding(10)
        .frame(width: 324, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            offered = snapshot.targets.map(\.id)
        }
        .onChange(of: snapshot.profiles.map(\.id)) { _, ids in
            if case .details(let id) = page, !ids.contains(id) { page = .overview }
            if page == .chooser, offered.allSatisfy({ !ids.contains($0) }) { page = .overview }
        }
        .onChange(of: pinCount, initial: true) { _, count in
            if count == 0 { pinnedOnly = false }
        }
        .onChange(of: snapshot.desktop.confirmed) { _, _ in
            page = .overview
            offered = snapshot.targets.map(\.id)
        }
        .onChange(of: session.phase) { _, _ in
            page = .overview
        }
    }

    private var drillDown: AnyTransition {
        reduced ? .identity : .opacity.combined(with: .offset(x: 6))
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if rows.isEmpty {
                Button { settings(.profiles) } label: {
                    Label("Add Codex profile…", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
                .buttonStyle(FeedbackButtonStyle(surface: .row))
            } else {
                list(rows, selecting: false).id(pinnedOnly)
                Divider().padding(.horizontal, 6)
                if session.message == nil {
                    HStack(spacing: 6) {
                        summary
                        Spacer(minLength: 0)
                        action
                    }
                    .frame(minHeight: 28)
                    .padding(.horizontal, 6)
                }
            }
            if session.message != nil {
                SwitchPanel(session: session, profiles: snapshot.profiles)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            Text("Ligents").font(.system(size: 13, weight: .semibold))
            if refreshing {
                Text("Refreshing…").font(.callout).foregroundStyle(.secondary).padding(.leading, 5)
            } else if let latest = rows.compactMap(\.lastSuccessfulSyncAt).max() {
                Text(DisplayFormatters.syncAgeLabel(for: latest)).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).help("Last successful sync").padding(.leading, 5)
            }
            Spacer(minLength: 0)
            if pinCount > 0 {
                let title = pinnedOnly ? "Show all profiles" : "Show pinned only"
                Button {
                    focusedProfile = nil
                    pinnedOnly.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pin.fill").font(.system(size: 11))
                        Text("\(pinCount)").monospacedDigit()
                        Image(systemName: pinnedOnly ? "chevron.down" : "chevron.up")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(pinnedOnly ? Color.accentColor : .secondary)
                    .padding(.horizontal, 6).frame(height: 26)
                    .background(Color.accentColor.opacity(pinnedOnly ? 0.10 : 0), in: .rect(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(FeedbackButtonStyle(surface: .row))
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text("\(pinCount) pinned"))
                .help("\(title) (⇧⌘P)")
            }
            Button(action: refresh) {
                if refreshing && !reduced {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(FeedbackButtonStyle(surface: .icon))
            .keyboardShortcut("r")
            .accessibilityLabel(refreshing ? "Refreshing limits" : "Refresh limits")
            .help("Refresh limits (⌘R)")
            .disabled(refreshing || rows.isEmpty || !snapshot.online)
            Button("Settings…", systemImage: "gearshape") { settings(nil) }
                .labelStyle(.iconOnly).buttonStyle(FeedbackButtonStyle(surface: .icon))
                .keyboardShortcut(",").help("Settings (⌘,)")
            Menu {
                Button("Profiles…") { settings(.profiles) }
                Button("Readiness…") { settings(.pings) }
                Button("Notifications…") { settings(.notifications) }
                Button("Diagnostics…") { settings(.diagnostics) }
                Divider()
                Button("Quit Ligents") { NSApp.terminate(nil) }
            } label: {
                Label("More actions", systemImage: "ellipsis").labelStyle(.iconOnly)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.leading, 8)
        .font(.system(size: 13))
    }

    private func meter(_ p: ProviderProfile, _ kind: UsageWindowKind, active: Bool) -> some View {
        let value = snapshot.read(p, kind)
        let selected = active && snapshot.metric == kind
        return VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.duration(kind.displayName))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(value.text)
                    .font(.callout.weight(selected ? .semibold : .medium))
                    .monospacedDigit().layoutPriority(1)
            }
            GeometryReader { geo in
                Capsule().fill(.primary.opacity(0.1))
                    .overlay(alignment: .leading) {
                        Capsule().fill(selected ? Color.accentColor : Color.secondary.opacity(0.75))
                            .frame(width: geo.size.width * (value.percent ?? 0) / 100)
                    }
            }
            .frame(height: 3)
            HStack(spacing: 3) {
                Image(systemName: "clock").font(.system(size: 9))
                Text(value.reset.map { DisplayFormatters.menuReset($0, now: snapshot.now) } ?? "—")
                    .font(.system(size: 11)).monospacedDigit()
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: value.duration(kind.displayName).count > 5 ? 88 : 81)
        .lineLimit(1)
        .help(value.resetDescription)
    }

    @ViewBuilder private func planAndCredits(_ p: ProviderProfile) -> some View {
        let plan = p.planLabel
        let credits = snapshot.creditLabel(for: p, style: .overview)
        if plan != nil || credits != nil {
            let full = [plan, credits].compactMap { $0 }.joined(separator: " · ")
            ViewThatFits(in: .horizontal) {
                Text(full).fixedSize()
                VStack(alignment: .leading, spacing: 1) {
                    if let plan { Text(plan) }
                    if let credits {
                        ViewThatFits(in: .horizontal) {
                            Text(credits).fixedSize()
                            Text(snapshot.creditLabel(for: p, style: .compact) ?? credits)
                        }
                    }
                }
            }
            .font(.system(size: 11)).monospacedDigit()
            .foregroundStyle(.secondary).lineLimit(1).help(full)
        }
    }

    private func list(_ items: [ProviderProfile], selecting: Bool) -> some View {
        let height: CGFloat = selecting ? 80 : 60
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(items) { p in
                        let active = snapshot.active?.id == p.id
                        let kinds = snapshot.kinds(for: p)
                        let name = p.menuName(among: snapshot.profiles)
                        Button {
                            if selecting { session.propose(p.id, in: snapshot.profiles) }
                            else { page = .details(p.id) }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                accountRow(p, name: name, active: active, kinds: kinds)
                                if selecting, let email = p.email {
                                    Text(email).font(.callout).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                            }
                            .padding(.horizontal, 8).frame(height: height)
                            .background(.primary.opacity(active ? 0.05 : 0), in: .rect(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(FeedbackButtonStyle(surface: .row))
                        .focused($focusedProfile, equals: p.id)
                        .onKeyPress(.rightArrow) {
                            guard !selecting else { return .ignored }
                            page = .details(p.id)
                            return .handled
                        }
                        .disabled(selecting && !snapshot.targets.contains(where: { $0.id == p.id }))
                        .help([name, p.email == name ? nil : p.email, p.planLabel, snapshot.creditLabel(for: p), DisplayFormatters.syncAgeLabel(for: p.lastSuccessfulSyncAt)]
                            .compactMap { $0 }.joined(separator: " · "))
                        .accessibilityLabel(snapshot.accountLabel(for: p))
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(6, items.count)) * (height + 2) - (items.isEmpty ? 0 : 2))
        }
    }

    private func accountRow(_ p: ProviderProfile, name: String, active: Bool, kinds: [UsageWindowKind]) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(verbatim: name).font(.system(size: 13, weight: active ? .semibold : .medium))
                        .lineLimit(1).truncationMode(.middle)
                    if active || pins.contains(p.id) {
                        Image(systemName: active ? "checkmark" : "pin.fill")
                            .font(.caption.weight(.bold)).foregroundStyle(.tint)
                    }
                }
                planAndCredits(p)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if kinds.isEmpty {
                Text(p.status == .active ? "No limits reported" : p.status.displayName)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            ForEach(kinds) { kind in
                meter(p, kind, active: active)
            }
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary).opacity(0.7)
        }
    }

    @ViewBuilder private var summary: some View {
        let value = snapshot.indicator
        VStack(alignment: .leading, spacing: 3) {
            Label(value.issue ?? resetText(value), systemImage: value.issue == nil ? "clock" : "info.circle")
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)
            if let active = snapshot.active {
                let other: UsageWindowKind = snapshot.metric == .weekly ? .session : .weekly
                let reading = snapshot.read(active, other)
                if reading.percent == 0 {
                    Text("\(reading.duration(other.displayName)) limit reached")
                }
            }
        }
        .font(.callout).monospacedDigit()
        .help(snapshot.accessibility)
    }

    private func resetText(_ reading: MenuBarState.Reading) -> String {
        guard let reset = reading.reset else { return "Reset unknown" }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.maximumUnitCount = 2
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropAll
        let seconds = reset.timeIntervalSince(snapshot.now)
        let wait = seconds < 60 ? "<1m" : formatter.string(from: seconds) ?? "—"
        let name = reading.duration(snapshot.metric.displayName)
        return name.count > 4 ? "Resets in \(wait)" : "\(name) resets in \(wait)"
    }

    @ViewBuilder private var action: some View {
        let targets = snapshot.targets
        if targets.isEmpty || !snapshot.online {
            Button("Profiles…") { settings(.profiles) }
        } else if targets.count == 1, let target = targets.first, offered == [target.id] {
            switchButton(target)
        } else {
            Button {
                offered = targets.map(\.id)
                page = .chooser
            } label: {
                Text("Switch…")
            }.buttonStyle(.bordered)
        }
    }

    private func switchButton(_ p: ProviderProfile) -> some View {
        Button { session.propose(p.id, in: snapshot.profiles) } label: {
            HStack(spacing: 3) {
                Text("Switch to")
                Text(verbatim: p.menuName(among: snapshot.profiles) + "…").lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: 118)
        }
        .buttonStyle(.bordered)
        .help("Switch to \(p.menuName(among: snapshot.profiles))…")
    }

    private func goBack() {
        let previous = page
        page = .overview
        if case .details(let id) = previous { focusedProfile = id }
    }

    private func back(_ title: String) -> some View {
        HStack(spacing: 4) {
            Button("Back", systemImage: "chevron.left", action: goBack)
                .labelStyle(.iconOnly).buttonStyle(FeedbackButtonStyle(surface: .icon))
                .keyboardShortcut(.cancelAction).help("Back (Esc)")
            Text(title).font(.headline).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func details(_ p: ProviderProfile) -> some View {
        let pinned = pins.contains(p.id)
        let active = snapshot.active?.id == p.id
        let status = active ? "Selected" : (p.status == .active ? "Monitoring" : p.status.displayName)
        let kinds = snapshot.kinds(for: p)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                back(p.menuName(among: snapshot.profiles))
                Spacer(minLength: 0)
                Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.fill" : "pin") {
                    pin(p)
                    focusedProfile = nil
                    page = .overview
                }
                    .labelStyle(.iconOnly).buttonStyle(FeedbackButtonStyle(surface: .icon))
                    .foregroundStyle(pinned ? Color.accentColor : .primary)
                    .help(pinned ? "Unpin account" : "Pin to top")
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(p.email ?? "No email").textSelection(.enabled)
                        .lineLimit(2).truncationMode(.middle)
                    CopyEmailButton(email: p.email)
                }
                Text([p.planLabel, snapshot.creditLabel(for: p), status].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .padding(.horizontal, 8)
            Divider().padding(.horizontal, 6)
            ForEach(kinds) { kind in
                let value = snapshot.read(p, kind)
                HStack(spacing: 8) {
                    Text(value.duration(kind.displayName)).fontWeight(.medium).frame(minWidth: 36, alignment: .leading)
                    Text(value.resetDescription).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(value.text).fontWeight(.semibold)
                }
                .monospacedDigit().padding(.horizontal, 8).frame(minHeight: 22)
            }
            if kinds.isEmpty { Text("No limits reported").foregroundStyle(.secondary).padding(.leading, 8) }
            Spacer(minLength: 0)
            Divider().padding(.horizontal, 6)
            HStack {
                Text(p.lastSuccessfulSyncAt == nil ? "Not synced" : "Updated " + DisplayFormatters.syncAgeLabel(for: p.lastSuccessfulSyncAt))
                    .foregroundStyle(.secondary).font(.callout)
                Spacer(minLength: 0)
                if snapshot.targets.contains(where: { $0.id == p.id }) && snapshot.online {
                    switchButton(p)
                } else {
                    Button("Profiles…") { settings(.profiles) }
                }
            }
            .padding(.horizontal, 6)
        }
        .frame(minHeight: 195, alignment: .topLeading)
        .onKeyPress(.leftArrow) { goBack(); return .handled }
    }
}
