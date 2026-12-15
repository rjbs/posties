import Foundation
import GRDB
import JinxStore
import Testing
@testable import PostiesKit

/// Makes a database holding `notes` notes, with local keys 1 through
/// `notes`; opens the stickies in `opened` and then closes those in
/// `closed`; destroys the notes in `destroyed`; and checks that the
/// stickies left open are `open`.
private func checkStickies(
  notes: Int,
  opened: [Int64],
  closed: [Int64] = [],
  destroyed: [Int64] = [],
  open expected: [Int64],
  sourceLocation: SourceLocation = #_sourceLocation
) async throws {
  let directory = URL.temporaryDirectory.appending(path: "posties-test-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }

  let database = try NoteAccount.openDatabase(at: directory.appending(path: "notes.sqlite"))
  try await database.write { db in
    for i in 1...notes {
      try db.execute(
        sql: "INSERT INTO jinx_object (account, type, id, local) VALUES ('u1', 'Note', ?, '{}')",
        arguments: ["N\(i)"]
      )
    }
  }

  let stickies = StickyStore(database: database)
  for key in opened { try await stickies.setOpen(LocalKey(key), true) }
  for key in closed { try await stickies.setOpen(LocalKey(key), false) }
  try await database.write { db in
    for key in destroyed {
      try db.execute(sql: "DELETE FROM jinx_object WHERE key = ?", arguments: [key])
    }
  }

  let open = try await stickies.openKeys().map(\.rawValue)
  #expect(open == expected, sourceLocation: sourceLocation)
}

@Test func openedStickiesAreOpen() async throws {
  try await checkStickies(notes: 3, opened: [3, 1], open: [1, 3])
}

@Test func closedStickiesAreNot() async throws {
  try await checkStickies(notes: 3, opened: [1, 2, 3], closed: [2], open: [1, 3])
}

@Test func closingEveryStickyLeavesNone() async throws {
  try await checkStickies(notes: 2, opened: [1, 2], closed: [1, 2], open: [])
}

@Test func openingTwiceIsHarmless() async throws {
  try await checkStickies(notes: 1, opened: [1, 1], open: [1])
}

@Test func destroyingANoteTakesItsSticky() async throws {
  try await checkStickies(notes: 3, opened: [1, 2, 3], destroyed: [2], open: [1, 3])
}
