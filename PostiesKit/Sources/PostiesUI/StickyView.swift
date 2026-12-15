import PostiesKit
import SwiftUI

/// One note shown as a sticky.  For now this is a read-only stand-in in
/// an ordinary window; the sticky proper comes in phase 3 of the plan,
/// and editing in phase 4.
struct StickyView: View {
  let ref: StickyRef?
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      if let note {
        VStack(alignment: .leading, spacing: 6) {
          Text(note.title)
            .font(.headline)
          ScrollView {
            Text(previewText(of: note))
              .frame(maxWidth: .infinity, alignment: .leading)
              .textSelection(.enabled)
          }
        }
        .padding(10)
        .navigationTitle(note.title)
      } else {
        ContentUnavailableView("No Such Note", systemImage: "questionmark.square.dashed")
      }
    }
    .frame(minWidth: 160, minHeight: 100)
    .onDisappear {
      guard let ref, !model.isTerminating else { return }
      model.setSticky(ref, isOpen: false)
    }
  }

  private var note: Note? {
    guard let ref else { return nil }
    return model.account(named: ref.account)?.note(ref.key)
  }
}

/// A note's body as plain text, good enough to preview.  Phase 4 replaces
/// this with real HTML handling.
func previewText(of note: Note) -> String {
  guard note.isHTML else { return note.body }
  var text = note.body
  for (pattern, replacement) in [
    (#"<br\s*/?>"#, "\n"),
    (#"</(div|p|li)>"#, "\n"),
    (#"<[^>]*>"#, ""),
  ] {
    text = text.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
  }
  for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&amp;", "&")] {
    text = text.replacingOccurrences(of: entity, with: character)
  }
  return text.trimmingCharacters(in: .whitespacesAndNewlines)
}
