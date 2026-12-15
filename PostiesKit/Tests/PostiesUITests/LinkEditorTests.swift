import AppKit
import PostiesKit
import Testing
@testable import PostiesUI

private typealias Run = RichText.Run
private typealias Style = RichText.Style

private func link(_ href: String, _ text: String) -> Run { Run(text, Style(link: href)) }

@MainActor
private func textView(_ paragraphs: [RichText.Paragraph], selected: NSRange) -> NSTextView {
  let look = TextLook(font: .systemFont(ofSize: 13), color: .black)
  let textView = NSTextView()
  textView.isRichText = true
  textView.textStorage?.setAttributedString(look.attributedString(RichText(paragraphs: paragraphs)))
  textView.setSelectedRange(selected)
  return textView
}

/// Checks what a link command in `paragraphs`, with `selected` selected,
/// would act on: `range`, now linking to `link`.
@MainActor
private func checkTarget(
  _ paragraphs: [RichText.Paragraph],
  selected: NSRange,
  range: NSRange,
  link: String?,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let target = LinkEditor.target(in: textView(paragraphs, selected: selected))
  #expect(target == LinkEditor.Target(range: range, link: link), sourceLocation: sourceLocation)
}

/// Checks that setting the link of what is selected to `address` (or
/// removing it, for `nil`) leaves `expected`.
@MainActor
private func checkApply(
  _ address: String?,
  in paragraphs: [RichText.Paragraph],
  selected: NSRange,
  _ expected: [RichText.Paragraph],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let view = textView(paragraphs, selected: selected)
  LinkEditor.apply(address, to: LinkEditor.target(in: view), in: view)
  #expect(RichText(view.attributedString()) == RichText(paragraphs: expected), sourceLocation: sourceLocation)
}

@MainActor @Test func aLinkCommandActsOnTheSelectionOrTheLinkAtTheCursor() {
  let text: [RichText.Paragraph] = [[Run("see "), link("https://x.test/", "this"), Run(" now")]]
  checkTarget(text, selected: NSRange(location: 0, length: 3), range: NSRange(location: 0, length: 3), link: nil)
  checkTarget(text, selected: NSRange(location: 5, length: 2), range: NSRange(location: 5, length: 2), link: "https://x.test/")
  checkTarget(text, selected: NSRange(location: 3, length: 3), range: NSRange(location: 3, length: 3), link: nil)
  checkTarget(text, selected: NSRange(location: 6, length: 0), range: NSRange(location: 4, length: 4), link: "https://x.test/")
  checkTarget(text, selected: NSRange(location: 8, length: 0), range: NSRange(location: 4, length: 4), link: "https://x.test/")
  checkTarget(text, selected: NSRange(location: 1, length: 0), range: NSRange(location: 1, length: 0), link: nil)
}

@MainActor @Test func linksAreAddedChangedAndRemoved() {
  checkApply(
    "https://y.test/", in: [[Run("see this")]], selected: NSRange(location: 4, length: 4),
    [[Run("see "), link("https://y.test/", "this")]]
  )
  checkApply(
    "https://y.test/", in: [[link("https://x.test/", "this")]], selected: NSRange(location: 2, length: 0),
    [[link("https://y.test/", "this")]]
  )
  checkApply(nil, in: [[Run("a "), link("https://x.test/", "b")]], selected: NSRange(location: 3, length: 0), [[Run("a b")]])
  checkApply(
    "https://y.test/", in: [[Run("go ")]], selected: NSRange(location: 3, length: 0),
    [[Run("go "), link("https://y.test/", "https://y.test/")]]
  )
  checkApply(
    "mailto:a@b.test", in: [[Run("mail ")]], selected: NSRange(location: 5, length: 0),
    [[Run("mail "), link("mailto:a@b.test", "a@b.test")]]
  )
}

@Test func typedAddressesAreMadeWhole() {
  #expect(LinkEditor.address(from: "https://x.test/a") == "https://x.test/a")
  #expect(LinkEditor.address(from: "  x.test/a ") == "https://x.test/a")
  #expect(LinkEditor.address(from: "someone@x.test") == "mailto:someone@x.test")
  #expect(LinkEditor.address(from: "mailto:someone@x.test") == "mailto:someone@x.test")
  #expect(LinkEditor.address(from: "  ") == nil)
}

@Test func onlyAWholeAddressIsPastedAsALink() {
  #expect(LinkEditor.address(ifWhole: " https://x.test/a?b=c \n") == "https://x.test/a?b=c")
  #expect(LinkEditor.address(ifWhole: "mailto:a@b.test") == "mailto:a@b.test")
  #expect(LinkEditor.address(ifWhole: "see https://x.test/") == nil)
  #expect(LinkEditor.address(ifWhole: "https://x.test/ and more") == nil)
  #expect(LinkEditor.address(ifWhole: "x.test") == nil)
  #expect(LinkEditor.address(ifWhole: "note: this") == nil)
}

@MainActor @Test func pastingAnAddressOverTextLinksIt() {
  let pasteboard = NSPasteboard(name: NSPasteboard.Name("posties-test-\(UUID())"))
  pasteboard.clearContents()
  pasteboard.setString("https://x.test/", forType: .string)
  let view = textView([[Run("see this")]], selected: NSRange(location: 4, length: 4))
  let address = LinkEditor.pastedAddress(from: pasteboard)
  LinkEditor.apply(address, to: LinkEditor.Target(range: view.selectedRange(), link: nil), in: view)
  #expect(RichText(view.attributedString()) == RichText(paragraphs: [[Run("see "), link("https://x.test/", "this")]]))
  pasteboard.releaseGlobally()
}
