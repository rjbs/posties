import PostiesKit
import SwiftUI

/// The notes of each account, one account at a time under a tab, from
/// which any can be opened as a sticky.
struct NotesView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.openSettings) private var openSettings
  @State private var selection: Set<StickyRef> = []
  @AppStorage("notesTab") private var chosenTab = ""

  var body: some View {
    Group {
      if model.accountNames.isEmpty {
        ContentUnavailableView {
          Label("No Accounts", systemImage: "note.text")
        } description: {
          Text("Add a Fastmail account to see its notes.")
        } actions: {
          Button("Open Settings") { openSettings() }
        }
      } else {
        if model.accountNames.count > 1 {
          TabView(selection: Binding(get: { tab }, set: { chosenTab = $0 })) {
            ForEach(model.accountNames, id: \.self) { name in
              Tab(value: name) { notes(of: name) } label: { Text(name) }
            }
          }
        } else {
          notes(of: tab)
        }
      }
    }
    .frame(minWidth: 320, minHeight: 300)
    .toolbar {
      Button("New Note", systemImage: "square.and.pencil") {
        model.newSticky(in: tab)
      }
      .help("Make a new note in this account, as a sticky")
      .disabled(model.account(named: tab) == nil)
    }
    .onChange(of: tab) { selection = [] }
    .task { await model.load() }
    .onAppear { NotesWindow.isOpen = true }
    .onDisappear {
      // Every window closes as the app quits, which is not closing this
      // one to keep it closed.
      if !model.isTerminating { NotesWindow.isOpen = false }
    }
  }

  /// The account whose tab is shown: the one last chosen, if it is still
  /// set up, or else the first.
  private var tab: String {
    model.accountNames.contains(chosenTab) ? chosenTab : model.accountNames.first ?? ""
  }

  @ViewBuilder
  private func notes(of name: String) -> some View {
    if let account = model.account(named: name) {
      list(of: account)
    } else if let failure = model.loadFailures[name] {
      ContentUnavailableView {
        Label("Not Opened", systemImage: "exclamationmark.triangle")
      } description: {
        Text(failure)
      }
    } else {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func list(of account: AccountModel) -> some View {
    List(selection: $selection) {
      ForEach(account.notes.map { ListedNote(account: account.name, note: $0) }) { listed in
        NoteRow(note: listed.note)
          .tag(listed.id)
      }
    }
    .safeAreaInset(edge: .bottom) {
      if let failure = account.syncFailure {
        Text(failure)
          .foregroundStyle(.red)
          .frame(maxWidth: .infinity)
          .padding(6)
          .background(.bar)
      }
    }
    .contextMenu(forSelectionType: StickyRef.self) { refs in
      Button("Open as Sticky") { refs.forEach(open) }
    } primaryAction: { refs in
      refs.forEach(open)
    }
  }

  private func open(_ ref: StickyRef) {
    model.openSticky(ref)
  }
}

/// A note in the list, identified by its account as well as its key: a
/// key is unique only within its account's database, and the list's rows
/// must be unique across every account.
private struct ListedNote: Identifiable {
  let account: String
  let note: Note
  var id: StickyRef { StickyRef(account: account, key: note.key) }
}

struct NoteRow: View {
  let note: Note

  var body: some View {
    let (color, title) = StickyColor.parse(title: note.title)
    HStack(spacing: 8) {
      RoundedRectangle(cornerRadius: 2)
        .fill(color.bar)
        .strokeBorder(color.border, lineWidth: 0.5)
        .frame(width: 6)
      details(title: String(title))
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  /// The title, without its color emoji, over a preview of the body.
  private func details(title: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(title.isEmpty ? "Untitled" : title)
          .font(.headline)
        if note.isPending {
          Image(systemName: "arrow.triangle.2.circlepath")
            .foregroundStyle(.secondary)
            .help("Not yet synced")
        }
      }
      Text(previewText(of: note))
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }
    .padding(.vertical, 2)
  }
}

/// A note's body as plain text, to preview.
func previewText(of note: Note) -> String {
  guard note.isHTML else { return note.body }
  return RichText.parse(html: note.body).text.plainText
}
