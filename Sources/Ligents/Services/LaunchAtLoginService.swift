import ServiceManagement

struct LaunchAtLoginService {
    private var service: SMAppService {
        SMAppService.mainApp
    }

    func currentState(errorMessage: String? = nil) -> LaunchAtLoginState {
        LaunchAtLoginState(
            status: LaunchAtLoginStatus(serviceStatus: service.status),
            errorMessage: errorMessage
        )
    }

    func setRegistered(_ registered: Bool) throws {
        if registered {
            try registerIfNeeded()
        } else {
            try unregisterIfNeeded()
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func registerIfNeeded() throws {
        switch service.status {
        case .enabled, .requiresApproval:
            return
        case .notRegistered, .notFound:
            try service.register()
        @unknown default:
            try service.register()
        }
    }

    private func unregisterIfNeeded() throws {
        switch service.status {
        case .notRegistered, .notFound:
            return
        case .enabled, .requiresApproval:
            try service.unregister()
        @unknown default:
            try service.unregister()
        }
    }
}

private extension LaunchAtLoginStatus {
    init(serviceStatus: SMAppService.Status) {
        switch serviceStatus {
        case .notRegistered:
            self = .notRegistered
        case .enabled:
            self = .enabled
        case .requiresApproval:
            self = .requiresApproval
        case .notFound:
            self = .notFound
        @unknown default:
            self = .unknown
        }
    }
}
