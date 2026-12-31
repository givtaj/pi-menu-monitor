import Foundation

/// The wire format of the existing Pi service. No shell commands or server changes.
struct PiStats: Decodable {
    struct CPU: Decodable { let percent: Double; let cores: Int?; let load: [Double]?; let mhz: Int? }
    struct GPU: Decodable { let percent: Double? }
    struct Capacity: Decodable { let percent: Double; let usedBytes: Int64; let totalBytes: Int64 }
    struct Throttle: Decodable { let now: [String]?; let sinceBoot: [String]? }
    struct Runner: Decodable {
        let name: String
        let state: String
        let forS: Int?
        let job: String?
        let lastJob: String?
        let lastResult: String?

        fileprivate var confirmsIdle: Bool {
            state == "idle" && nonblank(job) == nil && (forS ?? 0) >= 0
        }

        var detail: String {
            let status = stateWithDuration(state, seconds: forS)
            if let current = nonblank(job) { return "\(status) · \(current)" }
            guard state == "idle" else { return status }
            let previous = nonblank(lastJob)
            let result = nonblank(lastResult)
            guard previous != nil || result != nil else { return status }
            return "\(status)\nLast \(previous ?? "run")" + (result.map { " · \($0)" } ?? "")
        }
    }

    struct CI: Decodable {
        let state: String
        let idleS: Int?
        let okToPowerOff: Bool?
        let summary: String?
        let runners: [Runner]?

        private var runnersIdle: Bool { (runners ?? []).allSatisfy(\.confirmsIdle) }

        var displayTitle: String {
            guard state == "idle" else { return "CI · \(state)" }
            guard runnersIdle else { return "CI · check runners" }
            return "CI · " + stateWithDuration(state, seconds: idleS)
        }

        // This checks CI alone. Runner details are optional in pi-stats.v1,
        // but any supplied runner must agree with the aggregate idle state.
        var allowsShutdown: Bool {
            state == "idle" && okToPowerOff == true && (idleS ?? 0) >= 0 && runnersIdle
        }
    }
    struct Process: Decodable { let name: String; let cpuPercent: Double; let rssMb: Double }

    let schema: String
    let cpu: CPU
    let gpu: GPU?
    let memory: Capacity
    let disk: Capacity
    let temperatureC: Double?
    let fanRpm: Int?
    let fanDetected: Bool?
    let throttle: Throttle?
    let guardState: String?
    let uptimeS: Int?
    let canvas: String?
    let claudeSessions: Int?
    let ci: CI?
    let top: [Process]?

    enum CodingKeys: String, CodingKey {
        case schema, cpu, gpu, memory, disk, temperatureC, fanRpm, fanDetected, throttle, uptimeS, canvas, claudeSessions, ci, top
        case guardState = "guard"
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(Self.self, from: data)
        guard result.schema == "pi-stats.v1" else { throw MonitorError.unsupportedSchema }
        let values = [result.cpu.percent, result.memory.percent, result.disk.percent] + [result.gpu?.percent].compactMap { $0 }
        guard values.allSatisfy({ $0.isFinite && (0...100).contains($0) }),
              result.memory.totalBytes > 0, result.disk.totalBytes > 0,
              result.memory.usedBytes >= 0, result.disk.usedBytes >= 0,
              result.memory.usedBytes <= result.memory.totalBytes, result.disk.usedBytes <= result.disk.totalBytes else {
            throw MonitorError.invalidMetrics
        }
        if let temperature = result.temperatureC, !temperature.isFinite || !(-40...150).contains(temperature) { throw MonitorError.invalidMetrics }
        // A process can use multiple cores. Its percentage may exceed 100,
        // but both numbers must be safe to round and display as an Int.
        for process in result.top ?? [] {
            guard [process.cpuPercent, process.rssMb].allSatisfy({
                $0.isFinite && $0 >= 0 && $0 < Double(Int.max)
            }) else { throw MonitorError.invalidMetrics }
        }
        return result
    }

    var warning: String? {
        if guardState == "hold" { return "Guard hold" }
        if guardState == "off" { return "Guard off" }
        if temperatureC.map({ $0 >= 75 }) == true { return "High temperature" }
        if disk.percent >= 90 { return "Low disk space" }
        if ci?.state == "running" || ci?.okToPowerOff == false { return "CI active · keep Pi on" }
        return nil
    }
}

enum MonitorError: LocalizedError {
    case invalidEndpoint, unsupportedSchema, invalidMetrics, unsuccessfulResponse, tooLarge
    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return "Enter an HTTP or HTTPS base address, without credentials or a path."
        case .unsupportedSchema: return "The server did not return pi-stats.v1."
        case .invalidMetrics: return "The server returned invalid metrics."
        case .unsuccessfulResponse: return "The Pi did not return a successful HTTP response."
        case .tooLarge: return "The monitoring response is unexpectedly large."
        }
    }
}

struct PiEndpoint: Equatable {
    let base: URL
    init(_ raw: String) throws {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let c = URLComponents(string: text), let scheme = c.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/", c.port.map({ (1...65535).contains($0) }) ?? true,
              let url = c.url else { throw MonitorError.invalidEndpoint }
        base = url
    }
    var stats: URL { base.appendingPathComponent("stats.json") }
}

/// Derived presentation data: deliberately separate from transport and model state.
private func nonblank(_ text: String?) -> String? {
    guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    return trimmed
}

private func stateWithDuration(_ state: String, seconds: Int?) -> String {
    guard let seconds, seconds >= 0 else { return state }
    let hours = seconds / 3600
    let minutes = seconds / 60 % 60
    let duration = hours == 0 ? "\(minutes) min" : "\(hours) h \(minutes) min"
    return "\(state) for \(duration)"
}

struct MetricColumn: Equatable { let label: String; let value: String }
func percent(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))%" } ?? "—" }
func temperature(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))°" } ?? "—" }
func columns(for s: PiStats) -> [MetricColumn] {
    [MetricColumn(label: "CPU", value: percent(s.cpu.percent)), MetricColumn(label: "GPU", value: percent(s.gpu?.percent)),
     MetricColumn(label: "RAM", value: percent(s.memory.percent)), MetricColumn(label: "SD", value: percent(s.disk.percent)),
     MetricColumn(label: "TEMP", value: temperature(s.temperatureC))]
}
