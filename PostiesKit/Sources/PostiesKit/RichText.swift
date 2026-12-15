import Foundation

/// A note's body as Posties understands it: paragraphs of runs of text,
/// each run bold, italic, underlined, a link, or any mix, and each
/// paragraph perhaps an item in a list.  It is what Posties reads out of a
/// note's HTML and writes back into it.
public struct RichText: Hashable, Sendable {
  public var paragraphs: [Paragraph]

  public init(paragraphs: [Paragraph] = []) {
    self.paragraphs = paragraphs.map { Paragraph(Self.normalized($0.runs), lists: $0.lists) }
  }

  /// One paragraph: its runs, and the lists it is an item of.
  ///
  /// Lists are outermost first, so an item nested in a bulleted list's
  /// numbered list has `[.bulleted, .numbered]`, and a paragraph in no
  /// list has none.  Consecutive paragraphs whose lists are the same are
  /// items of the same lists.
  public struct Paragraph: Hashable, Sendable, ExpressibleByArrayLiteral {
    public var runs: [Run]
    public var lists: [ListKind]

    public init(_ runs: [Run], lists: [ListKind] = []) {
      self.runs = runs
      self.lists = lists
    }

    public init(arrayLiteral runs: Run...) {
      self.init(runs)
    }
  }

  public enum ListKind: Hashable, Sendable {
    case bulleted
    case numbered
  }

  public struct Run: Hashable, Sendable {
    public var text: String
    public var style: Style

    public init(_ text: String, _ style: Style = Style()) {
      self.text = text
      self.style = style
    }
  }

  public struct Style: Hashable, Sendable {
    public var bold = false
    public var italic = false
    public var underline = false
    public var link: String?

    public init(bold: Bool = false, italic: Bool = false, underline: Bool = false, link: String? = nil) {
      self.bold = bold
      self.italic = italic
      self.underline = underline
      self.link = link
    }
  }

  /// A paragraph with empty runs dropped and neighbors in the same style
  /// joined, so that equal text compares equal however it was cut up.
  static func normalized(_ runs: [Run]) -> [Run] {
    var result: [Run] = []
    for run in runs where !run.text.isEmpty {
      if let last = result.last, last.style == run.style {
        result[result.count - 1].text += run.text
      } else {
        result.append(run)
      }
    }
    return result
  }

  /// Plain text, one paragraph per line.  A final newline does not make a
  /// final empty paragraph.
  public init(plainText: String) {
    var lines = plainText.components(separatedBy: "\n")
    if lines.last == "" { lines.removeLast() }
    self.init(paragraphs: lines.map { Paragraph([Run($0)]) })
  }

  /// The text without styles, paragraphs joined by newlines.
  public var plainText: String {
    paragraphs.map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
  }
}

// MARK: - Writing HTML

extension RichText {
  /// The text as HTML in the shape Fastmail's own editor writes: a `<div>`
  /// per paragraph, `<div><br></div>` for an empty one, and `<a>`, `<b>`,
  /// `<i>` and `<u>` nested in that order around each run.
  ///
  /// A list item is an `<li>` in a `<ul>` or `<ol>`, with `<br>` for an
  /// empty one.  A nested list goes inside the item before it, as HTML
  /// would have it, or straight inside its parent list when it is the
  /// first thing there.
  ///
  /// Spaces that HTML would collapse (at either end of a paragraph, or
  /// after another space) are written as `&nbsp;`, so that the text reads
  /// back exactly as written.
  public var html: String {
    var html = ""
    // The lists open, outermost first, each with whether an item is open
    // in it.
    var open: [(kind: ListKind, inItem: Bool)] = []

    func close(downTo depth: Int) {
      while open.count > depth {
        let list = open.removeLast()
        if list.inItem { html += "</li>" }
        html += list.kind == .numbered ? "</ol>" : "</ul>"
      }
    }

    for paragraph in paragraphs {
      let lists = paragraph.lists
      let shared = zip(open, lists).prefix { $0.kind == $1 }.count
      close(downTo: shared)
      if !lists.isEmpty, shared == lists.count {
        if open[shared - 1].inItem { html += "</li>" }
      } else {
        for kind in lists[shared...] {
          html += kind == .numbered ? "<ol>" : "<ul>"
          open.append((kind, false))
        }
      }

      let body = Self.html(of: paragraph.runs)
      if lists.isEmpty {
        html += "<div>\(body.isEmpty ? "<br>" : body)</div>"
      } else {
        html += "<li>\(body.isEmpty ? "<br>" : body)"
        open[open.count - 1].inItem = true
      }
    }
    close(downTo: 0)
    return html
  }

