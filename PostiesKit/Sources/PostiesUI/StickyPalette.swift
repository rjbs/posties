import PostiesKit
import SwiftUI

/// How each sticky color is drawn: a body, a slightly darker title bar,
/// text that reads on both, and a thin border so that pale stickies
/// stand out on a pale desktop.
extension StickyColor {
  var body: Color {
    switch self {
    case .grey: Color(hex: 0xE4E4E4)
    case .red: Color(hex: 0xFFB8B8)
    case .orange: Color(hex: 0xFFD7A8)
    case .yellow: Color(hex: 0xFEF49C)
    case .green: Color(hex: 0xC6F5C0)
    case .blue: Color(hex: 0xBFE3FF)
    case .purple: Color(hex: 0xE2CCF6)
    case .brown: Color(hex: 0xDCC6AC)
    case .black: Color(hex: 0x1F1F1F)
    case .white: Color(hex: 0xFFFFFF)
    }
  }

  var bar: Color {
    switch self {
    case .grey: Color(hex: 0xCFCFCF)
    case .red: Color(hex: 0xF49494)
    case .orange: Color(hex: 0xF5BA74)
    case .yellow: Color(hex: 0xF2E35F)
    case .green: Color(hex: 0x9DE296)
    case .blue: Color(hex: 0x8FCBF6)
    case .purple: Color(hex: 0xC9A5EC)
    case .brown: Color(hex: 0xC4A580)
    case .black: Color(hex: 0x3A3A3A)
    case .white: Color(hex: 0xEDEDED)
    }
  }

  var text: Color {
    self == .black ? .white : .black
  }

  var border: Color {
    self == .black ? Color.white.opacity(0.35) : Color.black.opacity(0.3)
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255
    )
  }
}

extension StickyColor {
  var name: String { rawValue.capitalized }

  /// A swatch of the color for menus: the body, edged with the border.
  /// It is as tall as a menu's capitals, so that, standing on the
  /// baseline in an item's title, it is centered on the name beside it.
  var swatch: NSImage {
    let body = NSColor(body)
    let border = NSColor(border)
    let image = NSImage(size: NSSize(width: 24, height: 10), flipped: false) { rect in
      body.setFill()
      rect.fill()
      border.setStroke()
      NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
      return true
    }
    image.isTemplate = false
    return image
  }

  /// The colors in menu order, each with its shortcut digit: the emoji
  /// colors on 1 to 9, and grey, the color of no emoji, last on 0, as
  /// along the keyboard's number row.
  static var menuOrder: [(color: StickyColor, digit: Character)] {
    let colors = allCases.filter { $0 != .grey } + [.grey]
    return colors.enumerated().map { ($1, Character(String(($0 + 1) % 10))) }
  }
}

/// The items of a color menu: a swatch and a name for each color, the
/// current one checked.
struct ColorMenuItems: View {
  let current: StickyColor?
  var withShortcuts = false
  let choose: (StickyColor) -> Void

  var body: some View {
    ForEach(StickyColor.menuOrder, id: \.color) { color, digit in
      Toggle(isOn: Binding(get: { current == color }, set: { _ in choose(color) })) {
        // A menu item's own image is not drawn on this macOS; an image
        // in its title is.
        Text("\(Image(nsImage: color.swatch)) \(color.name)")
      }
      .keyboardShortcut(withShortcuts ? KeyboardShortcut(KeyEquivalent(digit), modifiers: .command) : nil)
    }
  }
}
