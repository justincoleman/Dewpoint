import ProbeKit
import SwiftUI

@main
struct DewpointApp: App {
  @State private var monitor = Monitor()
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      Dashboard(monitor: monitor)
        .onChange(of: phase, initial: true) { _, phase in
          if phase != .inactive { monitor.setActive(phase == .active) }
        }
        // Auto-Lock can be shorter than a download, and locking cancels it.
        .onChange(of: monitor.sync.busy) { _, busy in
          UIApplication.shared.isIdleTimerDisabled = busy
        }
    }
  }
}

struct Dashboard: View {
  let monitor: Monitor
  @AppStorage("hours") private var period = Period.day
  @State private var showingSettings = false
  @ScaledMetric(relativeTo: .body) private var minimumColumn: CGFloat = 320
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NavigationStack {
      GeometryReader { proxy in
        if let room = monitor.room {
          if DashboardLayout.twoColumns(
            availableWidth: Double(proxy.size.width),
            availableHeight: Double(proxy.size.height),
            minimumColumn: Double(minimumColumn),
            accessibility: typeSize.isAccessibilitySize)
          {
            columns(room)
          } else {
            stack(room)
          }
        } else {
          ContentUnavailableView(
            "Looking for a sensor", systemImage: "humidity",
            description: Text(
              monitor.problem ?? "Keep your TempPro nearby and close its official app.")
          )
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .background { background.ignoresSafeArea() }
      .navigationTitle(monitor.room?.title ?? "Dewpoint")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if monitor.rooms.count > 1 {
          ToolbarItem(placement: .topBarTrailing) { roomPicker }
        }
        if monitor.room != nil {
          ToolbarItem(placement: .topBarTrailing) {
            NavigationLink {
              InsightsView(monitor: monitor)
            } label: {
              Label("Insights", systemImage: "chart.bar.xaxis")
            }
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Settings", systemImage: "gearshape") { showingSettings = true }
        }
      }
      .sheet(isPresented: $showingSettings) { SettingsView(monitor: monitor) }
    }
  }

  private var roomPicker: some View {
    Menu("Rooms", systemImage: "door.left.hand.closed") {
      Picker(
        "Room", selection: Binding(get: { monitor.room?.id }, set: { monitor.select($0) })
      ) {
        ForEach(monitor.rooms) { room in
          Text(room.title + " · " + String(room.id.uuidString.prefix(4))).tag(Optional(room.id))
        }
      }
    }
  }

  private var background: some View {
    let comfort = monitor.room.map { Comfort(humidity: $0.latest.humidity) } ?? .comfortable
    return Theme.background(comfort).id(comfort).transition(.opacity)
      .animation(.easeInOut(duration: 1), value: comfort)
  }

  /// One scrolling column: the room now, then its history.
  private func stack(_ room: Room) -> some View {
    ScrollColumn {
      now(room, dial: 320)
      history(room)
    }
  }

  /// The room now beside its history, parting at the hinge when partly folded.
  private func columns(_ room: Room) -> some View {
    SplitColumns {
      ScrollColumn(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 6)) {
        Spacer(minLength: 0)
        now(room, dial: 380)
        Spacer(minLength: 0)
      }
    } trailing: {
      ScrollColumn(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 16)) { history(room) }
    }
  }

  @ViewBuilder private func now(_ room: Room, dial: CGFloat) -> some View {
    let change = room.change()
    let scale = monitor.fahrenheit ? 1.8 : 1
    notice
    // Checked every few seconds, so a lost signal shows even though nothing arrives.
    TimelineView(.periodic(from: .now, by: 5)) { clock in
      let isLive = clock.date.timeIntervalSince(room.latest.time) <= 90
      VStack(spacing: 2) {
        HumidityDial(sample: room.latest, isLive: isLive, change: change?.humidity)
          .frame(maxWidth: dial)
        SignalRow(
          sample: room.latest, isLive: isLive,
          isFilling: monitor.sync.automatic && monitor.sync.target == room.id)
      }
    }
    .padding(.vertical, 4)
    let tiles =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    tiles {
      Tile(
        title: "Temperature", symbol: "thermometer.medium", color: Theme.temperature,
        value: room.latest.temperature(monitor.fahrenheit),
        change: change.map { $0.celsius * scale })
      Tile(
        title: "Dew point", symbol: "drop.fill", color: Theme.humidity,
        value: room.latest.dewPoint.map { Sample.format($0, monitor.fahrenheit) } ?? "—",
        change: change?.dewPoint.map { $0 * scale })
    }
  }

  @ViewBuilder private func history(_ room: Room) -> some View {
    periodPicker
    card(room, .humidity)
    card(room, .temperature)
  }

  private func card(_ room: Room, _ metric: Metric) -> some View {
    MetricCard(
      room: room, archive: monitor.archive.rooms[room.id] ?? [], metric: metric,
      fahrenheit: monitor.fahrenheit, period: period)
  }

  private var periodPicker: some View {
    Picker("Period", selection: $period) {
      ForEach(Period.allCases, id: \.self) {
        Text($0.label).accessibilityLabel($0.spokenLabel).tag($0)
      }
    }
    .pickerStyle(.segmented)
  }

  /// Problems and download progress, which otherwise live in Settings.
  @ViewBuilder private var notice: some View {
    if let problem = monitor.problem {
      Label(problem, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(.orange)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
    if let battery = monitor.room?.weakBattery {
      BatteryNotice(battery: battery)
    }
    if let room = monitor.room {
      let events = monitor.events(for: room)
      if !events.isEmpty {
        EventsNotice(
          events: events, limits: room.limits ?? AlertLimits(), fahrenheit: monitor.fahrenheit
        ) { monitor.update(room.id) { $0.reviewedThrough = .now } }
      }
    }
    if monitor.sync.busy && !monitor.sync.automatic || !monitor.sync.preview.isEmpty {
      Button {
        showingSettings = true
      } label: {
        Label(monitor.sync.message, systemImage: "arrow.down.circle")
          .frame(maxWidth: .infinity, alignment: .leading)
          .cardStyle()
      }
    }
  }
}

/// Fills the height it is given, and scrolls when larger text needs more.
struct ScrollColumn<Content: View>: View {
  let insets: EdgeInsets
  let content: Content

  init(
    _ insets: EdgeInsets = EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16),
    @ViewBuilder content: () -> Content
  ) {
    self.insets = insets
    self.content = content()
  }

  var body: some View {
    GeometryReader { proxy in
      ScrollView {
        VStack(spacing: 12) { content }
          .padding(insets)
          .padding(.bottom)
          .frame(minHeight: proxy.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
  }
}

/// Side-by-side halves. On iPhone Duo the system moves the split to the hinge.
struct SplitColumns<Leading: View, Trailing: View>: View {
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing

  var body: some View {
    if #available(iOS 27.1, *) {
      ArrangementView {
        leading
      } secondary: {
        trailing
      }
      .arrangementViewStyle(.split)
    } else {
      HStack(spacing: 0) {
        leading
        trailing
      }
    }
  }
}
