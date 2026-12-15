import Foundation
import GRDB
import JinxStore
import Testing
@testable import PostiesKit

/// A database in a directory of its own, holding `count` notes with
/// local keys 1 through `count`.
private func makeDatabase(notes count: Int) async throws -> (any DatabaseWriter, URL) {
  let directory = URL.temporaryDirectory.appending(path: "posties-test-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  let database = try NoteAccount.openDatabase(at: directory.appending(path: "notes.sqlite"))
  try await database.write { db in
    for i in 1...count {
      try db.execute(
        sql: "INSERT INTO jinx_object (account, type, id, local) VALUES ('u1', 'Note', ?, '{}')",
        arguments: ["N\(i)"]
      )
    }
  }
  return (database, directory)
}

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
  let (database, directory) = try await makeDatabase(notes: notes)
  defer { try? FileManager.default.removeItem(at: directory) }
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

/// For one note: saves `saved` as its layout, if given, then sets it open
/// or closed, if `open` is given, and checks that its layout is
/// `expected` and whether it is open is `isOpen`.
private func checkLayout(
  saved: StickyLayout?,
  open: Bool? = nil,
  expected: StickyLayout,
  isOpen: Bool,
  sourceLocation: SourceLocation = #_sourceLocation
) async throws {
  let (database, directory) = try await makeDatabase(notes: 1)
  defer { try? FileManager.default.removeItem(at: directory) }
  let stickies = StickyStore(database: database)
  let key = LocalKey(1)

  if let saved { try await stickies.setLayout(key, saved) }
  if let open { try await stickies.setOpen(key, open) }

  #expect(try await stickies.layout(key) == expected, sourceLocation: sourceLocation)
  #expect(try await stickies.openKeys().contains(key) == isOpen, sourceLocation: sourceLocation)
}

private let placed = StickyLayout(
  frame: CGRect(x: 100, y: 200.5, width: 240, height: 180),
  isFloating: true,
  isCollapsed: true,
  isTranslucent: true,
  isMonospaced: true
)

@Test func aNoteNeverShownHasTheDefaultLayout() async throws {
  try await checkLayout(saved: nil, expected: StickyLayout(), isOpen: false)
}

@Test func aLayoutIsKept() async throws {
  try await checkLayout(saved: placed, expected: placed, isOpen: true)
}

@Test func aLayoutWithoutAFrameIsKept() async throws {
  let unplaced = StickyLayout(frame: nil, isFloating: true)
  try await checkLayout(saved: unplaced, expected: unplaced, isOpen: true)
}

@Test func closingAStickyKeepsItsLayout() async throws {
  try await checkLayout(saved: placed, open: false, expected: placed, isOpen: false)
}

@Test func openingAStickyKeepsItsLayout() async throws {
  try await checkLayout(saved: placed, open: true, expected: placed, isOpen: true)
}
