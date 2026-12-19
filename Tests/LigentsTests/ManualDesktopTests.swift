import Foundation
import Darwin
import Testing
@testable import Ligents

@MainActor private final class LocalLauncherFixture: DesktopLauncher {
    var version = ManualDesktopRuntime.candidate.version
    var isClosed = true
    var launches = 0
    var failNext = false
    func open() async throws {
        launches += 1
        if failNext { failNext = false; throw SwitchBlock.changed }
        isClosed = false
    }
}

private final class ManualVault: DesktopVault {
    var saved: [UUID: Data] = [:]
    func read(_ id: UUID) throws -> Data {
        guard let value = saved[id] else { throw SwitchBlock.vault }
        return value
    }
    func store(_ data: Data, for id: UUID) { saved[id] = data }
    func revoke(_ id: UUID) { saved[id] = nil }
}

private func savedProfile(_ name: String) -> ProviderProfile {
    var profile = Fixture().profile(name)
    profile.storageNamespace = profile.provider.rawValue + "-" + profile.id.uuidString.lowercased()
    return profile
}

@MainActor private struct LocalFixture {
    let vault = ManualVault()
    let launcher = LocalLauncherFixture()
    let a = savedProfile("studio")
    let b = savedProfile("lab")
    let files: SignInFiles
    let journal: SwitchJournal
    let runtime: ManualDesktopRuntime
    let engine: DesktopSwitch

    init(directory: URL) throws {
        files = .init(home: directory)
        journal = .init(file: directory.appendingPathComponent("journal.json"))
        runtime = ManualDesktopRuntime(files: files, launcher: launcher, directory: directory)
        engine = DesktopSwitch(runtime: runtime, vault: vault, journal: journal, approved: [ManualDesktopRuntime.candidate])
        try save(grant(a))
        vault.store(try grant(a), for: a.id)
        vault.store(try grant(b), for: b.id)
    }

    func save(_ value: Data) throws {
        try value.write(to: files.file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: files.file.path)
    }

    func grant(_ p: ProviderProfile, marker: String = "fixture-only", workspace: String = "shared",
               extra: [String: Any] = [:]) throws -> Data {
        let claims: [String: Any] = ["email": p.email!, "https://api.openai.com/auth":
            ["chatgpt_user_id": p.id.uuidString, "chatgpt_account_id": workspace]]
        let payload = try JSONSerialization.data(withJSONObject: claims, options: .sortedKeys)
            .base64EncodedString().replacingOccurrences(of: "=", with: "")
        var data: [String: Any] = ["auth_mode": "chatgpt", "OPENAI_API_KEY": NSNull(),
            "tokens": ["account_id": workspace, "id_token": "test." + payload + ".dummy",
                       "access_token": "fixture", "refresh_token": marker]]
        data.merge(extra) { _, new in new }
        return try JSONSerialization.data(withJSONObject: data, options: .sortedKeys)
    }

    func request(_ source: ProviderProfile, _ destination: ProviderProfile) throws -> SwitchRequest {
        try .init(source: source, destination: destination, generation: 0,
                  sourceBinding: LocalSignIn(grant(source)).binding,
                  destinationBinding: LocalSignIn(grant(destination)).binding)
    }
}

@MainActor private func isolatedManual(_ test: (LocalFixture) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: root) }
    try await test(LocalFixture(directory: root))
}

@MainActor @Test func manualRoundTripWithRotation() async throws {
    try await isolatedManual { f in
        let latest = try f.grant(f.a, marker: "new-fixture")
        try f.save(latest)
        let forward = try f.request(f.a, f.b)
        guard case .verified(let id) = await f.engine.perform(forward, phase: { _ in }) else {
            Issue.record("Switch failed"); return
        }
        #expect(id == forward.destinationBinding?.identity)
        #expect(try f.files.read() == f.grant(f.b))
        #expect(try f.vault.read(f.a.id) == latest)
        f.launcher.isClosed = true
        let back = try f.request(f.b, f.a)
        guard case .verified = await f.engine.perform(back, phase: { _ in }) else {
            Issue.record("Return failed"); return
        }
        #expect(try f.files.read() == latest)
        #expect(f.launcher.launches == 2)
        #expect(try f.journal.load()?.stage == .settled)
        #expect(try !String(contentsOf: f.journal.file, encoding: .utf8).contains("fixture"))
        try DesktopCompatibility.checkFile(f.files.file, expectedOwner: getuid())
    }
}

@MainActor @Test func manualRefusesBusyIncompatibleOrChangedSignIn() async throws {
    try await isolatedManual { f in
        let request = try f.request(f.a, f.b)
        f.launcher.isClosed = false
        guard case .refused(.busy) = await f.engine.perform(request, phase: { _ in }) else {
            Issue.record("Expected refusal while running"); return
        }
        f.launcher.isClosed = true
        f.launcher.version = "unknown"
        #expect(await f.engine.currentIdentity() == nil)
        f.launcher.version = ManualDesktopRuntime.candidate.version
        f.vault.store(try f.grant(f.b, workspace: "other"), for: f.b.id)
        guard case .refused(.changed) = await f.engine.perform(request, phase: { _ in }) else {
            Issue.record("Workspace mismatch"); return
        }
        #expect(try f.files.read() == f.grant(f.a))
        #expect(f.launcher.launches == 0)
        #expect(try f.journal.load() == nil)
    }
}

