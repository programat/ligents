import Foundation
import Network

struct SwitchRequest: Equatable, Identifiable {
    let id = UUID()
    let source: ProviderProfile
    let destination: ProviderProfile
    let generation: UInt64
    var sourceBinding: DesktopBinding?
    var destinationBinding: DesktopBinding?
}

enum SwitchPhase: String {
    case checking = "Checking account"
    case restarting = "Changing sign-in"
    case verifying = "Checking local sign-in"
    case recovering = "Restoring previous sign-in"
}

enum SwitchOutcome {
    case verified(DesktopIdentity)
    case refused(SwitchBlock)
    case restored(DesktopIdentity)
    case unknown
}

@MainActor
protocol DesktopConnection: AnyObject {
    func currentIdentity() async -> DesktopIdentity?
    func perform(_ request: SwitchRequest, phase: @escaping @MainActor (SwitchPhase) -> Void) async -> SwitchOutcome
}

@MainActor @Observable
final class DesktopSession {
    private let defaults: UserDefaults?
    private static let bindingsKey = "desktop.linkedProfiles.v1"
    var readyToSwitch: (SwitchRequest) -> Bool = { _ in true }
    var manualMode: Bool { defaults != nil }
    private let connection: (any DesktopConnection)?
    let savedProfiles: SavedProfiles?
    private let vault: any DesktopVault
    private(set) var connectionHint: String?
    private(set) var needsReview = false
    private var resolver: DesktopAccountResolver
    private(set) var request: SwitchRequest?
    private(set) var phase: SwitchPhase?
    @ObservationIgnored private var clearSuccess: Task<Void, Never>?
    private(set) var message: String? {
        didSet { clearSuccess?.cancel() }
    }
    private(set) var retryTarget: UUID?
    private(set) var online = true
    private let path = NWPathMonitor()
    private(set) var now = Date.now

    init(connection: (any DesktopConnection)? = nil, resolver: DesktopAccountResolver = .init(),
         savedProfiles: SavedProfiles? = nil, vault: any DesktopVault = KeychainDesktopVault(),
         defaults: UserDefaults? = nil) {
        self.defaults = defaults
        self.savedProfiles = savedProfiles
        self.vault = vault
        self.connection = connection
        self.resolver = resolver
        if let data = defaults?.data(forKey: Self.bindingsKey),
           let links = try? JSONDecoder().decode([UUID: DesktopBinding].self, from: data) {
            self.resolver.restore(links)
        }
    }

    private func persistBindings() {
        defaults?.set(try? JSONEncoder().encode(resolver.bindings), forKey: Self.bindingsKey)
    }

    // Only identities are retained here. Resolve the current grant under
    // the switch lease, since monitoring can refresh it after enrollment.
    func useSavedProfiles(_ profiles: [ProviderProfile], consent: Bool) {
        guard consent, let savedProfiles, phase == nil, request == nil else { return }
        let candidates = profiles.filter { $0.provider == .codex && $0.status == .active }
        let entries = candidates.compactMap { profile -> (ProviderProfile, DesktopBinding)? in
            guard let binding = try? savedProfiles.binding(profile) else { return nil }
            return (profile, binding)
        }
        var updated = resolver
        var count = 0
        for (profile, binding) in entries {
            guard entries.filter({ $0.1.identity == binding.identity }).count == 1,
                  updated.bindings[profile.id] == nil,
                  updated.link(binding.identity, email: binding.email, to: profile, consent: consent) else { continue }
            count += 1
        }
        guard count > 0 else {
            message = "No new saved sign-ins. Check the profiles and reconnect expired accounts."
            return
        }
        resolver = updated
        persistBindings()
        retryTarget = nil
        message = entries.count < candidates.count ? SwitchBlock.profile.rawValue : nil
        check()
    }

    @discardableResult
    func unlink(_ profile: UUID) -> Bool {
        guard phase == nil, request == nil else { return false }
        guard resolver.bindings[profile] != nil else { return true }
        if let engine = connection as? DesktopSwitch, engine.isLent(profile) {
            message = "Switch to another profile before removing this login."
            return false
        }
        do {
            try vault.revoke(profile)
            resolver.revoke(profile)
            persistBindings()
            message = "Desktop access removed. Current sign-in unchanged."
            check()
            return true
        } catch {
            message = SwitchBlock.vault.rawValue
            return false
        }
    }

