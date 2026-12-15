import Foundation
import Jinx
import JinxJSON
import JinxStore

/// Fastmail's Notes capability.  It is Fastmail's own, so its type
/// descriptor lives here rather than in JinxTypes.
public let notesCapability = "https://www.fastmail.com/dev/notes"

public enum NoteTypes {
  /// Note, mirrored in full.  Other clients write notes too, so Posties
  /// owns only what it edits; `lastSaved` and `isReadOnly` are the
  /// server's.
  public static let note = TypeDescriptor(
    name: "Note",
    capability: notesCapability,
    ownedProperties: ["title", "body", "isHTML", "isFlagged"]
  )
}

/// One note, as the mirror holds it: the server's value with any local
/// edits not yet pushed applied over it.
public struct Note: Sendable, Hashable {
  public var key: LocalKey
  /// The server's id, or `nil` for a note created here and not yet
  /// pushed.
  public var id: String?
  public var title: String
  /// HTML when `isHTML`, otherwise plain text.
  public var body: String
  public var isHTML: Bool
  public var isFlagged: Bool
  public var isReadOnly: Bool
  public var lastSaved: Date?
  /// Whether a local change is waiting to be pushed.
  public var isPending: Bool

  public init?(_ object: SyncedObject) {
    guard object.type == "Note" else { return nil }
    let value = object.value
    self.key = object.key
    self.id = object.id
    self.title = value["title"]?.stringValue ?? ""
    self.body = value["body"]?.stringValue ?? ""
    self.isHTML = value["isHTML"]?.boolValue ?? false
    self.isFlagged = value["isFlagged"]?.boolValue ?? false
    self.isReadOnly = value["isReadOnly"]?.boolValue ?? false
    self.lastSaved = value["lastSaved"]?.stringValue.flatMap { try? Date($0, strategy: .iso8601) }
    self.isPending = object.pending != nil
  }
}
