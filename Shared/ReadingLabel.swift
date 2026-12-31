import ProbeKit
import SwiftUI

struct ReadingLabel: View {
  let sample: Sample
  var body: some View {
    Label("\(sample.humidity)%", systemImage: "humidity.fill")
      .monospacedDigit()
  }
}
