import AppKit
import PostiesKit
import SwiftUI

/// A sticky's body: an editable rich text view over its note.
struct NoteTextView: NSViewRepresentable {
  let controller: StickyWindowController
  let ref: StickyRef
  let note: Note
  let look: TextLook
  @Environment(AppModel.self) private var model

  func makeCoordinator() -> NoteEditor {
    NoteEditor(ref: ref, model: model)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let scrollView = StickyTextView.scrollableTextView()
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .overlay
    let textView = scrollView.documentView as! NSTextView
    context.coordinator.attach(to: textView)
    controller.editor = context.coordinator
    context.coordinator.show(note, in: look)
    if controller.focusesBody {
      controller.focusesBody = false
      // The view is not in its window until this returns.
      DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
    }
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    context.coordinator.show(note, in: look)
  }
}

/// Keeps a text view and its note in step.
///
/// The note is read into the view when it changes, unless the view holds
/// edits not yet saved: those win, and are saved over the change, as Posties
/// resolves every conflict by the last write.  Edits are saved a second
/// after typing pauses, when the view loses focus, and when the window
/// closes or the app quits.
///
/// A note with formatting Posties cannot keep is shown as well as it can
/// be, but the first edit asks before going ahead, since saving would
/// lose that formatting.
@MainActor
final class NoteEditor: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
  let ref: StickyRef
  private weak var model: AppModel?
  private weak var textView: NSTextView?
  private var look: TextLook?
  /// What the view held when last read from the note or saved to it.
  private var shown: RichText?
  /// What the note has that Posties cannot keep.
  private var unsupported: Set<String> = []
  private var acceptedLoss = false
  /// Whether the change being made is a space typed at the cursor, which
  /// may finish a list marker; see `ListToggle.startList`.
  private var typedSpace = false
  private var isAsking = false
  private var isDirty = false
  private var pendingSave: Task<Void, Never>?

  init(ref: StickyRef, model: AppModel) {
    self.ref = ref
    self.model = model
  }

  func attach(to textView: NSTextView) {
    self.textView = textView
    textView.delegate = self
    textView.textStorage?.delegate = self
    textView.isRichText = true
    textView.importsGraphics = false
    textView.allowsUndo = true
    textView.isAutomaticLinkDetectionEnabled = true
    textView.drawsBackground = false
    textView.textContainerInset = NSSize(width: 4, height: 6)
  }

  /// Shows the note, drawn as `look` says.
  func show(_ note: Note, in look: TextLook) {
    guard let textView else { return }
    textView.isEditable = !note.isReadOnly
    apply(look, to: textView)

    let imported = note.isHTML
      ? RichText.parse(html: note.body)
      : RichText.Import(text: RichText(plainText: note.body), unsupported: [])
    guard !isDirty, imported.text != shown else { return }
    shown = imported.text
    unsupported = imported.unsupported
    let selection = textView.selectedRange()
    textView.textStorage?.setAttributedString(look.attributedString(imported.text))
    let length = textView.string.utf16.count
    textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
  }

  /// Draws the text in a new font or color, when either has changed.
  /// Only attributes change, so the text, the selection and undo are
  /// untouched.
  private func apply(_ look: TextLook, to textView: NSTextView) {
    guard look != self.look else { return }
    self.look = look
    textView.insertionPointColor = look.color
    textView.linkTextAttributes = [.foregroundColor: look.color, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
    textView.typingAttributes = look.restyled(textView.typingAttributes)
    if let storage = textView.textStorage, storage.length > 0 {
      normalize(storage, in: NSRange(location: 0, length: storage.length))
    }
  }

  // MARK: - Saving

  /// Saves now any edit not yet saved.
  func flush() async {
    pendingSave?.cancel()
    pendingSave = nil
    await save()
  }

  private func scheduleSave() {
    pendingSave?.cancel()
    pendingSave = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled else { return }
      await self?.save()
    }
  }

  private func save() async {
    guard isDirty, let textView else { return }
    isDirty = false
    let text = RichText(textView.attributedString())
    guard text != shown else { return }
    shown = text
    unsupported = []
    await model?.setBody(text.html, of: ref)
  }

  // MARK: - NSTextViewDelegate

  func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
    typedSpace = replacementString == " " && range.length == 0 && !(textView.undoManager?.isUndoing ?? false)
      && !(textView.undoManager?.isRedoing ?? false)
    guard !unsupported.isEmpty, !acceptedLoss else { return true }
    askToDropFormatting(in: textView)
    return false
  }

  func textDidChange(_ notification: Notification) {
    isDirty = true
    scheduleSave()
    if typedSpace, let textView {
      typedSpace = false
      ListToggle.startList(fromMarkerAt: textView.selectedRange().location, in: textView)
    }
  }

  func textDidEndEditing(_ notification: Notification) {
    Task { await flush() }
  }

  private func askToDropFormatting(in textView: NSTextView) {
    guard !isAsking, let window = textView.window else { return }
    isAsking = true
    let alert = NSAlert()
    alert.messageText = "Editing this note will remove some of its formatting."
    alert.informativeText = "Posties keeps bold, italic, underlining and links, but this note also has \(Self.describe(unsupported)).  Saving an edit removes them; the text stays."
    alert.addButton(withTitle: "Edit Anyway")
    alert.addButton(withTitle: "Cancel")
    alert.beginSheetModal(for: window) { [weak self] response in
      self?.isAsking = false
      if response == .alertFirstButtonReturn { self?.acceptedLoss = true }
    }
  }

  /// Names for what a note has that Posties cannot keep, for people.
  static func describe(_ unsupported: Set<String>) -> String {
    let names: [String: String] = [
      "ul": "lists", "ol": "lists", "li": "lists",
      "img": "images",
      "table": "tables", "tr": "tables", "td": "tables", "th": "tables",
      "h1": "headings", "h2": "headings", "h3": "headings", "h4": "headings", "h5": "headings", "h6": "headings",
      "style": "colors or fonts",
      "blockquote": "quotations",
      "pre": "preformatted text",
    ]
    let described = Set(unsupported.map { names[$0] ?? "<\($0)> elements" }).sorted()
    return ListFormatter.localizedString(byJoining: described)
  }

  // MARK: - NSTextStorageDelegate

  /// Restyles whatever was just edited to the sticky's look, keeping only
  /// what RichText keeps.  Text pasted from elsewhere then shows exactly
  /// as it will be saved.  Only attributes change here, so undo is
  /// unaffected.
  nonisolated func textStorage(
    _ textStorage: NSTextStorage,
    didProcessEditing editedMask: NSTextStorageEditActions,
    range editedRange: NSRange,
    changeInLength delta: Int
  ) {
    // Text storage belongs to its text view, which is edited only on the
    // main thread, but the delegate protocol does not say so.
    nonisolated(unsafe) let storage = textStorage
    MainActor.assumeIsolated { normalize(storage, in: editedRange) }
  }

  private func normalize(_ storage: NSTextStorage, in range: NSRange) {
    guard let look else { return }
    storage.enumerateAttributes(in: range) { attributes, range, _ in
      storage.setAttributes(look.restyled(attributes), range: range)
    }
  }
}
