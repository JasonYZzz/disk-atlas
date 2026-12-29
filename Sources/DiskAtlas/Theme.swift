import SwiftUI

enum Theme: String, CaseIterable, Identifiable {
  case orbit = "星图"
  case mac = "macOS"
  case console = "Switch"
  case eclipse = "日蚀"
  case crystal = "晶核"

  static func saved(_ value: String?) -> Theme {
    if value == "像素森林" { return .console }
    return value.flatMap(Theme.init(rawValue:)) ?? .orbit
  }

  var id: Self { self }
  var dark: Bool { self == .orbit || self == .eclipse }
  var radius: CGFloat { self == .eclipse ? 6 : 14 }
  var line: Color { ink.opacity(self == .orbit || self == .mac || self == .crystal ? 0.11 : 0.17) }
  var button: Color { self == .console ? Color(hex: 0xD91D37) : accent }
  var onButton: Color { dark ? bg : .white }
  var type: Font.Design { self == .console ? .rounded : .default }
  var titleType: Font.Design { self == .eclipse ? .serif : type }

  private var palette: (bg: Int, panel: Int, accent: Int, ink: Int, muted: Int) {
    switch self {
    case .orbit: return (0x0B1014, 0x151E24, 0x7BE8CC, 0xF0F5F6, 0x9DAEB8)
    case .mac: return (0xF5F6F9, 0xFFFFFF, 0x0075DF, 0x202126, 0x606874)
    case .console: return (0xF2F4F5, 0xFFFFFF, 0x006D82, 0x23262D, 0x505A66)
    case .crystal: return (0xF5F5F7, 0xFFFFFF, 0x0066CC, 0x1D1D1F, 0x626267)
    case .eclipse: return (0x110F15, 0x211B20, 0xFFB788, 0xFFF2DF, 0xC5B3AF)
    }
  }

  var bg: Color { Color(hex: palette.bg) }
  var panel: Color { Color(hex: palette.panel) }
  var accent: Color { Color(hex: palette.accent) }
  var ink: Color { Color(hex: palette.ink) }
  var muted: Color { Color(hex: palette.muted) }

  func swatch(_ index: Int) -> Color { Color(hex: swatchRGB(index)) }

  func swatchRGB(_ index: Int) -> Int {
    let colors: [Int]
    switch self {
    case .orbit:
      colors = [0x76EACB, 0x62B5FF, 0xF2BC66, 0xFF8975, 0x9BABC2, 0x81C5B7, 0xEAA9BC, 0x7A94D8]
    case .mac:
      colors = [0x2285E9, 0xE99B36, 0x4BB994, 0xE36870, 0x8194A5, 0x3766CC, 0xB98863, 0x4799AA]
    case .console:
      colors = [0x00B7D6, 0xFF414D, 0x8B63EC, 0xF4A509, 0x10AC80, 0x3363EF, 0xE55199, 0x64879B]
    case .crystal:
      colors = [0x619EDE, 0x68BBAB, 0xF39773, 0xE9BC71, 0x577C95, 0xDC8F9F, 0xA2C8D4, 0x92968A]
    case .eclipse:
      colors = [0xFFCB85, 0xFF794E, 0xED5478, 0xB282ED, 0x839DFF, 0x63D6C6, 0xCEE48F, 0xFFEACD]
    }
    return colors[index % colors.count]
  }
}

extension Color {
  init(hex: Int) {
    self.init(
      red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
}
