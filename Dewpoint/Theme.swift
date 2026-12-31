import ProbeKit
import SwiftUI
import UIKit

/// The colors of the app icon: a glass drop of aqua and deep blue water on teal and navy.
enum Theme {
  static let humidity = adaptive(light: rgb(0, 0.52, 0.58), dark: rgb(0.24, 0.90, 0.86))
  static let temperature = adaptive(light: rgb(0.86, 0.38, 0.10), dark: rgb(1, 0.64, 0.34))
  /// Tiles and charts sit on this, so the background shows through.
  static let card = adaptive(
    light: UIColor(white: 1, alpha: 0.66), dark: UIColor(white: 1, alpha: 0.08))
  static let glassEdge = adaptive(
    light: UIColor(white: 1, alpha: 0.9), dark: UIColor(white: 1, alpha: 0.22))
  static let glassFace = LinearGradient(
    colors: [
      adaptive(light: rgb(1, 1, 1), dark: rgb(0.10, 0.30, 0.38)),
      adaptive(light: rgb(0.92, 0.98, 0.99), dark: rgb(0.02, 0.11, 0.21)),
    ], startPoint: .top, endPoint: .bottom)
  static let glassShadow = adaptive(
    light: rgb(0, 0.28, 0.42, 0.24), dark: UIColor(white: 0, alpha: 0.45))
  static let water = LinearGradient(
    colors: [
      adaptive(light: rgb(0.30, 0.88, 0.86, 0.55), dark: rgb(0, 0.82, 0.80, 0.55)),
      adaptive(light: rgb(0.16, 0.56, 0.88, 0.45), dark: rgb(0, 0.32, 0.68, 0.75)),
    ], startPoint: .top, endPoint: .bottom)
  static let surface = adaptive(light: rgb(1, 1, 1, 0.95), dark: rgb(0.62, 1, 0.97, 0.38))

  /// The background takes on the mood of the room: warm when dry, blue when damp.
  static func background(_ comfort: Comfort) -> LinearGradient {
    let top =
      switch comfort {
      case .dry: adaptive(light: rgb(1, 0.87, 0.68), dark: rgb(0.40, 0.24, 0.11))
      case .comfortable: adaptive(light: rgb(0.64, 0.92, 0.90), dark: rgb(0.02, 0.36, 0.38))
      case .damp: adaptive(light: rgb(0.66, 0.82, 1), dark: rgb(0.07, 0.25, 0.55))
      }
    let middle =
      switch comfort {
      case .dry: adaptive(light: rgb(1, 0.95, 0.88), dark: rgb(0.15, 0.12, 0.15))
      case .comfortable: adaptive(light: rgb(0.88, 0.97, 0.97), dark: rgb(0.01, 0.15, 0.23))
      case .damp: adaptive(light: rgb(0.89, 0.94, 1), dark: rgb(0.02, 0.11, 0.29))
      }
    return LinearGradient(
      stops: [
        .init(color: top, location: 0),
        .init(color: middle, location: 0.55),
        .init(
          color: adaptive(light: rgb(0.96, 0.98, 0.99), dark: rgb(0.01, 0.07, 0.15)), location: 1),
      ], startPoint: .top, endPoint: .bottom)
  }

  static func zone(_ comfort: Comfort) -> Color {
    switch comfort {
    case .dry: adaptive(light: rgb(0.93, 0.58, 0.12), dark: rgb(1, 0.72, 0.32))
    case .comfortable: adaptive(light: rgb(0, 0.66, 0.66), dark: rgb(0.16, 0.90, 0.85))
    case .damp: adaptive(light: rgb(0.10, 0.40, 0.86), dark: rgb(0.38, 0.64, 1))
    }
  }

  private static func rgb(
    _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1
  ) -> UIColor {
    UIColor(red: red, green: green, blue: blue, alpha: alpha)
  }

  private static func adaptive(light: UIColor, dark: UIColor) -> Color {
    Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
  }
}
