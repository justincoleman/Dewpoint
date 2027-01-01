import Foundation

/// Outdoor air at one time.
public struct OutdoorAir: Equatable, Sendable {
  public let time: Date
  public let celsius: Double
  public let dewPoint: Double
  public init(time: Date, celsius: Double, dewPoint: Double) {
    self.time = time
    self.celsius = celsius
    self.dewPoint = dewPoint
  }
}

/// Whether letting outdoor air in would dry a room. Dew points compare the water
/// in the air directly, which relative humidity can't do across temperatures.
public enum Airing: Equatable, Sendable {
  case drier, same, damper
  /// Outdoor air would leave water on anything as cool as the room itself.
  case condensation

  public init?(room: Sample, outdoor: OutdoorAir) {
    guard let inside = room.dewPoint else { return nil }
    if outdoor.dewPoint >= room.celsius {
      self = .condensation
    } else if outdoor.dewPoint <= inside - 2 {
      self = .drier
    } else if outdoor.dewPoint >= inside + 2 {
      self = .damper
    } else {
      self = .same
    }
  }

  /// The driest coming hour, if airing then would help and clearly beats now.
  public static func bestTime(room: Sample, now: OutdoorAir, forecast: [OutdoorAir]) -> OutdoorAir?
  {
    guard
      let best = forecast.filter({ $0.time > now.time }).min(by: { $0.dewPoint < $1.dewPoint }),
      best.dewPoint <= now.dewPoint - 2, Airing(room: room, outdoor: best) == .drier
    else { return nil }
    return best
  }
}
