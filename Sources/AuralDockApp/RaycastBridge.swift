#if os(macOS)
import Foundation
import AppKit
import SwiftUI
import Darwin
import AuralDockCore
import AuralDockPresentation

@MainActor
final class RaycastBridge {
    private var lastPublish: ContinuousClock.Instant?
    private static var lastPrompt: ContinuousClock.Instant?
    private static var prompting = false
    private let isMCP: Bool
    init(isMCP: Bool = false) { self.isMCP = isMCP }
    private var channel: String { isMCP ? "MCP" : "Raycast" }
    private func isEnabled(_ model: AuralDockViewModel) -> Bool {
        isMCP ? model.preferences.mcpIntegrationEnabled == true : model.preferences.raycastIntegrationEnabled == true
    }
    private func allowsChanges(_ model: AuralDockViewModel) -> Bool {
        isEnabled(model) && (!isMCP || model.preferences.mcpAllowChanges == true)
    }
    private var enabled = false

    // This is an opt-in same-user data export, not an authentication channel.
    private var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AuralDock", isDirectory: true)
            .appendingPathComponent(channel, isDirectory: true)
    }
    private var file: URL { directory.appendingPathComponent("state-v1.json") }

    private func privateDirectory(create: Bool) -> Bool {
        if create {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                       attributes: [.posixPermissions: 0o700])
        }
        var info = stat()
        guard lstat(directory.path, &info) == 0 else { return false }
        return (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) &&
            info.st_uid == geteuid() && (info.st_mode & 0o077) == 0
    }

    func publish(_ model: AuralDockViewModel, force: Bool = false) {
        guard isEnabled(model) else {
            if enabled || lastPublish == nil { stop() }
            return
        }
        enabled = true
        let now = ContinuousClock.now
        if !force, let lastPublish, lastPublish.duration(to: now) < .seconds(3) { return }
        lastPublish = now
        guard privateDirectory(create: true) else { return }
        let snapshot = model.snapshot
        let hidden = model.preferences.hiddenDevices ?? []
        let apps = model.mixerRows.compactMap { row -> RaycastSnapshot.App? in
            guard let id = row.bundleID, !row.isIgnored, row.mix.gain.isFinite else { return nil }
            return .init(bundle: id, name: row.displayName,
                         percent: Int((min(1,max(0,row.mix.gain))*100).rounded()),
                         muted: row.mix.muted, armed: row.isArmed,
                         health: isMCP ? row.health.map { String(describing: $0) } : nil)
        }
        let devices = (snapshot.inventory?.devices ?? []).filter {
            !hidden.contains($0.id) && !VirtualDevicePolicy.isOwned($0.id)
        }.flatMap { device -> [RaycastSnapshot.Device] in
            var rows: [RaycastSnapshot.Device] = []
            if device.supports(.input) { rows.append(.init(uid: device.id, name: device.name, direction: "input", selected: snapshot.inventory?.routes.input == device.id)) }
            if device.supports(.output) { rows.append(.init(uid: device.id, name: device.name, direction: "output", selected: snapshot.inventory?.routes.output == device.id)) }
            return rows
        }
        let state = RaycastSnapshot(updatedAt: Date().timeIntervalSince1970, profileID: snapshot.profile.id,
            meeting: snapshot.meetingMode, bypassed: snapshot.mode == .bypassed,
            apps: Array(apps.prefix(256)), devices: Array(devices.prefix(256)),
            profiles: Array(model.settings.profiles.prefix(128).map { .init(id: $0.id, name: $0.name) }),
            allowChanges: isMCP ? allowsChanges(model) : nil,
            mixerAvailable: isMCP ? model.mixerAvailable : nil,
            inventoryAvailable: isMCP ? snapshot.inventory != nil : nil)
        do {
            let data = try JSONEncoder().encode(state)
            guard data.count <= 262144 else { stop(); return }
            // Atomic replacement in a mode-0700 directory; no credential or
            // command inbox is exported. chmod restricts the final file too.
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { stop() }
    }

    func stop() {
        enabled = false
        lastPublish = .now
        if privateDirectory(create: false) { try? FileManager.default.removeItem(at: file) }
    }

    private func description(_ request: RaycastRequest, model: AuralDockViewModel) -> String? {
        let snapshot = model.snapshot
        switch request {
        case .refresh: return nil
        case let .gain(bundle, profile, percent):
            guard profile == snapshot.profile.id,
                  let row = model.mixerRows.first(where: { $0.bundleID == bundle && $0.isArmed && !$0.isIgnored }) else { return nil }
            return "Set \(row.displayName) configured volume to \(percent)%?"
        case let .mute(bundle, profile, muted):
            guard profile == snapshot.profile.id,
                  let row = model.mixerRows.first(where: { $0.bundleID == bundle && $0.isArmed && !$0.isIgnored }) else { return nil }
            return "\(muted ? "Mute" : "Unmute") \(row.displayName)?"
        case let .route(direction, uid):
            guard !VirtualDevicePolicy.isOwned(uid), !(model.preferences.hiddenDevices ?? []).contains(uid),
                  let endpoint = snapshot.inventory?.endpoint(uid, for: direction == "input" ? .input : .output) else { return nil }
            guard endpoint.supports(direction == "input" ? .input : .output) else { return nil }
            return "Switch default \(direction) to \(endpoint.name)?"
        case let .profile(id):
            guard let profile = model.settings.profiles.first(where: { $0.id == id }) else { return nil }
            return "Preview profile \(profile.name)?"
        case let .meeting(enabled):
            guard model.mixerAvailable else { return nil }
            return "Turn Meeting Mix \(enabled ? "on" : "off")? This overrides automatic detection."
        case .muteMicrophones: return "Mute all supported connected microphones?"
        }
    }

    func handle(_ url: URL, model: AuralDockViewModel) {
        guard let request = RaycastRequest.parse(url, host: isMCP ? "mcp" : "raycast") else { return }
        guard isEnabled(model) else {
            model.handleDeepLink(URL(string: "auraldock://settings/automation")!)
            return
        }
        if request == .refresh { publish(model); return }
        guard allowsChanges(model), !Self.prompting,
              Self.lastPrompt.map({ $0.duration(to: .now) >= .seconds(2) }) ?? true else { return }
        model.refreshNow()
        // Muting remains available during bypass; other requests do not exit bypass.
        guard model.snapshot.mode != .bypassed || request == .muteMicrophones else { return }
        guard let prompt = description(request, model: model) else { return }
        Self.prompting = true; Self.lastPrompt = .now
        defer { Self.prompting = false; publish(model, force: true) }
        let alert = NSAlert()
        alert.messageText = prompt
        alert.informativeText = "A local application requested this action through the \(channel) interface. The sender cannot be verified. Continue only if you requested it."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Allow Once")
        NSApp.activate(ignoringOtherApps: true)
        let presentedAt = ContinuousClock.now
        guard alert.runModal() == .alertSecondButtonReturn,
              presentedAt.duration(to: .now) <= .seconds(60) else { return }
        model.refreshNow()
        guard allowsChanges(model),
              model.snapshot.mode != .bypassed || request == .muteMicrophones,
              description(request, model: model) == prompt else { return }
        switch request {
        case let .gain(bundle, _, percent): model.setAppGain(Double(percent)/100, for: bundle)
        case let .mute(bundle, _, muted): model.setAppMuted(muted, for: bundle)
        case let .route(direction, uid): model.selectDefault(uid, for: direction == "input" ? .input : .output)
        case let .profile(id):
            model.selectedPanelTab = .profiles
            model.isPanelPresented = true
            model.previewProfile(id) // existing explicit preview/confirm workflow
        case let .meeting(enabled): model.setMeetingMode(enabled)
        case .muteMicrophones: model.muteAllConnectedMicrophones()
        case .refresh: break
        }
    }
}

@MainActor
struct RaycastIntegrationCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Raycast Integration", isOn: Binding(
                    get: { viewModel.preferences.raycastIntegrationEnabled == true },
                    set: { value in viewModel.updatePreferences { $0.raycastIntegrationEnabled = value } }
                )).font(.system(size: 13, weight: .semibold))
                Text("Shares app names, configured volume, mute, connected device names and profile names in a local same-user file. No audio, credentials, or network access.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Every requested audio change needs confirmation here. Profile switching still uses the existing preview. Disable this setting to remove the export and reject requests.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
