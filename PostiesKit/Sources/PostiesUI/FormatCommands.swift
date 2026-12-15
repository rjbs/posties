import AppKit
import PostiesKit
import SwiftUI

/// The Format menu: bold, italic and underline, the styles a sticky
/// keeps, lists, and links.
///
/// SwiftUI's `TextFormattingCommands` enables its items only for SwiftUI's
/// own text views, so with a sticky's NSTextView focused they were
/// disabled.  Sending NSFontManager's `addFontTrait:` instead did nothing
/// either: the font manager never learned the sticky's selection.  So
/// these commands style the focused text view themselves.
struct FormatCommands: Commands {
  var body: some Commands {
    CommandMenu("Format") {
      Button("Bold") { Self.toggle(.bold) }
        .keyboardShortcut("b")
      Button("Italic") { Self.toggle(.italic) }
        .keyboardShortcut("i")
      Button("Underline") { Self.toggle(.underline) }
        .keyboardShortcut("u")
      Divider()
      Button("Bulleted List") { Self.toggle(.bulleted) }
        .keyboardShortcut("8", modifiers: [.command, .shift])
      Button("Numbered List") { Self.toggle(.numbered) }
        .keyboardShortcut("9", modifiers: [.command, .shift])
      Divider()
      Button("Add Link…") { Self.editLink() }
        .keyboardShortcut("k")
    }
  }

  @MainActor
  private static func toggle(_ style: TextStyleToggle) {
    guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
    style.toggle(in: textView)
  }

  @MainActor
  private static func editLink() {
    guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.isEditable else { return }
    LinkEditor.ask(in: textView)
  }

  @MainActor
  private static func toggle(_ list: ListToggle) {
    guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
    list.toggle(in: textView)
  }
}

/// One of the styles a sticky's text can be toggled into or out of.
enum TextStyleToggle {
  case bold
  case italic
  case underline

  /// Turns the style on across the selection, or off if the whole
  /// selection has it already.  With nothing selected, it turns the
  /// style on or off for what is typed next.
  ///
  /// The change goes through `shouldChangeText` and `didChangeText`, so
  /// it can be undone, the delegate hears of it, and the note is saved.
  @MainActor
  func toggle(in textView: NSTextView) {
    guard let storage = textView.textStorage else { return }
    let ranges = textView.selectedRanges.map(\.rangeValue).filter { $0.length > 0 }

    if ranges.isEmpty {
      textView.typingAttributes = applying(!isOn(in: textView.typingAttributes), to: textView.typingAttributes)
      return
    }

    var allOn = true
    for range in ranges {
      storage.enumerateAttributes(in: range) { attributes, _, stop in
        if !isOn(in: attributes) {
          allOn = false
          stop.pointee = true
        }
      }
    }

    guard textView.shouldChangeText(inRanges: ranges as [NSValue], replacementStrings: nil) else { return }
    storage.beginEditing()
    for range in ranges {
      storage.enumerateAttributes(in: range) { attributes, subrange, _ in
        storage.setAttributes(applying(!allOn, to: attributes), range: subrange)
      }
    }
    storage.endEditing()
    textView.didChangeText()
  }

  private func isOn(in attributes: [NSAttributedString.Key: Any]) -> Bool {
    let style = TextLook.style(of: attributes)
    switch self {
    case .bold: return style.bold
    case .italic: return style.italic
    case .underline: return style.underline
    }
  }

  private func applying(_ on: Bool, to attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
    var attributes = attributes
    switch self {
    // The editor redraws the font from these as the change is processed.
    case .bold:
      attributes[.postiesBold] = on
    case .italic:
      attributes[.postiesItalic] = on
    case .underline:
      attributes[.underlineStyle] = on ? NSUnderlineStyle.single.rawValue : nil
    }
    return attributes
  }
}

/// A kind of list the selected paragraphs can be put in or taken out of.
enum ListToggle {
  case bulleted
  case numbered

  var kind: RichText.ListKind {
    switch self {
    case .bulleted: .bulleted
    case .numbered: .numbered
    }
  }

