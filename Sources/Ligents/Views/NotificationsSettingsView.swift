import SwiftUI

struct NotificationsSettingsView: View {
    @Bindable var model: AppModel
    @State private var editingRule: AlertRule?
    @State var expandedProfileIDs: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(title: "Notifications") {
                Button(notificationButtonTitle, systemImage: notificationButtonImage) {
                    model.requestNotificationAuthorization()
                }
                .disabled(model.notificationAuthorizationState.canSendNotifications)
                .help(model.notificationAuthorizationState.displayName)

                Button("Refresh", systemImage: "arrow.clockwise") {
                    model.refreshNotificationAuthorizationStatus()
                }

                Button("Test", systemImage: "paperplane") {
                    model.sendTestNotification()
                }
                .disabled(!model.notificationAuthorizationState.canSendNotifications)
            }

            Divider()

            if model.codexProfiles.isEmpty {
                ContentUnavailableView {
                    Label("No Notification Profiles", systemImage: "bell.slash")
                } description: {
                    Text("Add a profile first to configure alert rules.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: SettingsLayout.stackSpacing) {
                        ForEach(model.codexProfiles) { profile in
                            NotificationProfileSection(
                                profile: profile,
                                accountName: profile.notificationName(among: model.codexProfiles),
                                alerts: model.availableAlerts(for: profile.id),
                                isExpanded: expandedProfileIDs.contains(profile.id),
                                onToggleExpanded: {
                                    toggleExpanded(profile.id)
                                },
                                onToggleRuleEnabled: { rule, enabled in
                                    model.setAlertRuleEnabled(rule, enabled: enabled)
                                },
                                onEditRule: { rule in
                                    editingRule = rule
                                }
                            )
                        }
                    }
                    .frame(maxWidth: SettingsLayout.contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, SettingsLayout.horizontalPadding)
                    .padding(.vertical, SettingsLayout.verticalPadding)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            model.refreshNotificationAuthorizationStatus()
        }
        .sheet(item: $editingRule) { rule in
            EditAlertRuleSheet(model: model, rule: rule)
        }
    }

    private func toggleExpanded(_ profileID: UUID) {
        if expandedProfileIDs.contains(profileID) {
            expandedProfileIDs.remove(profileID)
        } else {
            expandedProfileIDs.insert(profileID)
        }
    }

    private var notificationButtonTitle: String {
        switch model.notificationAuthorizationState {
        case .denied:
            "Open Settings"
        case .authorized, .provisional, .ephemeral:
            "Enabled"
        case .unknown, .notDetermined:
            "Enable"
        }
    }

    private var notificationButtonImage: String {
        switch model.notificationAuthorizationState {
        case .denied:
            "gear"
        case .authorized, .provisional, .ephemeral:
            "checkmark.circle"
        case .unknown, .notDetermined:
            "bell.badge"
        }
    }
}

private struct NotificationProfileSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let profile: ProviderProfile
    let accountName: String
    let alerts: [AppModel.AvailableAlert]
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    let onToggleRuleEnabled: (AlertRule, Bool) -> Void
    let onEditRule: (AlertRule) -> Void

    var body: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: onToggleExpanded) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: accountName)
                                .font(.headline)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(accountName)

                            Text(summaryLine)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        if profile.status != .active { StatusPill(status: profile.status) }

                        DisclosureChevron(expanded: isExpanded)
                    }
                    .contentShape(Rectangle())
                }
                .disclosureFeedback(isExpanded)

                if isExpanded {
                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        if alerts.isEmpty {
                            Text("No alert rules.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(alerts) { alert in
                                NotificationRuleRow(
                                    rule: alert.rule,
                                    windowLabel: alert.windowLabel,
                                    onToggleEnabled: { enabled in
                                        onToggleRuleEnabled(alert.rule, enabled)
                                    },
                                    onEdit: {
                                        onEditRule(alert.rule)
                                    }
                                )
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .animation(reduced ? nil : LigentsMotion.reveal, value: isExpanded)
    }

    private var summaryLine: String {
        let rules = alerts.map(\.rule)
        guard !rules.isEmpty else { return "No alerts" }
        if rules.count == 1 { return rules[0].enabled ? "1 alert enabled" : "1 alert disabled" }
        return "\(rules.filter(\.enabled).count) of \(rules.count) alerts enabled"
    }
}

private struct NotificationRuleRow: View {
    let rule: AlertRule
    let windowLabel: String
    let onToggleEnabled: (Bool) -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(windowLabel) · \(triggerSummary)")
                    .font(.body.weight(.medium))
                Text(rule.soundName).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Edit…", action: onEdit)
                .accessibilityLabel("Edit \(windowLabel) alert")
            Toggle("\(windowLabel), \(triggerSummary)", isOn: Binding(
                get: { rule.enabled }, set: { onToggleEnabled($0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .controlSize(.small)
        .padding(.vertical, 2)
    }

    private var triggerSummary: String {
        switch rule.triggerType {
        case .belowPercent:
            rule.thresholdPercent.map { "Below \(Int($0.rounded()))%" } ?? "Below threshold"
        case .beforeReset:
            rule.minutesBeforeReset.map { "\($0) min before reset" } ?? "Before reset"
        case .onExhausted:
            "Limit reached"
        case .onRestored:
            "Usage restored"
        }
    }
}
