import AppKit
import PostiesKit
import Testing
@testable import PostiesUI

private typealias Run = RichText.Run
private typealias Style = RichText.Style
private typealias Paragraph = RichText.Paragraph

/// Checks that `paragraphs`, drawn in `font` as an attributed string and
/// read back, are unchanged, and that the string's text is `string`.
@MainActor
private func checkRoundTrip(
  _ paragraphs: [Paragraph],
  string: String,
  font: NSFont = .systemFont(ofSize: 13),
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let look = TextLook(font: font, color: .black)
  let text = RichText(paragraphs: paragraphs)
  let attributed = look.attributedString(text)
  #expect(attributed.string == string, sourceLocation: sourceLocation)
  #expect(RichText(attributed) == text, sourceLocation: sourceLocation)
}

@MainActor @Test func everyStyleSurvivesDrawing() {
  checkRoundTrip(
    [[
      Run("plain "),
      Run("bold", Style(bold: true)),
      Run("italic", Style(italic: true)),
      Run("both", Style(bold: true, italic: true)),
      Run("under", Style(underline: true)),
      Run("link", Style(link: "https://x.test/")),
      Run("all", Style(bold: true, italic: true, underline: true, link: "https://x.test/")),
    ]],
    string: "plain bolditalicbothunderlinkall"
  )
}

@MainActor @Test func paragraphsAreLines() {
  checkRoundTrip([[Run("a")], [], [Run("b")]], string: "a\n\nb")
}

@MainActor @Test func nothingIsNothing() {
  checkRoundTrip([], string: "")
}

@MainActor @Test func aTrailingNewlineIsAnEmptyParagraph() {
  checkRoundTrip([[Run("a")], []], string: "a\n")
}

/// Shows `paragraphs` in a text view, selects `selected` (a range of the
/// view's text), toggles `style`, and checks that the view then holds
/// `expected`.
@MainActor
private func checkToggle(
  _ style: TextStyleToggle,
  in paragraphs: [Paragraph],
  selected: NSRange,
  _ expected: [Paragraph],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let look = TextLook(font: .systemFont(ofSize: 13), color: .black)
  let textView = NSTextView()
  textView.isRichText = true
  textView.textStorage?.setAttributedString(look.attributedString(RichText(paragraphs: paragraphs)))
  textView.setSelectedRange(selected)
  style.toggle(in: textView)
  #expect(RichText(textView.attributedString()) == RichText(paragraphs: expected), sourceLocation: sourceLocation)
}

@MainActor @Test func togglingTurnsAStyleOn() {
  checkToggle(.bold, in: [[Run("abc")]], selected: NSRange(location: 1, length: 1),
              [[Run("a"), Run("b", Style(bold: true)), Run("c")]])
  checkToggle(.italic, in: [[Run("abc")]], selected: NSRange(location: 0, length: 3),
              [[Run("abc", Style(italic: true))]])
  checkToggle(.underline, in: [[Run("abc")]], selected: NSRange(location: 0, length: 2),
              [[Run("ab", Style(underline: true)), Run("c")]])
}

@MainActor @Test func togglingAStyleAllOnTurnsItOff() {
  checkToggle(.bold, in: [[Run("abc", Style(bold: true))]], selected: NSRange(location: 0, length: 3),
              [[Run("abc")]])
  checkToggle(.underline, in: [[Run("abc", Style(underline: true))]], selected: NSRange(location: 1, length: 1),
              [[Run("a", Style(underline: true)), Run("b"), Run("c", Style(underline: true))]])
}

@MainActor @Test func togglingAMixedSelectionTurnsTheStyleOn() {
  checkToggle(.bold, in: [[Run("a", Style(bold: true)), Run("b")]], selected: NSRange(location: 0, length: 2),
              [[Run("ab", Style(bold: true))]])
}

@MainActor @Test func togglingKeepsOtherStyles() {
  checkToggle(.bold, in: [[Run("ab", Style(italic: true, link: "https://x.test/"))]],
              selected: NSRange(location: 0, length: 2),
              [[Run("ab", Style(bold: true, italic: true, link: "https://x.test/"))]])
}

@MainActor @Test func togglingSpansParagraphs() {
  checkToggle(.italic, in: [[Run("ab")], [Run("cd")]], selected: NSRange(location: 1, length: 3),
              [[Run("a"), Run("b", Style(italic: true))], [Run("c", Style(italic: true)), Run("d")]])
}

/// Every style, in one run each, for checking a typeface keeps them.
private let everyStyle: [Paragraph] = [[
  Run("plain "),
  Run("bold", Style(bold: true)),
  Run("italic", Style(italic: true)),
  Run("both", Style(bold: true, italic: true)),
]]

@MainActor @Test func stylesSurviveATypefaceWithoutBoldOrItalicFaces() {
  // Marker Felt has a thin face and a wide one, and neither is italic.
  let font = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: "Marker Felt"]), size: 15)!
  checkRoundTrip(everyStyle, string: "plain bolditalicboth", font: font)
}

