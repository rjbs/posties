import Foundation
import JinxJSON
import JinxWire
import Testing
@testable import PostiesKit

private let lastSaved = "2026-12-15T12:00:00Z"

/// Checks that `FastmailNotesShim.amendSet` turns `Note/set` arguments
/// `given` into `expected`, both written as JSON.
private func checkAmendSet(_ given: String, _ expected: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
  let amended = FastmailNotesShim.amendSet(try JSONValue(parsing: given), lastSaved: lastSaved)
  #expect(amended == (try JSONValue(parsing: expected)), sourceLocation: sourceLocation)
}

/// Checks that a `Note/get` response holding notes `served`, when `asked`
/// were the ids requested, is cut down to `kept` and `notFound`.
private func checkRestrictGet(
  asked: [String], served: [String], kept: [String], notFound: [String],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let response: JSONValue = [
    "list": .array(served.map { ["id": .string($0), "title": "t"] }),
    "notFound": [],
    "state": "1",
  ]
  let restricted = FastmailNotesShim.restrictGet(response, to: asked)
  let keptIds = restricted["list"]?.arrayValue?.compactMap { $0["id"]?.stringValue }
  let notFoundIds = restricted["notFound"]?.arrayValue?.compactMap(\.stringValue)
  #expect(keptIds == kept, sourceLocation: sourceLocation)
  #expect(notFoundIds == notFound, sourceLocation: sourceLocation)
  #expect(restricted["state"] == "1", sourceLocation: sourceLocation)
}

@Test func setAddsIsHTMLBesideBody() throws {
  try checkAmendSet(
    #"{"update": {"A": {"body": "<b>x</b>"}}}"#,
    #"{"update": {"A": {"body": "<b>x</b>", "isHTML": true}}}"#
  )
}

@Test func setLeavesAnExplicitIsHTMLAlone() throws {
  try checkAmendSet(
    #"{"update": {"A": {"body": "x", "isHTML": false}}}"#,
    #"{"update": {"A": {"body": "x", "isHTML": false}}}"#
  )
}

@Test func setLeavesTitleOnlyUpdatesAlone() throws {
  try checkAmendSet(
    #"{"update": {"A": {"title": "t"}}}"#,
    #"{"update": {"A": {"title": "t"}}}"#
  )
}

@Test func setAddsLastSavedToCreates() throws {
  try checkAmendSet(
    #"{"create": {"n1": {"title": "t"}}}"#,
    #"{"create": {"n1": {"title": "t", "lastSaved": "2026-12-15T12:00:00Z"}}}"#
  )
}

@Test func setKeepsAGivenLastSaved() throws {
  try checkAmendSet(
    #"{"create": {"n1": {"lastSaved": "2020-01-01T00:00:00Z"}}}"#,
    #"{"create": {"n1": {"lastSaved": "2020-01-01T00:00:00Z"}}}"#
  )
}

@Test func setLeavesDestroysAlone() throws {
  try checkAmendSet(
    #"{"accountId": "u1", "destroy": ["A"]}"#,
    #"{"accountId": "u1", "destroy": ["A"]}"#
  )
}

@Test func getKeepsOnlyWhatWasAsked() {
  checkRestrictGet(asked: ["B"], served: ["A", "B", "C"], kept: ["B"], notFound: [])
}

@Test func getReportsMissingIdsAsNotFound() {
  checkRestrictGet(asked: ["B", "Z"], served: ["A", "B"], kept: ["B"], notFound: ["Z"])
}

@Test func getOfNothingKeepsNothing() {
  checkRestrictGet(asked: [], served: ["A", "B"], kept: [], notFound: [])
}

@Test func lastSavedIsAUTCDate() {
  #expect(FastmailNotesShim.utcDate(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00Z")
}
