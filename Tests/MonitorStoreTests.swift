import Foundation

@main struct MonitorStoreTests {
    static func main() throws {
        var count = 0
        func check(_ condition: Bool, _ label: String) {
            guard condition else { fatalError(label) }
            count += 1
        }
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let first = MonitorStore(defaults: defaults)
        first.start()
        check(first.current == nil && !first.busy && !first.fresh, "No request on first run")
        check(first.configuredAddress.isEmpty && first.dashboardURL == nil, "No default server")
        first.draftAddress = "file:///stats.json"
        first.applyAddress()
        check(first.configError != nil && defaults.string(forKey: "endpoint") == nil, "Invalid address ignored")
        first.stop()

        let address = "https://metrics.invalid"
        defaults.register(defaults: ["endpoint": address])
        let configured = MonitorStore(defaults: defaults)
        check(configured.dashboardURL?.absoluteString == address, "Local endpoint restored")
        check(!configured.fresh && configured.current == nil, "Connecting has no cached reading")

        let url = URL(fileURLWithPath: "Tests/Fixtures/pi-stats.v1.json")
        let fixture = try PiStats.decode(Data(contentsOf: url))
        let demo = MonitorStore(defaults: defaults, sample: fixture)
        demo.start()
        demo.refresh()
        check(demo.isDemo && !demo.fresh && !demo.busy, "Demo never reports live data")
        check(demo.dashboardURL == nil && demo.draftAddress.isEmpty, "Demo ignores saved address")
        check(demo.current?.cpu.percent == 32, "Demo keeps the fixture")
        demo.draftAddress = "https://example.invalid"
        demo.applyAddress()
        check(defaults.string(forKey: "endpoint") == address && demo.dashboardURL == nil, "Demo leaves settings alone")
        demo.stop()
        print("\(count) monitor state assertions passed")
    }
}
