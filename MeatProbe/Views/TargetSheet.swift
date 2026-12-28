import ProbeKit
import SwiftUI

struct TargetSheet: View {
    @Environment(CookModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var degrees: Int

    private struct Preset: Identifiable {
        let name: String
        let fahrenheit: Int
        var id: String { name }
    }

    /// Minimum temperatures from foodsafety.gov.
    private static let presets = [
        Preset(name: "Steaks, chops, roasts", fahrenheit: 145),
        Preset(name: "Fish", fahrenheit: 145),
        Preset(name: "Ground meat", fahrenheit: 160),
        Preset(name: "Poultry", fahrenheit: 165),
    ]

    init(degrees: Int) {
        self.degrees = degrees
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Target", selection: $degrees) {
                        ForEach(range, id: \.self) { value in
                            Text("\(value)\(model.unit.symbol)").tag(value)
                        }
                    }
                    .pickerStyle(.wheel)
                    .labelsHidden()
                }
                Section {
                    ForEach(Self.presets) { preset in
                        let value = degrees(of: preset.fahrenheit)
                        Button {
                            degrees = value
                        } label: {
                            LabeledContent(preset.name, value: "\(value)\(model.unit.symbol)")
                        }
                        .tint(.primary)
                    }
                } header: {
                    Text("USDA minimums")
                } footer: {
                    Text("Let steaks, chops and roasts rest for 3 minutes.")
                }
            }
            .navigationTitle("Target")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        model.setTarget(degrees: degrees)
                        dismiss()
                    }
                }
            }
        }
    }

    /// The probe reads meat up to 100 °C.
    private var range: ClosedRange<Int> {
        model.unit.degrees(fromCelsius: 30)...model.unit.degrees(fromCelsius: 100)
    }

    private func degrees(of fahrenheit: Int) -> Int {
        model.unit.degrees(fromCelsius: TemperatureUnit.fahrenheit.celsius(fromDegrees: fahrenheit))
    }
}
