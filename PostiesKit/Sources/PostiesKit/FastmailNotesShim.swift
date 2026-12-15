import Foundation
import JinxJSON
import JinxWire

/// A transport that papers over the ways Fastmail's `Note` methods depart
/// from standard JMAP, so that Jinx need not know about them.  Each is a
/// server bug expected to be fixed; when all are, delete this file and
/// the line in `NoteAccount.open` that installs it.  See
/// doc/notes-api.md.
///
/// - A `Note/set` update that sets `body` must also set `isHTML`.  Jinx
///   sends only what changed, so the shim adds `isHTML: true`.  This is
///   right only because Posties writes nothing but HTML.
/// - A `Note/set` create must carry `lastSaved`.  The shim adds the
///   current time.
/// - `Note/get` ignores `ids` and returns every note.  The shim drops
///   what was not asked for and reports the missing ids as `notFound`.
public struct FastmailNotesShim: JMAPTransport {
  public var inner: any JMAPTransport
  public var now: @Sendable () -> Date

  public init(wrapping inner: any JMAPTransport, now: @escaping @Sendable () -> Date = { Date() }) {
    self.inner = inner
    self.now = now
  }

  public func fetchSession() async throws(JMAPError) -> Session {
    try await inner.fetchSession()
  }

  public func send(_ request: Request, to apiUrl: URL) async throws(JMAPError) -> Response {
    var request = request
    var askedFor: [String: [String]] = [:]
    let lastSaved = Self.utcDate(now())
    for i in request.methodCalls.indices {
      let call = request.methodCalls[i]
      switch call.name {
      case "Note/set":
        request.methodCalls[i].arguments = Self.amendSet(call.arguments, lastSaved: lastSaved)
      case "Note/get":
        if let ids = call.arguments["ids"]?.arrayValue {
          askedFor[call.callId] = ids.compactMap(\.stringValue)
        }
      default:
        break
      }
    }

    var response = try await inner.send(request, to: apiUrl)
    for i in response.methodResponses.indices {
      let reply = response.methodResponses[i]
      guard reply.name == "Note/get", let ids = askedFor[reply.callId] else { continue }
      response.methodResponses[i].arguments = Self.restrictGet(reply.arguments, to: ids)
    }
    return response
  }

  public func upload(_ data: Data, contentType: String, to uploadUrl: URL) async throws(JMAPError) -> UploadResponse {
    try await inner.upload(data, contentType: contentType, to: uploadUrl)
  }

  public func download(from url: URL, range: Range<Int>?) async throws(JMAPError) -> BlobDownload {
    try await inner.download(from: url, range: range)
  }

  public func events(from url: URL) -> AsyncThrowingStream<ServerSentEvent, any Error> {
    inner.events(from: url)
  }

  /// `Note/set` arguments with `isHTML` added beside every updated
  /// `body`, and `lastSaved` added to every create lacking one.
  public static func amendSet(_ arguments: JSONValue, lastSaved: String) -> JSONValue {
    var arguments = arguments
    if var updates = arguments["update"]?.objectValue {
      for (id, patch) in updates where patch["body"] != nil && patch["isHTML"] == nil {
        var patch = patch
        patch["isHTML"] = .bool(true)
        updates[id] = patch
      }
      arguments["update"] = .object(updates)
    }
    if var creates = arguments["create"]?.objectValue {
      for (id, note) in creates where note["lastSaved"] == nil {
        var note = note
        note["lastSaved"] = .string(lastSaved)
        creates[id] = note
      }
      arguments["create"] = .object(creates)
    }
    return arguments
  }

  /// A `Note/get` response cut down to `ids`, with any of them absent
  /// from the list moved to `notFound`.
  public static func restrictGet(_ arguments: JSONValue, to ids: [String]) -> JSONValue {
    var arguments = arguments
    let list = arguments["list"]?.arrayValue ?? []
    let wanted = Set(ids)
    let kept = list.filter { wanted.contains($0["id"]?.stringValue ?? "") }
    let found = Set(kept.compactMap { $0["id"]?.stringValue })
    let notFound = Set((arguments["notFound"]?.arrayValue ?? []).compactMap(\.stringValue))
      .union(wanted.subtracting(found))
    arguments["list"] = .array(kept)
    arguments["notFound"] = .array(notFound.sorted().map(JSONValue.string))
    return arguments
  }

  static func utcDate(_ date: Date) -> String {
    date.formatted(.iso8601)
  }
}
