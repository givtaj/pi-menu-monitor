import Foundation

// Intercept every request, including unexpected URLs. Nothing reaches the network.
private final class MetricsStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var body: Data?
    private static var requests: [URLRequest] = []

    static func reply(_ data: Data?) { lock.withLock { body = data } }
    static var recorded: [URLRequest] { lock.withLock { requests } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let data = Self.lock.withLock {
            Self.requests.append(request)
            return Self.body
        }
        guard let data else {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct ShutdownFlowTests {
    static func main() throws {
        var count = 0
        func check(_ condition: Bool, _ label: String) {
            guard condition else { fatalError(label) }
            count += 1
        }

        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let address = "https://metrics.invalid"
        let target = "local-test-alias"
        defaults.set(address, forKey: "endpoint")

        var clock = Date(timeIntervalSince1970: 1_000)
        var attempts: [String] = []
        var complete: ((Bool) -> Void)?
        func makeStore(sample: PiStats? = nil) -> MonitorStore {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [MetricsStub.self]
            return MonitorStore(defaults: defaults, sample: sample, config: config,
                                now: { clock }, recheckDelay: 0.02) { destination, done in
                attempts.append(destination)
                complete = done
            }
        }
        let store = makeStore()
        defer { store.stop() }

        typealias Object = [String: Any]
        let active = try Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/pi-stats.v1.json"))
        var fixture = try JSONSerialization.jsonObject(with: active) as! Object
        fixture["shutdownSSH"] = ["endpoint": address, "destination": "from-feed"]
        func reading(_ changes: Object) throws -> Data {
            try JSONSerialization.data(withJSONObject: fixture.merging(changes) { _, value in value })
        }
        let quiet: Object = ["state": "idle", "ok_to_power_off": true, "destination": "from-feed"]
        let idle = try reading(["ci": quiet])
        let blocked = [
            ("missing CI", try reading(["ci": NSNull()])),
            ("running CI", active),
            ("guard hold", try reading(["ci": quiet, "guard": "hold"]))
        ]

        // Store callbacks run on the main queue. Advance the test clock or cancel
        // synchronously before pumping it, without introducing real network delays.
        func waitForReading() {
            let deadline = Date().addingTimeInterval(3)
            while store.busy && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            guard !store.busy else { fatalError("Timed out waiting for the metrics stub") }
        }
        func refresh(_ data: Data) {
            MetricsStub.reply(data)
            store.refresh()
            waitForReading()
            check(store.fresh, "Expected a fresh synthetic reading")
        }
        func recheck(_ data: Data?) {
            let sent = attempts.count
            store.showShutdown = true
            store.beginShutdown()
            check(store.shutdownPhase == .confirming && !store.busy, "Wait for explicit confirmation")
            MetricsStub.reply(data)
            store.confirmShutdown()
            check(store.shutdownPhase == .checking && store.busy && attempts.count == sent,
                  "Confirmation must recheck the feed before sending")
        }

        store.showShutdown = true
        store.draftDestination = target
        store.enableShutdown()
        check(store.shutdownDestination == nil, "Opt-in needs a live reading")
        refresh(idle)
        store.beginShutdown()
        check(store.shutdownDestination == nil && store.shutdownPhase == .idle, "Feed cannot opt in or set the target")
        clock.addTimeInterval(30)
        store.enableShutdown()
        check(store.shutdownDestination == nil, "A stale reading cannot enable shutdown")
        refresh(idle)
        store.draftDestination = "-invalid"
        store.enableShutdown()
        check(store.shutdownDestination == nil, "Invalid destination rejected")
        store.draftDestination = target
        store.enableShutdown()
        check(makeStore().shutdownDestination == target && store.draftDestination.isEmpty, "Local opt-in persists")
        let demo = makeStore(sample: try PiStats.decode(idle))
        demo.showShutdown = true
        demo.draftDestination = target
        demo.enableShutdown()
        demo.beginShutdown()
        check(demo.shutdownDestination == nil && demo.shutdownPhase == .idle, "Demo ignores saved and draft targets")

        store.confirmShutdown()
        check(!store.busy && store.shutdownPhase == .idle, "Cannot skip the confirmation prompt")
        store.beginShutdown()
        clock.addTimeInterval(30)
        store.confirmShutdown()
        check(store.shutdownBlock != nil && !store.busy, "Expired confirmation cannot start a recheck")
        store.cancelShutdown()
        for (reason, body) in blocked {
            refresh(idle)
            store.beginShutdown()
            refresh(body)
            store.beginShutdown()
            check(store.shutdownBlock != nil && store.shutdownPhase == .idle, "Prompt blocked by \(reason)")
            refresh(idle)
            recheck(body)
            waitForReading()
            check(store.shutdownPhase == .idle && store.shutdownMessage != nil, "Final check blocked by \(reason)")
        }
        refresh(idle)
        recheck(nil)
        waitForReading()
        check(!store.fresh && store.shutdownPhase == .idle, "Transport failure blocks shutdown")
        refresh(idle)
        recheck(idle)
        clock.addTimeInterval(6)
        waitForReading()
        check(store.shutdownPhase == .idle && store.shutdownMessage != nil, "Delayed response rejected")
        recheck(idle)
        store.cancelShutdown()
        waitForReading()
        check(store.shutdownPhase == .idle, "Cancel pending request")
        recheck(idle)
        store.showShutdown = false
        waitForReading()
        store.beginShutdown()
        check(store.shutdownPhase == .idle && attempts.isEmpty, "Collapsing cancels and prevents confirmation")

        let before = MetricsStub.recorded.count
        recheck(idle)
        store.confirmShutdown()
        store.refresh()
        waitForReading()
        let requests = MetricsStub.recorded
        check(requests.count == before + 1 && requests.last?.httpMethod == "GET" &&
              requests.last?.url?.absoluteString == address + "/stats.json" &&
              requests.last?.value(forHTTPHeaderField: "Cache-Control") == "no-cache", "One uncached recheck")
        store.beginShutdown()
        store.confirmShutdown()
        store.disableShutdown()
        check(store.shutdownDestination == target, "Sending keeps the target fixed")
        check(attempts == [target] && store.shutdownPhase == .sending, "Only the local target is sent, once")
        complete?(true)
        check(store.shutdownPhase == .sent, "Successful send reported")
        store.acknowledgeShutdown()
        recheck(idle)
        waitForReading()
        complete?(false)
        check(store.shutdownPhase == .unconfirmed && attempts == [target, target], "Failed send stays unconfirmed")
        store.acknowledgeShutdown()

        recheck(idle)
        store.draftAddress = "https://another.invalid"
        MetricsStub.reply(active)
        store.applyAddress()
        waitForReading()
        check(store.current?.ci?.state == "running" && store.shutdownPhase == .idle && attempts.count == 2,
              "Changing address cancels pending send and loads the replacement feed")
        check(store.shutdownDestination == nil && makeStore().shutdownDestination == nil &&
              defaults.object(forKey: "shutdownSSH") == nil, "Address change clears saved opt-in")
        print("\(count) shutdown flow assertions passed")
    }
}
