import AppKit
import PostiesKit

extension NSAttributedString.Key {
  /// Whether text is bold or italic, as Posties understands it.  The font
  /// only draws the style: a typeface may have no bold or italic face, or
  /// a regular face that reads as bold, so the font cannot be trusted to
  /// say which the text is.
  static let postiesBold = NSAttributedString.Key("PostiesBold")
  static let postiesItalic = NSAttributedString.Key("PostiesItalic")
}

/// The attributes a sticky's text is drawn with: a base font and color,
/// with RichText's four styles shown as bold and italic faces of the
/// font, underlining, and links.
///
/// The attributes carry bold and italic themselves, as well as drawing
/// them; see `NSAttributedString.Key.postiesBold`.  A typeface without a
/// bold or italic face has them drawn with a heavier stroke or a slant.
struct TextLook: Equatable {
  var font: NSFont
  var color: NSColor

  func attributes(for style: RichText.Style) -> [NSAttributedString.Key: Any] {
    var attributes: [NSAttributedString.Key: Any] = [
      .foregroundColor: color,
      .postiesBold: style.bold,
      .postiesItalic: style.italic,
    ]
    let fonts = NSFontManager.shared
    var font = font
    if style.bold {
      let bolder = fonts.convert(font, toHaveTrait: .boldFontMask)
      if bolder == font { attributes[.strokeWidth] = -6.0 }
      font = bolder
    }
    if style.italic {
      let slanted = fonts.convert(font, toHaveTrait: .italicFontMask)
      font = slanted == font ? Self.sheared(font) : slanted
    }
    attributes[.font] = font
    if style.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
    if let link = style.link { attributes[.link] = URL(string: link) ?? link }
    return attributes
  }

  /// `font` slanted, for a typeface without an italic face.  The slant is
  /// in the font's own matrix, because TextKit 2, which a sticky's text
  /// view uses, ignores the `obliqueness` attribute.  A font matrix is in
  /// points, so the size is part of it.
  static func sheared(_ font: NSFont) -> NSFont {
    let size = font.pointSize
    let matrix = AffineTransform(m11: size, m12: 0, m21: 0.2 * size, m22: size, tX: 0, tY: 0)
    return NSFont(descriptor: font.fontDescriptor.withMatrix(matrix), size: 0) ?? font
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

  /// The RichText style that attributes show.  Bold and italic are read
  /// from Posties' own attributes; only text without them, as when pasted
  /// from elsewhere, has them read from its font.
  static func style(of attributes: [NSAttributedString.Key: Any]) -> RichText.Style {
    var style = RichText.Style()
    let traits = (attributes[.font] as? NSFont).map { NSFontManager.shared.traits(of: $0) } ?? []
    style.bold = attributes[.postiesBold] as? Bool ?? traits.contains(.boldFontMask)
    style.italic = attributes[.postiesItalic] as? Bool ?? traits.contains(.italicFontMask)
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
