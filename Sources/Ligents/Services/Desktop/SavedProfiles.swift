import Foundation

// Resolve only directories created for this profile by Ligents. Never accept
// a path supplied by the UI or a namespace pointing outside the profile root.
struct SavedProfiles {
    var root = PersistenceStore().profilesDirectory

    func files(_ profile: ProviderProfile) throws -> SignInFiles {
        let name = profile.storageNamespace
        let id = profile.id.uuidString.lowercased()
        guard profile.provider == .codex, profile.connectionType == .codexManagedOAuth,
              name.lowercased() == "codex-" + id || name.lowercased() == id else {
            throw SwitchBlock.changed
        }
        let folder = root.appendingPathComponent(name)
        for dir in [root, folder] {
            var attributes = stat()
            guard lstat(dir.path, &attributes) == 0, attributes.st_uid == getuid(),
                  attributes.st_mode & S_IFMT == S_IFDIR, attributes.st_mode & 0o022 == 0 else {
                throw SwitchBlock.unsupported
            }
        }
        return SignInFiles(home: folder.appendingPathComponent("codex-home"))
    }

    func binding(_ profile: ProviderProfile) throws -> DesktopBinding {
        let value = try LocalSignIn(files(profile).read()).binding
        guard value.email == profile.email else { throw SwitchBlock.changed }
        return value
    }
}
