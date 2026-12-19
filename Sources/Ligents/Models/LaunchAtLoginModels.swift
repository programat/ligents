enum LaunchAtLoginStatus: Equatable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
    case unknown

    var displayName: String {
        switch self {
        case .notRegistered:
            "Off"
        case .enabled:
            "Enabled"
        case .requiresApproval:
            "Needs Approval"
        case .notFound:
            "Off"
        case .unknown:
            "Unknown"
        }
    }

    var systemImage: String {
        switch self {
        case .notRegistered:
            "power"
        case .enabled:
            "checkmark.circle"
        case .requiresApproval:
            "exclamationmark.triangle"
        case .notFound, .unknown:
            "questionmark.circle"
        }
    }

    var isEnabled: Bool {
        self == .enabled
    }

    var canUseToggle: Bool {
        switch self {
        case .notRegistered, .enabled, .notFound:
            true
        case .requiresApproval, .unknown:
            false
        }
    }
}

struct LaunchAtLoginState: Equatable {
    var status: LaunchAtLoginStatus
    var errorMessage: String?

    static let unknown = LaunchAtLoginState(
        status: .unknown,
        errorMessage: nil
    )
}
