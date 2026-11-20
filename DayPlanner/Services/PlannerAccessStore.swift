import Foundation
import Security

// A private preview credential, scoped to its backend. This never stores an OpenAI key.
struct PlannerAccessStore {
    private let service = "com.shatbera.dayplanner.preview-access"

    func token(for endpoint: URL) throws -> String? {
        var query = attributes(for: endpoint)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else { throw AccessError.readFailed }
        return token
    }

    func save(_ token: String, for endpoint: URL) throws {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: "^[A-Za-z0-9_-]{32,256}$", options: .regularExpression) != nil,
              !value.hasPrefix("sk-") else { throw AccessError.invalidCode }
        let query = attributes(for: endpoint)
        let update = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = Data(value.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw AccessError.writeFailed }
        } else if status != errSecSuccess { throw AccessError.writeFailed }
    }

    func remove(for endpoint: URL) throws {
        let status = SecItemDelete(attributes(for: endpoint) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccessError.writeFailed }
    }

    private func attributes(for endpoint: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: endpoint.absoluteString,
         kSecAttrSynchronizable as String: false]
    }

    enum AccessError: LocalizedError {
        case invalidCode, readFailed, writeFailed
        var errorDescription: String? {
            switch self {
            case .invalidCode: "Enter the preview access code supplied for this build. An OpenAI API key cannot be used here."
            case .readFailed: "Couldn’t read preview access. Unlock your device and try again."
            case .writeFailed: "Couldn’t save preview access on this device. Please try again."
            }
        }
    }
}
