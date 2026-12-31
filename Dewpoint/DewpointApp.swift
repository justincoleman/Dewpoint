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
      .background(Color(.systemGroupedBackground))
      .navigationTitle(monitor.room?.title ?? "Dewpoint")
      .toolbar {
        if monitor.rooms.count > 1 {
          ToolbarItem(placement: .topBarTrailing) { roomPicker }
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

  /// One scrolling column of full-width cards.
  private func stack(_ room: Room) -> some View {
    let tiles =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    return column {
      notice
      periodPicker
      card(room, .humidity)
      card(room, .temperature)
      tiles {
        DewPointTile(room: room, fahrenheit: monitor.fahrenheit)
        SensorTile(room: room)
      }
    }
  }

  /// Two matching halves that part at the hinge when the phone is partly folded.
  private func columns(_ room: Room) -> some View {
    VStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 12) {
        notice
        periodPicker
      }
      // Stays within the leading half, clear of the hinge.
      .frame(maxWidth: minimumColumn)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal)
      SplitColumns {
        column(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 6)) {
          card(room, .humidity)
          DewPointTile(room: room, fahrenheit: monitor.fahrenheit)
        }
      } trailing: {
        column(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 16)) {
          card(room, .temperature)
          SensorTile(room: room)
        }
      }
    }
  }

  /// Fills the height it is given, and scrolls when larger text needs more.
  private func column(
    _ insets: EdgeInsets = EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16),
    @ViewBuilder _ content: @escaping () -> some View
  ) -> some View {
    GeometryReader { proxy in
      ScrollView {
        VStack(spacing: 12) { content() }
          .padding(insets)
          .padding(.bottom)
          .frame(minHeight: proxy.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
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
    if monitor.sync.busy || !monitor.sync.preview.isEmpty {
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
