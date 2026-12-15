import Foundation
import PostiesKit

let usage = """
  usage: posties [--account NAME] COMMAND [ARGS]

  The account's token is read from POSTIES_<NAME>_TOKEN, and its mirror
  is kept in ~/Library/Application Support/Posties/accounts/NAME.  NAME
  defaults to "test".

  Every command syncs before and after it runs.

    list                   list notes, newest first
    show ID                print a note's title and body
    create TITLE HTML      create a note
    title ID TITLE         retitle a note
    body ID HTML           replace a note's body
    destroy ID             destroy a note
  """

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
var accountName = "test"
if args.first == "--account" {
  guard args.count >= 2 else { fail(usage) }
  accountName = args[1]
  args.removeFirst(2)
}
guard let command = args.first else { fail(usage) }
args.removeFirst()

let tokenVariable = "POSTIES_\(accountName.uppercased())_TOKEN"
guard let token = ProcessInfo.processInfo.environment[tokenVariable] else {
  fail("no token in $\(tokenVariable)")
}

let directory = URL.applicationSupportDirectory
  .appending(path: "Posties/accounts/\(accountName)")

func describe(_ note: Note) -> String {
  let id = note.id ?? "(new)"
  let pending = note.isPending ? " *" : ""
  return "\(id)\(pending)  \(note.title)"
}

do {
  let account = try await NoteAccount.open(token: token, directory: directory)
  try await account.sync()

  switch (command, args.count) {
  case ("list", 0):
    for note in try await account.notes() { print(describe(note)) }
  case ("show", 1):
    let note = try await account.note(id: args[0])
    print(describe(note))
    print("isHTML: \(note.isHTML)  lastSaved: \(note.lastSaved.map { "\($0)" } ?? "-")")
    print(note.body)
  case ("create", 2):
    try await account.create(title: args[0], html: args[1])
  case ("title", 2):
    try await account.setTitle(args[1], of: try await account.note(id: args[0]))
  case ("body", 2):
    try await account.setBody(html: args[1], of: try await account.note(id: args[0]))
  case ("destroy", 1):
    try await account.destroy(try await account.note(id: args[0]))
  default:
    fail(usage)
  }

  if command != "list" && command != "show" {
    try await account.sync()
    for note in try await account.notes() { print(describe(note)) }
  }
} catch {
  fail("\(error.localizedDescription)")
}
