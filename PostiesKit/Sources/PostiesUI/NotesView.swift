import PostiesKit
import SwiftUI

/// Every account's notes, from which any can be opened as a sticky.
struct NotesView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.openSettings) private var openSettings
  @State private var selection: Set<StickyRef> = []

  var body: some View {
    Group {
      if model.accounts.isEmpty && model.loadFailures.isEmpty {
        ContentUnavailableView {
          Label("No Accounts", systemImage: "note.text")
        } description: {
          Text("Add a Fastmail account to see its notes.")
        } actions: {
          Button("Open Settings") { openSettings() }
        }
      } else {
        list
      }
    }
    .frame(minWidth: 320, minHeight: 300)
    .toolbar {
      Button("Open as Sticky", systemImage: "note.text.badge.plus") {
        selection.forEach(open)
      }
      .disabled(selection.isEmpty)
    }
    .task { await model.load() }
    .onAppear { NotesWindow.isOpen = true }
    .onDisappear {
      // Every window closes as the app quits, which is not closing this
      // one to keep it closed.
      if !model.isTerminating { NotesWindow.isOpen = false }
    }
  }

  private var list: some View {
    List(selection: $selection) {
      ForEach(model.accounts) { account in
        Section {
          ForEach(account.notes.map { ListedNote(account: account.name, note: $0) }) { listed in
            NoteRow(note: listed.note)
              .tag(listed.id)
          }
        } header: {
          Text(account.name)
        } footer: {
          if let failure = account.syncFailure {
            Text(failure).foregroundStyle(.red)
          }
        }
      }
      ForEach(model.loadFailures.keys.sorted(), id: \.self) { name in
        Section(name) {
          Text(model.loadFailures[name] ?? "").foregroundStyle(.red)
        }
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
