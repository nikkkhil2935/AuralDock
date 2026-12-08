#if os(macOS)
import AppKit
import OSLog
import Observation
import SwiftUI
import AuralDockCore
import AuralDockMac
import AuralDockPresentation

extension MacAudioRuntime: AudioRuntimeDriving {}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let lifecycleLog = Logger(subsystem: "com.auraldock.app", category: "lifecycle")
    private var viewModel: AuralDockViewModel?
    private var statusBarController: StatusBarController?
    private var notchPanelController: NotchPanelController?
    private var hudController: TransientHUDController?
    private var windowCoordinator: WindowCoordinator?
    private let shortcutManager = GlobalShortcutManager()
    private lazy var mediaKeys = MediaKeyController { [weak self] key in
        guard let model = self?.viewModel else { return false }
        switch key {
        case .up: return model.adjustDefaultOutputVolume(1)
        case .down: return model.adjustDefaultOutputVolume(-1)
        case .mute: return model.toggleDefaultOutputMute()
        }
    }
    private let batteryMonitor = AirPodsBatteryMonitor()
    private let raycastBridge = RaycastBridge()
    private let mcpBridge = RaycastBridge(isMCP: true)
    private let updateController = SignedUpdateController()
    private var isShuttingDown = false
    private var appliedAppearance: AppearanceChoice?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        do {
            let prefsURL = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            .appendingPathComponent("AuralDock", isDirectory: true)
            .appendingPathComponent("preferences.json")

            let runtime = try MacAudioRuntime(allowExperimentalMixer: true)
            let preferencesStore = PreferencesStore(file: prefsURL)
            let usageFile = prefsURL.deletingLastPathComponent()
                .appendingPathComponent("Usage", isDirectory: true).appendingPathComponent("usage-v1.json")
            let model = AuralDockViewModel(runtime: runtime, preferencesStore: preferencesStore, audioUsageFile: usageFile)
            model.onSystemPrivacyRequested = {
                SystemSettingsOpener.openMicrophonePrivacy()
            }
            self.viewModel = model
            model.onAirPodsBatteryRefresh = { [weak self] in self?.batteryMonitor.refreshNow() }

            let coordinator = WindowCoordinator(
                viewModel: model,
                onApplyShortcuts: { [weak self] in self?.registerShortcuts() },
                onApplyDockVisibility: { [weak self] in self?.syncDockPolicy() }
            )
            self.windowCoordinator = coordinator

            let statusController = StatusBarController(
                viewModel: model,
                onOpenSettings: { [weak coordinator] section in
                    coordinator?.openSettings(section: section)
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
            self.statusBarController = statusController

            let notchController = NotchPanelController(
                viewModel: model,
                onOpenSettings: { [weak coordinator] section in
                    coordinator?.openSettings(section: section)
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
            self.notchPanelController = notchController

            let hud = TransientHUDController(viewModel: model)
            self.hudController = hud

            model.start()
            updateController.start(model: model)
            model.onCheckForUpdates = { [weak self] in self?.updateController.checkNow() }
            registerShortcuts()
            syncPresentedSurfaces()
            observeViewModelChanges()

            if model.needsOnboarding {
                coordinator.openOnboarding()
            }
            lifecycleLog.notice("AuralDock finished launching")
        } catch {
            presentStartupFailure(error)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let viewModel else { return .terminateNow }
        isShuttingDown = true
        do {
            try viewModel.shutdown()
            batteryMonitor.stop()
            raycastBridge.stop()
            mcpBridge.stop()
            shortcutManager.unregisterAll()
            mediaKeys.update(enabled: false)
            return .terminateNow
        } catch {
            isShuttingDown = false
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "AuralDock could not finish releasing audio taps."
            alert.informativeText = DiagnosticsCopy.message(for: error)
            alert.addButton(withTitle: "Keep AuralDock Open")
            alert.addButton(withTitle: "Quit Anyway")
            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                return .terminateCancel
            }
            isShuttingDown = true
            batteryMonitor.stop()
            raycastBridge.stop()
            mcpBridge.stop()
            shortcutManager.unregisterAll()
            mediaKeys.update(enabled: false)
            return .terminateNow
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let viewModel, !isShuttingDown else { return }
        for url in urls {
            if url.host?.lowercased() == "mcp" {
                mcpBridge.handle(url, model: viewModel)
            } else if url.host?.lowercased() == "raycast" {
                raycastBridge.handle(url, model: viewModel)
            } else { viewModel.handleDeepLink(url) }
        }
        syncPresentedSurfaces()
    }

    private func observeViewModelChanges() {
        guard let viewModel, !isShuttingDown else { return }
        withObservationTracking {
            _ = viewModel.readiness
            _ = viewModel.snapshot.mode
            _ = viewModel.snapshot.meetingMode
            _ = viewModel.preferences
            _ = viewModel.transientHUD
            _ = viewModel.isSettingsPresented
            _ = viewModel.isOnboardingPresented
            _ = viewModel.isPanelPresented
            _ = viewModel.isInCallContext
            _ = viewModel.snapshot.processes
            _ = viewModel.recordingStatus
            _ = viewModel.microphoneNoiseStatus
            _ = viewModel.isStartingMicrophoneNoise
            _ = viewModel.isRunningMicTest
            _ = viewModel.isRunningToneTest
            _ = viewModel.showMicrophoneActivity
            _ = viewModel.localMicrophoneActive
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncPresentedSurfaces()
                self?.observeViewModelChanges()
            }
        }
    }

    private func syncPresentedSurfaces() {
        guard let viewModel, !isShuttingDown else { return }
        batteryMonitor.update(viewModel: viewModel)
        raycastBridge.publish(viewModel)
        mcpBridge.publish(viewModel)
        updateController.sync()
        mediaKeys.update(enabled: viewModel.preferences.handleMediaKeys == true)
        let appearance = viewModel.preferences.appearance ?? .system
        if appliedAppearance != appearance {
            appliedAppearance = appearance
            NSApp.appearance = switch appearance {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
        }
        viewModel.evaluateContextProfiles(frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        statusBarController?.updateAppearance()
        notchPanelController?.syncVisibility()
        hudController?.syncHUD()

        if viewModel.isSettingsPresented {
            windowCoordinator?.openSettings(section: viewModel.selectedSettingsSection)
            viewModel.isSettingsPresented = false
        }
        if viewModel.isOnboardingPresented {
            windowCoordinator?.openOnboarding()
        }
        if viewModel.isPanelPresented {
            statusBarController?.showPopover()
            viewModel.isPanelPresented = false
        }
    }

    private func registerShortcuts() {
        guard let viewModel else { return }
        let bindings = ShortcutBinding.defaults.merging(viewModel.preferences.shortcutBindings) { _, stored in stored }.filter {
            viewModel.availableShortcutActions.contains($0.key)
        }
        shortcutManager.register(bindings: bindings) { [weak self] action in
            Task { @MainActor [weak self] in
                self?.handleShortcut(action)
            }
        }
    }

    private func handleShortcut(_ action: ShortcutAction) {
        guard let viewModel else { return }
        switch action {
        case .togglePanel:
            if notchPanelController?.isVisibleOnCurrentScreen == true {
                notchPanelController?.toggleExpanded(animated: false)
            } else {
                statusBarController?.togglePopover()
            }
        case .runPreflight:
            viewModel.selectedPanelTab = .overview
            statusBarController?.showPopover()
            viewModel.refreshNow()
        case .emergencyBypass:
            if viewModel.snapshot.mode == .bypassed {
                viewModel.exitBypass()
            } else {
                viewModel.emergencyBypass()
            }
        case .toggleMeetingMode:
            viewModel.setMeetingMode(!viewModel.snapshot.meetingMode)
        case .toggleInputGuard:
            viewModel.setInputGuardEnabled(!viewModel.snapshot.profile.guardInput)
        case .muteConnectedMicrophones:
            viewModel.muteAllConnectedMicrophones()
        case .appVolumeUp, .appVolumeDown, .appMute:
            viewModel.handleAppHotkey(action,
                                      frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        }
    }

    private func syncDockPolicy() {
        windowCoordinator?.syncDockActivationPolicy()
    }

    private func presentStartupFailure(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "AuralDock failed to start"
        alert.informativeText = DiagnosticsCopy.message(for: error)
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        NSApp.terminate(nil)
    }
}

@MainActor
final class StatusBarController: NSObject {
    private let viewModel: AuralDockViewModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let onOpenSettings: (SettingsSection) -> Void
    private let onQuit: () -> Void
    private var lastOutputUID: String?
    private var showOutputUntil = Date.distantPast

    init(
        viewModel: AuralDockViewModel,
        onOpenSettings: @escaping (SettingsSection) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: MainPanelView(
                viewModel: viewModel,
                isNotchHosted: false,
                onOpenSettings: { [weak self] section in
                    self?.closePopover()
                    onOpenSettings(section)
                },
                onClose: { [weak self] in
                    self?.closePopover()
                },
                onQuit: onQuit
            )
        )

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateAppearance()
    }

    func updateAppearance() {
        guard let button = statusItem.button else { return }
        let readiness = viewModel.readiness
        let output = viewModel.currentOutputEndpoint
        if let lastOutputUID, let output, lastOutputUID != output.id {
            showOutputUntil = .now.addingTimeInterval(0.8)
        }
        lastOutputUID = output?.id
        let symbolName: String
        switch viewModel.preferences.statusIcon ?? .automatic {
        case .automatic: symbolName = readiness.symbolName
        case .waveform: symbolName = "waveform"
        case .equalizer: symbolName = "slider.horizontal.3"
        case .speaker:
            let uid = viewModel.snapshot.inventory?.routes.output
            let controls = uid.flatMap { try? viewModel.backend.outputControls(on: $0) }
            if controls?.muted == true || controls?.volume == 0 { symbolName = "speaker.slash.fill" }
            else if let volume = controls?.volume {
                symbolName = volume < 0.33 ? "speaker.wave.1.fill"
                    : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
            } else { symbolName = "speaker.fill" }
        }
        let shownName = Date.now < showOutputUntil
            ? output?.transport.symbolName(for: .output) ?? symbolName : symbolName
        let recording = viewModel.recordingStatus?.state == .recording
        let mic = viewModel.showMicrophoneActivity
        let title = recording && mic ? " REC · MIC" : recording ? " REC" : mic ? " MIC" : ""
        let description = recording && mic ? "Recording playback; audio input activity" :
            recording ? "Recording application audio" : mic ? "Audio input activity detected" : readiness.headline
        let symbol = NSImage(systemSymbolName: recording ? "record.circle.fill" : mic ? "mic.fill" : shownName,
                             accessibilityDescription: description)
        symbol?.isTemplate = true
        button.image = symbol
        button.contentTintColor = recording ? .systemRed : mic ? .systemOrange : nil
        button.imagePosition = recording || mic ? .imageLeading : .imageOnly
        button.title = title
        button.toolTip = "AuralDock — \(description)"
    }

    @objc private func handleStatusButtonClick(_ sender: AnyObject?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button, !popover.isShown else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func closePopover() {
        popover.performClose(nil)
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "AuralDock: \(viewModel.readiness.headline)", action: nil, keyEquivalent: "")
        menu.addItem(.separator())

        let bypassTitle = viewModel.snapshot.mode == .bypassed ? "Exit Emergency Bypass" : "Emergency Bypass"
        let bypassItem = NSMenuItem(title: bypassTitle, action: #selector(triggerBypass), keyEquivalent: "")
        bypassItem.target = self
        menu.addItem(bypassItem)

        if viewModel.snapshot.mode == .active {
            let pauseItem = NSMenuItem(title: "Pause Guard for 15 Minutes", action: #selector(triggerPause), keyEquivalent: "")
            pauseItem.target = self
            menu.addItem(pauseItem)
        } else if viewModel.snapshot.mode != .bypassed {
            let resumeItem = NSMenuItem(title: "Resume Guard", action: #selector(triggerResume), keyEquivalent: "")
            resumeItem.target = self
            menu.addItem(resumeItem)
        }

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(triggerSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit AuralDock", action: #selector(triggerQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func triggerBypass() {
        if viewModel.snapshot.mode == .bypassed { viewModel.exitBypass() }
        else { viewModel.emergencyBypass() }
    }

    @objc private func triggerPause() { viewModel.pause(preset: .fifteenMinutes) }
    @objc private func triggerResume() { viewModel.resumeGuard() }
    @objc private func triggerSettings() { onOpenSettings(.general) }
    @objc private func triggerQuit() { onQuit() }
}

@MainActor
final class NotchPanelController: NSObject {
    private let viewModel: AuralDockViewModel
    private let onOpenSettings: (SettingsSection) -> Void
    private let onQuit: () -> Void
    private var panel: NSPanel?
    private let panelState = NotchPanelState()
    private var isExpanded: Bool { panelState.expanded }
    private var hoverTask: Task<Void, Never>?
    private var screenObserver: (any NSObjectProtocol)?
    private var outsideClickMonitor: Any?

    init(
        viewModel: AuralDockViewModel,
        onOpenSettings: @escaping (SettingsSection) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        super.init()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncVisibility()
            }
        }
        syncVisibility()
    }

    var isVisibleOnCurrentScreen: Bool {
        panel?.isVisible == true
    }

    func toggleExpanded(animated: Bool = true) {
        setExpanded(!isExpanded, animated: animated)
    }

    func setExpanded(_ expanded: Bool, animated: Bool = true) {
        guard isExpanded != expanded else { return }
        panelState.expanded = expanded
        if !expanded { panelState.fullControls = false }
        rebuildPanelFrame(animated: animated)
        if expanded {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let panel = self.panel else { return }
                    let screenPoint = NSEvent.mouseLocation
                    if !panel.frame.contains(screenPoint) {
                        self.setExpanded(false, animated: true)
                    }
                }
            }
        } else if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    func syncVisibility() {
        guard viewModel.preferences.notchEnabled, let screen = notchScreen() else {
            setExpanded(false, animated: false)
            hoverTask?.cancel()
            panelState.visible = false
            panel?.orderOut(nil)
            return
        }
        let shouldHideIdle = viewModel.preferences.notchAutoHideWhenIdle
            && !isExpanded
            && viewModel.readiness.state == .verified
            && !viewModel.isInCallContext
            && viewModel.recordingStatus?.state != .recording
            && !viewModel.showMicrophoneActivity
            && !(viewModel.snapshot.processes ?? []).contains(where: { $0.isPlaying })
        if shouldHideIdle {
            hoverTask?.cancel()
            panelState.visible = false
            panel?.orderOut(nil)
            return
        }
        panelState.visible = true
        ensurePanel(for: screen)
        rebuildPanelFrame(animated: false)
        panel?.orderFrontRegardless()
    }

    private func notchScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
    }

    private func ensurePanel(for screen: NSScreen) {
        if panel != nil { return }
        let newPanel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isFloatingPanel = true
        newPanel.level = .statusBar
        newPanel.backgroundColor = .clear
        newPanel.isOpaque = false
        newPanel.hasShadow = false
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        newPanel.hidesOnDeactivate = false

        let host = NSHostingController(
            rootView: NotchHostView(
                viewModel: viewModel,
                panelState: panelState,
                onSetExpanded: { [weak self] next in self?.setExpanded(next) },
                onSetFullControls: { [weak self] next in
                    guard let self, self.panelState.fullControls != next else { return }
                    self.panelState.fullControls = next
                    self.rebuildPanelFrame(animated: true)
                },
                onHoverChanged: { [weak self] hovering in
                    self?.handleHover(hovering)
                },
                onOpenSettings: { [weak self] section in
                    self?.setExpanded(false)
                    self?.onOpenSettings(section)
                },
                onQuit: onQuit
            )
        )
        newPanel.contentViewController = host
        self.panel = newPanel
    }

    private func handleHover(_ hovering: Bool) {
        guard viewModel.preferences.notchHoverToExpand else { return }
        hoverTask?.cancel()
        if hovering {
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                self?.setExpanded(true)
            }
        }
    }

    private func rebuildPanelFrame(animated: Bool) {
        guard let panel, let screen = notchScreen() else { return }
        let notchHeight = max(30, screen.safeAreaInsets.top)
        let width: CGFloat = isExpanded ? AuralTokens.notchExpandedWidth : 300
        let expandedHeight: CGFloat = panelState.fullControls ? 660 : 430
        let height: CGFloat = isExpanded ? min(expandedHeight, screen.frame.height - notchHeight - 12) : 36
        let x = screen.frame.midX - width / 2
        // Both states remain below the physical camera housing.
        let y = screen.frame.maxY - notchHeight - height
        let frame = NSRect(x: x, y: y, width: width, height: height)
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                // Asymmetric open/close timing per motion tokens: open 240ms, close 150ms.
                context.duration = isExpanded ? 0.24 : 0.15
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }
}

@MainActor
final class TransientHUDController {
    private let viewModel: AuralDockViewModel
    private var panel: NSPanel?
    private var lastShownID: UUID?
    private var dismissTask: Task<Void, Never>?

    init(viewModel: AuralDockViewModel) {
        self.viewModel = viewModel
    }

    func syncHUD() {
        guard let message = viewModel.transientHUD, message.id != lastShownID else { return }
        lastShownID = message.id
        show(message: message)
    }

    private func show(message: TransientHUDMessage) {
        dismissTask?.cancel()
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        let hudPanel = panel ?? NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 46),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isFloatingPanel = true
        hudPanel.level = .statusBar
        hudPanel.backgroundColor = .clear
        hudPanel.isOpaque = false
        hudPanel.ignoresMouseEvents = message.outputUID == nil && message.appBundleID == nil
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hudPanel.contentViewController = NSHostingController(rootView: TransientHUDView(
            message: message, style: viewModel.preferences.volumeHUDStyle ?? .tahoe
        ).modifier(ScrollAdjustment(enabled: !hudPanel.ignoresMouseEvents) { [weak viewModel] delta in
            guard let viewModel else { return }
            if let bundle = message.appBundleID { viewModel.adjustAppVolume(delta, for: bundle) }
            if let uid = message.outputUID { viewModel.adjustOutputVolume(delta, on: uid) }
        }))
        self.panel = hudPanel

        let size = NSSize(width: 260, height: 46)
        let origin = NSPoint(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 48)
        hudPanel.setFrame(NSRect(origin: origin, size: size), display: true)
        hudPanel.orderFrontRegardless()

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
            self?.viewModel.dismissHUD()
        }
    }
}

@MainActor
final class WindowCoordinator: NSObject, NSWindowDelegate {
    private let viewModel: AuralDockViewModel
    private let onApplyShortcuts: () -> Void
    private let onApplyDockVisibility: () -> Void
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    init(
        viewModel: AuralDockViewModel,
        onApplyShortcuts: @escaping () -> Void,
        onApplyDockVisibility: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onApplyShortcuts = onApplyShortcuts
        self.onApplyDockVisibility = onApplyDockVisibility
        super.init()
    }

    func openSettings(section: SettingsSection) {
        viewModel.selectedSettingsSection = section
        if settingsWindow == nil {
            let root = SettingsWindowView(
                viewModel: viewModel,
                onApplyShortcuts: onApplyShortcuts,
                onApplyDockVisibility: onApplyDockVisibility,
                onOpenOnboarding: { [weak self] in
                    self?.viewModel.reopenOnboarding()
                    self?.openOnboarding()
                }
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "AuralDock Settings"
            window.center()
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentViewController = NSHostingController(rootView: root)
            self.settingsWindow = window
        }
        syncDockActivationPolicy(settingsWillShow: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openOnboarding() {
        guard onboardingWindow?.isVisible != true else { return }
        if onboardingWindow == nil {
            let root = OnboardingView(viewModel: viewModel) { [weak self] in
                self?.onboardingWindow?.close()
            }
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 540, height: 500),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "AuralDock Setup"
            window.center()
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentViewController = NSHostingController(rootView: root)
            self.onboardingWindow = window
        }
        onboardingWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        if closing == settingsWindow {
            syncDockActivationPolicy(settingsWillShow: false)
        }
        if closing == onboardingWindow {
            viewModel.isOnboardingPresented = false
            onboardingWindow = nil
        }
    }

    func syncDockActivationPolicy(settingsWillShow: Bool? = nil) {
        let isSettingsOpen = settingsWillShow ?? (settingsWindow?.isVisible == true)
        let shouldShowDock = isSettingsOpen && viewModel.preferences.showDockIconWithSettings
        NSApp.setActivationPolicy(shouldShowDock ? .regular : .accessory)
    }
}
#endif
