import AppKit
import PostiesKit
import Testing
@testable import PostiesUI

private typealias Run = RichText.Run
private typealias Style = RichText.Style

/// Checks that `paragraphs`, drawn in `font` as an attributed string and
/// read back, are unchanged, and that the string's text is `string`.
@MainActor
private func checkRoundTrip(
  _ paragraphs: [[Run]],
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
  in paragraphs: [[Run]],
  selected: NSRange,
  _ expected: [[Run]],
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
private let everyStyle: [[Run]] = [[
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
