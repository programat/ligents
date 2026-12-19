import Darwin
import Foundation

// Metadata identifies the user's own local grant. It does not authorize
// requests or establish that a running Desktop has loaded that grant.
struct LocalSignIn {
    let binding: DesktopBinding

    init(_ data: Data) throws {
        typealias Object = [String: Any]
        guard data.count <= 512 * 1024,
              let root = try? JSONSerialization.jsonObject(with: data) as? Object,
              root["auth_mode"] == nil || root["auth_mode"] as? String == "chatgpt",
              root["OPENAI_API_KEY"] == nil || root["OPENAI_API_KEY"] is NSNull,
              root["other_sessions"] == nil || (root["other_sessions"] as? [Any])?.isEmpty == true,
              let tokens = root["tokens"] as? Object,
              let workspace = tokens["account_id"] as? String, !workspace.isEmpty,
              let encoded = tokens["id_token"] as? String,
              let access = tokens["access_token"] as? String, !access.isEmpty,
              let refresh = tokens["refresh_token"] as? String, !refresh.isEmpty
        else { throw SwitchBlock.unsupported }
        let parts = encoded.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, !parts.contains(where: { $0.isEmpty }) else { throw SwitchBlock.unsupported }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let bytes = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: bytes) as? Object,
              let info = claims["https://api.openai.com/auth"] as? Object,
              let user = (info["chatgpt_user_id"] ?? info["user_id"]) as? String, !user.isEmpty,
              info["chatgpt_account_id"] as? String == workspace,
              let email = (claims["email"] ?? (claims["https://api.openai.com/profile"] as? Object)?["email"]) as? String,
              !email.isEmpty else { throw SwitchBlock.unsupported }
        binding = DesktopBinding(identity: .init(user: user, workspace: workspace), email: email)
    }
}

struct SignInFiles {
    let home: URL
    var file: URL { home.appendingPathComponent("auth.json") }

    func validateHome() throws {
        var s = stat()
        guard lstat(home.path, &s) == 0, s.st_uid == getuid(), s.st_mode & S_IFMT == S_IFDIR,
              s.st_mode & 0o022 == 0 else { throw SwitchBlock.unsupported }
        let config = home.appendingPathComponent("config.toml")
        if lstat(config.path, &s) != 0 {
            guard errno == ENOENT else { throw SwitchBlock.unsupported }
            return
        }
        guard s.st_uid == getuid(), s.st_mode & S_IFMT == S_IFREG, s.st_mode & 0o022 == 0,
              s.st_size <= 1024 * 1024 else { throw SwitchBlock.unsupported }
        let text = try String(contentsOf: config, encoding: .utf8)
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
            if line.contains("cli_auth_credentials_store") {
                guard line.wholeMatch(of: /cli_auth_credentials_store\s*=\s*("file"|'file')/) != nil else {
                    throw SwitchBlock.unsupported
                }
            }
        }
    }

    func read() throws -> Data {
        try validateHome()
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw SwitchBlock.unsupported }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_uid == getuid(), s.st_nlink == 1,
              s.st_mode & S_IFMT == S_IFREG, s.st_mode & 0o777 == 0o600,
              s.st_size > 0, s.st_size <= 512 * 1024,
              let data = try handle.read(upToCount: Int(s.st_size) + 1), data.count == s.st_size
        else { throw SwitchBlock.unsupported }
        return data
    }

    // Use the same stable sidecar as the native file store. Never hold it
    // across an application launch, browser interaction or Keychain prompt.
    func exchange(expected: Data, destination: Data, isClosed: () -> Bool) throws {
        try validateHome()
        let lock = open(file.path + ".lock", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard lock >= 0 else { throw SwitchBlock.conflict }
        defer { close(lock) }
        var s = stat()
        guard fstat(lock, &s) == 0, s.st_uid == getuid(), s.st_nlink == 1, s.st_mode & S_IFMT == S_IFREG,
              flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw SwitchBlock.conflict }
        guard isClosed(), try read() == expected else { throw SwitchBlock.conflict }
        _ = try LocalSignIn(destination)
        let temporary = home.appendingPathComponent(".ligents-" + UUID().uuidString)
        let fd = open(temporary.path, O_WRONLY | O_EXCL | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw SwitchBlock.conflict }
        let writer = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? writer.close(); unlink(temporary.path) }
        try writer.write(contentsOf: destination)
        try writer.synchronize()
        guard isClosed(), try read() == expected, rename(temporary.path, file.path) == 0 else {
            throw SwitchBlock.conflict
        }
    }
}
