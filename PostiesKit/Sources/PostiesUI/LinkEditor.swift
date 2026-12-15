import AppKit

/// Adding, changing and removing a link in a sticky's text.
@MainActor
enum LinkEditor {
  /// What a link command acts on: the selection, or, with nothing
  /// selected, the link the cursor is in, or else just the cursor, where
  /// the link's address is put as its text.
  struct Target: Equatable {
    var range: NSRange
    var link: String?
  }

  static func target(in textView: NSTextView) -> Target {
    let storage = textView.textStorage ?? NSTextStorage()
    let selected = textView.selectedRange()
    func link(at location: Int) -> (String, NSRange)? {
      guard location >= 0, location < storage.length else { return nil }
      var range = NSRange()
      let value = storage.attribute(
        .link, at: location, longestEffectiveRange: &range, in: NSRange(location: 0, length: storage.length)
      )
      switch value {
      case let url as URL: return (url.absoluteString, range)
      case let string as String: return (string, range)
      default: return nil
      }
    }
    if selected.length > 0 {
      let existing = link(at: selected.location)
      let covers = existing.map { NSIntersectionRange($0.1, selected) == selected } ?? false
      return Target(range: selected, link: covers ? existing?.0 : nil)
    }
    if let (url, range) = link(at: selected.location) ?? link(at: selected.location - 1) {
      return Target(range: range, link: url)
    }
    return Target(range: selected, link: nil)
  }

  /// What was typed as an address, made one: a bare domain gets https,
  /// and a bare email address mailto.  Empty text is no address.
  nonisolated static func address(from typed: String) -> String? {
    let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !typed.isEmpty else { return nil }
    if typed.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#, options: .regularExpression) != nil { return typed }
    if typed.range(of: #"^[^@\s/]+@[^@\s/]+\.[^@\s/]+$"#, options: .regularExpression) != nil { return "mailto:\(typed)" }
    return "https://\(typed)"
  }

  /// Sets the target's link to `address`, or removes it if `address` is
  /// `nil`.  With an empty target, the address is inserted as linked text.
  static func apply(_ address: String?, to target: Target, in textView: NSTextView) {
    guard let storage = textView.textStorage else { return }
    if target.range.length == 0 {
      guard let address else { return }
      let shown = address.hasPrefix("mailto:") ? String(address.dropFirst(7)) : address
      var attributes = textView.typingAttributes
      attributes[.link] = URL(string: address) ?? address
      guard textView.shouldChangeText(in: target.range, replacementString: shown) else { return }
      storage.replaceCharacters(in: target.range, with: NSAttributedString(string: shown, attributes: attributes))
      textView.didChangeText()
      textView.setSelectedRange(NSRange(location: target.range.location + (shown as NSString).length, length: 0))
      return
    }
    guard textView.shouldChangeText(in: target.range, replacementString: nil) else { return }
    if let address {
      storage.addAttribute(.link, value: URL(string: address) ?? address, range: target.range)
    } else {
      storage.removeAttribute(.link, range: target.range)
    }
    textView.didChangeText()
  }

  /// Asks for the target's address in a sheet on the text view's window.
  static func ask(in textView: NSTextView) {
    guard let window = textView.window else { return }
    let target = target(in: textView)

    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
    field.placeholderString = "https://example.com"
    field.stringValue = target.link ?? copiedAddress() ?? ""

    let alert = NSAlert()
    alert.messageText = target.link == nil ? "Add Link" : "Edit Link"
    alert.informativeText = target.range.length == 0
      ? "The address is put in as the link's text."
      : "The selected text links to this address."
    alert.accessoryView = field
    alert.addButton(withTitle: target.link == nil ? "Add" : "Change")
    alert.addButton(withTitle: "Cancel")
    if target.link != nil { alert.addButton(withTitle: "Remove Link") }
    alert.window.initialFirstResponder = field

    alert.beginSheetModal(for: window) { response in
      switch response {
      case .alertFirstButtonReturn:
        if let address = address(from: field.stringValue) { apply(address, to: target, in: textView) }
      case .alertThirdButtonReturn:
        apply(nil, to: target, in: textView)
      default:
        break
      }
      window.makeFirstResponder(textView)
    }
  }

  /// The address on the clipboard, if what is there is one.
  private static func copiedAddress() -> String? {
    let pasteboard = NSPasteboard.general
    if let url = pasteboard.readObjects(forClasses: [NSURL.self])?.first as? URL, url.scheme != nil {
      return url.absoluteString
    }
    return pastedAddress(from: pasteboard)
  }
}

/// A sticky's text view.  Pasting an address over selected text links the
/// text to it, as in Notes and most editors, rather than replacing it.
final class StickyTextView: NSTextView {
  override func paste(_ sender: Any?) {
    guard isEditable, let address = LinkEditor.pastedAddress(), selectedRange().length > 0 else {
      super.paste(sender)
      return
    }
    LinkEditor.apply(address, to: LinkEditor.Target(range: selectedRange(), link: nil), in: self)
  }
}

extension LinkEditor {
  /// The address on the clipboard, if the clipboard holds just one.
  static func pastedAddress(from pasteboard: NSPasteboard = .general) -> String? {
    guard let string = pasteboard.string(forType: .string) else { return nil }
    return address(ifWhole: string)
  }

  /// `text` as an address, if it is one and nothing more: an absolute URL
  /// with no spaces in it.
  nonisolated static func address(ifWhole text: String) -> String? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:\S+$"#, options: .regularExpression) != nil,
          let url = URL(string: text), url.scheme != nil else { return nil }
    return text
  }
}
