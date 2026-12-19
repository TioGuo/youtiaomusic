import SwiftUI
import UIKit

private func dynamicHex(_ dark: UInt32, _ light: UInt32) -> Color {
  Color(UIColor { traits in
    let h = traits.userInterfaceStyle == .dark ? dark : light
    return UIColor(
      red: CGFloat((h >> 16) & 0xFF) / 255.0,
      green: CGFloat((h >> 8) & 0xFF) / 255.0,
      blue: CGFloat(h & 0xFF) / 255.0,
      alpha: 1.0
    )
  })
}

enum AppTheme {
  static let bgPrimary = dynamicHex(0x0B0A0E, 0xF6F6F7)
  static let bgSecondary = dynamicHex(0x0A090E, 0xF3F2F6)
  static let bgSheet = dynamicHex(0x14111B, 0xF4F3F7)
  static let bgSurface = dynamicHex(0x16121C, 0xF6F5F9)
  static let onAccent = dynamicHex(0x141018, 0xFFFFFF)

  static let textPrimary = dynamicHex(0xF2EFF7, 0x1A1820)
  static let textBody = dynamicHex(0xEAE6F2, 0x1C1A24)
  static let textSecondary = dynamicHex(0xC6C0D2, 0x565262)
  static let textMuted = dynamicHex(0x9E98AA, 0x6E6A7A)
  static let textFaint = dynamicHex(0x8A8497, 0x807C8D)

  static let statusDanger = dynamicHex(0xFF9E9E, 0xC62828)
  static let brandAccentFallback = dynamicHex(0x6E2D4C, 0xE06D8D)
}

extension Color {
  static let adaptiveInk = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor.white
      : UIColor(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x1A / 255.0, alpha: 1)
  })

  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255.0,
      green: Double((hex >> 8) & 0xFF) / 255.0,
      blue: Double(hex & 0xFF) / 255.0
    )
  }
}

func formatBytes(_ bytes: Int64) -> String {
  if bytes >= 1024 * 1024 { return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0)) }
  if bytes >= 1024 { return "\(bytes / 1024) KB" }
  return bytes > 0 ? "\(bytes) B" : "0 MB"
}

func greeting() -> String {
  let hour = Calendar.current.component(.hour, from: Date())
  if hour < 6 { return "夜深了" }
  if hour < 12 { return "上午好" }
  if hour < 18 { return "下午好" }
  return "晚上好"
}
