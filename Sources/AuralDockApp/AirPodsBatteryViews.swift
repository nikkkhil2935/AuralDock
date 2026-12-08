#if os(macOS)
import SwiftUI
import AuralDockPresentation

@MainActor
struct AirPodsBatteryRow: View {
    let device: AirPodsBatteryDevice
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(device.name, systemImage: "headphones").font(.caption.weight(.semibold)).lineLimit(1)
            HStack(spacing: 8) {
                if device.main != nil && device.left == nil && device.right == nil && device.chargingCase == nil {
                    component("Headphones", device.main, device.mainCharging)
                } else {
                    component("Left", device.left, device.leftCharging)
                    component("Right", device.right, device.rightCharging)
                    component("Case", device.chargingCase, device.caseCharging)
                }
            }
        }.accessibilityElement(children: .contain)
    }
    private func component(_ title: String, _ percent: Int?, _ charging: Bool?) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                if charging == true { Image(systemName: "bolt.fill").font(.caption2) }
                Text(percent.map { "\($0)%" } ?? "—").font(.caption.monospacedDigit().weight(.semibold))
            }.foregroundStyle(percent.map { $0 <= 20 } == true ? Color.orange : Color.primary)
            if let percent {
                ProgressView(value: Double(percent) / 100).tint(percent <= 20 ? .orange : .accentColor)
            } else {
                Text("Not reported").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
            .accessibilityLabel("\(title), \(percent.map { "\($0) percent" } ?? "not reported")\(charging == true ? ", charging" : "")")
    }
}

@MainActor
struct AirPodsBatteryCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 9) {
                Toggle("AirPods battery indicator", isOn: Binding(
                    get: { viewModel.preferences.airPodsBatteryEnabled == true },
                    set: { enabled in viewModel.updatePreferences { $0.airPodsBatteryEnabled = enabled } }
                )).font(.system(size: 13, weight: .semibold))
                if viewModel.preferences.airPodsBatteryEnabled == true {
                    Toggle("Low battery warnings (20%)", isOn: Binding(
                        get: { viewModel.preferences.airPodsLowBatteryWarnings == true },
                        set: { enabled in viewModel.updatePreferences { $0.airPodsLowBatteryWarnings = enabled } }
                    )).font(.caption)
                    if let report = viewModel.airPodsBatteryReport, report.available {
                        if report.devices.isEmpty {
                            Text("No unambiguous connected AirPods readings found.").font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(report.devices) { device in AirPodsBatteryRow(device: device) }
                        Text("Last queried \(report.sampledAt, style: .relative) ago")
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text(viewModel.airPodsBatteryRefreshing ? "Reading macOS Bluetooth report…" : "Battery report unavailable.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Refresh battery") { viewModel.onAirPodsBatteryRefresh?() }
                        .buttonStyle(.bordered).disabled(viewModel.airPodsBatteryRefreshing)
                    Text("Uses connected-device battery values reported by macOS. Case readings and charging status may be missing or cached by the system. Open the case near your Mac if needed.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text("Opt-in, local polling only. No Bluetooth scan, pairing, audio capture or saved device identifiers.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
