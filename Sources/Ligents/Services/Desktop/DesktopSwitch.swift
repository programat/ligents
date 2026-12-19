import Foundation
import CryptoKit

enum SwitchBlock: String, Error {
    case unsupported = "Manual switching requires Desktop 26.1215.40051 and a single local file sign-in."
    case busy = "Quit Desktop first, then retry."
    case profile = "Check the saved profile and refresh its limits before switching."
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

    // Default deny. The manual path injects its own explicit version gate.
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
        // Only fingerprints, never login data. Preserve both sides until
        // launch or explicit recovery establishes which login is in use.
        var sourceStamp: Data?
        var targetStamp: Data?
        var selected: UUID?

        func stamp(for id: UUID) -> Data? {
            if id == source { return sourceStamp }
            if id == target { return targetStamp }
            return nil
        }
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
// before handing over the lease. Manual switching requires a closed application.
@MainActor protocol DesktopRuntime {
    func currentIdentity() async -> DesktopIdentity?
    // Validate the version and file again after acquiring a lease.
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
    private(set) var problem: SwitchBlock?
    private let approved: Set<DesktopCompatibility>
    private let savedProfiles: SavedProfiles?

    init(runtime: any DesktopRuntime, vault: any DesktopVault, journal: SwitchJournal,
         approved: Set<DesktopCompatibility> = DesktopCompatibility.approved, savedProfiles: SavedProfiles? = nil) {
        self.savedProfiles = savedProfiles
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
            if let prior = try journal.load(), prior.stage != .settled { throw SwitchBlock.pending }
            guard let identity = await runtime.currentIdentity() else { throw SwitchBlock.unsupported }
            problem = nil
            return identity
        } catch {
            problem = error as? SwitchBlock ?? .unsupported
            return nil
        }
    }

    // An explicit review may acknowledge a local sign-in, never replay a write.
    func keepCurrent(links: [UUID: DesktopBinding]) throws {
        guard !running, let manual = runtime as? ManualDesktopRuntime else { throw SwitchBlock.busy }
        try manual.lock()
        defer { manual.release() }
        try validateConfiguration()
        guard manual.launcher.isClosed else { throw SwitchBlock.busy }
        guard var record = try journal.load(), record.stage != .settled else { throw SwitchBlock.pending }
        let actual = try LocalSignIn(manual.files.read()).binding
        guard links[record.source] == actual || links[record.target] == actual else { throw SwitchBlock.changed }
        record.selected = links[record.source] == actual ? record.source : record.target
        record.stage = .settled
        try journal.save(record)
    }

    // While Desktop owns a profile login its old profile file may already
    // be stale. Only query limits against the validated, current owner.
    func monitorHome(for profile: ProviderProfile, binding: DesktopBinding?) throws -> URL? {
        guard savedProfiles != nil, let record = try journal.load() else { return nil }
        guard record.source == profile.id || record.target == profile.id else { return nil }
        guard record.stage == .settled else { throw SwitchBlock.pending }
        guard record.selected == profile.id, record.stamp(for: profile.id) != nil else { return nil }
        try validateConfiguration()
        guard let manual = runtime as? ManualDesktopRuntime, let binding,
              profile.email == binding.email,
              try LocalSignIn(manual.files.read()).binding == binding else { throw SwitchBlock.changed }
        return manual.files.home
    }

    func isLent(_ id: UUID) -> Bool {
        guard savedProfiles != nil else { return false }
        do {
            guard let record = try journal.load() else { return false }
            if record.stage != .settled { return record.source == id || record.target == id }
            return record.selected == id && record.stamp(for: id) != nil
        } catch { return true }
    }

    private func stamp(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

    func perform(_ request: SwitchRequest, phase: @escaping @MainActor (SwitchPhase) -> Void) async -> SwitchOutcome {
        guard !running else { return .refused(.busy) }
        running = true
        defer { running = false }
        do {
            try await runtime.acquire(request)
            defer { runtime.release() }
            try validateConfiguration()
            let prior = try journal.load()
            if let prior, prior.stage != .settled { throw SwitchBlock.pending }
            let source = request.source.id
            let target = request.destination.id
            guard source != target else { throw SwitchBlock.changed }
            let targetFiles = try savedProfiles?.files(request.destination)
            let sourceFiles = try savedProfiles?.files(request.source)
            let destination = try targetFiles?.read() ?? vault.read(target)
            let expected = try runtime.validate(destination, profile: target)
            let savedSource = try sourceFiles?.read() ?? vault.read(source)
            let previous = try runtime.validate(savedSource, profile: source)
            if savedProfiles != nil, let prior, let owner = prior.selected, owner != source,
               prior.stamp(for: owner) != nil {
                throw SwitchBlock.changed
            }
            guard previous != expected, await runtime.currentIdentity() == previous else { throw SwitchBlock.changed }
            phase(.restarting)
            let latest = try await runtime.stopWhenIdle()
            var record = SwitchJournal.Record(operation: request.id, source: source, target: target, stage: .prepared)
            try validateConfiguration()
            guard try runtime.validate(latest, profile: source) == previous else { throw SwitchBlock.changed }
            if let sourceFiles, let targetFiles {
                // Never overwrite a separately signed-in monitoring account.
                // Hand back rotations only for grants previously lent by Ligents.
                if let original = prior?.stamp(for: source), prior?.selected == source {
                    guard stamp(savedSource) == original || savedSource == latest else { throw SwitchBlock.changed }
                    if savedSource != latest {
                        try sourceFiles.exchange(expected: savedSource, destination: latest) { true }
                    }
                    record.sourceStamp = stamp(latest)
                } else if savedSource == latest {
                    record.sourceStamp = stamp(latest)
                }
                record.targetStamp = stamp(destination)
                record.selected = source
                guard try targetFiles.read() == destination else { throw SwitchBlock.conflict }
            }
            try vault.store(latest, for: source)
            do {
                if let targetFiles, try targetFiles.read() != destination { throw SwitchBlock.conflict }
                try journal.save(record)
                try runtime.replace(ifUnchanged: latest, with: destination)
            } catch {
                // Do not launch on a rejected write. Settle only an unchanged source.
                if let current = try? await runtime.stopWhenIdle(), current == latest {
                    record.stage = .settled
                    try journal.save(record)
                    return .refused(error as? SwitchBlock ?? .conflict)
                }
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
            if savedProfiles != nil { record.selected = target }
            record.stage = .settled
            try journal.save(record)
            return .verified(expected)
        } catch let reason as SwitchBlock { return .refused(reason) }
        catch { return .unknown }
    }
}
