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
          ForEach(account.notes, id: \.key) { note in
            NoteRow(note: note)
              .tag(StickyRef(account: account.name, key: note.key))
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

struct NoteRow: View {
  let note: Note

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(note.title.isEmpty ? "Untitled" : note.title)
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
