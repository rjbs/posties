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

  /// The note with a local key, or `nil` if there is none.  Unlike the
  /// server's id, the local key exists from the moment a note is made.
  public func note(key: LocalKey) async throws -> Note? {
    try await engine.object(key: key).flatMap(Note.init)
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
    // The frame is the expanded one, even while collapsed, in screen
    // coordinates; it is null until the sticky has been placed.
    migrator.registerMigration("posties-2") { db in
      try db.execute(sql: """
        ALTER TABLE posties_sticky ADD COLUMN x REAL;
        ALTER TABLE posties_sticky ADD COLUMN y REAL;
        ALTER TABLE posties_sticky ADD COLUMN width REAL;
        ALTER TABLE posties_sticky ADD COLUMN height REAL;
        ALTER TABLE posties_sticky ADD COLUMN is_floating INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE posties_sticky ADD COLUMN is_collapsed INTEGER NOT NULL DEFAULT 0;
        """)
    }
    migrator.registerMigration("posties-3") { db in
      try db.execute(sql: "ALTER TABLE posties_sticky ADD COLUMN is_translucent INTEGER NOT NULL DEFAULT 0")
    }
    migrator.registerMigration("posties-4") { db in
      try db.execute(sql: "ALTER TABLE posties_sticky ADD COLUMN is_monospaced INTEGER NOT NULL DEFAULT 0")
    }
    try migrator.migrate(pool)
    return pool
  }
}

// MARK: - Stickies

/// How a sticky's window is laid out on this Mac.  None of it syncs: two
/// Macs may show the same note in different places, or not at all.
public struct StickyLayout: Sendable, Hashable {
  /// The window's frame when expanded, or `nil` for one never placed.
  public var frame: CGRect?
  public var isFloating: Bool
  public var isCollapsed: Bool
  public var isTranslucent: Bool
  /// Whether the text is in a monospaced face rather than the usual
  /// proportional one.
  public var isMonospaced: Bool

  public init(
    frame: CGRect? = nil,
    isFloating: Bool = false,
    isCollapsed: Bool = false,
    isTranslucent: Bool = false,
    isMonospaced: Bool = false
  ) {
    self.frame = frame
    self.isFloating = isFloating
    self.isCollapsed = isCollapsed
    self.isTranslucent = isTranslucent
    self.isMonospaced = isMonospaced
  }
}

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

  /// A sticky's layout, or the default for a note never shown as one.
  public func layout(_ key: LocalKey) async throws -> StickyLayout {
    try await database.read { db in
      guard let row = try Row.fetchOne(
        db,
        sql: "SELECT x, y, width, height, is_floating, is_collapsed, is_translucent, is_monospaced FROM posties_sticky WHERE key = ?",
        arguments: [key.rawValue]
      ) else { return StickyLayout() }
      var frame: CGRect?
      if let x: Double = row["x"], let y: Double = row["y"],
         let width: Double = row["width"], let height: Double = row["height"] {
        frame = CGRect(x: x, y: y, width: width, height: height)
      }
      return StickyLayout(
        frame: frame,
        isFloating: row["is_floating"],
        isCollapsed: row["is_collapsed"],
        isTranslucent: row["is_translucent"],
        isMonospaced: row["is_monospaced"]
      )
    }
  }

  /// Records a sticky's layout, leaving whether it is open alone.
  public func setLayout(_ key: LocalKey, _ layout: StickyLayout) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO posties_sticky (key, is_open, x, y, width, height, is_floating, is_collapsed, is_translucent, is_monospaced)
          VALUES (?, 1, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT (key) DO UPDATE SET
            x = excluded.x, y = excluded.y, width = excluded.width, height = excluded.height,
            is_floating = excluded.is_floating, is_collapsed = excluded.is_collapsed,
            is_translucent = excluded.is_translucent, is_monospaced = excluded.is_monospaced
          """,
        arguments: [
          key.rawValue,
          layout.frame.map { Double($0.minX) }, layout.frame.map { Double($0.minY) },
          layout.frame.map { Double($0.width) }, layout.frame.map { Double($0.height) },
          layout.isFloating, layout.isCollapsed, layout.isTranslucent, layout.isMonospaced,
        ]
      )
    }
  }
}