  private static func html(of runs: [Run]) -> String {
    let count = runs.map(\.text.count).reduce(0, +)
    var position = 0
    var previous: Character?
    var body = ""
    for run in runs {
      var escaped = ""
      for character in run.text {
        let isLast = position == count - 1
        if character == " ", previous == nil || previous == " " || isLast {
          escaped += "&nbsp;"
        } else {
          escaped += escape(character)
        }
        previous = character
        position += 1
      }
      body += wrap(escaped, in: run.style)
    }
    return body
  }

  private static func wrap(_ html: String, in style: Style) -> String {
    var html = html
    if style.underline { html = "<u>\(html)</u>" }
    if style.italic { html = "<i>\(html)</i>" }
    if style.bold { html = "<b>\(html)</b>" }
    if let link = style.link {
      html = "<a href=\"\(link.map(escape).joined().replacingOccurrences(of: "\"", with: "&quot;"))\">\(html)</a>"
    }
    return html
  }

  private static func escape(_ character: Character) -> String {
    switch character {
    case "&": "&amp;"
    case "<": "&lt;"
    case ">": "&gt;"
    case "\u{A0}": "&nbsp;"
    default: String(character)
    }
  }
}

// MARK: - Reading HTML

extension RichText {
  /// What reading a note's HTML found: the text, and the names of any
  /// elements or attributes whose effect Posties does not keep, so that
  /// rewriting the note would lose them.
  public struct Import: Hashable, Sendable {
    public var text: RichText
    public var unsupported: Set<String>

    public init(text: RichText, unsupported: Set<String>) {
      self.text = text
      self.unsupported = unsupported
    }
  }

  /// Reads HTML, either a whole document or a fragment.
  ///
  /// This is not a general HTML parser; it reads what note editors write.
  /// Block elements break paragraphs, `<br>` breaks a line, and the four
  /// inline styles and lists are kept.  The text of anything else is
  /// kept, but the element is named in `unsupported`, as is any `style`
  /// attribute.
  public static func parse(html: String) -> Import {
    var reader = HTMLReader()
    reader.read(html)
    return Import(text: RichText(paragraphs: reader.paragraphs), unsupported: reader.unsupported)
  }
}

private struct HTMLReader {
  var paragraphs: [RichText.Paragraph] = []
  var unsupported: Set<String> = []

  private var line: [RichText.Run] = []
  /// The lists open, outermost first.
  private var lists: [RichText.ListKind] = []
  /// Open inline elements, innermost last, each with the style inside it.
  private var styles: [(name: String, style: RichText.Style)] = []
  /// How deep inside an element whose text is not content (a `<head>`, a
  /// `<style>`) the reader is.
  private var skipping = 0
  /// Whitespace seen in the source but not yet written.  HTML collapses
  /// it to one space, which is dropped at the start and end of a line,
  /// so it is written only when more text follows on the same line.
  private var pendingSpace: RichText.Style?

  private static let blocks: Set<String> = [
    "div", "p", "li", "ul", "ol", "blockquote", "pre", "table", "tr", "td", "th",
    "h1", "h2", "h3", "h4", "h5", "h6", "hr",
  ]
  private static let known: Set<String> = [
    "html", "head", "body", "title", "meta", "div", "p", "br", "span", "b", "strong", "i", "em", "u", "a",
    "ul", "ol", "li",
  ]
  private static let skipped: Set<String> = ["head", "title", "style", "script"]
  private static let void: Set<String> = ["br", "meta", "img", "hr", "input", "link"]

  private var style: RichText.Style { styles.last?.style ?? RichText.Style() }

  mutating func read(_ html: String) {
    var rest = html[...]
    while !rest.isEmpty {
      if rest.hasPrefix("<!--") {
        rest = rest.range(of: "-->").map { rest[$0.upperBound...] } ?? ""
      } else if rest.hasPrefix("<"), let tag = Self.tag(in: rest) {
        rest = rest[tag.end...]
        handle(tag)
      } else {
        let end = rest.dropFirst().firstIndex(of: "<") ?? rest.endIndex
        if skipping == 0 { text(Self.decode(rest[..<end])) }
        rest = rest[end...]
      }
    }
    endLine()
  }

  private mutating func handle(_ tag: Tag) {
    let name = tag.name
    if name.hasPrefix("!") || name.hasPrefix("?") { return }
    if Self.skipped.contains(name) {
      skipping += tag.isClosing ? -1 : (tag.isSelfClosing ? 0 : 1)
      skipping = max(skipping, 0)
      return
    }
    guard skipping == 0 else { return }

    if !Self.known.contains(name) { unsupported.insert(name) }
    if tag.attributes["style"] != nil { unsupported.insert("style") }

    if name == "br" {
      breakLine()
    } else if Self.blocks.contains(name) {
      if !line.isEmpty { breakLine() }
      pendingSpace = nil
      if name == "ul" || name == "ol", !tag.isSelfClosing {
        if tag.isClosing {
          _ = lists.popLast()
        } else {
          lists.append(name == "ol" ? .numbered : .bulleted)
        }
      }
    } else if tag.isClosing {
      if let index = styles.lastIndex(where: { $0.name == name }) {
        styles.removeSubrange(index...)
      }
    } else if !tag.isSelfClosing, !Self.void.contains(name) {
      var inner = style
      switch name {
      case "b", "strong": inner.bold = true
      case "i", "em": inner.italic = true
      case "u": inner.underline = true
      case "a": inner.link = tag.attributes["href"].map(Self.decode)
      default: break
      }
      styles.append((name, inner))
    }
  }

