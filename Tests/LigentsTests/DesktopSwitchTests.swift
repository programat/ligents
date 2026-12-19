import Foundation
import Testing
@testable import Ligents

private final class MemoryVault: DesktopVault {
    var values: [UUID: Data] = [:]
    func read(_ profile: UUID) throws -> Data {
        guard let value = values[profile] else { throw SwitchBlock.vault }
        return value
    }
    func store(_ data: Data, for profile: UUID) { values[profile] = data }
    func revoke(_ profile: UUID) { values[profile] = nil }
}

// Synthetic markers only. The fixture has no application discovery or OAuth parser.
@MainActor private final class SandboxRuntime: DesktopRuntime {
    let m = MenuFixture()
    let vault = MemoryVault()
    let file: URL
    let journal: SwitchJournal
    let initial = Data("fixture-one-original".utf8)
    let refreshed = Data("fixture-one-rotated".utf8)
    let work = Data("fixture-two".utf8)
    let external = Data("unrelated-session".utf8)
    var blocked: SwitchBlock?
    var failVerification = false
    var externalWrite = false
    var acquired = false
    var commits = 0
    var stops = 0

    init(_ root: URL) throws {
        file = root.appendingPathComponent("simulated.data")
        journal = .init(file: root.appendingPathComponent("journal.json"))
        vault.store(initial, for: m.profiles[0].id)
        vault.store(work, for: m.profiles[1].id)
        try write(refreshed)
    }

    func write(_ data: Data) throws {
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    var request: SwitchRequest {
        .init(source: m.profiles[0], destination: m.profiles[1], generation: m.desktop.generation)
    }

    var configuration: (DesktopCompatibility, URL) {
        (.init(version: "fixture", runtime: "test", storage: "file"), file)
    }

    var engine: DesktopSwitch {
        DesktopSwitch(runtime: self, vault: vault, journal: journal, approved: [configuration.0])
    }

    func currentIdentity() async -> DesktopIdentity? {
        guard let value = try? Data(contentsOf: file) else { return nil }
        if value == refreshed { return m.personal }
        return value == work ? m.work : nil
    }

    func acquire(_ request: SwitchRequest) async throws {
        if let blocked { throw blocked }
        try DesktopCompatibility.checkFile(file, expectedOwner: getuid())
        acquired = true
    }

    func release() { acquired = false }

    func validate(_ session: Data, profile: UUID) throws -> DesktopIdentity {
        if profile == m.profiles[0].id && (session == initial || session == refreshed) { return m.personal }
        if profile == m.profiles[1].id && session == work { return m.work }
        throw SwitchBlock.unsupported
    }

    func stopWhenIdle() async throws -> Data {
        stops += 1
        return try Data(contentsOf: file)
    }

    func replace(ifUnchanged expected: Data, with value: Data) throws {
        guard acquired, try Data(contentsOf: file) == expected else { throw SwitchBlock.conflict }
        try write(value)
        commits += 1
    }

    func startAndVerify() async throws -> DesktopIdentity {
        if externalWrite { try write(external) }
        guard let identity = await currentIdentity(), !(identity == m.work && failVerification) else {
            throw SwitchBlock.changed
        }
        return identity
    }
}

@MainActor private func sandbox(_ run: (SandboxRuntime) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let runtime = try SandboxRuntime(folder)
    try await run(runtime)
    #expect(!runtime.acquired)
}

@MainActor @Test func roundTripWithRotation() async throws {
    try await sandbox { r async throws in
        let engine = r.engine
        let request = r.request
        var stages = [SwitchPhase]()
        let result = await engine.perform(request) { stages.append($0) }
        guard case .verified(r.m.work) = result else { Issue.record("Expected verified result"); return }
        #expect(stages == [.restarting, .verifying])
        #expect(try r.vault.read(request.source.id) == r.refreshed)
        let back = SwitchRequest(source: request.destination, destination: request.source, generation: 3)
        guard case .verified(r.m.personal) = await engine.perform(back, phase: { _ in }) else {
            Issue.record("Expected the original account"); return
        }
        #expect(try Data(contentsOf: r.file) == r.refreshed)
        #expect(try r.journal.load()?.stage == .settled)
        let report = try String(contentsOf: r.journal.file, encoding: .utf8)
        #expect(!report.contains("fixture") && !report.contains("example.com"))
        r.vault.revoke(request.destination.id)
        #expect(try Data(contentsOf: r.file) == r.refreshed)
        #expect(throws: SwitchBlock.vault) { try r.vault.read(request.destination.id) }
    }
}

@MainActor @Test func refuseBeforeStop() async throws {
    try await sandbox { r async throws in
        for block in [SwitchBlock.busy, .conflict, .timeout, .unsupported] {
            r.blocked = block
            guard case .refused(block) = await r.engine.perform(r.request, phase: { _ in }) else {
                Issue.record("Expected refusal"); return
            }
        }
        r.blocked = nil
        for marker in ["apiKey", "unknown", ""] {
            r.vault.store(Data(marker.utf8), for: r.request.destination.id)
            guard case .refused(.unsupported) = await r.engine.perform(r.request, phase: { _ in }) else {
                Issue.record("Unexpected credential accepted"); return
            }
        }
        r.vault.revoke(r.request.destination.id)
        guard case .refused(.vault) = await r.engine.perform(r.request, phase: { _ in }) else {
            Issue.record("Expected vault denial"); return
        }
        #expect(r.stops == 0 && r.commits == 0)
        #expect(try Data(contentsOf: r.file) == r.refreshed)
    }
}

@MainActor @Test func untrustedPathsAndVersions() async throws {
    try await sandbox { r async throws in
        let shipping = DesktopSwitch(runtime: r, vault: r.vault, journal: r.journal)
        guard case .refused(.unsupported) = await shipping.perform(r.request, phase: { _ in }) else {
            Issue.record("No production runtime has passed acceptance")
            return
        }
        let link = r.file.deletingLastPathComponent().appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: r.file)
        #expect(throws: SwitchBlock.unsupported) { try DesktopCompatibility.checkFile(link, expectedOwner: getuid()) }
        #expect(throws: SwitchBlock.unsupported) { try DesktopCompatibility.checkFile(r.file, expectedOwner: getuid() + 1) }
        for storage in ["file", "keyring", "apiKey", "unknown"] {
            let tuple = DesktopCompatibility(version: "26.1215.40051", runtime: "0.179.0-alpha.5.1", storage: storage)
            #expect(throws: SwitchBlock.unsupported) { try tuple.validate(file: r.file) }
        }
        #expect(try Data(contentsOf: r.file) == r.refreshed)
    }
}

