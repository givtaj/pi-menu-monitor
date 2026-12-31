import Foundation

@main struct Tests {
    static func main() throws {
        var count = 0
        func check(_ condition: Bool, _ label: String) {
            guard condition else { fatalError(label) }
            count += 1
        }

        let url = URL(fileURLWithPath: "Tests/Fixtures/pi-stats.v1.json")
        let data = try Data(contentsOf: url)
        let sample = try PiStats.decode(data)
        check(sample.schema == "pi-stats.v1", "schema")
        check(columns(for: sample).map(\.value) == ["32%", "0%", "19%", "31%", "59°"], "menu values")
        check(sample.fanRpm == 3216 && sample.memory.usedBytes == 1_900_000_000 &&
              sample.top?.first?.rssMb == 89, "snake case")
        check(sample.warning == "CI active · keep Pi on", "busy CI warning")
        check(sample.ci?.runners?.first?.lastResult == "success", "runner decoding")
        check(sample.ci?.displayTitle == "CI · running" && sample.ci?.allowsShutdown == false, "busy CI")
        check(sample.ci?.runners?.first?.detail == "running · demo-task", "current job without duration")

        // Change JSON fields independently of the fixture's formatting or key order.
        typealias Object = [String: Any]
        guard let fixture = try JSONSerialization.jsonObject(with: data) as? Object else {
            fatalError("Expected a JSON object")
        }
        func variant(_ changes: Object) throws -> Data {
            try JSONSerialization.data(withJSONObject: fixture.merging(changes) { _, new in new })
        }
        func reject(_ changes: Object, _ label: String) throws {
            let bytes = try variant(changes)
            check((try? PiStats.decode(bytes)) == nil, label)
        }

        func decodeCI(_ fields: Object) throws -> PiStats.CI {
            guard let ci = try PiStats.decode(variant(["ci": fields])).ci else { fatalError("Missing CI") }
            return ci
        }
        let idle: Object = ["state": "idle", "ok_to_power_off": true]
        let aggregate = try decodeCI(idle)
        check(aggregate.displayTitle == "CI · idle", "missing idle duration stays unknown")
        check(aggregate.allowsShutdown, "explicit idle and positive flag suffice when runner details are absent")
        let runner: Object = ["name": "one", "state": "idle", "for_s": 13_799, "job": " \n",
                              "last_job": "compile", "last_result": "success"]
        func withRunner(_ changes: Object) throws -> PiStats.CI {
            var fields = idle
            fields["idle_s"] = 13_799
            let second: Object = ["name": "two", "state": "idle", "last_result": "success"]
            fields["runners"] = [runner, second.merging(changes) { _, new in new }]
            return try decodeCI(fields)
        }
        let quiet = try withRunner([:])
        check(quiet.displayTitle == "CI · idle for 3 h 49 min", "idle seconds round down to whole minutes")
        check(quiet.runners?.first?.detail == "idle for 3 h 49 min\nLast compile · success", "runner history")
        check(quiet.runners?.last?.detail == "idle\nLast run · success", "last result without job label")
        check(quiet.allowsShutdown, "past jobs and whitespace do not count as active jobs")
        let recent = try decodeCI(["state": "idle", "idle_s": 0, "ok_to_power_off": true, "runners": []])
        check(recent.displayTitle == "CI · idle for 0 min" && recent.allowsShutdown, "zero idle time")
        let active = try withRunner(["state": "running", "job": "test", "for_s": 59])
        check(active.runners?.last?.detail == "running for 0 min · test", "current job takes priority")
        check(!active.allowsShutdown, "active runner overrides aggregate")
        check(active.displayTitle == "CI · check runners", "conflicts must not advertise idle time")
        for changes: Object in [["state": "unknown"], ["job": "test"], ["for_s": -1]] {
            check(try !withRunner(changes).allowsShutdown, "runner conflicts must block shutdown")
        }
        for fields: Object in [
            ["state": "idle"], ["state": "idle", "ok_to_power_off": false],
            ["state": "running", "ok_to_power_off": true], ["state": "unknown", "ok_to_power_off": true],
            ["state": "idle", "ok_to_power_off": true, "idle_s": -1]
        ] {
            check(try !decodeCI(fields).allowsShutdown, "CI needs explicit, consistent idle evidence")
        }

        let minimal: Object = [
            "schema": "pi-stats.v1",
            "cpu": ["percent": 100],
            "memory": ["percent": 0, "used_bytes": 0, "total_bytes": 100],
            "disk": ["percent": 31, "used_bytes": 31, "total_bytes": 100]
        ]
        let required = try PiStats.decode(JSONSerialization.data(withJSONObject: minimal))
        check(columns(for: required).map(\.value) == ["100%", "—", "0%", "31%", "—"], "missing metrics")
        check(required.warning == nil, "no optional warnings")
        check(required.ci?.allowsShutdown != true, "absent CI gives no permission")
        let unknown = try PiStats.decode(variant(["gpu": ["percent": NSNull()], "new_field": true]))
        check(columns(for: unknown)[1].value == "—", "null GPU and extra field")
        let held = try PiStats.decode(variant(["guard": "hold", "temperature_c": 80]))
        check(held.warning == "Guard hold", "guard prioritised")
        let hot = try PiStats.decode(variant(["temperature_c": 75]))
        check(hot.warning == "High temperature", "high temperature threshold")
        let full = try PiStats.decode(variant(["disk": ["percent": 90, "used_bytes": 90, "total_bytes": 100]]))
        check(full.warning == "Low disk space", "low disk threshold")

        try reject(["schema": "pi-stats.v2"], "unsupported schema")
        try reject(["cpu": ["percent": 132]], "invalid CPU range")
        try reject(["gpu": ["percent": -1]], "invalid GPU range")
        try reject(["temperature_c": 151], "invalid temperature")
        try reject(["memory": ["percent": 0, "used_bytes": 0, "total_bytes": 0]], "zero capacity")
        try reject(["disk": ["percent": 100, "used_bytes": 101, "total_bytes": 100]], "capacity exceeded")
        try reject(["cpu": NSNull()], "null required field")
        try reject(["fan_detected": "true"], "optional field with the wrong type")
        try reject(["ci": ["runners": []]], "missing CI state")
        try reject(["ci": ["state": "idle", "idle_s": "20"]], "invalid idle duration")
        try reject(["top": [["name": "demo-process"]]], "missing process metrics")
        func process(cpu: Double, rss: Double) -> Object {
            ["top": [["name": "demo-process", "cpu_percent": cpu, "rss_mb": rss]]]
        }
        let multiCore = try PiStats.decode(variant(process(cpu: 150, rss: 0)))
        check(multiCore.top?.first?.cpuPercent == 150, "multi-core process and zero RSS")
        try reject(process(cpu: -1, rss: 0), "negative process CPU")
        try reject(process(cpu: 0, rss: -1), "negative RSS")
        try reject(process(cpu: Double(Int.max), rss: 0), "process CPU outside integer range")
        try reject(process(cpu: 0, rss: Double(Int.max)), "RSS outside integer range")

        let endpoint = try PiEndpoint("http://metrics.invalid:8099")
        check(endpoint.stats.absoluteString == "http://metrics.invalid:8099/stats.json", "stats route")
        let secure = try PiEndpoint(" https://metrics.invalid/ ")
        check(secure.stats.absoluteString == "https://metrics.invalid/stats.json", "HTTPS and trailing slash")
        for input in ["file:///tmp/x", "https://@metrics.invalid", "http://metrics.invalid/admin",
                      "http://metrics.invalid?q=command", "http://metrics.invalid/#fragment",
                      "http://metrics.invalid:99999", "http://metrics.invalid:0", ""] {
            check((try? PiEndpoint(input)) == nil, "invalid endpoint accepted")
        }
        print("\(count) PiStats assertions passed")
    }
}
