import Foundation
import AuralDockCore

public enum DiagnosticFixKind: Equatable, Sendable {
    case switchInput(uid: String, label: String)
    case resumeGuard
    case exitBypass
    case retryBypassCleanup
    case openPrivacySettings
    case openDevicesTab
}

public struct DiagnosticBanner: Identifiable, Equatable, Sendable {
    public let id: String
    public let code: Incident.Code
    public let title: String
    public let detail: String
    public let isInferred: Bool
    public let fixAction: DiagnosticFixKind?
    public let fixButtonTitle: String?

    public init(
        id: String,
        code: Incident.Code,
        title: String,
        detail: String,
        isInferred: Bool,
        fixAction: DiagnosticFixKind? = nil,
        fixButtonTitle: String? = nil
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.detail = detail
        self.isInferred = isInferred
        self.fixAction = fixAction
        self.fixButtonTitle = fixButtonTitle
    }
}

public struct CallReadySummary: Equatable, Sendable {
    public let state: CheckState
    public let headline: String
    public let explanation: String
    public let isVerified: Bool
    public let isInferred: Bool
    public let symbolName: String
    public let banners: [DiagnosticBanner]
    public let checkedSignals: [String]
    public let bypassDisclosure: String?

    public init(
        state: CheckState,
        headline: String,
        explanation: String,
        isVerified: Bool,
        isInferred: Bool,
        symbolName: String,
        banners: [DiagnosticBanner],
        checkedSignals: [String],
        bypassDisclosure: String?
    ) {
        self.state = state
        self.headline = headline
        self.explanation = explanation
        self.isVerified = isVerified
        self.isInferred = isInferred
        self.symbolName = symbolName
        self.banners = banners
        self.checkedSignals = checkedSignals
        self.bypassDisclosure = bypassDisclosure
    }
}

public enum CallReadinessEvaluator {
    public static func evaluate(
        snapshot: BackendSnapshot,
        preflight: Preflight
    ) -> CallReadySummary {
        var signals: [String] = []
        if let inventory = snapshot.inventory {
            if let inEp = inventory.endpoint(inventory.routes.input, for: .input) {
                signals.append("Input observed: \(inEp.name) (\(inEp.transport.displayName))")
            }
            if let outEp = inventory.endpoint(inventory.routes.output, for: .output) {
                signals.append("Output observed: \(outEp.name) (\(outEp.transport.displayName))")
            }
        }
        switch preflight.microphonePermission {
        case .authorized:
            signals.append("Microphone test permission granted")
        case .undetermined:
            signals.append("Microphone permission not yet requested")
        case .denied:
            signals.append("Microphone permission denied")
        case .unavailable:
            signals.append("Microphone permission status unavailable")
        }

        let banners = buildBanners(snapshot: snapshot, preflight: preflight)
        let bypassNote: String? = snapshot.mode == .bypassed
            ? "Emergency bypass released managed taps and returned audio to macOS. Unmanaged audio may play on the system-selected output."
            : nil

        switch snapshot.mode {
        case .bypassed:
            return CallReadySummary(
                state: .paused,
                headline: "Bypass Active",
                explanation: "All taps are released and macOS controls audio directly.",
                isVerified: false,
                isInferred: false,
                symbolName: "bolt.slash.circle.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: bypassNote
            )
        case let .paused(until):
            let timeText = until.formatted(date: .omitted, time: .shortened)
            return CallReadySummary(
                state: .paused,
                headline: "Guard Paused",
                explanation: "Route automation is paused until \(timeText).",
                isVerified: false,
                isInferred: false,
                symbolName: "pause.circle.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: nil
            )
        case .manualHold:
            return CallReadySummary(
                state: .attention,
                headline: "Manual Override",
                explanation: "Route automation is on hold after a manual change or retry limit.",
                isVerified: false,
                isInferred: false,
                symbolName: "hand.raised.circle.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: nil
            )
        case .active:
            break
        }

        switch snapshot.status {
        case .verified:
            let guardText = snapshot.profile.guardInput
                ? "Preferred microphone guard is active."
                : "Default input and output endpoints are available."
            return CallReadySummary(
                state: .verified,
                headline: "Verified Ready",
                explanation: guardText,
                isVerified: true,
                isInferred: false,
                symbolName: "checkmark.shield.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: nil
            )
        case .inferred:
            return CallReadySummary(
                state: .inferred,
                headline: "Bluetooth Call-Mode Risk",
                explanation: "Endpoints are available, but both use Bluetooth transport. Switching input to a separate mic helps keep output quality high.",
                isVerified: false,
                isInferred: true,
                symbolName: "exclamationmark.triangle.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: nil
            )
        case .attention:
            let lead = banners.first?.title ?? "Route needs attention"
            return CallReadySummary(
                state: .attention,
                headline: "Attention Needed",
                explanation: lead + ". Review the active issue below.",
                isVerified: false,
                isInferred: false,
                symbolName: "exclamationmark.shield.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: nil
            )
        case .paused:
            return CallReadySummary(
                state: .paused,
                headline: "Paused",
                explanation: "Automatic route protection is paused.",
                isVerified: false,
                isInferred: false,
                symbolName: "pause.circle.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: nil
            )
        case .unknown:
            return CallReadySummary(
                state: .unknown,
                headline: "State Unknown",
                explanation: "macOS audio inventory could not be read right now.",
                isVerified: false,
                isInferred: false,
                symbolName: "questionmark.circle.fill",
                banners: banners,
                checkedSignals: signals,
                bypassDisclosure: nil
            )
        }
    }