@MainActor @Test func manualFileGuards() async throws {
    try await isolatedManual { f in
        let a = try f.grant(f.a), b = try f.grant(f.b)
        for extra: [String: Any] in [["auth_mode": "apikey"], ["OPENAI_API_KEY": "fake"],
                                    ["other_sessions": ["another"]], ["tokens": ["account_id": "bad"]]] {
            let data = try f.grant(f.a, extra: extra)
            #expect(throws: SwitchBlock.unsupported) { try LocalSignIn(data) }
        }
        #expect(throws: SwitchBlock.conflict) { try f.files.exchange(expected: b, destination: a) { true } }
        let lock = open(f.files.file.path + ".lock", O_RDWR)
        defer { close(lock) }
        #expect(flock(lock, LOCK_EX | LOCK_NB) == 0)
        #expect(throws: SwitchBlock.conflict) { try f.files.exchange(expected: a, destination: b) { true } }
        #expect(try f.files.read() == a)
        let config = f.files.home.appendingPathComponent("config.toml")
        try "cli_auth_credentials_store = \"keyring\"".write(to: config, atomically: true, encoding: .utf8)
        #expect(throws: SwitchBlock.unsupported) { try f.files.read() }
    }
}

@MainActor @Test func manualFailedLaunchRestoresSource() async throws {
    try await isolatedManual { f in
        f.launcher.failNext = true
        let request = try f.request(f.a, f.b)
        guard case .restored = await f.engine.perform(request, phase: { _ in }) else {
            Issue.record("Expected recovery"); return
        }
        #expect(f.launcher.launches == 2)
        #expect(try f.files.read() == f.grant(f.a))
    }
}

@MainActor @Test func manualReviewNeverReplays() async throws {
    try await isolatedManual { f in
        let request = try f.request(f.a, f.b)
        try f.journal.save(.init(operation: request.id, source: f.a.id, target: f.b.id, stage: .verifying))
        #expect(await f.engine.currentIdentity() == nil)
        #expect(f.engine.problem == .pending)
        #expect(throws: SwitchBlock.changed) { try f.engine.keepCurrent(links: [:]) }
        try f.engine.keepCurrent(links: [f.a.id: request.sourceBinding!])
        #expect(try f.files.read() == f.grant(f.a))
        #expect(try f.journal.load()?.stage == .settled)
        #expect(f.launcher.launches == 0)
    }
}

@MainActor @Test func manualClientCheckSeparatesMonitoringFromExternalClients() throws {
    let owned = """
      12     1 /Applications/Ligents.app/Contents/MacOS/Ligents
      14    12 /opt/homebrew/bin/node
      15    14 /path with spaces/codex
    """
    try MacDesktopLauncher.checkClients(owned, owner: 12)
    #expect(throws: SwitchBlock.conflict) {
        try MacDesktopLauncher.checkClients(owned + "\n 19  1 /usr/local/bin/codex", owner: 12)
    }
    #expect(throws: SwitchBlock.conflict) {
        try MacDesktopLauncher.checkClients("", owner: 12)
    }
}

