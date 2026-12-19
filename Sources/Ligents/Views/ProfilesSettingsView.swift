import SwiftUI

struct ProfilesSettingsView: View {
    @Bindable var model: AppModel
    @State private var isAddingProfile = false
    @State private var pendingRemoval: ProviderProfile?
    @State private var confirmRecovery = false
    @State private var confirmSaved = false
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
                        if model.desktop.savedProfiles != nil && model.codexProfiles.contains(where: {
                            $0.status == .active && state.desktop.bindings[$0.id] == nil
                        }) {
                            Button("Use saved profiles…", systemImage: "arrow.left.arrow.right") {
                                confirmSaved = true
                            }.disabled(model.desktop.request != nil)
                        }
                        if model.desktop.needsReview {
                            Button("Review interrupted switch…") { confirmRecovery = true }
                        }
                        ForEach(model.codexProfiles) { profile in
                            ProfileSettingsRow(
                                profile: profile,
                                name: profile.menuName(among: model.codexProfiles),
                                linked: state.desktop.bindings[profile.id] != nil,
                                locked: model.desktop.request != nil || model.desktop.isLent(profile.id),
                                manageAccess: { model.desktop.unlink(profile.id) },
                                isActive: state.active?.id == profile.id,
                                canSwitch: state.targets.contains { $0.id == profile.id } && state.online && model.desktop.request == nil,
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
                        if let hint = model.desktop.connectionHint {
                            Text(hint).fixedSize(horizontal: false, vertical: true)
                        } else if state.supported && state.active == nil {
                            Text("Include the account currently signed in to Desktop.")
                        } else if state.supported && state.targets.isEmpty {
                            Text("Connect another profile to switch accounts.")
                        } else if let active = state.active, model.desktop.isLent(active.id) {
                            Text("Switch away before editing this profile. Scheduled pings for it are paused.")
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
        .alert("Keep the current sign-in?", isPresented: $confirmRecovery) {
            Button("Keep current sign-in") { model.desktop.acknowledge() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Check the account in Desktop, then quit it. This clears the interrupted switch without replacing your sign-in.")
        }
        .alert("Use saved profiles?", isPresented: $confirmSaved) {
            Button("Use profiles") { model.desktop.useSavedProfiles(model.codexProfiles, consent: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enable switching for connected profiles and check the current Desktop sign-in. Each switch still needs confirmation.")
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
    let name: String
    let linked: Bool
    let locked: Bool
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
                                Text(name).font(.headline).truncationMode(.middle)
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
                            Label("Selected", systemImage: "checkmark").foregroundStyle(.tint)
                        } else if canSwitch {
                            Text(summary).font(.callout).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).help(summary)
                        } else if profile.status == .active {
                            Text(linked ? "Linked" : "Monitoring").font(.callout).foregroundStyle(.secondary)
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
                if linked {
                    Button("Remove Desktop access", action: manageAccess)
                        .disabled(locked)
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
                .disabled(locked)
            }
        }
        .animation(reducedMotion ? nil : LigentsMotion.reveal, value: isExpanded)
    }

}
