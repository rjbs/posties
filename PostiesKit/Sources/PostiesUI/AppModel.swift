import Foundation
import JinxStore
import Observation
import PostiesKit

/// Names one sticky: a note, by its account and local key.  It is the
/// value each sticky window is opened for.
public struct StickyRef: Codable, Hashable, Sendable {
  public var account: String
  public var key: LocalKey

  public init(account: String, key: LocalKey) {
    self.account = account
    self.key = key
  }
}

public enum AppModelError: Error, LocalizedError {
  case noToken(String)
  case badName
  case duplicateName(String)

  public var errorDescription: String? {
    switch self {
    case .noToken(let name): "There is no token in the Keychain for \(name)."
    case .badName: "An account name must be non-empty and contain no slash."
    case .duplicateName(let name): "There is already an account named \(name)."
    }
  }
}

/// Every account Posties is set up for, each syncing in the background.
@MainActor @Observable
public final class AppModel {
  public private(set) var accounts: [AccountModel] = []
  /// Accounts that could not be opened at launch, by name, with why.
  public private(set) var loadFailures: [String: String] = [:]
  /// Set as the app quits, so that sticky windows closing then are not
  /// taken as the user closing them.
  @ObservationIgnored public var isTerminating = false
  /// Whether the stickies open at last quit have been opened again.
  @ObservationIgnored public var restoredStickies = false
  @ObservationIgnored private let registry = AccountRegistry()
  @ObservationIgnored private var loaded = false

  public init() {}

  /// Opens every registered account.  Later calls do nothing.
  public func load() async {
    guard !loaded else { return }
    loaded = true
    for name in registry.names() {
      do {
        guard let token = try TokenStore.token(for: name) else { throw AppModelError.noToken(name) }
        try await open(name: name, token: token)
      } catch {
        loadFailures[name] = error.localizedDescription
      }
    }
  }

  private func open(name: String, token: String) async throws {
    let account = try await NoteAccount.open(token: token, directory: PostiesFiles.directory(forAccount: name))
    let model = AccountModel(name: name, account: account)
    model.start()
    accounts.append(model)
  }

  public func account(named name: String) -> AccountModel? {
    accounts.first { $0.name == name }
  }

  /// Adds an account.  The token is checked with the server before
  /// anything is saved, unless a database for that name is already
  /// on disk, say from the command-line tool.
  public func addAccount(name: String, token: String) async throws {
    let name = name.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty, !name.contains("/") else { throw AppModelError.badName }
    guard !registry.names().contains(name) else { throw AppModelError.duplicateName(name) }
    try await open(name: name, token: token)
    try TokenStore.setToken(token, for: name)
    try registry.save(registry.names() + [name])
    loadFailures[name] = nil
  }

  /// Forgets an account: its token, its mirror and its stickies.  The
  /// notes on the server are untouched.
  public func removeAccount(named name: String) throws {
    if let model = account(named: name) {
      model.stop()
      accounts.removeAll { $0 === model }
    }
    loadFailures[name] = nil
    try TokenStore.removeToken(for: name)
    try registry.save(registry.names().filter { $0 != name })
    try? FileManager.default.removeItem(at: PostiesFiles.directory(forAccount: name))
  }

  /// The stickies open at last quit, across every account.
  public func openStickies() async -> [StickyRef] {
    var refs: [StickyRef] = []
    for account in accounts {
      let keys = (try? await account.account.stickies.openKeys()) ?? []
      refs += keys.map { StickyRef(account: account.name, key: $0) }
    }
    return refs
  }

  public func setSticky(_ ref: StickyRef, isOpen: Bool) {
    guard let account = account(named: ref.account) else { return }
    Task { try? await account.account.stickies.setOpen(ref.key, isOpen) }
  }
}

/// One account's notes, kept current from its mirror while it syncs.
@MainActor @Observable
public final class AccountModel: Identifiable {
  public let name: String
  nonisolated public var id: String { name }
  /// Most recently saved first.
  public private(set) var notes: [Note] = []
  /// The last sync failure, if the most recent sync failed.
  public private(set) var syncFailure: String?
  @ObservationIgnored let account: NoteAccount
  @ObservationIgnored private var tasks: [Task<Void, Never>] = []

  init(name: String, account: NoteAccount) {
    self.name = name
    self.account = account
  }

  public func note(_ key: LocalKey) -> Note? {
    notes.first { $0.key == key }
  }

  /// Loads the notes and keeps them current: every change set reloads
  /// them all, which is cheap at the scale of a few hundred notes.
  func start() {
    let engine = account.engine
    tasks.append(Task { [weak self] in
      let changes = await engine.changes()
      await self?.reload()
      for await _ in changes { await self?.reload() }
    })
    tasks.append(Task {
      // Push keeps the mirror current; the poll is a backstop for a push
      // connection that has quietly died.
      await engine.run(pollInterval: .seconds(300))
    })
    tasks.append(Task { [weak self] in
      // A sync failure is recorded in the engine's status rather than
      // thrown from its run loop, so it's read from there.
      while !Task.isCancelled {
        if let status = try? await engine.currentStatus() {
          self?.syncFailure = status.lastFailure
        }
        try? await Task.sleep(for: .seconds(2))
      }
    })
  }

  func stop() {
    tasks.forEach { $0.cancel() }
    tasks = []
  }

  private func reload() async {
    if let notes = try? await account.notes() { self.notes = notes }
  }
}