@MainActor private extension LocalFixture {
    func saved(_ profile: ProviderProfile, _ data: Data) throws {
        let dir = savedProfiles.root.appendingPathComponent(profile.storageNamespace).appendingPathComponent("codex-home")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = dir.appendingPathComponent("auth.json")
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    var savedProfiles: SavedProfiles { SavedProfiles(root: files.home.appendingPathComponent("Profiles")) }

    func connected(defaults: UserDefaults? = nil) throws -> DesktopSession {
        let engine = DesktopSwitch(runtime: runtime, vault: vault, journal: journal,
                                   approved: [ManualDesktopRuntime.candidate], savedProfiles: savedProfiles)
        return DesktopSession(connection: engine, savedProfiles: savedProfiles, vault: vault, defaults: defaults)
    }

    func prepareSaved() throws {
        vault.saved = [:]
        try saved(a, grant(a, marker: "separate-monitor"))
        try saved(b, grant(b))
    }
}

@MainActor private func waitForAccount(_ session: DesktopSession, _ profiles: [ProviderProfile]) async {
    for _ in 0..<100 {
        if session.snapshot(profiles, [], metric: .weekly).active != nil { return }
        await Task.yield()
    }
}

@MainActor @Test func savedAccountsNeedNoSecondLogin() async throws {
    try await isolatedManual { f in
        try f.prepareSaved()
        let name = "test." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let profiles = [f.a, f.b]
        let session = try f.connected(defaults: defaults)
        session.useSavedProfiles(profiles, consent: false)
        #expect(session.snapshot(profiles, [], metric: .weekly).desktop.bindings.isEmpty)
        session.useSavedProfiles(profiles, consent: true)
        await waitForAccount(session, profiles)
        #expect(session.snapshot(profiles, [], metric: .weekly).targets.map(\.id) == [f.b.id])
        #expect(f.vault.saved.isEmpty && f.launcher.launches == 0)
        let again = try f.connected(defaults: defaults)
        again.check()
        await waitForAccount(again, profiles)
        #expect(again.snapshot(profiles, [], metric: .weekly).targets.map(\.id) == [f.b.id])
        let domain = try #require(defaults.persistentDomain(forName: name))
        for case let data as Data in domain.values {
            #expect(!String(decoding: data, as: UTF8.self).contains("fixture-only"))
        }
        #expect(again.unlink(f.b.id))
        #expect(try f.savedProfiles.files(f.b).read() == f.grant(f.b))
        #expect(try f.files.read() == f.grant(f.a))
    }
}

@MainActor @Test func useFreshProfileAndReturnRotatedLogin() async throws {
    try await isolatedManual { f in
        try f.prepareSaved()
        let profiles = [f.a, f.b]
        let session = try f.connected()
        session.useSavedProfiles(profiles, consent: true)
        await waitForAccount(session, profiles)
        session.propose(f.b.id, in: profiles)
        let latest = try f.grant(f.b, marker: "newer-monitor")
        try f.saved(f.b, latest)
        await session.confirm(in: profiles)
        #expect(try f.files.read() == latest)
        #expect(try session.borrowedHome(f.b) == f.files.home)
        #expect(try session.borrowedHome(f.a) == nil)
        #expect(!session.unlink(f.b.id))
        let rotated = try f.grant(f.b, marker: "desktop-rotated")
        try f.save(rotated)
        f.launcher.isClosed = true
        session.propose(f.a.id, in: profiles)
        await session.confirm(in: profiles)
        #expect(f.launcher.launches == 2)
        #expect(try f.savedProfiles.files(f.b).read() == rotated)
        #expect(try f.files.read() == f.grant(f.a, marker: "separate-monitor"))
        #expect(try session.borrowedHome(f.b) == nil)
        #expect(try !String(contentsOf: f.journal.file, encoding: .utf8).contains("newer-monitor"))
    }
}

@MainActor @Test func excludeInvalidAmbiguousAndDisabledProfiles() async throws {
    try await isolatedManual { f in
        try f.prepareSaved()
        var duplicate = savedProfile("studio")
        try f.saved(duplicate, f.grant(f.a))
        var bad = savedProfile("someone")
        try f.saved(bad, f.grant(f.b))
        var disabled = f.b
        disabled.status = .disabled
        let profiles = [f.a, duplicate, disabled, bad]
        let session = try f.connected()
        session.useSavedProfiles(profiles, consent: true)
        #expect(session.snapshot(profiles, [], metric: .weekly).desktop.bindings.isEmpty)
        bad.storageNamespace = "../other"
        #expect(throws: SwitchBlock.changed) { try f.savedProfiles.files(bad) }
        duplicate.storageNamespace = f.b.storageNamespace
        #expect(throws: SwitchBlock.changed) { try f.savedProfiles.files(duplicate) }
        #expect(f.vault.saved.isEmpty && f.launcher.launches == 0)
    }
}

@MainActor @Test func savedProfileChangedBeforeConfirm() async throws {
    try await isolatedManual { f in
        try f.prepareSaved()
        let session = try f.connected()
        let profiles = [f.a, f.b]
        session.useSavedProfiles(profiles, consent: true)
        await waitForAccount(session, profiles)
        session.propose(f.b.id, in: profiles)
        session.readyToSwitch = { _ in false }
        await session.confirm(in: profiles)
        #expect(session.retryTarget == f.b.id)
        session.readyToSwitch = { _ in true }
        session.propose(f.b.id, in: profiles)
        try f.saved(f.b, f.grant(f.b, workspace: "other"))
        await session.confirm(in: profiles)
        #expect(session.message == SwitchBlock.changed.rawValue)
        #expect(try f.files.read() == f.grant(f.a))
        #expect(f.vault.saved.isEmpty && f.launcher.launches == 0)
    }
}

@MainActor @Test func newerIndependentLoginIsNeverOverwritten() async throws {
    try await isolatedManual { f in
        try f.prepareSaved()
        let profiles = [f.a,f.b]
        let session = try f.connected()
        session.useSavedProfiles(profiles, consent: true)
        await waitForAccount(session, profiles)
        session.propose(f.b.id, in: profiles)
        await session.confirm(in: profiles)
        let other = try f.grant(f.b, marker: "independent")
        try f.saved(f.b, other)
        f.launcher.isClosed = true
        session.propose(f.a.id, in: profiles)
        await session.confirm(in: profiles)
        #expect(session.message == SwitchBlock.changed.rawValue)
        #expect(try f.savedProfiles.files(f.b).read() == other)
        #expect(f.launcher.launches == 1)
    }
}
