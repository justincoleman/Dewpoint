import SwiftUI
import UIKit

/// The colors of the app icon: a blue sky, a cream dial, a navy scale and a red-hot end.
enum Theme {
    /// The cool part of the scale. Navy on the cream dial, pale blue on the dark one.
    static let scale = adaptive(light: UIColor(red: 0.10, green: 0.21, blue: 0.46, alpha: 1),
                                dark: UIColor(red: 0.62, green: 0.82, blue: 1, alpha: 1))
    static let amber = Color(red: 1, green: 0.69, blue: 0.10)
    static let hot = Color(red: 1, green: 0.10, blue: 0.04)
    /// The needle's orange, for a temperature that's still climbing.
    static let ember = Color(red: 1, green: 0.29, blue: 0)
    static let needle = LinearGradient(
        colors: [ember, Color(red: 0.94, green: 0.02, blue: 0.11)],
        startPoint: .top, endPoint: .bottom
    )
    /// The Live Activity's background, and the widgets' in dark mode.
    static let night = Color(red: 0.05, green: 0.13, blue: 0.32)
    /// Rows and the chart sit on this.
    static let card = adaptive(light: UIColor(white: 1, alpha: 0.7), dark: UIColor(white: 1, alpha: 0.09))

    static let dialFace = LinearGradient(
        colors: [
            adaptive(light: .white, dark: UIColor(red: 0.13, green: 0.25, blue: 0.49, alpha: 1)),
            adaptive(light: UIColor(red: 1, green: 0.97, blue: 0.89, alpha: 1),
                     dark: UIColor(red: 0.06, green: 0.12, blue: 0.29, alpha: 1)),
        ],
        startPoint: .top, endPoint: .bottom
    )
    static let dialShadow = adaptive(light: UIColor(red: 0.10, green: 0.25, blue: 0.60, alpha: 0.28),
                                     dark: UIColor(white: 0, alpha: 0.5))

    static let background = LinearGradient(
        stops: [
            .init(color: adaptive(light: UIColor(red: 0.66, green: 0.86, blue: 1, alpha: 1),
                                  dark: UIColor(red: 0.09, green: 0.25, blue: 0.51, alpha: 1)), location: 0),
            .init(color: adaptive(light: UIColor(red: 0.88, green: 0.94, blue: 1, alpha: 1),
                                  dark: UIColor(red: 0.04, green: 0.11, blue: 0.29, alpha: 1)), location: 0.55),
            .init(color: adaptive(light: UIColor(red: 0.95, green: 0.97, blue: 1, alpha: 1),
                                  dark: UIColor(red: 0.03, green: 0.07, blue: 0.21, alpha: 1)), location: 1),
        ],
        startPoint: .top, endPoint: .bottom
    )

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}
