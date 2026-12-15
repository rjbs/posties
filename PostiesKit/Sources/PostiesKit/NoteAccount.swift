import Foundation
import Jinx
import JinxJSON
import JinxPatch
import JinxStore
import JinxWire

public enum NoteAccountError: Error, LocalizedError {
  case noNotes
  case noSuchNote(String)

  public var errorDescription: String? {
    switch self {
    case .noNotes: "That token's session has no account with Notes."
    case .noSuchNote(let id): "There is no note with id \(id)."
    }
  }
}

/// One Fastmail account's notes: a Jinx mirror of its Note objects in a
/// database file of its own.
///
/// Only the session's primary account for Notes has any, so a token
/// names exactly one account.  Posties keeps several accounts by
/// opening one `NoteAccount` for each token.
public final class NoteAccount: Sendable {
  public static let fastmailSession = URL(string: "https://api.fastmail.com/jmap/session")!

  public let engine: SyncEngine<GRDBSyncStore>
  public let accountId: String

  init(engine: SyncEngine<GRDBSyncStore>, accountId: String) {
    self.engine = engine
    self.accountId = accountId
  }

  /// Opens the account whose token is `token`, keeping its mirror in
  /// `directory`.
  ///
  /// The account id is asked of the server once and remembered in
  /// `directory`, so later opens work offline.
  public static func open(
    token: String,
    directory: URL,
    sessionUrl: URL = fastmailSession
  ) async throws -> NoteAccount {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let client = JMAPClient(sessionUrl: sessionUrl, authenticator: BearerToken(token))
    let transport = FastmailNotesShim(wrapping: client)

    let accountFile = directory.appending(path: "account")
    let accountId: String
    if let saved = try? String(contentsOf: accountFile, encoding: .utf8), !saved.isEmpty {
      accountId = saved
    } else {
      let session = try await transport.fetchSession()
      guard let id = session.primaryAccountId(for: notesCapability) else { throw NoteAccountError.noNotes }
      try Data(id.utf8).write(to: accountFile)
      accountId = id
    }

    let store = try GRDBSyncStore(path: directory.appending(path: "notes.sqlite").path)
    let engine = try SyncEngine(
      configuration: SyncConfiguration(accountId: accountId, types: [NoteTypes.note]),
      transport: transport,
      store: store
    )
    return NoteAccount(engine: engine, accountId: accountId)
  }

  /// Pushes local changes and pulls the server's, once.
  public func sync() async throws {
    try await engine.sync()
  }

  /// Every note in the mirror, most recently saved first.
  public func notes() async throws -> [Note] {
    try await engine.objects(type: "Note")
      .compactMap(Note.init)
      .sorted { ($0.lastSaved ?? .distantFuture) > ($1.lastSaved ?? .distantFuture) }
  }

  public func note(id: String) async throws -> Note {
    guard let object = try await engine.object(type: "Note", id: id), let note = Note(object) else {
      throw NoteAccountError.noSuchNote(id)
    }
    return note
  }

  // MARK: - Writing
  //
  // Every write goes to the mirror and reaches the server on the next
  // sync, so it works offline.  Bodies are always written as HTML: see
  // FastmailNotesShim for why that matters.

  @discardableResult
  public func create(title: String, html: String) async throws -> LocalKey {
    try await engine.create("Note", .object([
      "title": .string(title),
      "body": .string(html),
      "isHTML": .bool(true),
      "isFlagged": .bool(false),
    ]))
  }

  public func setTitle(_ title: String, of note: Note) async throws {
    try await engine.update(note.key, patch: PatchObject(["title": .string(title)]))
  }

  public func setBody(html: String, of note: Note) async throws {
    try await engine.update(note.key, patch: PatchObject([
      "body": .string(html),
      "isHTML": .bool(true),
    ]))
  }

  public func destroy(_ note: Note) async throws {
    try await engine.destroy(note.key)
  }
}
