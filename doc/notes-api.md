# Fastmail's Notes API, as probed

What Fastmail's `Note` type actually does, found on 2026-12-15 by
sending calls with `bin/jmap` to a test account.  Where it departs from
standard JMAP, the consequence for Posties or Jinx follows.

## Capability

- The capability is `https://www.fastmail.com/dev/notes`.  Its session
  and account capability objects are both empty.
- Only the primary account has it; other accounts in the same session
  (shared calendars, and so on) do not.
- Blob extensions (`urn:ietf:params:jmap:blob`) are not advertised in
  this session.

## Properties

| Property | Type | Notes |
|---|---|---|
| `id` | String | An uppercase UUID; durable across title and body updates |
| `title` | String | Independent of the body |
| `body` | String | HTML or plain text, as `isHTML` says |
| `isHTML` | Boolean | |
| `isFlagged` | Boolean | |
| `isReadOnly` | Boolean | |
| `lastSaved` | UTCDate | Required on create; the server sets it on update |

Bodies written by other clients are complete documents
(`<!DOCTYPE html><html><head><title></title></head><body>…`), with a
`<div>` per line and `<div><br></div>` for a blank line.  A body written
through the API is stored as sent, plus a trailing newline.

## Methods

- **`Note/get`** ignores `ids` and `properties`: every call returns every
  note in full, and `notFound` is always empty.  An unresolved creation
  reference such as `#n1` in `ids` likewise returns everything.
- **`Note/changes`** always fails with `cannotCalculateChanges`
  ("Not currently supported for this object type"), even from the
  current state.  Sync is therefore a full refetch whenever the state
  moves.
- **`Note/query`** fails with `serverFail`, with or without `filter` and
  `sort`.  Posties does not need it.
- **`Note/set`** works for create, update and destroy, but:
  - a create without `lastSaved` fails with `invalidProperties`;
  - an update that sets `body` without `isHTML`, or the reverse, fails
    with `invalidArguments`: "When setting body or isHTML, must always
    pass both".
- A failing call is accompanied by an unrequested `showMessage` response
  under a server-chosen call id, carrying a user-facing error text.

## State and push

- The `Note` state is a counter shared with the account's other data:
  one write moved it by about four.  It holds still when nothing is
  written.
- EventSource reports `Note` in its `StateChange` events.  One title
  update produced three events in a row (11937, 11938, 11939), so a
  client should debounce before syncing.

## Consequences

For Jinx, if it took these on (it will not; see below):

1. **Properties that must travel together.**  Jinx diffs to build
   patches, so a body edit yields `{ body }` alone, which the server
   rejects.  The type descriptor needs a way to say that `body` and
   `isHTML` are always sent together.
2. **`/get` that returns more than asked.**  A full mirror fetches with
   `ids: null` and is unaffected, but any fetch of specific ids (after a
   push, say) gets every note back.  Jinx must accept objects it did not
   ask for, or at least not choke on them.
3. **Normalized values echo back as changes.**  The trailing newline the
   server adds means the value Jinx pushed never equals what it reads
   back.  The rebase handles this as an ordinary server change, but the
   app should not treat it as a remote edit (for instance, by moving the
   cursor).
4. **No `/changes`**, so every state change is a full refetch.  Cheap at
   the scale of a few hundred notes.
5. Unrequested `showMessage` responses are harmless: JinxWire matches
   responses by call id.

## Where the workarounds live

The server bugs (`ids` and `properties` ignored, `lastSaved` required,
`body` and `isHTML` inseparable) are expected to be fixed, so Jinx does
not learn about them.  Posties wraps `JMAPClient` in a transport of its
own that adds `isHTML: true` to any `Note/set` update setting `body`,
adds `lastSaved` to creates, and filters `Note/get` lists to the ids
asked for.  When the server is fixed, that file and the line installing
it are deleted.

For Posties:

- New notes must set `lastSaved`.
- The HTML importer must accept complete documents and bare fragments
  alike, and treat `<div>` as a line.
- Only the primary account has Notes, so "two accounts" means two
  sessions with two tokens, not two accounts in one session.

## What the web editor writes

A note written by hand in Fastmail's web editor (2026-12-15) came back as
a complete document with a `<div>` per line, `<div><br></div>` for a
blank line, `<b>`, `<i>`, `<u>` and `<a href>`.  The editor puts `&nbsp;`
on both sides of each formatted run, where a plain space was typed.

Its lists (checked the same day) are `<ul>` or `<ol>` with an `<li>` per
item, set between the `<div>` lines, as in
`<div>Bullets:</div><ul><li>one</li><li>two</li></ul><div>…`.  Posties writes
lists the same way, with a nested list inside the item before it and
`<br>` for an empty item.  Nesting from the web editor is untested.

## Not yet probed

- What Apple Notes writes.
