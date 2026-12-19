import Foundation
import Network

struct SwitchRequest: Equatable, Identifiable {
    let id = UUID()
    let source: ProviderProfile
    let destination: ProviderProfile
    let generation: UInt64
}

enum SwitchPhase: String {
    case checking = "Checking account"
    case restarting = "Restarting Codex"
    case verifying = "Verifying sign-in"
    case recovering = "Restoring previous sign-in"
}

enum SwitchOutcome {
    case verified(DesktopIdentity)
    case refused(SwitchBlock)
    case restored(DesktopIdentity)
    case unknown
}

// The enrollment provider owns a separate, short-lived login client. It must
// stop refreshing credentials before it hands the verified session back.
struct DesktopEnrollment {
    let identity: DesktopIdentity
    let email: String
    let credential: Data
}

@MainActor protocol DesktopEnrollmentProvider {
    func authorize(_ profile: ProviderProfile) async throws -> DesktopEnrollment
}

@MainActor
protocol DesktopConnection: AnyObject {
    func currentIdentity() async -> DesktopIdentity?
    func perform(_ request: SwitchRequest, phase: @escaping @MainActor (SwitchPhase) -> Void) async -> SwitchOutcome
}

@MainActor @Observable
final class DesktopSession {
    // No production tuple is approved. Only isolated tests provide a connection.
    private let connection: (any DesktopConnection)?
    private let enrollment: (any DesktopEnrollmentProvider)?
    private let vault: any DesktopVault
    private(set) var linking: UUID?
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
         enrollment: (any DesktopEnrollmentProvider)? = nil, vault: any DesktopVault = KeychainDesktopVault()) {
        self.enrollment = enrollment
        self.vault = vault
        self.connection = connection
        self.resolver = resolver
    }

    var canEnroll: Bool { connection != nil && enrollment != nil }

    func link(_ profile: ProviderProfile, consent: Bool, current: () -> ProviderProfile?) async {
        guard consent, online, canEnroll, let enrollment, phase == nil, request == nil,
              linking == nil, profile.status == .active, profile.provider == .codex,
              profile.email != nil, resolver.bindings[profile.id] == nil else { return }
        retryTarget = nil
        linking = profile.id
        defer { linking = nil }
        do {
            let grant = try await enrollment.authorize(profile)
            var updated = resolver
            guard let live = current(), live.id == profile.id, live.email == profile.email,
                  live.status == .active, !grant.credential.isEmpty,
                  updated.link(grant.identity, email: grant.email, to: live, consent: consent) else {
                message = SwitchBlock.changed.rawValue
                return
            }
            try vault.store(grant.credential, for: live.id)
            resolver = updated
            message = "Desktop access linked."
            check()
        } catch {
            message = "Couldn’t link Desktop access. Check the account and Keychain."
        }
    }

    @discardableResult
    func unlink(_ profile: UUID) -> Bool {
        guard phase == nil, linking == nil, request == nil else { return false }
        guard resolver.bindings[profile] != nil else { return true }
        do {
            try vault.revoke(profile)
            resolver.revoke(profile)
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

    func check() {
        now = .now
        guard phase == nil, let connection else { return }
        let ticket = resolver.invalidate()
        Task {
            let response = await connection.currentIdentity()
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
        guard phase == nil, linking == nil, request == nil, let source = state.active,
              let destination = state.targets.first(where: { $0.id == target }) else { return }
        retryTarget = nil
        message = nil
        request = .init(source: source, destination: destination, generation: resolver.generation)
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
        phase = .checking
        let ticket = resolver.invalidate()
        let result = await connection.perform(request) { [weak self] stage in self?.phase = stage }
        self.request = nil
        phase = nil
        switch result {
        case let .verified(id) where resolver.bindings[request.destination.id]?.identity == id:
            resolver.receive(id, generation: ticket)
            message = "Switched to \(request.destination.menuName(among: profiles))"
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
            message = "Sign-in unverified. Check your account in Desktop before continuing."
        }
    }
}
