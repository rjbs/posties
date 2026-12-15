import AppKit
import SwiftUI

/// The Format menu: bold, italic and underline, the styles a sticky
/// keeps.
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
    }
  }

  @MainActor
  private static func toggle(_ style: TextStyleToggle) {
    guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
    style.toggle(in: textView)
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
    case .bold, .italic:
      guard let font = attributes[.font] as? NSFont else { return attributes }
      let trait: NSFontTraitMask = self == .bold ? .boldFontMask : .italicFontMask
      attributes[.font] = on
        ? NSFontManager.shared.convert(font, toHaveTrait: trait)
        : NSFontManager.shared.convert(font, toNotHaveTrait: trait)
    case .underline:
      attributes[.underlineStyle] = on ? NSUnderlineStyle.single.rawValue : nil
    }
    return attributes
  }
}
