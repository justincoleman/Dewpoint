import CoreLocation
import MapKit
import Observation
import ProbeKit
import SwiftUI
import WeatherKit

/// Outdoor air for a town the person picked. Nothing is fetched until they pick one.
@MainActor @Observable
final class OutdoorWeather {
  struct Place: Codable, Equatable {
    let name: String
    let latitude: Double
    let longitude: Double

    /// Rounded to a tenth of a degree, about 10 km, so it never points at a home.
    init(name: String, _ coordinate: CLLocationCoordinate2D) {
      self.name = name
      latitude = (coordinate.latitude * 10).rounded() / 10
      longitude = (coordinate.longitude * 10).rounded() / 10
    }
  }

  private(set) var place: Place?
  private(set) var air: OutdoorAir?
  private(set) var forecast = [OutdoorAir]()
  private(set) var failed = false
  private(set) var attribution: WeatherAttribution?
  @ObservationIgnored private var updated = Date.distantPast
  @ObservationIgnored private var loading = false

  init() {
    place = UserDefaults.standard.data(forKey: "place")
      .flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
  }

  func choose(_ place: Place?) {
    self.place = place
    air = nil
    forecast = []
    failed = false
    updated = .distantPast
    UserDefaults.standard.set(place.flatMap { try? JSONEncoder().encode($0) }, forKey: "place")
  }

  /// Fetches at most twice an hour.
  func refresh() async {
    guard let place, !loading, Date().timeIntervalSince(updated) > 1800 else { return }
    loading = true
    dropOldWeather()
    defer { loading = false }
    do {
      let service = WeatherService.shared
      let (current, hourly) = try await service.weather(
        for: CLLocation(latitude: place.latitude, longitude: place.longitude),
        including: .current, .hourly)
      if attribution == nil { attribution = try await service.attribution }
      // Another town may have been picked meanwhile.
      guard place == self.place else { return }
      func celsius(_ value: Measurement<UnitTemperature>) -> Double {
        value.converted(to: .celsius).value
      }
      air = OutdoorAir(
        time: current.date, celsius: celsius(current.temperature),
        dewPoint: celsius(current.dewPoint))
      forecast = hourly.forecast
        .filter { $0.date > .now && $0.date < .now.addingTimeInterval(86400) }
        .map {
          OutdoorAir(
            time: $0.date, celsius: celsius($0.temperature), dewPoint: celsius($0.dewPoint))
        }
      updated = .now
      failed = false
    } catch {
      guard place == self.place else { return }
      failed = true
      dropOldWeather()
    }
  }

  /// Old weather would give wrong advice.
  private func dropOldWeather() {
    if let time = air?.time, Date().timeIntervalSince(time) > 7200 { air = nil }
  }
}

/// Apple requires its mark and legal link wherever its weather is shown.
struct WeatherCredit: View {
  let attribution: WeatherAttribution
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    HStack {
      AsyncImage(
        url: scheme == .dark ? attribution.combinedMarkDarkURL : attribution.combinedMarkLightURL
      ) { image in
        image.resizable().scaledToFit()
      } placeholder: {
        Text(attribution.serviceName).font(.caption2)
      }
      .frame(height: 12)
      .accessibilityLabel(attribution.serviceName)
      Spacer()
      Link("Data sources", destination: attribution.legalPageURL).font(.caption2)
    }
  }
}

struct OutdoorPage: View {
  let weather: OutdoorWeather
  @State private var query = ""
  @State private var results = [OutdoorWeather.Place]()
  @State private var message: String?

  var body: some View {
    Form {
      if let place = weather.place {
        Section {
          LabeledContent("Town", value: place.name)
          Button("Turn off outdoor weather", role: .destructive) { weather.choose(nil) }
        }
      }
      Section {
        TextField("Search for your town", text: $query)
          .submitLabel(.search)
          .autocorrectionDisabled()
          .onSubmit { Task { await search() } }
        ForEach(results, id: \.name) { place in
          Button(place.name) {
            weather.choose(place)
            results = []
            query = ""
            Task { await weather.refresh() }
          }
        }
        if let message { Text(message).foregroundStyle(.secondary) }
      } footer: {
        Text(
          "Insights compares the air outside with this room. Your search goes to Apple Maps. Weather requests to Apple use the town’s position, rounded to about 10 km. Dewpoint never asks for your location."
        )
      }
    }
    .navigationTitle("Outdoor weather")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func search() async {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    message = nil
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = text
    request.resultTypes = .address
    do {
      let items = try await MKLocalSearch(request: request).start().mapItems
      var seen = Set<String>()
      results = items.compactMap { item in
        guard let name = item.addressRepresentations?.cityWithContext ?? item.name,
          seen.insert(name).inserted
        else { return nil }
        return OutdoorWeather.Place(name: name, item.location.coordinate)
      }
      if results.isEmpty { message = "No towns found." }
    } catch {
      results = []
      message = "Couldn’t search. Check the spelling and your connection."
    }
  }
}
