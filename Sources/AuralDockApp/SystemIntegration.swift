#if os(macOS)
import AppKit
import AVFoundation
import Carbon
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import AuralDockCore
import AuralDockPresentation

@MainActor
enum SystemSettingsOpener {
    static func openMicrophonePrivacy() {
        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }

    static func openCameraPrivacy() {
        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
    }

    static func openAudioCapturePrivacy() {
        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")
    }

    static func openSoundSettings() {
        openURL("x-apple.systempreferences:com.apple.Sound-Settings.extension")
    }

    private static func openURL(_ raw: String) {
        guard let url = URL(string: raw) else { return }
        NSWorkspace.shared.open(url)
    }
}

@MainActor
enum LaunchAtLoginManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        }
    }
}

@MainActor
enum AppIconResolver {
    private static var cache: [String: NSImage] = [:]

    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = cache[bundleID] { return cached }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        icon.size = NSSize(width: 20, height: 20)
        cache[bundleID] = icon
        return icon
    }
}

@MainActor
enum IncidentExporter {
    static func copyToPasteboard(data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func saveWithPanel(data: Data) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "auraldock-incidents.json"
        panel.title = "Export Sanitized Incident Log"
        panel.message = "Device names, UIDs, process IDs, and audio samples are excluded."
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
        }
    }
}

struct CameraPreviewView: NSViewRepresentable {
    func makeNSView(context: Context) -> CameraPreviewNSView {
        let view = CameraPreviewNSView()
        view.startSession()
        return view
    }

    func updateNSView(_ nsView: CameraPreviewNSView, context: Context) {}

    static func dismantleNSView(_ nsView: CameraPreviewNSView, coordinator: ()) {
        nsView.stopSession()
    }
}

private final class UncheckedSessionBox: @unchecked Sendable {
    let session: AVCaptureSession
    init(_ session: AVCaptureSession) { self.session = session }
}

final class CameraPreviewNSView: NSView {
    private static let sessionQueue = DispatchQueue(label: "com.auraldock.camera-preview")
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var permissionTask: Task<Void, Never>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }

    func startSession() {
        guard session == nil, permissionTask == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                permissionTask = Task { [weak self] in
                    let granted = await AVCaptureDevice.requestAccess(for: .video)
                    guard !Task.isCancelled, let self else { return }
                    self.permissionTask = nil
                    if granted { self.configureCaptureSession() }
                }
            }
            return
        }
        configureCaptureSession()
    }

    private func configureCaptureSession() {
        guard session == nil,
              let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            return
        }
        let captureSession = AVCaptureSession()
        captureSession.sessionPreset = .low
        guard captureSession.canAddInput(input) else { return }
        captureSession.addInput(input)
        let preview = AVCaptureVideoPreviewLayer(session: captureSession)
        preview.videoGravity = .resizeAspectFill
        preview.frame = bounds
        layer?.addSublayer(preview)
        self.previewLayer = preview
        self.session = captureSession
        let box = UncheckedSessionBox(captureSession)
        Self.sessionQueue.async {
            box.session.startRunning()
        }
    }

    func stopSession() {
        permissionTask?.cancel()
        permissionTask = nil
        let running = session
        session = nil
        previewLayer?.removeFromSuperlayer()
        previewLayer = nil
        if let running {
            let box = UncheckedSessionBox(running)
            Self.sessionQueue.async {
                box.session.stopRunning()
            }
        }
    }
}

@MainActor
final class GlobalShortcutManager {
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?
    private var actionByID: [UInt32: ShortcutAction] = [:]
    private var onTrigger: ((ShortcutAction) -> Void)?

    private static weak var sharedInstance: GlobalShortcutManager?

    init() {
        Self.sharedInstance = self
    }

    func register(bindings: [ShortcutAction: ShortcutBinding], onTrigger: @escaping (ShortcutAction) -> Void) {
        self.onTrigger = onTrigger
        unregisterAll()
        installHandlerIfNeeded()

        var nextID: UInt32 = 1
        for action in ShortcutAction.allCases {
            guard let binding = bindings[action], binding.isValid,
                  let keyCode = Self.virtualKeyCode(for: binding.key) else { continue }
            let modifiers = Self.carbonModifiers(for: binding)
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: OSType(0x4155_444B), id: nextID) // 'AUDK'
            let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
            if status == noErr, let hotKeyRef {
                hotKeyRefs[nextID] = hotKeyRef
                actionByID[nextID] = action
                nextID += 1
            }
        }
    }

    func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        actionByID.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr else { return OSStatus(eventNotHandledErr) }
            let id = hotKeyID.id
            Task { @MainActor in
                GlobalShortcutManager.sharedInstance?.handleHotKeyID(id)
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventSpec, nil, &eventHandler)
    }

    private func handleHotKeyID(_ id: UInt32) {
        guard let action = actionByID[id] else { return }
        onTrigger?(action)
    }

    private static func carbonModifiers(for binding: ShortcutBinding) -> UInt32 {
        var flags: UInt32 = 0
        if binding.command { flags |= UInt32(cmdKey) }
        if binding.option { flags |= UInt32(optionKey) }
        if binding.shift { flags |= UInt32(shiftKey) }
        if binding.control { flags |= UInt32(controlKey) }
        return flags
    }

    private static func virtualKeyCode(for key: String) -> UInt32? {
        switch key.uppercased() {
        case "A": return UInt32(kVK_ANSI_A)
        case "B": return UInt32(kVK_ANSI_B)
        case "C": return UInt32(kVK_ANSI_C)
        case "D": return UInt32(kVK_ANSI_D)
        case "E": return UInt32(kVK_ANSI_E)
        case "F": return UInt32(kVK_ANSI_F)
        case "G": return UInt32(kVK_ANSI_G)
        case "H": return UInt32(kVK_ANSI_H)
        case "I": return UInt32(kVK_ANSI_I)
        case "J": return UInt32(kVK_ANSI_J)
        case "K": return UInt32(kVK_ANSI_K)
        case "L": return UInt32(kVK_ANSI_L)
        case "M": return UInt32(kVK_ANSI_M)
        case "N": return UInt32(kVK_ANSI_N)
        case "O": return UInt32(kVK_ANSI_O)
        case "P": return UInt32(kVK_ANSI_P)
        case "Q": return UInt32(kVK_ANSI_Q)
        case "R": return UInt32(kVK_ANSI_R)
        case "S": return UInt32(kVK_ANSI_S)
        case "T": return UInt32(kVK_ANSI_T)
        case "U": return UInt32(kVK_ANSI_U)
        case "V": return UInt32(kVK_ANSI_V)
        case "W": return UInt32(kVK_ANSI_W)
        case "X": return UInt32(kVK_ANSI_X)
        case "Y": return UInt32(kVK_ANSI_Y)
        case "Z": return UInt32(kVK_ANSI_Z)
        case "0": return UInt32(kVK_ANSI_0)
        case "1": return UInt32(kVK_ANSI_1)
        case "2": return UInt32(kVK_ANSI_2)
        case "3": return UInt32(kVK_ANSI_3)
        case "4": return UInt32(kVK_ANSI_4)
        case "5": return UInt32(kVK_ANSI_5)
        case "6": return UInt32(kVK_ANSI_6)
        case "7": return UInt32(kVK_ANSI_7)
        case "8": return UInt32(kVK_ANSI_8)
        case "9": return UInt32(kVK_ANSI_9)
        default: return nil
        }
    }
}
#endif