    private static func buildBanners(snapshot: BackendSnapshot, preflight: Preflight) -> [DiagnosticBanner] {
        var result: [DiagnosticBanner] = []
        var seenCodes: Set<Incident.Code> = []

        for code in snapshot.issues {
            guard seenCodes.insert(code).inserted else { continue }
            switch code {
            case .bluetoothQualityRisk:
                let action: DiagnosticFixKind?
                let buttonTitle: String?
                if let suggested = preflight.suggestedInput {
                    action = .switchInput(uid: suggested.id, label: suggested.name)
                    buttonTitle = "Use \(suggested.name)"
                } else {
                    action = .openDevicesTab
                    buttonTitle = "Review inputs"
                }
                result.append(DiagnosticBanner(
                    id: code.rawValue,
                    code: code,
                    title: DiagnosticsCopy.title(for: code),
                    detail: "Inferred from Bluetooth transport on both input and output. Using a non-Bluetooth mic avoids low-bandwidth headset call mode.",
                    isInferred: true,
                    fixAction: action,
                    fixButtonTitle: buttonTitle
                ))
            case .routeConflict:
                result.append(DiagnosticBanner(
                    id: code.rawValue,
                    code: code,
                    title: DiagnosticsCopy.title(for: code),
                    detail: DiagnosticsCopy.explanation(for: code),
                    isInferred: false,
                    fixAction: snapshot.mode == .bypassed ? .exitBypass : .resumeGuard,
                    fixButtonTitle: "Resume guard"
                ))
            case .tapError:
                result.append(DiagnosticBanner(
                    id: code.rawValue,
                    code: code,
                    title: DiagnosticsCopy.title(for: code),
                    detail: DiagnosticsCopy.explanation(for: code),
                    isInferred: false,
                    fixAction: .retryBypassCleanup,
                    fixButtonTitle: "Reset taps"
                ))
            case .permissionDenied:
                result.append(DiagnosticBanner(
                    id: code.rawValue,
                    code: code,
                    title: DiagnosticsCopy.title(for: code),
                    detail: DiagnosticsCopy.explanation(for: code),
                    isInferred: false,
                    fixAction: .openPrivacySettings,
                    fixButtonTitle: "Open Privacy"
                ))
            case .inputMissing, .outputMissing, .inputChanged:
                result.append(DiagnosticBanner(
                    id: code.rawValue,
                    code: code,
                    title: DiagnosticsCopy.title(for: code),
                    detail: DiagnosticsCopy.explanation(for: code),
                    isInferred: false,
                    fixAction: .openDevicesTab,
                    fixButtonTitle: "Check devices"
                ))
            }
        }

        if preflight.microphonePermission == .denied && !seenCodes.contains(.permissionDenied) {
            result.append(DiagnosticBanner(
                id: "MIC_PERMISSION_DENIED",
                code: .permissionDenied,
                title: "Microphone test permission denied",
                detail: "Grant Microphone access in System Settings to run explicit level checks.",
                isInferred: false,
                fixAction: .openPrivacySettings,
                fixButtonTitle: "Open Privacy"
            ))
        }

        return result
    }
}
