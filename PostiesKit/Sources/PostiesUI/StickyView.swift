import PostiesKit
import SwiftUI

/// What is inside a sticky's window: a title bar and the note's body, in
/// the note's color.  The body is still a read-only stand-in; editing
/// comes in phase 4 of the plan.
struct StickyView: View {
  let controller: StickyWindowController
  @Environment(AppModel.self) private var model

  var body: some View {
    let note = model.note(for: controller.ref)
    let color = note.map { StickyColor.parse(title: $0.title).color } ?? .grey

    VStack(spacing: 0) {
      StickyTitleBar(controller: controller, note: note, color: color)
      if !controller.layout.isCollapsed {
        ScrollView {
          Text(note.map(previewText(of:)) ?? "This note is gone.")
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .textSelection(.enabled)
        }
        .scrollIndicators(.never)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .foregroundStyle(color.text)
    .tint(color.text)
    .background(color.body)
    .overlay(Rectangle().strokeBorder(color.border, lineWidth: 1))
    .environment(\.colorScheme, color == .black ? .dark : .light)
  }
}

/// A sticky's title bar: a close box, the title without its color emoji,
/// and a collapse box.  Dragging it moves the window, double-clicking it
/// collapses the sticky, and its context menu has everything else.
struct StickyTitleBar: View {
  let controller: StickyWindowController
  let note: Note?
  let color: StickyColor
  @Environment(AppModel.self) private var model
  @State private var draft: String?
  @FocusState private var editing: Bool

  var body: some View {
    let shown = note.map { String(StickyColor.parse(title: $0.title).shown) } ?? ""

    HStack(spacing: 6) {
      BoxButton(systemImage: "xmark", help: "Close") { controller.close() }
      if let draft {
        TextField("Title", text: Binding(get: { draft }, set: { self.draft = $0 }))
          .textFieldStyle(.plain)
          .focused($editing)
          .onSubmit { commitRename() }
          .onExitCommand { self.draft = nil }
          .onChange(of: editing) { _, isEditing in
            if !isEditing { commitRename() }
          }
      } else {
        Text(shown.isEmpty ? " " : shown)
          .lineLimit(1)
          .truncationMode(.tail)
          .frame(maxWidth: .infinity)
      }
      BoxButton(
        systemImage: controller.layout.isCollapsed ? "chevron.down" : "chevron.up",
        help: controller.layout.isCollapsed ? "Expand" : "Collapse"
      ) {
        controller.toggleCollapsed()
      }
    }
    .font(.system(size: 11, weight: .medium))
    .padding(.horizontal, 5)
    .frame(height: StickyWindowController.titleBarHeight)
    .frame(maxWidth: .infinity)
    .background(color.bar)
    .contentShape(Rectangle())
    .gesture(WindowDragGesture())
    .simultaneousGesture(TapGesture(count: 2).onEnded { controller.toggleCollapsed() })
    .allowsWindowActivationEvents(true)
    .contextMenu { menu(shown: shown) }
  }

  @ViewBuilder
  private func menu(shown: String) -> some View {
    let canEdit = note.map { !$0.isReadOnly } ?? false
    Picker("Color", selection: Binding(
      get: { color },
      set: { model.setColor($0, of: controller.ref) }
    )) {
      ForEach(StickyColor.allCases, id: \.self) { color in
        Text("\(color.emoji.map(String.init) ?? "◻️") \(color.rawValue.capitalized)")
          .tag(color)
      }
    }
    .pickerStyle(.inline)
    .disabled(!canEdit)

    Divider()
    Button("Rename…") {
      draft = shown
      editing = true
    }
    .disabled(!canEdit)
    Toggle("Float on Top", isOn: Binding(
      get: { controller.layout.isFloating },
      set: { _ in controller.toggleFloating() }
    ))
    Button(controller.layout.isCollapsed ? "Expand" : "Collapse") {
      controller.toggleCollapsed()
    }
    Divider()
    Button("Close") { controller.close() }
  }

  private func commitRename() {
    guard let draft else { return }
    self.draft = nil
    model.rename(controller.ref, showing: draft)
  }
}

/// One of the small square boxes at either end of a sticky's title bar.
private struct BoxButton: View {
  let systemImage: String
  let help: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(.system(size: 7, weight: .bold))
        .frame(width: 11, height: 11)
        .overlay(Rectangle().strokeBorder(.primary.opacity(0.5), lineWidth: 1))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(help)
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
