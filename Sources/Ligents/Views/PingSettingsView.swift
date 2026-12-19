import SwiftUI

private enum ReadinessLayout {
    static let contentMaxWidth: CGFloat = SettingsLayout.wideContentMaxWidth
    static let stackSpacing: CGFloat = SettingsLayout.stackSpacing
    static let cardPadding: CGFloat = SettingsLayout.cardPadding
    static let sectionPadding: CGFloat = SettingsLayout.sectionPadding
    static let cardCornerRadius: CGFloat = SettingsLayout.cardCornerRadius
    static let innerCornerRadius: CGFloat = SettingsLayout.rowCornerRadius
}

struct PingSettingsView: View {
    @Bindable var model: AppModel
    @Binding var selection: SettingsSection?
    @State private var showsSuggestionSheet = false
    @State var expandedProfileIDs: Set<UUID> = []

    private var codexProfiles: [ProviderProfile] {
        model.codexProfiles
            .sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
    }

    private var wakeSuggestion: WakeScheduleCommandSuggestion? {
        model.nextWakeScheduleSuggestion()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(title: "Readiness") {
                if !codexProfiles.isEmpty {
                    Button("Quick Setup", systemImage: "wand.and.stars") {
                        showsSuggestionSheet = true
                    }
                }
            }

            Divider()

            if codexProfiles.isEmpty {
                ContentUnavailableView {
                    Label("No Codex Profiles", systemImage: "wave.3.right.circle")
                } description: {
                    Text("Add a Codex profile to enable keep-ready.")
                } actions: {
                    Button("Open Profiles") {
                        selection = .profiles
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: ReadinessLayout.stackSpacing) {
                        ForEach(codexProfiles) { profile in
                            PingProfileCard(
                                model: model,
                                profile: profile,
                                isExpanded: expandedProfileIDs.contains(profile.id),
                                onToggleExpanded: {
                                    toggleExpanded(profile.id)
                                }
                            )
                        }
                        if let wakeSuggestion { WakeCommandCard(suggestion: wakeSuggestion) }
                    }
                    .frame(maxWidth: ReadinessLayout.contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, SettingsLayout.horizontalPadding)
                    .padding(.vertical, SettingsLayout.verticalPadding)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: $showsSuggestionSheet) {
            PingSuggestionSheet(model: model, profiles: codexProfiles)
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

private struct PingProfileCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Bindable var model: AppModel
    let profile: ProviderProfile
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    @State private var showsReliabilityDetails = false

    private var settings: PingAutomationSettings {
        model.pingSettings(for: profile)
    }

    private var plan: PingSchedulePlan {
        model.pingPlan(for: profile)
    }

    private var lastExecution: PingExecutionRecord? {
        model.latestPingExecution(for: profile.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onToggleExpanded) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.displayName).lineLimit(1).truncationMode(.middle)
                            .font(.headline)

                        Text(headerSummary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer()

                    if profile.status != .active { StatusPill(status: profile.status) }

                    DisclosureChevron(expanded: isExpanded)
                }
                .contentShape(Rectangle())
            }
            .disclosureFeedback(isExpanded)

            if isExpanded {
                Divider()
                HStack {
                    toggleBar
                    Spacer()
                    Button("Ping Now") { model.runPingNow(for: profile) }
                        .disabled(profile.status == .disabled)
                }
                .controlSize(.small)
                scheduleSection
                statusSection
            }
        }
        .animation(reduced ? nil : LigentsMotion.reveal, value: isExpanded)
        .padding(ReadinessLayout.cardPadding)
        .background(SettingsLayout.cardFill, in: RoundedRectangle(cornerRadius: ReadinessLayout.cardCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: ReadinessLayout.cardCornerRadius)
                .strokeBorder(DashboardPalette.hairline, lineWidth: 1)
        }
    }

    private var toggleBar: some View {
        Toggle("Scheduled pings", isOn: binding(for: \.enabled))
            .toggleStyle(.switch)
    }

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    readyTimeBlock

                    Divider()
                        .frame(height: 48)

                    leadTimeBlock
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                VStack(alignment: .leading, spacing: 12) {
                    readyTimeBlock
                    leadTimeBlock
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    dayLabel
                        .frame(width: 64, alignment: .leading)

                    daySelection
                }

