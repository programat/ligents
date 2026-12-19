import Foundation

struct DesktopIdentity: Codable, Equatable, Hashable, Sendable {
    let user: String
    let workspace: String
}

struct DesktopBinding: Codable, Equatable, Sendable {
    let identity: DesktopIdentity
    let email: String
}

// An explicitly linked identity selects a local sign-in. A file match
// alone cannot prove which account a running client uses for requests.
struct DesktopAccountResolver {
    private(set) var generation: UInt64 = 0
    private(set) var confirmed: DesktopIdentity?
    private(set) var bindings: [UUID: DesktopBinding] = [:]

    mutating func restore(_ saved: [UUID: DesktopBinding]) {
        bindings = saved.filter { entry in
            !entry.value.email.isEmpty && !entry.value.identity.user.isEmpty &&
            !entry.value.identity.workspace.isEmpty &&
            saved.values.filter { $0.identity == entry.value.identity }.count == 1
        }
        invalidate()
    }

    @discardableResult
    mutating func invalidate() -> UInt64 {
        generation += 1
        confirmed = nil
        return generation
    }

    mutating func receive(_ identity: DesktopIdentity?, generation request: UInt64) {
        guard request == generation else { return }
        confirmed = identity
    }

    mutating func link(_ identity: DesktopIdentity, email: String, to profile: ProviderProfile,
                       consent: Bool) -> Bool {
        guard consent, profile.provider == .codex, !identity.user.isEmpty, !identity.workspace.isEmpty,
              !email.isEmpty, profile.email == email,
              !bindings.contains(where: { $0.key != profile.id && $0.value.identity == identity }) else {
            return false
        }
        bindings[profile.id] = DesktopBinding(identity: identity, email: email)
        invalidate()
        return true
    }

    mutating func revoke(_ id: UUID) {
        bindings[id] = nil
        invalidate()
    }

    func matches(_ profile: ProviderProfile) -> Bool {
        guard profile.provider == .codex, let binding = bindings[profile.id] else { return false }
        return binding.email == profile.email
    }

    func active(in profiles: [ProviderProfile]) -> UUID? {
        guard let confirmed else { return nil }
        let matches = profiles.filter { self.matches($0) && bindings[$0.id]?.identity == confirmed }
        return matches.count == 1 ? matches.first?.id : nil
    }
}

enum MenuMetric: String {
    case automatic, session, weekly
}

struct MenuBarState {
    static let interval: TimeInterval = 90
    static let preference = "menu.remainingWindow"

    struct Reading {
        let text: String
        let issue: String?
        let reset: Date?
        let minutes: Double?
        var percent: Double? = nil

        static func unknown(_ reason: String) -> Self {
            Self(text: "—", issue: reason, reset: nil, minutes: nil)
        }

        var resetDescription: String {
            if let reset { return "Resets \(DisplayFormatters.resetLabel(for: reset))" }
            return issue ?? "Reset unknown"
        }

        func duration(_ fallback: String) -> String {
            DisplayFormatters.limitDuration(minutes, fallback: fallback)
        }
    }

    let profiles: [ProviderProfile]
    let windows: [UsageWindow]
    let desktop: DesktopAccountResolver
    let online: Bool
    let now: Date
    let switching: Bool
    let supported: Bool
    var metric: UsageWindowKind

    var active: ProviderProfile? {
        guard !switching, let id = desktop.active(in: profiles) else { return nil }
        return profiles.first { $0.id == id }
    }

    var targets: [ProviderProfile] {
        guard supported, let active else { return [] }
        return profiles.filter { $0.id != active.id && $0.status == .active && desktop.matches($0) }
    }

    var indicator: Reading {
        if switching { return .unknown("Verifying Desktop sign-in…") }
        if !online { return .unknown("Offline") }
        guard let active else {
            return .unknown(supported ? (desktop.bindings.isEmpty ? "Use saved profiles" : "Check Desktop sign-in") :
                "Monitoring only")
        }
        return read(active, metric)
    }

    var accessibility: String {
        let value = indicator
        let detail = value.issue ?? "\(value.duration(metric.displayName)), \(value.text) left, resets \(DisplayFormatters.resetLabel(for: value.reset))"
        return "Ligents, \(active?.menuName(among: profiles) ?? "Codex"), \(detail)"
    }

