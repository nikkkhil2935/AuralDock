import Foundation
import CoreFoundation

public struct AirPodsBatteryDevice: Equatable, Identifiable, Sendable {
    // Name is used only for unique matching within the current connected report.
    // Raw Bluetooth addresses are not retained or published.
    public var id: String { name }
    public let name: String
    public let left, right, chargingCase, main: Int?
    public let leftCharging, rightCharging, caseCharging, mainCharging: Bool?
    public var lowestEarbudPercent: Int? { [left, right, main].compactMap { $0 }.min() }
}

public struct AirPodsBatteryReport: Equatable, Sendable {
    public let devices: [AirPodsBatteryDevice]
    public let sampledAt: Date
    public let available: Bool
    public init(devices: [AirPodsBatteryDevice], sampledAt: Date, available: Bool) {
        self.devices = devices; self.sampledAt = sampledAt; self.available = available
    }
    public func uniqueDevice(named name: String) -> AirPodsBatteryDevice? {
        guard available else { return nil }
        let matches = devices.filter { $0.name == name }
        return matches.count == 1 ? matches[0] : nil
    }
}

public enum AirPodsBatteryParser {
    public enum ParseError: Error { case invalidReport }
    public static func parse(_ data: Data, sampledAt: Date) throws -> AirPodsBatteryReport {
        guard data.count <= 1_048_576,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]], !controllers.isEmpty else {
            throw ParseError.invalidReport
        }
        var candidates: [AirPodsBatteryDevice] = []
        var recognized = false
        for controller in controllers {
            guard let connected = controller["device_connected"] as? [[String: Any]] else {
                // Missing group can mean no connected devices or a schema change.
                continue
            }
            recognized = true
            for entry in connected {
                for (name, raw) in entry {
                    guard let fields = raw as? [String: Any], !name.isEmpty, name.count <= 200 else { continue }
                    let vendor = (fields["device_vendorID"] as? String)?.lowercased()
                    let split = ["device_batteryLevelLeft", "device_batteryLevelRight", "device_batteryLevelCase"]
                        .contains { fields[$0] != nil }
                    let namedAirPods = name.range(of: "AirPods", options: .caseInsensitive) != nil
                    // Renamed Apple earbuds can be recognized by vendor and split fields.
                    guard namedAirPods || (vendor == "0x004c" && split) else { continue }
                    // Reject explicitly non-Apple vendor IDs even when a user
                    // has renamed another device "AirPods".
                    if let vendor, vendor != "0x004c" { continue }
                    candidates.append(AirPodsBatteryDevice(name: name,
                        left: percent(fields["device_batteryLevelLeft"]),
                        right: percent(fields["device_batteryLevelRight"]),
                        chargingCase: percent(fields["device_batteryLevelCase"]),
                        main: percent(fields["device_batteryLevelMain"]),
                        leftCharging: charging(fields["device_isChargingLeft"]),
                        rightCharging: charging(fields["device_isChargingRight"]),
                        caseCharging: charging(fields["device_isChargingCase"]),
                        mainCharging: charging(fields["device_isChargingMain"])))
                }
            }
        }
        // Ambiguous duplicate names are withheld rather than attaching a reading
        // to the wrong device or merging separate earbuds.
        let grouped = Dictionary(grouping: candidates, by: \.name)
        let unique = grouped.values.filter { $0.count == 1 }.compactMap(\.first)
            .sorted { $0.name < $1.name }
        return AirPodsBatteryReport(devices: unique, sampledAt: sampledAt, available: recognized)
    }
    private static func percent(_ value: Any?) -> Int? {
        let number: Int?
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let digits = trimmed.hasSuffix("%") ? String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces) : trimmed
            guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            number = Int(digits)
        } else if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue.isFinite, (0...100).contains(n.doubleValue), n.doubleValue.rounded() == n.doubleValue {
            number = n.intValue
        } else { number = nil }
        guard let number, (0...100).contains(number) else { return nil }
        return number
    }
    private static func charging(_ value: Any?) -> Bool? {
        if let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }
        if let s = value as? String {
            switch s.lowercased() { case "yes", "true": return true; case "no", "false": return false; default: return nil }
        }
        return nil
    }
}

public struct AirPodsWarningState: Sendable {
    public struct Warning: Equatable, Sendable { public let name: String; public let percent: Int }
    private var warned: Set<String> = []
    public init() {}
    public mutating func evaluate(_ devices: [AirPodsBatteryDevice]) -> [Warning] {
        // Re-arm only on an explicitly reported recovery above 25%. Missing
        // readings and temporary disconnects do not imply recharge.
        var result: [Warning] = []
        for device in devices {
            guard let level = device.lowestEarbudPercent else { continue }
            if level > 25 { warned.remove(device.name) }
            if level <= 20, !warned.contains(device.name), warned.count < 128 {
                warned.insert(device.name)
                result.append(Warning(name: device.name, percent: level))
            }
        }
        return result
    }
}
