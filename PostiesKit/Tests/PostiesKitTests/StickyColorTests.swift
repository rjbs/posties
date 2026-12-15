import Testing
@testable import PostiesKit

/// Checks that `title` parses as `color`, shown as `shown`.
private func checkParse(
  _ title: String, _ color: StickyColor, _ shown: String,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let parsed = StickyColor.parse(title: title)
  #expect(parsed.color == color, sourceLocation: sourceLocation)
  #expect(String(parsed.shown) == shown, sourceLocation: sourceLocation)
}

/// Checks that giving `title` the color `color` makes `expected`.
private func checkApply(
  _ color: StickyColor, to title: String, _ expected: String,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  #expect(color.applied(to: title) == expected, sourceLocation: sourceLocation)
}

@Test func plainTitlesAreGrey() {
  checkParse("Groceries", .grey, "Groceries")
  checkParse("", .grey, "")
}

@Test func circlesNameColors() {
  checkParse("🔴 Urgent", .red, "Urgent")
  checkParse("🟠 Soon", .orange, "Soon")
  checkParse("🟡 Ideas", .yellow, "Ideas")
  checkParse("🟢 Done", .green, "Done")
  checkParse("🔵 Work", .blue, "Work")
  checkParse("🟣 Books", .purple, "Books")
  checkParse("🟤 Garden", .brown, "Garden")
  checkParse("⚫ Night", .black, "Night")
  checkParse("⚪ Day", .white, "Day")
}

@Test func aVariationSelectorIsPartOfTheCircle() {
  checkParse("⚫\u{FE0F} Night", .black, "Night")
  checkParse("⚪\u{FE0F}Day", .white, "Day")
}

@Test func onlyOneSpaceIsHidden() {
  checkParse("🔵  Indented", .blue, " Indented")
  checkParse("🔵Snug", .blue, "Snug")
  checkParse("🔵", .blue, "")
}

@Test func onlyALeadingCircleCounts() {
  checkParse("Work 🔵", .grey, "Work 🔵")
  checkParse("🟥 Square", .grey, "🟥 Square")
  checkParse("🔵 🔴 Both", .blue, "🔴 Both")
}

@Test func applyingAColorReplacesTheOld() {
  checkApply(.yellow, to: "🔵 Work", "🟡 Work")
  checkApply(.yellow, to: "⚫\u{FE0F} Night", "🟡 Night")
  checkApply(.red, to: "Plain", "🔴 Plain")
}

@Test func greyRemovesTheCircle() {
  checkApply(.grey, to: "🔵 Work", "Work")
  checkApply(.grey, to: "Plain", "Plain")
}

@Test func anEditedTitleKeepsItsColor() {
  #expect(StickyColor.green.title(showing: "New name") == "🟢 New name")
  #expect(StickyColor.grey.title(showing: "New name") == "New name")
}