  /// Takes the selected paragraphs out of their lists if each is an item
  /// of this kind of list already, or otherwise makes each one an item of
  /// this kind, in place of its innermost list if it has one.
  ///
  /// The paragraphs made items all go in one new list, or, when they were
  /// in no list and the paragraph above is an item of this kind of list
  /// and no other, in that one, so that numbering counts on.
  @MainActor
  func toggle(in textView: NSTextView) {
    guard let storage = textView.textStorage else { return }
    let string = textView.string as NSString
    let selected = textView.selectedRanges.map(\.rangeValue)
    let start = selected.map(\.location).min() ?? 0
    let end = selected.map(NSMaxRange).max() ?? 0
    let range = string.paragraphRange(for: NSRange(location: start, length: end - start))

    func lists(at location: Int) -> [NSTextList] {
      let attributes = location < storage.length
        ? storage.attributes(at: location, effectiveRange: nil)
        : textView.typingAttributes
      return (attributes[.paragraphStyle] as? NSParagraphStyle)?.textLists ?? []
    }

    var paragraphs: [NSRange] = []
    string.enumerateSubstrings(in: range, options: [.byParagraphs, .substringNotRequired]) { _, _, enclosing, _ in
      paragraphs.append(enclosing)
    }
    // The empty last line of the text, where the cursor may be, is not a
    // paragraph to enumerate, and is in no list.
    let atEmptyEnd = range.location == storage.length
    let starts = atEmptyEnd ? [storage.length] : paragraphs.map(\.location)

    let isOn = starts.allSatisfy { lists(at: $0).last.map(TextLook.kind(of:)) == kind }
    var joined: NSTextList?
    if !isOn, starts.allSatisfy({ lists(at: $0).isEmpty }), range.location > 0 {
      let above = lists(at: string.paragraphRange(for: NSRange(location: range.location - 1, length: 0)).location)
      if above.count == 1, TextLook.kind(of: above[0]) == kind { joined = above[0] }
    }
    var made: [Int: NSTextList] = [:]
    func newLists(for old: [NSTextList]) -> [NSTextList] {
      if isOn { return [] }
      if let joined { return [joined] }
      let depth = max(old.count - 1, 0)
      let list = made[depth] ?? TextLook.textList(kind, depth: depth)
      made[depth] = list
      return old.dropLast() + [list]
    }

    // A text view keeps no lists in its typing attributes, so the empty
    // last line is given a newline to carry them, as a text view does
    // itself when Return makes an empty item there.
    if atEmptyEnd {
      let lists = newLists(for: [])
      guard !lists.isEmpty, textView.shouldChangeText(in: range, replacementString: "\n") else { return }
      var attributes = textView.typingAttributes
      attributes[.paragraphStyle] = TextLook.paragraphStyle(lists: lists)
      storage.replaceCharacters(in: range, with: NSAttributedString(string: "\n", attributes: attributes))
      textView.didChangeText()
      textView.setSelectedRange(range)
      return
    }
    guard textView.shouldChangeText(in: range, replacementString: nil) else { return }
    storage.beginEditing()
    for paragraph in paragraphs {
      let style = TextLook.paragraphStyle(lists: newLists(for: lists(at: paragraph.location)))
      storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
    }
    storage.endEditing()
    textView.didChangeText()
  }
}

extension ListToggle {
  /// What, typed at the start of a paragraph, starts a list: a dash or a
  /// star and a space for a bulleted one, "1." and a space for a numbered
  /// one, as in Notes.
  static let markers: [String: ListToggle] = ["- ": .bulleted, "* ": .bulleted, "1. ": .numbered]

  /// Makes the paragraph at `cursor` a list item, if it is in no list and
  /// what is before the cursor in it is a list marker, which then goes.
  /// The whole change is one step to undo, which leaves the marker as it
  /// was typed.
  @MainActor
  static func startList(fromMarkerAt cursor: Int, in textView: NSTextView) {
    guard let storage = textView.textStorage else { return }
    let string = textView.string as NSString
    let paragraph = string.paragraphRange(for: NSRange(location: cursor, length: 0))
    let marker = NSRange(location: paragraph.location, length: cursor - paragraph.location)
    guard marker.length > 0, let list = markers[string.substring(with: marker)] else { return }
    let style = storage.attribute(.paragraphStyle, at: marker.location, effectiveRange: nil) as? NSParagraphStyle
    guard style?.textLists.isEmpty ?? true else { return }

    textView.breakUndoCoalescing()
    textView.undoManager?.beginUndoGrouping()
    defer { textView.undoManager?.endUndoGrouping() }
    guard textView.shouldChangeText(in: marker, replacementString: "") else { return }
    storage.replaceCharacters(in: marker, with: "")
    textView.didChangeText()
    textView.setSelectedRange(NSRange(location: marker.location, length: 0))
    list.toggle(in: textView)
  }
}
