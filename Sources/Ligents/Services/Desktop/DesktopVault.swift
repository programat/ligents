import Foundation
import Security

protocol DesktopVault {
    func store(_ data: Data, for profile: UUID) throws
    func read(_ profile: UUID) throws -> Data
    func revoke(_ profile: UUID) throws
}

struct KeychainDesktopVault: DesktopVault {
    private func query(_ profile: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConstants.bundleIdentifier + ".desktop-session",
            kSecAttrAccount as String: profile.uuidString,
            kSecAttrSynchronizable as String: false
        ]
    }

    func store(_ data: Data, for profile: UUID) throws {
        guard !data.isEmpty else { throw SwitchBlock.vault }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let base = query(profile)
        let status = SecItemUpdate(base as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(base.merging(attrs) { _, new in new } as CFDictionary, nil) == errSecSuccess
            else { throw SwitchBlock.vault }
        } else if status != errSecSuccess {
            throw SwitchBlock.vault
        }
    }

    func read(_ profile: UUID) throws -> Data {
        var base = query(profile)
        base[kSecReturnData as String] = true
        base[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(base as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, !data.isEmpty else { throw SwitchBlock.vault }
        return data
    }

    func revoke(_ profile: UUID) throws {
        let result = SecItemDelete(query(profile) as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw SwitchBlock.vault }
    }
}
