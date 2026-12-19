import Foundation

enum Provider: String, Codable, CaseIterable, Identifiable {
    case codex
    // Preserve the original serialized keys when users save older profiles.
    case legacy = "claude"

    var id: String { rawValue }
    var displayName: String { self == .codex ? "Codex" : "Unsupported" }
    var defaultProfileName: String { "\(displayName) Profile" }
    var systemImage: String { "sparkles" }
    var logoResourceName: String { self == .codex ? "codex" : "" }
    var usesTemplateLogo: Bool { true }
    var defaultConnectionType: ConnectionType { self == .codex ? .codexManagedOAuth : .legacy }
    var initialStatus: ProfileStatus { self == .codex ? .authRequired : .degraded }
    var defaultLastError: String? { self == .codex ? "Connect this profile with Codex managed OAuth." : nil }
}

enum ProfileStatus: String, Codable, CaseIterable {
    case authenticating
    case active
    case authRequired
    case syncing
    case degraded
    case error
    case disabled

    var displayName: String {
        switch self {
        case .authenticating:
            "Authenticating"
        case .active:
            "Active"
        case .authRequired:
            "Auth Required"
        case .syncing:
            "Syncing"
        case .degraded:
            "Degraded"
        case .error:
            "Error"
        case .disabled:
            "Disabled"
        }
    }
}

enum ConnectionType: String, Codable, CaseIterable {
    case codexManagedOAuth
    case legacy = "claudeSubscriptionOAuth"
    case browserSessionObserver

    var displayName: String {
        switch self {
        case .codexManagedOAuth:
            "Codex Managed OAuth"
        case .legacy:
            "Unsupported"
        case .browserSessionObserver:
            "Browser Session Observer"
        }
    }
}

enum CreditBalance: Codable, Equatable, Sendable {
    case amount(Decimal)
    case unlimited
}

struct ProviderProfile: Codable, Identifiable, Equatable {
    var id: UUID
    var provider: Provider
    var displayName: String
    var email: String? {
        didSet { if email != oldValue { credits = nil } }
    }
    var planType: String?

    func menuName(among profiles: [ProviderProfile]) -> String {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty && name != provider.defaultProfileName { return name }
        return notificationName(among: profiles)
    }

    private var notificationLogin: String? {
        guard let email = email?.trimmingCharacters(in: .whitespacesAndNewlines),
              let at = email.lastIndex(of: "@"), at != email.startIndex,
              email.index(after: at) != email.endIndex else { return nil }
        return String(email[..<at])
    }

    func notificationName(among profiles: [ProviderProfile]) -> String {
        let others = profiles.filter { $0.id != id && $0.provider == provider }
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = name.isEmpty ? provider.displayName : name
        let uniqueFallback = "\(fallback) · \(id.uuidString.prefix(6))"
        guard let login = notificationLogin, let email else {
            return others.contains { $0.notificationLogin == nil && $0.displayName == displayName }
                ? uniqueFallback : fallback
        }
        let matches = others.filter { $0.notificationLogin?.lowercased() == login.lowercased() }
        guard !matches.isEmpty else { return login }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if matches.contains(where: { $0.email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == address.lowercased() }) {
            return "\(login) · \(id.uuidString.prefix(6))"
        }
        return address
    }

    var planLabel: String? {
        Self.planLabel(planType)
    }

    static func planLabel(_ raw: String?) -> String? {
        guard let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, name.lowercased() != "unknown" else { return nil }
        if name == name.lowercased() {
            return name.replacingOccurrences(of: "_", with: " ").capitalized
        }
        return name
    }

    var status: ProfileStatus
    var connectionType: ConnectionType
    var storageNamespace: String
    var createdAt: Date
    var updatedAt: Date
    var lastSuccessfulSyncAt: Date?
    var lastError: String?
    var credits: CreditBalance?
}