  private mutating func text(_ text: String) {
    for character in text {
      if character == " " || character == "\t" || character == "\n" || character == "\r" || character == "\u{0C}" {
        if !line.isEmpty, pendingSpace == nil {
          pendingSpace = style
        }
      } else {
        if let space = pendingSpace {
          append(" ", space)
          pendingSpace = nil
        }
        append(character == "\u{A0}" ? " " : character, style)
      }
    }
  }

  private mutating func append(_ character: Character, _ style: RichText.Style) {
    if let last = line.last, last.style == style {
      line[line.count - 1].text.append(character)
    } else {
      line.append(RichText.Run(String(character), style))
    }
  }

  private mutating func breakLine() {
    paragraphs.append(RichText.Paragraph(line, lists: lists))
    line = []
    pendingSpace = nil
  }

  private mutating func endLine() {
    if !line.isEmpty { breakLine() }
  }

  // MARK: Tags

  struct Tag {
    var name: String
    var isClosing: Bool
    var isSelfClosing: Bool
    var attributes: [String: String]
    var end: Substring.Index
  }

  /// The tag at the start of `source`, or `nil` if the `<` there does not
  /// start one, as in `a < b`.
  static func tag(in source: Substring) -> Tag? {
    var index = source.index(after: source.startIndex)
    func peek() -> Character? { index < source.endIndex ? source[index] : nil }
    func skipSpace() { while let c = peek(), c.isWhitespace { index = source.index(after: index) } }

    var isClosing = false
    if peek() == "/" {
      isClosing = true
      index = source.index(after: index)
    }
    let nameStart = index
    while let c = peek(), !c.isWhitespace, c != ">", c != "/" {
      index = source.index(after: index)
    }
    let name = source[nameStart..<index].lowercased()
    guard let first = name.first, first.isLetter || first == "!" || first == "?" else { return nil }

    var attributes: [String: String] = [:]
    var isSelfClosing = false
    while true {
      skipSpace()
      guard let c = peek() else { return nil }
      if c == ">" {
        index = source.index(after: index)
        break
      }
      if c == "/" {
        isSelfClosing = true
        index = source.index(after: index)
        continue
      }
      let keyStart = index
      while let c = peek(), !c.isWhitespace, c != "=", c != ">", c != "/" {
        index = source.index(after: index)
      }
      let key = source[keyStart..<index].lowercased()
      skipSpace()
      var value = ""
      if peek() == "=" {
        index = source.index(after: index)
        skipSpace()
        if let quote = peek(), quote == "\"" || quote == "'" {
          index = source.index(after: index)
          let valueStart = index
          while let c = peek(), c != quote { index = source.index(after: index) }
          value = String(source[valueStart..<index])
          if peek() != nil { index = source.index(after: index) }
        } else {
          let valueStart = index
          while let c = peek(), !c.isWhitespace, c != ">" { index = source.index(after: index) }
          value = String(source[valueStart..<index])
        }
      }
      if key.isEmpty {
        index = source.index(after: index)
      } else {
        attributes[key] = value
      }
    }
    return Tag(name: name, isClosing: isClosing, isSelfClosing: isSelfClosing, attributes: attributes, end: index)
  }

  // MARK: Entities

  private static let entities: [String: Character] = [
    "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}",
  ]

  /// Text with character references replaced.  An unknown named
  /// reference is left as it was.
  static func decode<S: StringProtocol>(_ text: S) -> String {
    guard text.contains("&") else { return String(text) }
    var result = ""
    var rest = text[...]
    while let amp = rest.firstIndex(of: "&") {
      result += rest[..<amp]
      rest = rest[amp...]
      guard let semi = rest.prefix(12).firstIndex(of: ";") else {
        result += "&"
        rest = rest.dropFirst()
        continue
      }
      let name = rest[rest.index(after: rest.startIndex)..<semi]
      var decoded: Character?
      if name.hasPrefix("#x") || name.hasPrefix("#X") {
        decoded = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map(Character.init)
      } else if name.hasPrefix("#") {
        decoded = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map(Character.init)
      } else {
        decoded = entities[String(name)]
      }
      if let decoded {
        result.append(decoded)
        rest = rest[rest.index(after: semi)...]
      } else {
        result += "&"
        rest = rest.dropFirst()
      }
    }
    return result + rest
  }
}
