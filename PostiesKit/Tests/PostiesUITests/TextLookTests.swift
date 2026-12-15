import AppKit
import PostiesKit
import Testing
@testable import PostiesUI

private typealias Run = RichText.Run
private typealias Style = RichText.Style

/// Checks that `paragraphs`, drawn as an attributed string and read back,
/// are unchanged, and that the string's text is `string`.
@MainActor
private func checkRoundTrip(
  _ paragraphs: [[Run]],
  string: String,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let look = TextLook(font: .systemFont(ofSize: 13), color: .black)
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
