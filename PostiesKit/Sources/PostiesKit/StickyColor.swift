import Foundation

/// A sticky's color, which is named by a colored circle emoji at the
/// start of its note's title.  A title without one is grey.  Keeping the
/// color in the title means it syncs, and shows in Fastmail's own UI.
public enum StickyColor: String, CaseIterable, Sendable {
  case grey
  case red
  case orange
  case yellow
  case green
  case blue
  case purple
  case brown
  case black
  case white

  /// The emoji naming the color, or `nil` for grey, which has none.
  public var emoji: Character? {
    switch self {
    case .grey: nil
    case .red: "🔴"
    case .orange: "🟠"
    case .yellow: "🟡"
    case .green: "🟢"
    case .blue: "🔵"
    case .purple: "🟣"
    case .brown: "🟤"
    case .black: "⚫"
    case .white: "⚪"
    }
  }

  private static let byScalar: [Unicode.Scalar: StickyColor] = Dictionary(
    uniqueKeysWithValues: allCases.compactMap { color in
      color.emoji.map { ($0.unicodeScalars.first!, color) }
    }
  )

  /// The color a title names, and the title to show with its color
  /// emoji and one following space removed.
  ///
  /// The match is by scalar rather than by Character, because ⚫ and ⚪
  /// are often written with a trailing variation selector (U+FE0F),
  /// which makes a different Character of the same circle.
  public static func parse(title: String) -> (color: StickyColor, shown: Substring) {
    let scalars = title.unicodeScalars
    guard let first = scalars.first, let color = byScalar[first] else {
      return (.grey, title[...])
    }
    var rest = scalars.index(after: scalars.startIndex)
    if rest < scalars.endIndex, scalars[rest] == "\u{FE0F}" {
      rest = scalars.index(after: rest)
    }
    if rest < scalars.endIndex, scalars[rest] == " " {
      rest = scalars.index(after: rest)
    }
    return (color, title[rest...])
  }

  /// `title` with its color emoji, if any, replaced by this color's.
  public func applied(to title: String) -> String {
    let shown = Self.parse(title: title).shown
    guard let emoji else { return String(shown) }
    return "\(emoji) \(shown)"
  }

  /// A title to store for `shown`, as edited, keeping this color.
  public func title(showing shown: String) -> String {
    guard let emoji else { return shown }
    return "\(emoji) \(shown)"
  }
}
