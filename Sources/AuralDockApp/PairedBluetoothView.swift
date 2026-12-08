#if os(macOS)
import AppKit
import IOBluetooth
import IOKit
import SwiftUI

private struct PairedDevice: Identifiable {
    let id: String
    let name: String
    let connected: Bool
}

struct PairedBluetoothButton: View {
    @State private var isOpen = false
    @State private var devices: [PairedDevice] = []
    @State private var connecting: String?
    @State private var message: String?

    var body: some View {
        Button("Bluetooth", systemImage: "dot.radiowaves.up.forward") {
            refresh()
            isOpen = true
        }
        .controlSize(.small)
        .popover(isPresented: $isOpen) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Paired Bluetooth Devices").font(.headline)
                if devices.isEmpty {
                    Text("No paired devices are available to AuralDock.").foregroundStyle(.secondary)
                }
                ForEach(devices) { device in
                    HStack {
                        Text(device.name)
                        Spacer()
                        if device.connected {
                            Text("Connected").foregroundStyle(.secondary)
                        } else {
                            Button(connecting == device.id ? "Connecting…" : "Connect") { connect(device) }
                                .disabled(connecting != nil)
                        }
                    }
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                HStack {
                    Button("Refresh") { refresh() }
                    Spacer()
                    Button("Bluetooth Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            .frame(width: 300)
            .padding(14)
        }
    }

    private func refresh() {
        let available = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        devices = available.compactMap { device in
            guard let address = device.addressString else { return nil }
            return PairedDevice(id: address, name: device.name ?? "Bluetooth device", connected: device.isConnected())
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func connect(_ device: PairedDevice) {
        let address = device.id
        connecting = address
        message = nil
        Task {
            let connected = await Task.detached(priority: .userInitiated) {
                guard let target = IOBluetoothDevice(addressString: address), target.isPaired() else { return false }
                if target.isConnected() { return true }
                return target.openConnection() == kIOReturnSuccess || target.isConnected()
            }.value
            refresh()
            connecting = nil
            message = connected
                ? "Connected. Choose the audio route in Devices once macOS lists it."
                : "Could not connect. Check that the device is in range and available in Bluetooth Settings."
        }
    }
}
#endif