@MainActor @Test func verificationFailure() async throws {
    try await sandbox { r async throws in
        r.failVerification = true
        guard case .restored(r.m.personal) = await r.engine.perform(r.request, phase: { _ in }) else {
            Issue.record("Expected verified recovery"); return
        }
        #expect(try Data(contentsOf: r.file) == r.refreshed)
        #expect(r.commits == 2)
    }
}

@MainActor @Test func externalChangeBlocksRollbackAndReplay() async throws {
    try await sandbox { r async throws in
        r.externalWrite = true
        guard case .unknown = await r.engine.perform(r.request, phase: { _ in }) else {
            Issue.record("Must require manual recovery"); return
        }
        #expect(try Data(contentsOf: r.file) == r.external)
        let restarted = r.engine
        #expect(await restarted.currentIdentity() == nil)
        guard case .refused(.pending) = await restarted.perform(r.request, phase: { _ in }) else {
            Issue.record("Must not retry interrupted writes"); return
        }
        #expect(r.commits == 1)
        #expect(try Data(contentsOf: r.file) == r.external)
    }
}

@MainActor @Test func journalCannotAuthorizeReplay() async throws {
    try await sandbox { r async throws in
        for stage in [SwitchJournal.Record.Stage.prepared, .applied, .verifying, .restoring] {
            try r.journal.save(.init(operation: UUID(), source: r.request.source.id,
                                     target: r.request.destination.id, stage: stage))
            let newProcess = r.engine
            #expect(await newProcess.currentIdentity() == nil)
            guard case .refused(.pending) = await newProcess.perform(r.request, phase: { _ in }) else {
                Issue.record("An interrupted transfer must not authorize a new one")
                return
            }
        }
        #expect(r.stops == 0 && r.commits == 0)
        #expect(try Data(contentsOf: r.file) == r.refreshed)
    }
}

@MainActor @Test func monitoredProfileSurvivesRevocation() async throws {
    try await sandbox { r async throws in
        var bindings = r.m.desktop
        let profile = r.m.profiles[1]
        let before = r.m.windows
        let session = DesktopSession(connection: r.engine, resolver: bindings)
        session.propose(profile.id, in: r.m.profiles)
        await session.confirm(in: r.m.profiles)
        #expect(session.snapshot(r.m.profiles, [], metric: .session).active?.id == profile.id)
        r.vault.revoke(profile.id)
        bindings.revoke(profile.id)
        let fallback = DesktopSession()
        let state = fallback.snapshot(r.m.profiles, before, metric: .session)
        #expect(!state.supported && state.targets.isEmpty && state.indicator.text == "—")
        #expect(state.profiles == r.m.profiles && state.windows == before)
        #expect(!bindings.matches(profile))
        #expect(try Data(contentsOf: r.file) == r.work)
    }
}

@MainActor private final class EnrollmentFixture: DesktopEnrollmentProvider {
    var response: DesktopEnrollment
    var calls = 0

    init(_ response: DesktopEnrollment) { self.response = response }

    func authorize(_ profile: ProviderProfile) async throws -> DesktopEnrollment {
        calls += 1
        return response
    }
}

@MainActor @Test func independentEnrollment() async throws {
    try await sandbox { r async throws in
        let p = r.m.profiles[0]
        let vault = MemoryVault()
        let good = DesktopEnrollment(identity: r.m.personal, email: p.email!, credential: r.refreshed)
        let flow = EnrollmentFixture(good)
        let session = DesktopSession(connection: r.engine, enrollment: flow, vault: vault)
        await session.link(p, consent: false) { p }
        #expect(flow.calls == 0 && vault.values.isEmpty)
        await session.link(p, consent: true) { nil }
        #expect(vault.values.isEmpty)
        flow.response = DesktopEnrollment(identity: r.m.work, email: "wrong@example.com", credential: r.work)
        await session.link(p, consent: true) { p }
        #expect(vault.values.isEmpty)
        flow.response = good
        await session.link(p, consent: true) { p }
        #expect(session.snapshot([p], [], metric: .weekly).desktop.matches(p))
        #expect(try vault.read(p.id) == r.refreshed)
        #expect(session.unlink(p.id))
        #expect(vault.values.isEmpty)
        #expect(try Data(contentsOf: r.file) == r.refreshed)
        #expect(r.stops == 0 && r.commits == 0)
    }
}
