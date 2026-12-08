import Foundation
import Testing
@testable import AuralDockPresentation

struct AirPodsBatteryTests {
    private func report(_ fields: String) throws -> AirPodsBatteryReport {
        let json = "{\"SPBluetoothDataType\":[{\"device_connected\":[\(fields)]}]}"
        return try AirPodsBatteryParser.parse(Data(json.utf8), sampledAt: Date(timeIntervalSince1970: 100))
    }

    @Test func readsSeparateComponentsWithoutInventingMissingValues() throws {
        let result = try report(#"{"AirPods Pro":{"device_vendorID":"0x004C","device_batteryLevelLeft":"82%","device_batteryLevelRight":76,"device_batteryLevelCase":"0%","device_isChargingCase":true}}"#)
        let device = try #require(result.uniqueDevice(named: "AirPods Pro"))
        #expect(result.available)
        #expect(result.sampledAt == Date(timeIntervalSince1970: 100))
        #expect(device.left == 82)
        #expect(device.right == 76)
        #expect(device.chargingCase == 0)
        #expect(device.lowestEarbudPercent == 76)
        #expect(device.main == nil)
        #expect(device.caseCharging == true)
        #expect(device.leftCharging == nil)
    }

    @Test func malformedFieldsStayUnavailableAndBooleanIsNotPercent() throws {
        let result = try report(#"{"AirPods":{"device_batteryLevelLeft":"101%","device_batteryLevelRight":true,"device_batteryLevelCase":"unknown","device_batteryLevelMain":45.5,"device_isChargingCase":"unknown","device_isChargingLeft":1}}"#)
        let device = try #require(result.devices.first)
        #expect(device.left == nil)
        #expect(device.right == nil)
        #expect(device.chargingCase == nil)
        #expect(device.main == nil)
        #expect(device.lowestEarbudPercent == nil)
        #expect(device.caseCharging == nil)
        #expect(device.leftCharging == nil)
    }

    @Test func mainBatteryAndRenamedAppleEarbuds() throws {
        let result = try report(#"{"AirPods Max":{"device_batteryLevelMain":"42%"}},{"Studio buds":{"device_vendorID":"0x004C","device_batteryLevelLeft":19}},{"Keyboard":{"device_vendorID":"0x004C","device_batteryLevelMain":70}},{"AirPods fake":{"device_vendorID":"0x1234","device_batteryLevelMain":99}}"#)
        #expect(result.devices.count == 2)
        #expect(result.uniqueDevice(named: "AirPods Max")?.main == 42)
        #expect(result.uniqueDevice(named: "Studio buds")?.left == 19)
        #expect(result.uniqueDevice(named: "studio buds") == nil)
    }

    @Test func disconnectedAndDuplicateDevicesAreExcluded() throws {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"AirPods":{"device_batteryLevelLeft":"90%"}},{"AirPods":{"device_batteryLevelLeft":"20%"}}],"device_not_connected":[{"Old AirPods":{"device_batteryLevelMain":"99%"}}]}]}"#
        let result = try AirPodsBatteryParser.parse(Data(json.utf8), sampledAt: .now)
        #expect(result.available)
        #expect(result.devices.isEmpty)
        #expect(result.uniqueDevice(named: "AirPods") == nil)
    }

    @Test func unsupportedSchemaAndSizeAreExplicit() throws {
        let missing = try AirPodsBatteryParser.parse(Data(#"{"SPBluetoothDataType":[{}]}"#.utf8), sampledAt: .now)
        #expect(!missing.available)
        #expect(throws: AirPodsBatteryParser.ParseError.self) {
            try AirPodsBatteryParser.parse(Data("{}".utf8), sampledAt: .now)
        }
        #expect(throws: AirPodsBatteryParser.ParseError.self) {
            try AirPodsBatteryParser.parse(Data(repeating: 32, count: 1_048_577), sampledAt: .now)
        }
    }

    @Test func lowWarningUsesEarbudNotCaseAndHasHysteresis() throws {
        var state = AirPodsWarningState()
        let caseOnly = try report(#"{"AirPods":{"device_batteryLevelLeft":80,"device_batteryLevelCase":1}}"#)
        #expect(state.evaluate(caseOnly.devices).isEmpty)
        let low = try report(#"{"AirPods":{"device_batteryLevelLeft":20,"device_batteryLevelRight":80}}"#)
        #expect(state.evaluate(low.devices).first?.percent == 20)
        #expect(state.evaluate(low.devices).isEmpty)
        #expect(state.evaluate([]).isEmpty)
        #expect(state.evaluate(low.devices).isEmpty)
        let marginal = try report(#"{"AirPods":{"device_batteryLevelLeft":25}}"#)
        #expect(state.evaluate(marginal.devices).isEmpty)
        #expect(state.evaluate(low.devices).isEmpty)
        let recovered = try report(#"{"AirPods":{"device_batteryLevelLeft":26}}"#)
        #expect(state.evaluate(recovered.devices).isEmpty)
        #expect(state.evaluate(low.devices).first?.percent == 20)
    }
}
