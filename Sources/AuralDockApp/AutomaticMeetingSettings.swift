#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct AutomaticMeetingSettings: View {
    @Bindable var viewModel: AuralDockViewModel
    private var status: MeetingDetectionStatus { viewModel.snapshot.meetingDetection }
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 9) {
                Toggle("Automatic Meeting Detection", isOn: Binding(
                    get: { viewModel.preferences.automaticMeetingDetection == true },
                    set: { enabled in viewModel.updatePreferences { $0.automaticMeetingDetection = enabled } }
                )).font(.system(size: 13, weight: .semibold))
                Text("Uses active input and output streams from recognized meeting apps. No microphone recording, calendar access, browser inspection or meeting-content analysis.")
                    .font(.caption).foregroundStyle(.secondary)
                if viewModel.preferences.automaticMeetingDetection == true {
                    Label(phaseText, systemImage: status.appliesMix ? "person.2.wave.2.fill" : "person.2")
                        .font(.caption.weight(.semibold))
                    ForEach(status.bundleIDs.sorted(), id: \.self) { bundle in
                        Text(AudioAppCatalog.displayName(for: bundle)).font(.caption)
                    }
                    if status.phase == .manualOn || status.phase == .manualOff {
                        Button("Resume automatic detection") { viewModel.resumeAutomaticMeetingDetection() }
                            .buttonStyle(.bordered)
                    }
                    Text("Starts after two seconds of observed input and output activity; ends after eight seconds without observed input. Quiet calls, muted calls, device tests and preview screens may be misclassified.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("Automatic mode only applies your existing Meeting Mix volume caps to already managed apps. It does not arm apps, switch devices, change microphone settings or save new volumes.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("Add custom meeting bundle IDs in the existing app settings. Browsers are not included by default; browser-wide activity cannot identify a specific meeting tab.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var phaseText: String {
        switch status.phase {
        case .off: "Off or mixer unavailable"
        case .waiting: "Waiting for meeting activity"
        case .candidate: "Checking possible meeting"
        case .active: "Meeting inferred · mix active"
        case .ending: "Waiting for meeting end"
        case .unavailable: status.appliesMix ? "Activity unavailable · holding mix briefly" : "Activity unavailable"
        case .suspended: "Detection suspended by guard pause"
        case .manualOn: "Manual Meeting Mix on"
        case .manualOff: "Manual override off"
        }
    }
}
#endif