    func start() {
        path.pathUpdateHandler = { [weak self] update in
            let connected = update.status == .satisfied
            Task { @MainActor in
                self?.online = connected
                self?.check()
            }
        }
        path.start(queue: DispatchQueue(label: "Ligents.Path"))
        guard connection != nil else { return }
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.now = .now
            }
        }
    }

    func isLent(_ id: UUID) -> Bool {
        (connection as? DesktopSwitch)?.isLent(id) == true
    }

    func borrowedHome(_ profile: ProviderProfile) throws -> URL? {
        guard let engine = connection as? DesktopSwitch else { return nil }
        return try engine.monitorHome(for: profile, binding: resolver.bindings[profile.id])
    }

    func acknowledge() {
        guard needsReview, request == nil, phase == nil,
              let engine = connection as? DesktopSwitch else { return }
        do {
            try engine.keepCurrent(links: resolver.bindings)
            message = nil
            check()
        } catch { message = (error as? SwitchBlock)?.rawValue ?? SwitchBlock.pending.rawValue }
    }

    func check() {
        now = .now
        guard phase == nil, request == nil, let connection else { return }
        if manualMode && resolver.bindings.isEmpty {
            connectionHint = nil
            needsReview = false
            return
        }
        let ticket = resolver.invalidate()
        Task {
            let response = await connection.currentIdentity()
            guard resolver.generation == ticket else { return }
            if manualMode, let engine = connection as? DesktopSwitch {
                connectionHint = engine.problem?.rawValue
                needsReview = engine.problem == .pending
            }
            resolver.receive(response, generation: ticket)
        }
    }

    func menuSnapshot(_ profiles: [ProviderProfile], _ windows: [UsageWindow], preference: MenuMetric,
                      at date: Date? = nil) -> MenuBarState {
        var state = snapshot(profiles, windows, metric: preference == .weekly ? .weekly : .session, at: date)
        // Only an absent short window qualifies. A stale or failed reading must stay unknown.
        if preference == .automatic, let active = state.active, state.kinds(for: active) == [.weekly] {
            state.metric = .weekly
        }
        return state
    }

    func snapshot(_ profiles: [ProviderProfile], _ windows: [UsageWindow], metric: UsageWindowKind, at date: Date? = nil) -> MenuBarState {
        MenuBarState(profiles: profiles, windows: windows, desktop: resolver, online: online, now: date ?? (connection == nil ? .now : now),
                     switching: phase != nil, supported: connection != nil, metric: metric)
    }

    func propose(_ target: UUID, in profiles: [ProviderProfile]) {
        let state = snapshot(profiles, [], metric: .session)
        guard phase == nil, request == nil, let source = state.active,
              let destination = state.targets.first(where: { $0.id == target }) else { return }
        retryTarget = nil
        message = nil
        request = .init(source: source, destination: destination, generation: resolver.generation,
                        sourceBinding: resolver.bindings[source.id], destinationBinding: resolver.bindings[destination.id])
    }

    func cancel() {
        guard phase == nil else { return }
        request = nil
        retryTarget = nil
        message = nil
    }

    func confirm(in profiles: [ProviderProfile]) async {
        guard let connection, let request, phase == nil else { return }
        let state = snapshot(profiles, [], metric: .session)
        let destination = state.targets.first { $0.id == request.destination.id }
        guard online, request.generation == resolver.generation, request.source.id == state.active?.id,
              destination?.email == request.destination.email, destination?.displayName == request.destination.displayName,
              state.active?.displayName == request.source.displayName else {
            self.request = nil
            message = "Account or connection changed. Review profiles and try again."
            return
        }
        guard readyToSwitch(request) else {
            self.request = nil
            message = "Wait for the profile update to finish, then retry."
            retryTarget = request.destination.id
            return
        }
        phase = .checking
        if savedProfiles != nil {
            for profile in [request.source, request.destination] {
                if let home = try? savedProfiles?.files(profile).home {
                    await CodexClientPool.shared.closeClients(for: home)
                }
            }
        }
        let ticket = resolver.invalidate()
        let result = await connection.perform(request) { [weak self] stage in self?.phase = stage }
        self.request = nil
        phase = nil
        switch result {
        case let .verified(id) where resolver.bindings[request.destination.id]?.identity == id:
            resolver.receive(id, generation: ticket)
            message = manualMode ? "Opened Desktop. Check the account before sending." :
                "Switched to \(request.destination.menuName(among: profiles))"
            guard !manualMode else { return }
            clearSuccess = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                self?.message = nil
            }
        case let .restored(id) where resolver.bindings[request.source.id]?.identity == id:
            resolver.receive(id, generation: ticket)
            retryTarget = request.destination.id
            message = "Switch failed. Restored \(request.source.menuName(among: profiles))."
        case .refused(let reason):
            if [.busy, .timeout, .conflict].contains(reason) { retryTarget = request.destination.id }
            message = reason.rawValue
            check()
        default:
            message = "Check the current sign-in in Desktop, then review Profiles."
            if manualMode { check() }
        }
    }
}
