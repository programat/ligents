import Foundation

enum SwitchBlock: String, Error {
    case unsupported = "Switching is unavailable for this version or storage mode."
    case busy = "Finish active tasks in Desktop before switching."
    case conflict = "Another client may be using this sign-in. Close it and retry."
    case vault = "Unlock the keychain or reconnect the account."
    case changed = "The sign-in changed. Review both accounts before switching."
    case timeout = "Desktop did not exit. Quit it manually and retry."
    case pending = "Resolve the previous sign-in before switching."
}

struct DesktopCompatibility: Hashable {
    let version: String
    let runtime: String
    let storage: String

    // Add individual tuples only after the two-way Desktop acceptance run.
    static let approved: Set<Self> = []

    func validate(file: URL, allowed: Set<Self> = Self.approved) throws {
        guard allowed.contains(self), storage == "file" else { throw SwitchBlock.unsupported }
        try Self.checkFile(file, expectedOwner: getuid())
    }

    static func checkFile(_ file: URL, expectedOwner: uid_t) throws {
        var attributes = stat()
        guard file.isFileURL, lstat(file.path, &attributes) == 0,
              attributes.st_uid == expectedOwner, attributes.st_nlink == 1,
              attributes.st_mode & S_IFMT == S_IFREG, attributes.st_mode & 0o777 == 0o600 else {
            throw SwitchBlock.unsupported
        }
    }
}

struct SwitchJournal {
    struct Record: Codable, Equatable {
        enum Stage: String, Codable { case prepared, applied, verifying, restoring, settled }
        let operation: UUID
        let source: UUID
        let target: UUID
        var stage: Stage
    }

    let file: URL

    func load() throws -> Record? {
        do { return try JSONDecoder().decode(Record.self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    func save(_ record: Record) throws {
        try JSONEncoder().encode(record).write(to: file, options: .atomic)
    }
}

// An adapter must hold the interprocess lock and quiesce affected clients
// before handing over the lease. The released build supplies no live adapter.
@MainActor protocol DesktopRuntime {
    func currentIdentity() async -> DesktopIdentity?
    // Called under the lease before stopping any process. A live adapter
    // must supply a certified version and the exact file it will operate on.
    var configuration: (DesktopCompatibility, URL) { get }
    func acquire(_ request: SwitchRequest) async throws
    func release()
    func validate(_ session: Data, profile: UUID) throws -> DesktopIdentity
    func stopWhenIdle() async throws -> Data
    func replace(ifUnchanged expected: Data, with value: Data) throws
    func startAndVerify() async throws -> DesktopIdentity
}

@MainActor
final class DesktopSwitch: DesktopConnection {
    private let runtime: any DesktopRuntime
    private let vault: any DesktopVault
    private let journal: SwitchJournal
    private var running = false
    private let approved: Set<DesktopCompatibility>

    init(runtime: any DesktopRuntime, vault: any DesktopVault, journal: SwitchJournal,
         approved: Set<DesktopCompatibility> = DesktopCompatibility.approved) {
        self.approved = approved
        self.runtime = runtime
        self.vault = vault
        self.journal = journal
    }

    private func validateConfiguration() throws {
        let (tuple, file) = runtime.configuration
        try tuple.validate(file: file, allowed: approved)
    }

    func currentIdentity() async -> DesktopIdentity? {
        do {
            try validateConfiguration()
            if let prior = try journal.load(), prior.stage != .settled { return nil }
        } catch { return nil }
        return await runtime.currentIdentity()
    }

    func perform(_ request: SwitchRequest, phase: @escaping @MainActor (SwitchPhase) -> Void) async -> SwitchOutcome {
        guard !running else { return .refused(.busy) }
        running = true
        defer { running = false }
        do {
            try await runtime.acquire(request)
            defer { runtime.release() }
            try validateConfiguration()
            if let prior = try journal.load(), prior.stage != .settled { throw SwitchBlock.pending }
            let source = request.source.id
            let target = request.destination.id
            guard source != target else { throw SwitchBlock.changed }
            let destination = try vault.read(target)
            let expected = try runtime.validate(destination, profile: target)
            let previous = try runtime.validate(vault.read(source), profile: source)
            guard previous != expected, await runtime.currentIdentity() == previous else { throw SwitchBlock.changed }
            phase(.restarting)
            let latest = try await runtime.stopWhenIdle()
            var record = SwitchJournal.Record(operation: request.id, source: source, target: target, stage: .prepared)
            do {
                try validateConfiguration()
                guard try runtime.validate(latest, profile: source) == previous else { throw SwitchBlock.changed }
                try vault.store(latest, for: source)
                try journal.save(record)
                try runtime.replace(ifUnchanged: latest, with: destination)
            } catch {
                // A failed commit may be ambiguous. Never overwrite an external change.
                _ = try? await runtime.startAndVerify()
                return .unknown
            }
            do {
                record.stage = .applied
                try journal.save(record)
                phase(.verifying)
                record.stage = .verifying
                try journal.save(record)
                guard try await runtime.startAndVerify() == expected else { throw SwitchBlock.changed }
            } catch {
                phase(.recovering)
                do {
                    try validateConfiguration()
                    let owned = try await runtime.stopWhenIdle()
                    guard owned == destination else {
                        _ = try? await runtime.startAndVerify()
                        return .unknown
                    }
                    record.stage = .restoring
                    try journal.save(record)
                    try runtime.replace(ifUnchanged: destination, with: latest)
                    guard try await runtime.startAndVerify() == previous else { return .unknown }
                    record.stage = .settled
                    try journal.save(record)
                    return .restored(previous)
                } catch { return .unknown }
            }
            record.stage = .settled
            try journal.save(record)
            return .verified(expected)
        } catch let reason as SwitchBlock { return .refused(reason) }
        catch { return .unknown }
    }
}