                VStack(alignment: .leading, spacing: 8) {
                    dayLabel
                    daySelection
                }
            }
        }
        .padding(ReadinessLayout.sectionPadding)
        .background(SettingsLayout.sectionFill, in: RoundedRectangle(cornerRadius: ReadinessLayout.innerCornerRadius))
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let readyAt = plan.readyAt {
                PlanRow(label: "Ready by", value: DisplayFormatters.resetLabel(for: readyAt))
            }

            if let lastExecution {
                PlanRow(
                    label: "Last run",
                    value: "\(lastExecution.status.displayName) • \(DisplayFormatters.syncTimestampLabel(for: lastExecution.finishedAt))"
                )

                Text(lastExecution.message)
                    .font(.caption)
                    .foregroundStyle(lastExecution.status == .failed ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                PlanRow(label: "Last run", value: "No pings yet")
            }

            reliabilityDisclosure
        }
        .padding(ReadinessLayout.sectionPadding)
        .background(SettingsLayout.sectionFill, in: RoundedRectangle(cornerRadius: ReadinessLayout.innerCornerRadius))
        .disabled(!settings.enabled)
    }

    private var selectedWeekdays: [Int] {
        settings.weekdays
    }

    private var reliabilityDisclosure: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggleReliabilityDetails) {
                HStack(spacing: 8) {
                    DisclosureChevron(expanded: showsReliabilityDetails)

                    Text("Wake & Reliability")
                        .foregroundStyle(.primary)

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .disclosureFeedback(showsReliabilityDetails)

            if showsReliabilityDetails {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Catch up after wake", isOn: binding(for: \.catchUpAfterWake))
                        .toggleStyle(.checkbox)

                    Toggle("Prevent idle sleep near ping", isOn: binding(for: \.preventIdleSleep))
                        .toggleStyle(.checkbox)

                    if let resetAt = plan.predictedResetAt {
                        PlanRow(label: "Predicted reset", value: DisplayFormatters.resetLabel(for: resetAt))
                    }

                    if let currentResetAt = plan.currentResetAt {
                        PlanRow(label: "Current reset", value: DisplayFormatters.resetLabel(for: currentResetAt))
                    }

                    Text(sleepFootnote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 22)
                .transition(.opacity)
            }
        }
        .animation(reduced ? nil : LigentsMotion.reveal, value: showsReliabilityDetails)
    }

    private var readyTimeBinding: Binding<Date> {
        Binding(
            get: {
                dateForTime(minutesAfterMidnight: settings.readyMinutesAfterMidnight)
            },
            set: { newValue in
                var updated = settings
                updated.readyMinutesAfterMidnight = minutesAfterMidnight(from: newValue)
                model.updatePingSettings(updated)
            }
        )
    }

    private var headerSummary: String {
        switch plan.state {
        case .due:
            return "Ping due now"
        case .scheduled:
            if let pingAt = plan.pingAt {
                return "Next ping \(DisplayFormatters.resetLabel(for: pingAt))."
            }
            return plan.summary
        case .alreadyCovered:
            return "Ready for the next work slot"
        case .disabled, .unsupported:
            return plan.summary
        }
    }

    private var sleepFootnote: String {
        "Missed pings resume after wake."
    }

    private var readyTimeBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ready by")
                .font(.caption)
                .foregroundStyle(.secondary)

            DatePicker(
                "Ready by",
                selection: readyTimeBinding,
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()
            .frame(width: 90, alignment: .leading)
        }
    }

    private var leadTimeBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Lead time")
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker("Lead Time", selection: binding(for: \.leadTimeMinutes)) {
                ForEach(PingAutomationSettings.supportedLeadTimes, id: \.self) { minutes in
                    Text(leadTitle(minutes: minutes))
                        .tag(minutes)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dayLabel: some View {
        Text("Days")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var daySelection: some View {
        DaySelectionBar(
            selectedWeekdays: Set(selectedWeekdays),
            onToggle: toggleWeekday
        )
    }


    private func binding<Value>(
        for keyPath: WritableKeyPath<PingAutomationSettings, Value>
    ) -> Binding<Value> {
        Binding(
            get: {
                model.pingSettings(for: profile)[keyPath: keyPath]
            },
            set: { newValue in
                var updated = model.pingSettings(for: profile)
                updated[keyPath: keyPath] = newValue
                model.updatePingSettings(updated)
            }
        )
    }

    private func toggleWeekday(_ weekday: Int) {
        var updated = settings
        var weekdays = Set(updated.weekdays)

        if weekdays.contains(weekday) {
            weekdays.remove(weekday)
        } else {
            weekdays.insert(weekday)
        }

        updated.weekdays = Array(weekdays).sorted()
        model.updatePingSettings(updated)
    }

    private func toggleReliabilityDetails() {
        showsReliabilityDetails.toggle()
    }

    private func leadTitle(minutes: Int) -> String {
        switch minutes {
        case 120:
            "2h"
        case 150:
            "2.5h"
        case 180:
            "3h"
        case 210:
            "3.5h"
        default:
            "\(minutes)m"
        }
    }

    private func dateForTime(minutesAfterMidnight: Int) -> Date {
        Calendar.autoupdatingCurrent.startOfDay(for: .now)
            .addingTimeInterval(TimeInterval(minutesAfterMidnight * 60))
    }

    private func minutesAfterMidnight(from date: Date) -> Int {
        let components = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}

private struct PlanRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .leading)

            Text(value)
                .foregroundStyle(.primary)

            Spacer(minLength: 0)
        }
        .font(.callout)
    }
}

private struct WakeCommandCard: View {
    let suggestion: WakeScheduleCommandSuggestion
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                Button { expanded.toggle() } label: {
                    HStack {
                        Text("Wake Mac").font(.headline)
                        Text(DisplayFormatters.resetLabel(for: suggestion.wakeAt))
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        DisclosureChevron(expanded: expanded)
                    }
                    .contentShape(Rectangle())
                }
                .disclosureFeedback(expanded)
                if expanded {
                    Divider()
                    Text("Run Install in Terminal to schedule one wake for \(suggestion.profileName). Remove cancels that event.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    command("Install", suggestion.installCommand)
                    command("Remove", suggestion.removeCommand)
                    command("Inspect", suggestion.inspectCommand)
                }
            }
            .animation(reduced ? nil : LigentsMotion.reveal, value: expanded)
        }
    }

    private func command(_ title: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.callout).frame(width: 54, alignment: .leading)
            Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            CopyValueButton(value: text, label: "Copy \(title.lowercased()) command")
        }
    }
}
