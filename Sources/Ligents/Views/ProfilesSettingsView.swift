import SwiftUI

struct ProfilesSettingsView: View {
    @Bindable var model: AppModel
    @State private var isAddingProfile = false
    @State private var pendingRemoval: ProviderProfile?
    @State private var pendingLink: ProviderProfile?
    @State private var editingProfile: ProviderProfile?
    @State var expandedProfileIDs: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(title: "Profiles") {
                Button("Add Profile", systemImage: "plus") {
                    isAddingProfile = true
                }
            }

            Divider()

            if model.codexProfiles.isEmpty {
                ContentUnavailableView {
                    Label("No Profiles", systemImage: "person.crop.circle.badge.plus")
                } description: {
                    Text("Connect a Codex account to see its limits.")
                } actions: {
                    Button("Add Profile") {
                        isAddingProfile = true
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let state = model.desktop.snapshot(model.codexProfiles, model.usageWindows, metric: .session)
                Form {
                    Section {
                        if model.desktop.request != nil || model.desktop.message != nil {
                            SwitchPanel(session: model.desktop, profiles: model.codexProfiles)
                        }
                        ForEach(model.codexProfiles) { profile in
                            ProfileSettingsRow(
                                profile: profile,
                                desktopEnabled: model.desktop.canEnroll && profile.provider == .codex,
                                linked: state.desktop.bindings[profile.id] != nil,
                                linking: model.desktop.linking == profile.id,
                                manageAccess: {
                                    if state.desktop.bindings[profile.id] != nil {
                                        model.desktop.unlink(profile.id)
                                    } else {
                                        pendingLink = profile
                                    }
                                },
                                isActive: state.active?.id == profile.id,
                                canSwitch: state.targets.contains { $0.id == profile.id } && state.online,
                                onSwitch: { model.desktop.propose(profile.id, in: model.codexProfiles) },
                                storagePath: model.profileStoragePath(for: profile),
                                runtimePath: model.providerRuntimePath(for: profile),
                                summary: state.summary(for: profile),
                                authSession: model.latestAuthSession(for: profile.id),
                                isExpanded: expandedProfileIDs.contains(profile.id),
                                onToggleExpanded: {
                                    toggleExpanded(profile.id)
                                },
                                onConnect: {
                                    model.startBrowserAuth(for: profile)
                                },
                                onEdit: {
                                    editingProfile = profile
                                },
                                onToggleEnabled: {
                                    model.setProfileEnabled(profile, enabled: profile.status == .disabled)
                                },
                                onRemove: {
                                    pendingRemoval = profile
                                }
                            )
                        }
                    } footer: {
                        if !state.supported {
                            Text("Desktop switching unavailable in this build.")
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert("Remove profile?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { profile in
            Button("Remove", role: .destructive) { model.removeProfile(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text("This removes \(profile.displayName) and its local Ligents data from this Mac.")
        }
        .alert("Link Desktop access?", isPresented: Binding(
            get: { pendingLink != nil }, set: { if !$0 { pendingLink = nil } }
        ), presenting: pendingLink) { profile in
            Button("Continue") {
                Task {
                    await model.desktop.link(profile, consent: true) {
                        model.codexProfiles.first { $0.id == profile.id }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text("Sign in separately as \(profile.email ?? profile.displayName). Ligents will keep the switching credential in Keychain. Chats, memory and skills stay shared across Desktop sign-ins.")
        }
        .sheet(isPresented: $isAddingProfile) {
            AddProfileSheet(model: model)
        }
        .sheet(item: $editingProfile) { profile in
            EditProfileSheet(model: model, profile: profile)
        }
    }

    private func toggleExpanded(_ profileID: UUID) {
        if expandedProfileIDs.contains(profileID) {
            expandedProfileIDs.remove(profileID)
        } else {
            expandedProfileIDs.insert(profileID)
        }
    }
}

private struct ProfileSettingsRow: View {
    let profile: ProviderProfile
    let desktopEnabled: Bool
    let linked: Bool
    let linking: Bool
    let manageAccess: () -> Void
    let isActive: Bool
    let canSwitch: Bool
    let onSwitch: () -> Void
    let storagePath: String
    let runtimePath: String
    let summary: String
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    let authSession: BrowserAuthSession?
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    let onConnect: () -> Void
    let onEdit: () -> Void
    let onToggleEnabled: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button(action: onToggleExpanded) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text(profile.displayName).font(.headline)
                                if let plan = profile.planLabel {
                                    Text(plan).font(.callout).foregroundStyle(.secondary)
                                        .layoutPriority(1).help(plan)
                                }
                            }
                            .lineLimit(1)
                            Text(profile.email ?? summary)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if isActive {
                            Label("Active", systemImage: "checkmark").foregroundStyle(.tint)
                        } else if canSwitch {
                            Text(summary).font(.callout).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).help(summary)
                        } else if profile.status == .active {
                            Text("Monitoring").font(.callout).foregroundStyle(.secondary)
                        } else {
                            StatusPill(status: profile.status)
                        }
                        DisclosureChevron(expanded: isExpanded)
                    }
                    .contentShape(Rectangle())
                }
                .disclosureFeedback(isExpanded)
                if canSwitch {
                    Button("Switch…", action: onSwitch).controlSize(.small)
                }
            }
            if isExpanded {
                if desktopEnabled {
                    Button(linked ? "Remove Desktop access" : "Link Desktop access…", action: manageAccess)
                        .disabled(linking || (!linked && (profile.status != .active || profile.email == nil)))
                }
                if !summary.isEmpty { Text(summary).monospacedDigit().foregroundStyle(.secondary) }
                Divider()
                DisclosureGroup("Connection details") {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                        GridRow {
                            Text("Provider")
                                .foregroundStyle(.secondary)
                            Text(profile.provider.displayName)
                        }
                        GridRow {
                            Text("Connection")
                                .foregroundStyle(.secondary)
                            Text(profile.connectionType.displayName)
                        }
                        GridRow {
                            Text("Storage")
                                .foregroundStyle(.secondary)
                            Text(storagePath)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                        GridRow {
                            Text("CODEX_HOME")
                                .foregroundStyle(.secondary)
                            Text(runtimePath)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                    }
                    .font(.callout)
                    .padding(.top, 6)
                }
                .font(.callout)
                if profile.lastSuccessfulSyncAt == nil {
                    Text("No usage yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let lastError = profile.lastError {
                    Label(lastError, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let authSession {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Browser auth: \(authSession.state.displayName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    Button("Remove…", role: .destructive, action: onRemove)
                    Spacer()
                    Button("Connect", action: onConnect)
                    Button("Edit", action: onEdit)
                    Button(profile.status == .disabled ? "Enable" : "Disable", action: onToggleEnabled)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .animation(reducedMotion ? nil : LigentsMotion.reveal, value: isExpanded)
    }

}
