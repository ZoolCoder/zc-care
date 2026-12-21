import Testing
import ZCCareCore

struct InspectorDestinationTests {
    @Test func inspectorRoutesKeepTheirContext() {
        #expect(MacDetail.summary.destination == .smartCare)
        #expect(MacDetail.disk.destination == .cleanup)
        #expect(MacDetail.protection.destination == .protection)
        #expect(MacDetail.updates.destination == .applications)
        #expect(MacDetail.memory.destination == .memory)
        #expect(MacDetail.cpu.destination == .cpu)
        #expect(MacDetail.battery.destination == .energy)
        #expect(MacDetail.battery.destination.settingsPane == nil)
    }

    @Test func systemLinksHaveDedicatedPanes() {
        #expect(MacDetail.network.destination.settingsPane == "com.apple.Network-Settings.extension")
        #expect(MacDetail.devices.destination.settingsPane == "com.apple.Displays-Settings.extension")
        #expect(MacDetail.Destination.batterySettings.settingsPane == "com.apple.Battery-Settings.extension")
    }
}