    private func window(_ profile: ProviderProfile, _ kind: UsageWindowKind) -> UsageWindow? {
        windows.filter({
            $0.profileId == profile.id && $0.kind == kind &&
                ProfileInsights.isMainCodexWindow($0)
        }).max(by: { $0.observedAt < $1.observedAt })
    }

    func kinds(for profile: ProviderProfile) -> [UsageWindowKind] {
        [UsageWindowKind.session, .weekly].filter { window(profile, $0) != nil }
    }

    enum CreditStyle { case overview, compact, detail }

    func creditLabel(for profile: ProviderProfile, style: CreditStyle = .detail,
                     locale: Locale = .autoupdatingCurrent) -> String? {
        guard online, profile.status == .active || profile.status == .syncing,
              let sync = profile.lastSuccessfulSyncAt,
              (0..<(Self.interval * 2)).contains(now.timeIntervalSince(sync)),
              let balance = profile.credits else { return nil }
        switch balance {
        case .unlimited: return style == .compact ? "∞ credits" : "Unlimited credits"
        case .amount(let amount):
            let compact = style == .compact
            let unit = compact ? "cr" : "credits"
            let minimum = Decimal(1) / 100
            if amount > 0 && amount < minimum {
                return "<\(minimum.formatted(.number.locale(locale))) \(unit)"
            }
            let digits = style == .detail || amount < 100 ? 2 : 0
            let number = amount.formatted(.number.locale(locale).precision(.fractionLength(0...digits)))
            if compact && number.count > 9 {
                let short = amount.formatted(.number.locale(locale).notation(.compactName)
                    .precision(.significantDigits(1...3)))
                return "≈\(short) cr"
            }
            return "\(number) \(number == "1" && !compact ? "credit" : unit)"
        }
    }

    func accountLabel(for profile: ProviderProfile) -> String {
        let limits = kinds(for: profile).map { kind in
            let value = read(profile, kind)
            let name = value.duration(kind.displayName)
            let remaining = value.issue ?? "\(value.text) remaining"
            if value.reset == nil, value.issue != nil { return "\(name), \(remaining)" }
            return "\(name), \(remaining), \(value.resetDescription)"
        }
        let status = active?.id == profile.id ? "selected local sign-in" : profile.status.displayName
        let metadata = [profile.planLabel, creditLabel(for: profile)].compactMap { $0 }
        return ([profile.menuName(among: profiles), status] + metadata + limits)
            .joined(separator: ", ")
    }

    func summary(for profile: ProviderProfile) -> String {
        kinds(for: profile).map { kind in
            let reading = read(profile, kind)
            return "\(reading.duration(kind.displayName)) \(reading.text)"
        }.joined(separator: "  ·  ")
    }

    func read(_ profile: ProviderProfile, _ kind: UsageWindowKind) -> Reading {
        guard online else { return .unknown("Offline") }
        guard profile.status == .active || profile.status == .syncing else {
            return .unknown(profile.status.displayName)
        }
        guard let window = window(profile, kind) else { return .unknown("Window unavailable") }
        let age = now.timeIntervalSince(window.observedAt)
        guard age >= 0, age < Self.interval * 2, window.state != .stale,
              window.resetsAt.map({ $0 > now }) ?? true else { return .unknown("Expired. Refresh limits.") }
        guard window.state != .unknown, let value = window.remainingPercent ?? window.usedPercent.map({ 100 - $0 }),
              (0...100).contains(value) else {
            return Reading(text: "—", issue: "Usage unknown", reset: window.resetsAt, minutes: window.durationMinutes)
        }
        return Reading(text: value > 0 && value < 1 ? "<1%" : "\(Int(value))%",
                       issue: nil, reset: window.resetsAt, minutes: window.durationMinutes, percent: value)
    }

    func menuProfiles(pins: [UUID], pinnedOnly: Bool) -> [ProviderProfile] {
        let pinned = pins.compactMap { id in profiles.first { $0.id == id } }
        guard !pinned.isEmpty else { return profiles }
        if pinnedOnly { return pinned }
        return pinned + profiles.filter { !pins.contains($0.id) }
    }
}
