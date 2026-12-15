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

  /// `attributes`, as a sticky draws them: their style redrawn in this
  /// look, and the lists their paragraph is in kept, but nothing else.
  /// This is how text pasted from elsewhere takes on the sticky's look.
  func restyled(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
    var restyled = self.attributes(for: Self.style(of: attributes))
    let lists = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textLists ?? []
    restyled[.paragraphStyle] = Self.paragraphStyle(lists: lists)
    return restyled
  }

  /// A paragraph style for an item of `lists`, or for a paragraph in no
  /// list.  The lists are kept as they are, not copied: items are numbered
  /// by which list object they are in.
  static func paragraphStyle(lists: [NSTextList]) -> NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.textLists = lists
    return style
  }

  /// A new list of `kind`, marked as suits a list `depth` lists deep.
  static func textList(_ kind: RichText.ListKind, depth: Int) -> NSTextList {
    let formats: [NSTextList.MarkerFormat] = switch kind {
    case .bulleted: [.disc, .circle, .square]
    case .numbered: ["{decimal}.", "{lower-alpha}.", "{lower-roman}."].map { NSTextList.MarkerFormat(rawValue: $0) }
    }
    return NSTextList(markerFormat: formats[depth % formats.count], options: 0)
  }

  static func kind(of list: NSTextList) -> RichText.ListKind {
    list.isOrdered ? .numbered : .bulleted
  }

  func attributedString(_ text: RichText) -> NSAttributedString {
    let result = NSMutableAttributedString()
    // The lists of the paragraph before, which this paragraph is in too as
    // far as its lists are the same, so that a numbered list counts on.
    var lists: [NSTextList] = []
    for (index, paragraph) in text.paragraphs.enumerated() {
      let shared = zip(lists, paragraph.lists).prefix { Self.kind(of: $0) == $1 }.count
      lists = Array(lists[..<shared])
      for (depth, kind) in paragraph.lists.enumerated().dropFirst(shared) {
        lists.append(Self.textList(kind, depth: depth))
      }
      let paragraphStyle = Self.paragraphStyle(lists: lists)
      func attributes(_ style: RichText.Style) -> [NSAttributedString.Key: Any] {
        var attributes = self.attributes(for: style)
        attributes[.paragraphStyle] = paragraphStyle
        return attributes
      }

      for run in paragraph.runs {
        result.append(NSAttributedString(string: run.text, attributes: attributes(run.style)))
      }
      // A paragraph's newline is part of it, and so is in its lists.  An
      // empty list item at the end of the text has one all the same, as
      // a text view gives it, because without a character it could be in
      // no list.
      let isEmptyLastItem = paragraph.runs.isEmpty && !paragraph.lists.isEmpty
      if index < text.paragraphs.count - 1 || isEmptyLastItem {
        result.append(NSAttributedString(string: "\n", attributes: attributes(RichText.Style())))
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
  /// The text an attributed string shows, one paragraph per line, each in
  /// the lists its paragraph style says.
  ///
  /// A final empty paragraph has no characters to carry lists, so a text
  /// view ends the text with an empty list item by giving it a newline of
  /// its own.  The empty paragraph after that newline is not part of the
  /// note's text.
  init(_ attributed: NSAttributedString) {
    guard attributed.length > 0 else {
      self.init()
      return
    }
    var paragraphs: [Paragraph] = [[]]
    var starts = [0]
    let string = attributed.string as NSString
    attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
      let style = TextLook.style(of: attributes)
      var location = range.location
      let lines = string.substring(with: range).components(separatedBy: .newlines)
      for (index, line) in lines.enumerated() {
        if index > 0 {
          paragraphs.append([])
          starts.append(location)
        }
        paragraphs[paragraphs.count - 1].runs.append(Run(line, style))
        // Every newline character is one UTF-16 unit.
        location += (line as NSString).length + 1
      }
    }
    for (index, start) in starts.enumerated() where start < attributed.length {
      let style = attributed.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle
      paragraphs[index].lists = (style?.textLists ?? []).map(TextLook.kind(of:))
    }
    if paragraphs.count > 1, paragraphs.last!.runs.allSatisfy(\.text.isEmpty) {
      let item = paragraphs[paragraphs.count - 2]
      if item.runs.allSatisfy(\.text.isEmpty), !item.lists.isEmpty { paragraphs.removeLast() }
    }
    self.init(paragraphs: paragraphs)
  }
}
