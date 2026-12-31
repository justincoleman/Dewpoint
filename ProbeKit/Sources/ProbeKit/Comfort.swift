/// What a relative humidity means for a room. The EPA advises staying below 60%
/// to prevent mould, and ideally between 30% and 50%.
public enum Comfort: String, CaseIterable, Sendable {
  case dry = "Dry"
  case comfortable = "Comfortable"
  case damp = "Damp"

  /// The share of the 0 to 100% scale each zone covers.
  public var humidity: Range<Double> {
    switch self {
    case .dry: 0..<30
    case .comfortable: 30..<60
    case .damp: 60..<100
    }
  }

  public init(humidity: Int) {
    self = humidity < 30 ? .dry : (humidity < 60 ? .comfortable : .damp)
  }
}
