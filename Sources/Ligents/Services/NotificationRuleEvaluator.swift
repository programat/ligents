import Foundation

struct NotificationRuleEvaluationResult {
    var events: [NotificationEvent]
    var dedupStates: [NotificationDedupState]
}

extension UsageWindow {
    var alertLabel: String {
        DisplayFormatters.limitDuration(durationMinutes, fallback: kind.displayName)
    }
}

struct NotificationRuleEvaluator {
    // Extra model quotas and retained display windows are not subscription limits.
    static func availableWindows(for profileID: UUID, in windows: [UsageWindow]) -> [UsageWindowKind: UsageWindow] {
        let main = windows.filter {
            $0.profileId == profileID && ProfileInsights.isMainCodexWindow($0) &&
                $0.state != .stale && ($0.kind == .session || $0.kind == .weekly)
        }
        return Dictionary(grouping: main, by: \.kind)
            .compactMapValues { $0.max { $0.observedAt < $1.observedAt } }
    }

    func evaluate(
        profile: ProviderProfile,
        profiles: [ProviderProfile] = [],
        previousWindows: [UsageWindow],
        newWindows: [UsageWindow],
        rules: [AlertRule],
        existingDedupStates: [NotificationDedupState]
    ) -> NotificationRuleEvaluationResult {
        guard profile.status == .active else {
            return NotificationRuleEvaluationResult(events: [], dedupStates: existingDedupStates)
        }
        let accountName = profile.notificationName(among: profiles)
        let previousByKind = Self.availableWindows(for: profile.id, in: previousWindows)
        let newByKind = Self.availableWindows(for: profile.id, in: newWindows)
        var dedupMap = Dictionary(uniqueKeysWithValues: existingDedupStates
            .filter { newByKind[$0.windowKind] != nil }
            .map { (dedupKey(profileId: $0.profileId, windowKind: $0.windowKind), $0) })
        var events: [NotificationEvent] = []

        for rule in rules where rule.enabled && rule.profileId == profile.id {
            guard let newWindow = newByKind[rule.windowKind] else {
                continue
            }

            let previousWindow = previousByKind[rule.windowKind]
            let key = dedupKey(profileId: profile.id, windowKind: rule.windowKind)
            let previousDedup = dedupMap[key] ?? NotificationDedupState(
                profileId: profile.id,
                windowKind: rule.windowKind,
                lastState: previousWindow?.state ?? .unknown,
                lastRemainingPercentBucket: previousWindow?.remainingPercent.map(bucketizePercent),
                lastBeforeResetBucket: previousWindow?.resetsAt.flatMap(bucketizeMinutesUntilReset)
            )

            let currentRemainingBucket = newWindow.remainingPercent.map(bucketizePercent)
            let currentBeforeResetBucket = newWindow.resetsAt.flatMap(bucketizeMinutesUntilReset)

            if let event = makeEvent(
                profile: profile,
                accountName: accountName,
                window: newWindow,
                previousWindow: previousWindow,
                rule: rule,
                previousDedup: previousDedup,
                currentRemainingBucket: currentRemainingBucket,
                currentBeforeResetBucket: currentBeforeResetBucket
            ) {
                events.append(event)
            }

            dedupMap[key] = NotificationDedupState(
                profileId: profile.id,
                windowKind: rule.windowKind,
                lastState: newWindow.state,
                lastRemainingPercentBucket: currentRemainingBucket,
                lastBeforeResetBucket: currentBeforeResetBucket
            )
        }

        return NotificationRuleEvaluationResult(
            events: events,
            dedupStates: Array(dedupMap.values)
                .sorted { lhs, rhs in
                    if lhs.profileId == rhs.profileId {
                        return lhs.windowKind.rawValue < rhs.windowKind.rawValue
                    }
                    return lhs.profileId.uuidString < rhs.profileId.uuidString
                }
        )
    }

    private func makeEvent(
        profile: ProviderProfile,
        accountName: String,
        window: UsageWindow,
        previousWindow: UsageWindow?,
        rule: AlertRule,
        previousDedup: NotificationDedupState,
        currentRemainingBucket: Int?,
        currentBeforeResetBucket: Int?
    ) -> NotificationEvent? {
        switch rule.triggerType {
        case .belowPercent:
            guard let thresholdPercent = rule.thresholdPercent,
                  let remainingPercent = window.remainingPercent,
                  remainingPercent <= thresholdPercent
            else {
                return nil
            }

            let thresholdBucket = bucketizePercent(thresholdPercent)
            guard previousDedup.lastRemainingPercentBucket.map({ $0 > thresholdBucket }) ?? true else {
                return nil
            }

            return NotificationEvent(
                id: "\(profile.id.uuidString)-\(window.kind.rawValue)-below-\(thresholdBucket)",
                profileId: profile.id,
                profileName: accountName,
                windowKind: window.kind,
                kind: .belowPercent,
                title: "\(accountName) running low",
                body: "\(window.alertLabel) remaining is \(Int(remainingPercent.rounded()))%.",
                soundName: rule.soundName
            )

        case .beforeReset:
            guard let minutesBeforeReset = rule.minutesBeforeReset,
                  let resetsAt = window.resetsAt,
                  let currentBucket = currentBeforeResetBucket,
                  currentBucket <= minutesBeforeReset
            else {
                return nil
            }

            guard previousDedup.lastBeforeResetBucket.map({ $0 > minutesBeforeReset }) ?? true else {
                return nil
            }

            return NotificationEvent(
                id: "\(profile.id.uuidString)-\(window.kind.rawValue)-reset-\(currentBucket)",
                profileId: profile.id,
                profileName: accountName,
                windowKind: window.kind,
                kind: .beforeReset,
                title: "\(accountName) resets soon",
                body: "\(window.alertLabel) resets at \(DisplayFormatters.resetLabel(for: resetsAt)).",
                soundName: rule.soundName
            )

        case .onExhausted:
            guard previousDedup.lastState != .exhausted, window.state == .exhausted else {
                return nil
            }

            return NotificationEvent(
                id: "\(profile.id.uuidString)-\(window.kind.rawValue)-exhausted",
                profileId: profile.id,
                profileName: accountName,
                windowKind: window.kind,
                kind: .onExhausted,
                title: "\(accountName) exhausted",
                body: "\(window.alertLabel) limit is exhausted.",
                soundName: rule.soundName
            )

        case .onRestored:
            let previousState = previousWindow?.state ?? previousDedup.lastState
            guard previousState == .exhausted,
                  window.state != .exhausted,
                  window.state != .unknown,
                  window.state != .stale
            else {
                return nil
            }

            return NotificationEvent(
                id: "\(profile.id.uuidString)-\(window.kind.rawValue)-restored",
                profileId: profile.id,
                profileName: accountName,
                windowKind: window.kind,
                kind: .onRestored,
                title: "\(accountName) restored",
                body: "\(window.alertLabel) is available again.",
                soundName: rule.soundName
            )
        }
    }

    private func dedupKey(profileId: UUID, windowKind: UsageWindowKind) -> String {
        "\(profileId.uuidString)-\(windowKind.rawValue)"
    }

    private func bucketizePercent(_ value: Double) -> Int {
        Int(value.rounded(.down))
    }

    private func bucketizeMinutesUntilReset(_ date: Date) -> Int? {
        let minutes = Int(date.timeIntervalSinceNow / 60)
        return minutes >= 0 ? minutes : nil
    }
}
