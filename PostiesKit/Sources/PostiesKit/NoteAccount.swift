import Foundation
import GRDB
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

/// One Fastmail account's notes: a Jinx mirror of its Note objects, and
/// Posties' local state about them, in a database file of its own.
///
/// Only the session's primary account for Notes has any, so a token
/// names exactly one account.  Posties keeps several accounts by
/// opening one `NoteAccount` for each token.
public final class NoteAccount: Sendable {
  public static let fastmailSession = URL(string: "https://api.fastmail.com/jmap/session")!

  public let engine: SyncEngine<GRDBSyncStore>
  public let accountId: String
  public let stickies: StickyStore

  init(engine: SyncEngine<GRDBSyncStore>, accountId: String, database: any DatabaseWriter) {
    self.engine = engine
    self.accountId = accountId
    self.stickies = StickyStore(database: database)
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

    let database = try openDatabase(at: directory.appending(path: "notes.sqlite"))
    let engine = try SyncEngine(
      configuration: SyncConfiguration(
        accountId: accountId,
        types: [NoteTypes.note],
        // The app and the command-line tool may share the database.
        signalName: "systems.semiotic.posties.\(accountId)"
      ),
      transport: transport,
      store: GRDBSyncStore(writer: database)
    )
    return NoteAccount(engine: engine, accountId: accountId, database: database)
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

// MARK: - The database

extension NoteAccount {
  /// Opens the account's database, with Jinx's tables and Posties' own.
  ///
  /// A sticky's row references its note's row in Jinx's object table, so
  /// a note destroyed, here or on the server, takes its sticky with it.
  /// It references the local key rather than the server's id so that a
  /// note made here can be a sticky before it has been pushed.
  static func openDatabase(at url: URL) throws -> any DatabaseWriter {
    var configuration = Configuration()
    configuration.foreignKeysEnabled = true
    let pool = try DatabasePool(path: url.path, configuration: configuration)
    var migrator = DatabaseMigrator()
    GRDBSyncStore.registerMigrations(in: &migrator)
    migrator.registerMigration("posties-1") { db in
      try db.execute(sql: """
        CREATE TABLE posties_sticky (
          key     INTEGER PRIMARY KEY REFERENCES jinx_object(key) ON DELETE CASCADE,
          is_open INTEGER NOT NULL
        );
        """)
    }
    try migrator.migrate(pool)
    return pool
  }
}

// MARK: - Stickies

/// What Posties keeps locally about stickies, in the account's database.
public struct StickyStore: Sendable {
  let database: any DatabaseWriter

  /// The notes shown as stickies, by local key.
  public func openKeys() async throws -> [LocalKey] {
    try await database.read { db in
      try Int64.fetchAll(db, sql: "SELECT key FROM posties_sticky WHERE is_open ORDER BY key")
        .map(LocalKey.init)
    }
  }

  /// Shows a note as a sticky, or stops showing it.  Closing a sticky
  /// keeps its row, so that what is kept about it locally survives until
  /// it is opened again.
  public func setOpen(_ key: LocalKey, _ isOpen: Bool) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO posties_sticky (key, is_open) VALUES (?, ?)
          ON CONFLICT (key) DO UPDATE SET is_open = excluded.is_open
          """,
        arguments: [key.rawValue, isOpen]
      )
    }
  }
}
