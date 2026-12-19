import AppKit
import Darwin

@MainActor protocol DesktopLauncher {
    var version: String { get }
    var isClosed: Bool { get }
    func checkOtherClients() throws
    func open() async throws
}

extension DesktopLauncher {
    func checkOtherClients() throws {}
}

@MainActor struct MacDesktopLauncher: DesktopLauncher {
    private let identifier = "com.openai.codex"
    private var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) }
    var version: String {
        guard let url, let bundle = Bundle(url: url), bundle.bundleIdentifier == identifier,
              let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { return "" }
        return version
    }
    var isClosed: Bool { NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty }
    // No arguments or environment variables. Monitoring clients descend
    // from Ligents and use their own separate directories.
    func checkOtherClients() throws {
        let ps = Process()
        let pipe = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-ww", "-U", String(getuid()), "-o", "pid=,ppid=,comm="]
        ps.standardOutput = pipe
        ps.standardError = FileHandle.nullDevice
        try ps.run()
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        guard ps.terminationStatus == 0 else { throw SwitchBlock.conflict }
        try Self.checkClients(String(decoding: bytes, as: UTF8.self), owner: getpid())
    }

    static func checkClients(_ listing: String, owner: Int32) throws {
        var parents: [Int32: Int32] = [:]
        var clients: [Int32] = []
        for row in listing.split(separator: "\n") {
            let parts = row.split(maxSplits: 2, whereSeparator: { $0.isWhitespace })
            guard parts.count == 3, let pid = Int32(parts[0]), let parent = Int32(parts[1]) else {
                throw SwitchBlock.conflict
            }
            parents[pid] = parent
            let name = (String(parts[2]) as NSString).lastPathComponent
            if name == "codex" || name.hasPrefix("codex-") { clients.append(pid) }
        }
        guard parents[owner] != nil else { throw SwitchBlock.conflict }
        for client in clients {
            var pid = client
            var seen = Set<Int32>()
            while pid != owner {
                guard seen.insert(pid).inserted, let parent = parents[pid] else { throw SwitchBlock.conflict }
                pid = parent
            }
        }
    }

    func open() async throws {
        guard let url, isClosed else { throw SwitchBlock.busy }
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        try await Task.sleep(for: .seconds(2))
        guard app.bundleIdentifier == identifier, !app.isTerminated else { throw SwitchBlock.changed }
    }
}

// Foreground opt-in only. The user quits Desktop. Never stop or kill a client.
@MainActor final class ManualDesktopRuntime: DesktopRuntime {
    static let candidate = DesktopCompatibility(version: "26.1215.40051", runtime: "manual", storage: "file")
    let files: SignInFiles
    let launcher: any DesktopLauncher
    let directory: URL
    private var lease: Int32 = -1
    private var expected: [UUID: DesktopBinding] = [:]
    init(files: SignInFiles, launcher: any DesktopLauncher, directory: URL) {
        self.files = files
        self.launcher = launcher
        self.directory = directory
    }

    var configuration: (DesktopCompatibility, URL) {
        (.init(version: launcher.version, runtime: "manual", storage: "file"), files.file)
    }

    func currentIdentity() async -> DesktopIdentity? {
        try? LocalSignIn(files.read()).binding.identity
    }

    func lock() throws {
        guard lease == -1 else { throw SwitchBlock.conflict }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let fd = Darwin.open(directory.appendingPathComponent("switch.lock").path,
                             O_CREAT | O_NOFOLLOW | O_RDWR | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard fd >= 0 else { throw SwitchBlock.conflict }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); throw SwitchBlock.conflict }
        lease = fd
    }

    func acquire(_ request: SwitchRequest) async throws {
        guard launcher.isClosed else { throw SwitchBlock.busy }
        guard let source = request.sourceBinding, let target = request.destinationBinding,
              request.source.email == source.email, request.destination.email == target.email,
              request.source.id != request.destination.id, source.identity != target.identity
        else { throw SwitchBlock.changed }
        try launcher.checkOtherClients()
        try lock()
        expected = [request.source.id: source, request.destination.id: target]
    }

    func release() {
        if lease != -1 { close(lease); lease = -1 }
        expected = [:]
    }

    func validate(_ session: Data, profile: UUID) throws -> DesktopIdentity {
        let binding = try LocalSignIn(session).binding
        guard binding == expected[profile] else { throw SwitchBlock.changed }
        return binding.identity
    }

    func stopWhenIdle() async throws -> Data {
        guard lease != -1, launcher.isClosed else { throw SwitchBlock.busy }
        return try files.read()
    }

    func replace(ifUnchanged expected: Data, with value: Data) throws {
        guard lease != -1, configuration.0 == Self.candidate else { throw SwitchBlock.unsupported }
        try launcher.checkOtherClients()
        try files.exchange(expected: expected, destination: value) { launcher.isClosed }
    }

    func startAndVerify() async throws -> DesktopIdentity {
        guard lease != -1, configuration.0 == Self.candidate else { throw SwitchBlock.unsupported }
        try await launcher.open()
        return try LocalSignIn(files.read()).binding.identity
    }
}

extension DesktopSession {
    static func manual() -> DesktopSession {
        let directory = URL.applicationSupportDirectory.appendingPathComponent("Ligents/Switching")
        let runtime = ManualDesktopRuntime(
            files: .init(home: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")),
            launcher: MacDesktopLauncher(), directory: directory
        )
        let journal = SwitchJournal(file: directory.appendingPathComponent("journal.json"))
        let vault = KeychainDesktopVault()
        let saved = SavedProfiles()
        let engine = DesktopSwitch(runtime: runtime, vault: vault, journal: journal,
                                   approved: [ManualDesktopRuntime.candidate], savedProfiles: saved)
        return DesktopSession(connection: engine, savedProfiles: saved, vault: vault, defaults: .standard)
    }
}
