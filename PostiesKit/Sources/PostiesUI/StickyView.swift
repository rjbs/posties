import PostiesKit
import SwiftUI

/// What is inside a sticky's window: its note, or, for a new sticky not
/// yet named, a draft.
struct StickyView: View {
  let controller: StickyWindowController

  var body: some View {
    if let ref = controller.ref {
      NoteStickyView(controller: controller, ref: ref)
    } else {
      DraftStickyView(controller: controller)
    }
  }
}

/// A sticky showing its note: a title bar and the note's body, in the
/// note's color.
struct NoteStickyView: View {
  let controller: StickyWindowController
  let ref: StickyRef
  @Environment(AppModel.self) private var model

  var body: some View {
    let note = model.note(for: ref)
    let color = note.map { StickyColor.parse(title: $0.title).color } ?? .grey

    VStack(spacing: 0) {
      StickyTitleBar(controller: controller, ref: ref, note: note, color: color)
      if !controller.layout.isCollapsed {
        if let note {
          NoteTextView(
            controller: controller,
            ref: ref,
            note: note,
            look: TextLook(
              font: model.textFont(monospaced: controller.layout.isMonospaced),
              color: NSColor(color.text)
            )
          )
        } else {
          Text("This note is gone.")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
        }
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
  let ref: StickyRef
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
    .onChange(of: controller.renameRequested) { _, requested in
      guard requested else { return }
      controller.renameRequested = false
      draft = shown
      editing = true
    }
  }

  @ViewBuilder
  private func menu(shown: String) -> some View {
    let canEdit = note.map { !$0.isReadOnly } ?? false
    Picker("Color", selection: Binding(
      get: { color },
      set: { model.setColor($0, of: ref) }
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
    Toggle("Translucent", isOn: Binding(
      get: { controller.layout.isTranslucent },
      set: { _ in controller.toggleTranslucent() }
    ))
    Toggle("Monospaced", isOn: Binding(
      get: { controller.layout.isMonospaced },
      set: { _ in controller.toggleMonospaced() }
    ))
    Button(controller.layout.isCollapsed ? "Expand" : "Collapse") {
      controller.toggleCollapsed()
    }
    let others = model.accounts.filter { $0.name != ref.account }
    if !others.isEmpty {
      Menu("Move to Account") {
        ForEach(others) { account in
          Button(account.name) { model.move(ref, to: account.name) }
        }
      }
      .disabled(!canEdit)
    }
    Divider()
    Button("Close") { controller.close() }
  }

  private func commitRename() {
    guard let draft else { return }
    self.draft = nil
    model.rename(ref, showing: draft)
  }
}

/// A new sticky not yet named.  It is only a window: its note is made when
/// a title is entered and Return pressed, and closing it first, or
/// pressing Escape, leaves nothing behind.  Its dashed border and
/// waiting title field show that it is not yet a note.
struct DraftStickyView: View {
  let controller: StickyWindowController
  @Environment(AppModel.self) private var model
  @State private var title = ""
  @FocusState private var isFocused: Bool

  private let color = StickyColor.grey

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        BoxButton(systemImage: "xmark", help: "Discard") { controller.close() }
        TextField("Title", text: $title)
          .textFieldStyle(.plain)
          .multilineTextAlignment(.center)
          .focused($isFocused)
          .onSubmit(commit)
          .onExitCommand { controller.close() }
        Color.clear.frame(width: 11, height: 11)
      }
      .font(.system(size: 11, weight: .medium))
      .padding(.horizontal, 5)
      .frame(height: StickyWindowController.titleBarHeight)
      .frame(maxWidth: .infinity)
      .background(color.bar)
      .contentShape(Rectangle())
      .gesture(WindowDragGesture())
      .allowsWindowActivationEvents(true)

      Text("Name this sticky, then press Return.")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(8)
    }
    .foregroundStyle(color.text)
    .background(color.body)
    .overlay(Rectangle().strokeBorder(color.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    .environment(\.colorScheme, .light)
    .defaultFocus($isFocused, true)
    .task {
      // The window becomes key just after the view appears.
      await Task.yield()
      isFocused = true
    }
  }

  private func commit() {
    let title = title.trimmingCharacters(in: .whitespaces)
    guard !title.isEmpty else { return }
    model.commitDraft(controller, title: title)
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

