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
