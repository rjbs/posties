# Posties: plan

Posties replaces macOS Stickies.  Each sticky is a window showing one note
from a Fastmail account, synced over JMAP with Jinx (`../jinx`).

## Decisions

- **Storage is Fastmail Notes**, through the `Note/get`, `Note/set` and
  `Note/changes` API.  Notes are emails under the hood, but the API gives
  them durable ids, so that detail does not leak.  Files was the
  alternative; it lacks a web editor and would need offline blob uploads.
- **Not every note is a sticky.**  The app lists the account's notes, and
  clicking one opens it as a sticky.  Closing a sticky stops displaying
  it; the note is not destroyed.
- **Color comes from the title.**  A sticky is grey unless the first
  character of its note's title is a colored circle emoji, in which case
  the sticky takes that color and the emoji (and one following space) is
  hidden.  Changing color rewrites the title, so color syncs and shows in
  Fastmail's web UI.  The emoji names the background color; ⚫ and ⚪
  are literal, giving white text on black and black text on white.
  Every sticky has a thin border, so that a white one stays visible on a
  light desktop.
- **A sticky has a title bar** showing the title, where it is edited.
  To be refined later.
- **Everything else is local-only state**, keyed by account and note id:
  which notes are open as stickies, frame, floating, translucency,
  collapsed, and whether the text is monospaced.  Two clients may show
  different sets of stickies in different places.  Text is in the system
  font, SF, or its monospaced face, SF Mono; the size is one local
  setting for the whole app.
- **Formatting is a subset of HTML:** bold, italic, underline, links, and
  bulleted and numbered lists, nested as deep as wanted.  A note whose
  body holds markup outside the subset warns on the first edit that
  saving will lose it.
- **Conflicts are last-write-wins** on the whole body.  CRDTs await some
  future API.
- **Several accounts**, each with its own Jinx engine and its own
  database file, which also holds that account's local sticky state.
- **Credentials are API tokens**, one per account, stored in the
  Keychain.  Notes are not in a public OAuth scope, so OAuth waits.
- **Each sticky is an AppKit window holding SwiftUI.**  The window is a
  borderless `NSWindow`, made and tracked by the app model; its contents
  are a SwiftUI view drawing the colored body and title bar.  SwiftUI
  scenes were the first plan, but nearly everything a sticky does is
  per-window behavior SwiftUI offers only per scene or not at all: exact
  frames from the database, floating, collapse, and reopening at launch
  without a view to do it from.  The notes list and Settings are
  SwiftUI scenes.

## Phases

### 0. Probe

`bin/jmap`, a Perl tool that sends raw JMAP calls with a test
account's token from `POSTIES_TEST_TOKEN`, answering the questions
below.  Findings are in [notes-api.md](notes-api.md).

- the Notes capability URN and its session properties;
- `Note/get`: the full property list, and how title and body relate
  (is the title independent, or derived from the body?);
- `Note/changes` and `Note/query`: do they work, and is
  `canCalculateChanges` true?
- `Note/set`: create, update of title and body, destroy; are ids stable
  across body updates?
- what body HTML looks like when written by Fastmail's web editor and by
  Apple Notes, for bold, italic, links and lists;
- whether Note state changes arrive over EventSource.

### 1. Sync

A `TypeDescriptor` for Note, defined in this app since the capability is
Fastmail's own.  A full mirror per account in its own GRDB file.  A CLI
command that syncs an account and lists its notes, to prove it before
any UI exists.

### 2. App skeleton

Account setup (token into the Keychain), the notes list grouped by
account, "open as sticky", and the local sticky-state table.

### 3. The sticky window

Plain window, colored body, title bar with the color emoji hidden, drag
to move, close box, color menu, float on top, collapse, frame saved and
restored per note.

### 4. Text

HTML subset to `AttributedString` and back: bold, italic, underline,
links and lists.  The unsupported-markup warning.  The editor is an
`NSTextView`, not SwiftUI's `TextEditor`: the window is AppKit anyway,
and `NSTextView` gives the Format menu, undo, link detection and a hook
before every change.  It also supports lists natively (`NSTextList`):
it draws them, and Return, Tab and Shift-Tab edit them.  Posties reads
and writes `<ul>`, `<ol>` and `<li>`, and adds Format menu commands and
Notes-style typed markers (`- `, `* `, `1. `) to start a list.

### 5. Polish

Typeface and size, translucency, live updates from push.

## Several accounts

New stickies (File > New Sticky) go to a default account, chosen in
Settings; any sticky can be moved to another account from its menu.  The
accounts may belong to different Fastmail customers, so a move is a copy
and a destroy, and the original is destroyed only once the server has
the copy.
