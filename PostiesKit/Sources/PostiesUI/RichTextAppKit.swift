import AppKit
import PostiesKit

/// The attributes a sticky's text is drawn with: a base font and color,
/// with RichText's four styles shown as bold and italic faces of the
/// font, underlining, and links.
struct TextLook {
  var font: NSFont
  var color: NSColor

  func attributes(for style: RichText.Style) -> [NSAttributedString.Key: Any] {
    var font = font
    let fonts = NSFontManager.shared
    if style.bold { font = fonts.convert(font, toHaveTrait: .boldFontMask) }
    if style.italic { font = fonts.convert(font, toHaveTrait: .italicFontMask) }
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    if style.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
    if let link = style.link { attributes[.link] = URL(string: link) ?? link }
    return attributes
  }

  func attributedString(_ text: RichText) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for (index, paragraph) in text.paragraphs.enumerated() {
      if index > 0 { result.append(NSAttributedString(string: "\n", attributes: attributes(for: .init()))) }
      for run in paragraph {
        result.append(NSAttributedString(string: run.text, attributes: attributes(for: run.style)))
      }
    }
    return result
  }

  /// The RichText style that attributes show, whatever font or color they
  /// are in.
  static func style(of attributes: [NSAttributedString.Key: Any]) -> RichText.Style {
    var style = RichText.Style()
    if let font = attributes[.font] as? NSFont {
      let traits = NSFontManager.shared.traits(of: font)
      style.bold = traits.contains(.boldFontMask)
      style.italic = traits.contains(.italicFontMask)
    }
    if let underline = attributes[.underlineStyle] as? Int, underline != 0 { style.underline = true }
    switch attributes[.link] {
    case let url as URL: style.link = url.absoluteString
    case let string as String: style.link = string
    default: break
    }
    return style
  }
}

extension RichText {
  /// The text an attributed string shows, one paragraph per line.
  init(_ attributed: NSAttributedString) {
    guard attributed.length > 0 else {
      self.init()
      return
    }
    var paragraphs: [[Run]] = [[]]
    let string = attributed.string as NSString
    attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
      let style = TextLook.style(of: attributes)
      let lines = string.substring(with: range).components(separatedBy: .newlines)
      for (index, line) in lines.enumerated() {
        if index > 0 { paragraphs.append([]) }
        paragraphs[paragraphs.count - 1].append(Run(line, style))
      }
    }
    self.init(paragraphs: paragraphs)
  }
}
