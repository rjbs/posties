import Foundation
import Security

/// Where Posties keeps its files: the list of accounts, and a directory
/// per account holding its database.
public enum PostiesFiles {
  public static var root: URL {
    URL.applicationSupportDirectory.appending(path: "Posties")
  }

  public static func directory(forAccount name: String) -> URL {
    root.appending(path: "accounts/\(name)")
  }
}

/// The accounts Posties is set up for, by the name the user gave each,
/// in the order they were added.  Tokens are not here but in the
/// Keychain; see `TokenStore`.
public struct AccountRegistry: Sendable {
  public var file: URL

  public init(file: URL = PostiesFiles.root.appending(path: "accounts.json")) {
    self.file = file
  }

  public func names() -> [String] {
    guard let data = try? Data(contentsOf: file) else { return [] }
    return (try? JSONDecoder().decode([String].self, from: data)) ?? []
  }

  public func save(_ names: [String]) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(names).write(to: file, options: .atomic)
  }
}

public enum TokenStoreError: Error, LocalizedError {
  case keychain(OSStatus)

  public var errorDescription: String? {
    switch self {
    case .keychain(let status):
      "Keychain error: \(SecCopyErrorMessageString(status, nil) as String? ?? "\(status)")"
    }
  }
}

/// API tokens in the login Keychain, one generic password per account
/// name.
public enum TokenStore {
  static let service = "systems.semiotic.posties"

  private static func query(_ name: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: name,
    ]
  }

  public static func token(for name: String) throws -> String? {
    var query = query(name)
    query[kSecReturnData as String] = true
    var result: AnyObject?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else { throw TokenStoreError.keychain(status) }
    return (result as? Data).flatMap { String(data: $0, encoding: .utf8) }
  }

  public static func setToken(_ token: String, for name: String) throws {
    let data = Data(token.utf8)
    let status = SecItemUpdate(query(name) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if status == errSecItemNotFound {
      var item = query(name)
      item[kSecValueData as String] = data
      let added = SecItemAdd(item as CFDictionary, nil)
      guard added == errSecSuccess else { throw TokenStoreError.keychain(added) }
    } else if status != errSecSuccess {
      throw TokenStoreError.keychain(status)
    }
  }

  public static func removeToken(for name: String) throws {
    let status = SecItemDelete(query(name) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw TokenStoreError.keychain(status) }
  }
}
