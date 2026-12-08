#if os(macOS)
import SwiftUI
import AppKit
import AuralDockCore
import AuralDockPresentation

@MainActor
struct AudioConflictCard: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var report: AudioConflictReport?
    @State private var autoScan = false
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 9) {
                Label("Audio Utility Conflicts", systemImage: "exclamationmark.triangle").font(.headline)
                Text("Read-only checks for exclusive device ownership, recognized running audio utilities and virtual routing risks. A running utility is not proof of a conflict.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Scan for conflicts") { scan() }.buttonStyle(.borderedProminent)
                    Toggle("Rescan while this card is displayed", isOn: $autoScan).font(.caption)
                }
                if let report {
                    Text("Last scan: \(report.sampledAt, style: .time) · \(report.checkedCount)/\(report.targetCount) route checks")
                        .font(.caption2).foregroundStyle(.secondary)
                    if !report.inventoryAvailable || !report.processInventoryAvailable ||
                        report.unknownOwnershipCount > 0 || report.checkedCount < report.targetCount {
                        Text("Coverage incomplete. \(report.unknownOwnershipCount) route ownership readings unavailable; some devices or processes may be missing.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    if !report.virtualDeviceNames.isEmpty {
                        Text("Virtual devices observed (up to 32): " + report.virtualDeviceNames.joined(separator: ", "))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if report.findings.isEmpty {
                        Text("No findings in this scan. This does not establish that all utilities are compatible.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(report.findings) { finding in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(finding.title).font(.caption.weight(.semibold))
                                Spacer()
                                Text(finding.evidence == .observed ? "Observed" : "Possible")
                                    .font(.caption2).foregroundStyle(finding.kind == .exclusiveAccess || finding.kind == .unavailableRoute ? Color.orange : Color.secondary)
                            }
                            Text(finding.detail).font(.caption2)
                            Text(finding.recommendation).font(.caption2).foregroundStyle(.secondary)
                        }.padding(8).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                Text("AuralDock never terminates apps, seizes exclusive access, changes routes or disables drivers in this scan. No scan history or process names are saved or exported.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .task(id: autoScan) {
            guard autoScan else { return }
            while !Task.isCancelled {
                scan()
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
    }
    private func scan() {
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.map {
            ConflictProcess(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier, name: $0.localizedName)
        }
        report = viewModel.backend.scanAudioConflicts(runningApps: apps,
            selfPID: ProcessInfo.processInfo.processIdentifier)
    }
}
#endif
