import Testing
@testable import PostiesKit

private typealias Run = RichText.Run
private typealias Style = RichText.Style

private func t(_ text: String) -> Run { Run(text) }
private func b(_ text: String) -> Run { Run(text, Style(bold: true)) }
private func i(_ text: String) -> Run { Run(text, Style(italic: true)) }
private func u(_ text: String) -> Run { Run(text, Style(underline: true)) }
private func bi(_ text: String) -> Run { Run(text, Style(bold: true, italic: true)) }
private func link(_ href: String, _ text: String) -> Run { Run(text, Style(link: href)) }

/// Checks that reading `html` finds `paragraphs`, and that the elements
/// and attributes it cannot keep are `unsupported`.
private func checkParse(
  _ html: String,
  _ paragraphs: [[Run]],
  unsupported: Set<String> = [],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let parsed = RichText.parse(html: html)
  #expect(parsed.text == RichText(paragraphs: paragraphs), sourceLocation: sourceLocation)
  #expect(parsed.unsupported == unsupported, sourceLocation: sourceLocation)
}

/// Checks that `paragraphs` are written as `html`.
private func checkHTML(_ paragraphs: [[Run]], _ html: String, sourceLocation: SourceLocation = #_sourceLocation) {
  #expect(RichText(paragraphs: paragraphs).html == html, sourceLocation: sourceLocation)
}

/// Checks that `paragraphs`, written as HTML and read back, are unchanged.
/// A note Posties saves must not look edited when it comes back from the
/// server.
private func checkRoundTrip(_ paragraphs: [[Run]], sourceLocation: SourceLocation = #_sourceLocation) {
  let text = RichText(paragraphs: paragraphs)
  let parsed = RichText.parse(html: text.html)
  #expect(parsed.text == text, "via \(text.html)", sourceLocation: sourceLocation)
  #expect(parsed.unsupported.isEmpty, sourceLocation: sourceLocation)
}

// MARK: - Reading

@Test func readsWhatFastmailsEditorWrites() {
  checkParse(
    """
    <!DOCTYPE html><html><head><title></title></head><body><div>This sentence has a word in&nbsp;<b>bold</b>&nbsp;and one that is&nbsp;<i>italic</i>&nbsp;and one that is&nbsp;<u>underlined</u>.</div><div><br></div><div>Also, here is a <a href="https://semiotic.systems/">link</a>.</div></body></html>

    """,
    [
      [t("This sentence has a word in "), b("bold"), t(" and one that is "), i("italic"),
       t(" and one that is "), u("underlined"), t(".")],
      [],
      [t("Also, here is a "), link("https://semiotic.systems/", "link"), t(".")],
    ]
  )
}

@Test func readsAFragment() {
  checkParse("<div>Edited <b>body</b>.</div>\n", [[t("Edited "), b("body"), t(".")]])
}

@Test func strongAndEmAreBoldAndItalic() {
  checkParse("<strong>s</strong><em>e</em>", [[b("s"), i("e")]])
}

@Test func stylesNest() {
  checkParse("<b>bold <i>both</i></b> plain", [[b("bold "), bi("both"), t(" plain")]])
}

@Test func whitespaceCollapses() {
  checkParse("<div>  a \n\t b  </div>", [[t("a b")]])
  checkParse("<div>a</div>\n<div>b</div>", [[t("a")], [t("b")]])
}

@Test func nonBreakingSpacesDoNotCollapse() {
  checkParse("<div>&nbsp;a&nbsp; b&nbsp;</div>", [[t(" a  b ")]])
}

@Test func aSpaceTakesTheStyleWhereItWasWritten() {
  checkParse("<b>a </b>b", [[b("a "), t("b")]])
  checkParse("a <b>b</b>", [[t("a "), b("b")]])
}

@Test func lineBreaksSplitParagraphs() {
  checkParse("<div>a<br>b</div>", [[t("a")], [t("b")]])
  checkParse("<div>a<br></div><div>b</div>", [[t("a")], [t("b")]])
  checkParse("<div><br></div>", [[]])
  checkParse("a<br/><br />b", [[t("a")], [], [t("b")]])
}

@Test func entitiesAreDecoded() {
  checkParse("&lt;tag&gt; &amp; &quot;&apos; &#233; &#x263A;", [[t("<tag> & \"' é ☺")]])
}

@Test func unknownEntitiesAreLeftAlone() {
  checkParse("a &bogus; b & c", [[t("a &bogus; b & c")]])
}

@Test func aLoneAngleBracketIsText() {
  checkParse("a < b", [[t("a < b")]])
}

@Test func commentsAndHeadsAreSkipped() {
  checkParse("<head><style>div { x: y }</style></head>a<!-- <b>no</b> -->b", [[t("ab")]])
}

@Test func linkTargetsAreDecoded() {
  checkParse(#"<a href="https://x.test/?a=1&amp;b=2">x</a>"#, [[link("https://x.test/?a=1&b=2", "x")]])
}

@Test func otherMarkupKeepsItsTextButIsReported() {
  checkParse("<ul><li>one</li><li>two</li></ul>", [[t("one")], [t("two")]], unsupported: ["ul", "li"])
  checkParse(#"<span style="color: red">red</span>"#, [[t("red")]], unsupported: ["style"])
  checkParse(#"a<img src="x.png">b"#, [[t("ab")]], unsupported: ["img"])
  checkParse("<h1>Head</h1>body", [[t("Head")], [t("body")]], unsupported: ["h1"])
}

@Test func plainSpansAreHarmless() {
  checkParse("<span>a</span>", [[t("a")]])
}

// MARK: - Writing

@Test func paragraphsAreDivs() {
  checkHTML([[t("a")], [], [t("b")]], "<div>a</div><div><br></div><div>b</div>")
}

@Test func stylesNestInOneOrder() {
  checkHTML(
    [[Run("x", Style(bold: true, italic: true, underline: true, link: "https://x.test/"))]],
    #"<div><a href="https://x.test/"><b><i><u>x</u></i></b></a></div>"#
  )
}

@Test func specialCharactersAreEscaped() {
  checkHTML([[t("<a> & b")]], "<div>&lt;a&gt; &amp; b</div>")
  checkHTML([[link(#"https://x.test/?q="a"&b"#, "x")]], #"<div><a href="https://x.test/?q=&quot;a&quot;&amp;b">x</a></div>"#)
}

@Test func spacesHTMLWouldCollapseAreNonBreaking() {
  checkHTML([[t(" a  b ")]], "<div>&nbsp;a &nbsp;b&nbsp;</div>")
  checkHTML([[t("a "), b(" b")]], "<div>a <b>&nbsp;b</b></div>")
}

// MARK: - Round trips

@Test func textSurvivesARoundTrip() {
  checkRoundTrip([[t("plain")]])
  checkRoundTrip([[t("a")], [], [], [t("b")]])
  checkRoundTrip([[t(" leading"), b(" and "), t("trailing ")]])
  checkRoundTrip([[t("double  spaces   here")]])
  checkRoundTrip([[t(" ")]])
  checkRoundTrip([[t("a "), i("b"), t(" c")]])
  checkRoundTrip([[link("https://x.test/?a=1&b=\"2\"", "x & y")]])
  checkRoundTrip([[t("<not a tag> &amp;")]])
}

// MARK: - Plain text

@Test func plainTextIsOneParagraphPerLine() {
  #expect(RichText(plainText: "a\n\nb\n") == RichText(paragraphs: [[t("a")], [], [t("b")]]))
  #expect(RichText(plainText: "") == RichText(paragraphs: []))
}
