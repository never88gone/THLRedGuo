import Foundation
import Security

public enum TopShelfKeychainAccessGroupResolver {
    private static let lock = NSLock()
    private static var cachedGroups: [String: String] = [:]

    public static func resolve(sharedSuffix: String, teamPrefixFallback: String = "876385K952") -> String {
        lock.lock()
        defer { lock.unlock() }

        if let cached = cachedGroups[sharedSuffix] {
            return cached
        }

        let resolved = probeActiveAccessGroup() ?? "\(teamPrefixFallback).\(sharedSuffix)"
        cachedGroups[sharedSuffix] = resolved
        return resolved
    }

    private static func probeActiveAccessGroup() -> String? {
        let account = "probe.\(UUID().uuidString)"
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.thl.tvtopshelf.probe",
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = Data([0x01])
        addQuery[kSecReturnAttributes as String] = kCFBooleanTrue

        var result: AnyObject?
        let status = SecItemAdd(addQuery as CFDictionary, &result)
        SecItemDelete(baseQuery as CFDictionary)

        guard status == errSecSuccess,
              let attributes = result as? [String: Any],
              let group = attributes[kSecAttrAccessGroup as String] as? String,
              !group.isEmpty else {
            return nil
        }

        return group
    }
}