@MainActor @Test func stylesSurviveEveryInstalledTypeface() {
  for family in NSFontManager.shared.availableFontFamilies {
    guard let font = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: 13) else { continue }
    checkRoundTrip(everyStyle, string: "plain bolditalicboth", font: font)
  }
}

@MainActor @Test func pastedTextHasItsStyleReadFromItsFont() {
  let bold = NSFont.boldSystemFont(ofSize: 20)
  let italic = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 9), toHaveTrait: .italicFontMask)
  let pasted = NSMutableAttributedString(string: "b", attributes: [.font: bold])
  pasted.append(NSAttributedString(string: "i", attributes: [.font: italic]))
  #expect(RichText(pasted) == RichText(paragraphs: [[Run("b", Style(bold: true)), Run("i", Style(italic: true))]]))
}

@MainActor @Test func stylesSurviveTheMonospacedFace() {
  checkRoundTrip(everyStyle, string: "plain bolditalicboth", font: .monospacedSystemFont(ofSize: 13, weight: .regular))
}

// MARK: - Lists

private func item(_ lists: [RichText.ListKind], _ text: String) -> Paragraph {
  Paragraph([Run(text)], lists: lists)
}

@MainActor @Test func listsSurviveDrawing() {
  checkRoundTrip(
    [item([.bulleted], "a"), item([.bulleted, .numbered], "b"), item([.bulleted], "c"), [Run("d")]],
    string: "a\nb\nc\nd"
  )
  checkRoundTrip([item([.numbered], "a"), Paragraph([], lists: [.numbered]), item([.numbered], "c")], string: "a\n\nc")
}

@MainActor @Test func aFinalEmptyItemHasANewlineOfItsOwn() {
  checkRoundTrip([item([.bulleted], "a"), Paragraph([], lists: [.bulleted])], string: "a\n\n")
  checkRoundTrip([Paragraph([], lists: [.numbered])], string: "\n")
}

/// Checks which list objects each paragraph of `paragraphs` is drawn in,
/// by naming them: paragraphs whose `expected` names are the same must be
/// in the very same NSTextList objects, as numbering counts by object.
@MainActor
private func checkListObjects(
  _ paragraphs: [Paragraph],
  _ expected: [[String]],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let look = TextLook(font: .systemFont(ofSize: 13), color: .black)
  let attributed = look.attributedString(RichText(paragraphs: paragraphs))
  var names: [ObjectIdentifier: String] = [:]
  var found: [[String]] = []
  var location = 0
  for paragraph in paragraphs {
    let style = attributed.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
    found.append((style?.textLists ?? []).map { list in
      let id = ObjectIdentifier(list)
      if names[id] == nil { names[id] = String(UnicodeScalar(UInt8(97 + names.count))) }
      return names[id]!
    })
    location += paragraph.runs.map { ($0.text as NSString).length }.reduce(0, +) + 1
  }
  #expect(found == expected, sourceLocation: sourceLocation)
}

@MainActor @Test func itemsOfOneListShareItsObject() {
  checkListObjects(
    [item([.numbered], "1"), item([.numbered, .bulleted], "1.a"), item([.numbered], "2"), [Run("x")], item([.numbered], "1")],
    [["a"], ["a", "b"], ["a"], [], ["c"]]
  )
  checkListObjects([item([.bulleted], "a"), item([.numbered], "b")], [["a"], ["b"]])
}

@MainActor @Test func restylingKeepsListsAndNothingElseOfTheParagraph() {
  let look = TextLook(font: .systemFont(ofSize: 13), color: .black)
  let list = NSTextList(markerFormat: .decimal, options: 0)
  let pasted = NSMutableParagraphStyle()
  pasted.textLists = [list]
  pasted.alignment = .center
  let restyled = look.restyled([.font: NSFont.boldSystemFont(ofSize: 30), .paragraphStyle: pasted])
  let style = restyled[.paragraphStyle] as? NSParagraphStyle
  #expect(style?.textLists.map(ObjectIdentifier.init) == [ObjectIdentifier(list)])
  #expect(style?.alignment == .natural)
  #expect(TextLook.style(of: restyled) == Style(bold: true))
}

