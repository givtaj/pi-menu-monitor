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

        let minimal: Object = [
            "schema": "pi-stats.v1",
            "cpu": ["percent": 100],
            "memory": ["percent": 0, "used_bytes": 0, "total_bytes": 100],
            "disk": ["percent": 31, "used_bytes": 31, "total_bytes": 100]
        ]
        let required = try PiStats.decode(JSONSerialization.data(withJSONObject: minimal))
        check(columns(for: required).map(\.value) == ["100%", "—", "0%", "31%", "—"], "missing metrics")
        check(required.warning == nil, "no optional warnings")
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
