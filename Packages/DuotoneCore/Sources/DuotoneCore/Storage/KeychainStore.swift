import Foundation
import Security

/// Thread-safe Keychain helper storing platform tokens & AI API keys strictly on-device.
public final class KeychainStore: @unchecked Sendable {
    public static let shared = KeychainStore()

    private let service: String

    public init(service: String = "com.duotone.music.keychain") {
        self.service = service
    }

    public enum Key: String {
        case neteaseCookie = "netease_cookie"
        case neteaseProfile = "netease_profile"
        case appleMusicUserToken = "apple_music_user_token"
        case appleMusicDevToken = "apple_music_dev_token"
        case appleMusicStorefront = "apple_music_storefront"
        case appleMusicProfile = "apple_music_profile"
        case aiApiKey = "ai_curator_api_key"
    }

    @discardableResult
    public func set(_ value: String, for key: Key) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        return setData(data, for: key.rawValue)
    }

    public func get(_ key: Key) -> String? {
        guard let data = getData(for: key.rawValue) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public func setCodable<T: Encodable>(_ value: T, for key: Key) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        return setData(data, for: key.rawValue)
    }

    public func getCodable<T: Decodable>(_ type: T.Type, for key: Key) -> T? {
        guard let data = getData(for: key.rawValue) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    @discardableResult
    public func delete(_ key: Key) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    public func clearPlatform(_ platform: MusicPlatform) {
        switch platform {
        case .netease:
            delete(.neteaseCookie)
            delete(.neteaseProfile)
        case .appleMusic:
            delete(.appleMusicUserToken)
            delete(.appleMusicDevToken)
            delete(.appleMusicStorefront)
            delete(.appleMusicProfile)
        }
    }

    private func setData(_ data: Data, for account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    private func getData(for account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }
}