/// Shows `paragraphs` in a text view, selects `selected`, toggles `list`,
/// and checks that the view then holds `expected`.  Paragraphs that
/// became items of the same list must be in the same NSTextList: their
/// innermost lists' objects are checked against `sameList`, pairs of
/// paragraph indexes.
@MainActor
private func checkListToggle(
  _ list: ListToggle,
  in paragraphs: [Paragraph],
  selected: NSRange,
  _ expected: [Paragraph],
  sameList: [(Int, Int)] = [],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let look = TextLook(font: .systemFont(ofSize: 13), color: .black)
  let textView = NSTextView()
  textView.isRichText = true
  textView.textStorage?.setAttributedString(look.attributedString(RichText(paragraphs: paragraphs)))
  textView.setSelectedRange(selected)
  list.toggle(in: textView)
  let attributed = textView.attributedString()
  #expect(RichText(attributed) == RichText(paragraphs: expected), sourceLocation: sourceLocation)

  var starts: [Int] = []
  (attributed.string as NSString).enumerateSubstrings(
    in: NSRange(location: 0, length: attributed.length), options: [.byParagraphs, .substringNotRequired]
  ) { _, range, _, _ in starts.append(range.location) }
  func innermost(_ index: Int) -> NSTextList? {
    (attributed.attribute(.paragraphStyle, at: starts[index], effectiveRange: nil) as? NSParagraphStyle)?.textLists.last
  }
  for (a, b) in sameList {
    #expect(innermost(a) != nil && innermost(a) === innermost(b), "paragraphs \(a) and \(b)", sourceLocation: sourceLocation)
  }
}

@MainActor @Test func listTogglesMakeItems() {
  checkListToggle(
    .bulleted, in: [[Run("a")], [Run("b")], [Run("c")]], selected: NSRange(location: 0, length: 3),
    [item([.bulleted], "a"), item([.bulleted], "b"), [Run("c")]],
    sameList: [(0, 1)]
  )
  checkListToggle(
    .numbered, in: [item([.bulleted], "a"), item([.bulleted, .bulleted], "b")], selected: NSRange(location: 2, length: 0),
    [item([.bulleted], "a"), item([.bulleted, .numbered], "b")]
  )
  checkListToggle(
    .numbered, in: [item([.bulleted], "a"), item([.bulleted], "b")], selected: NSRange(location: 0, length: 3),
    [item([.numbered], "a"), item([.numbered], "b")],
    sameList: [(0, 1)]
  )
}

@MainActor @Test func listTogglesUnmakeItems() {
  checkListToggle(
    .bulleted, in: [item([.bulleted], "a"), item([.bulleted], "b")], selected: NSRange(location: 0, length: 3),
    [[Run("a")], [Run("b")]]
  )
}

@MainActor @Test func aNewItemJoinsTheListAboveIt() {
  checkListToggle(
    .numbered, in: [item([.numbered], "a"), item([.numbered], "b"), [Run("c")]], selected: NSRange(location: 4, length: 0),
    [item([.numbered], "a"), item([.numbered], "b"), item([.numbered], "c")],
    sameList: [(0, 2)]
  )
}

@MainActor @Test func aListToggleOnTheEmptyLastLineGivesItANewline() {
  checkListToggle(
    .bulleted, in: [[Run("a")], []], selected: NSRange(location: 2, length: 0),
    [[Run("a")], Paragraph([], lists: [.bulleted])]
  )
  checkListToggle(.bulleted, in: [], selected: NSRange(location: 0, length: 0), [Paragraph([], lists: [.bulleted])])
}

/// Shows `paragraphs` in a text view with the cursor at `cursor`, as if a
/// space had just been typed there, and checks that the view then holds
/// `expected`.
@MainActor
private func checkMarker(
  in paragraphs: [Paragraph],
  cursor: Int,
  _ expected: [Paragraph],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let look = TextLook(font: .systemFont(ofSize: 13), color: .black)
  let textView = NSTextView()
  textView.isRichText = true
  textView.textStorage?.setAttributedString(look.attributedString(RichText(paragraphs: paragraphs)))
  textView.setSelectedRange(NSRange(location: cursor, length: 0))
  ListToggle.startList(fromMarkerAt: cursor, in: textView)
  #expect(RichText(textView.attributedString()) == RichText(paragraphs: expected), sourceLocation: sourceLocation)
}

@MainActor @Test func typedMarkersStartLists() {
  checkMarker(in: [[Run("- ")]], cursor: 2, [Paragraph([], lists: [.bulleted])])
  checkMarker(in: [[Run("* ")]], cursor: 2, [Paragraph([], lists: [.bulleted])])
  checkMarker(in: [[Run("x")], [Run("1. ")]], cursor: 5, [[Run("x")], Paragraph([], lists: [.numbered])])
  checkMarker(in: [[Run("- rest")], [Run("y")]], cursor: 2, [item([.bulleted], "rest"), [Run("y")]])
}

@MainActor @Test func otherTextStartsNoList() {
  checkMarker(in: [[Run("a- ")]], cursor: 3, [[Run("a- ")]])
  checkMarker(in: [[Run("2. ")]], cursor: 3, [[Run("2. ")]])
  checkMarker(in: [[Run("- a ")]], cursor: 4, [[Run("- a ")]])
  checkMarker(in: [item([.bulleted], "- ")], cursor: 2, [item([.bulleted], "- ")])
}
