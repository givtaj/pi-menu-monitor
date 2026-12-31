import Foundation
import Combine

/// Do not follow instructions or redirects returned by the monitoring endpoint.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

final class MonitorStore: ObservableObject {
    enum ShutdownPhase { case idle, confirming, checking, sending, sent, unconfirmed }
    typealias SendShutdown = (String, @escaping (Bool) -> Void) -> Void

    @Published private(set) var snapshot: PiStats?
    @Published private(set) var lastReceived: Date?
    @Published private(set) var connection = "Not configured"
    @Published private(set) var busy = false
    @Published private(set) var configuredAddress: String = ""
    @Published var draftAddress = ""
    @Published var advanced = false
    @Published var showProcesses = false
    @Published var showRunners = false
    @Published var showShutdown = false {
        didSet { if !showShutdown { cancelShutdown(); draftDestination = "" } }
    }
    @Published var draftDestination = ""
    @Published private(set) var shutdownDestination: String?
    @Published private(set) var shutdownPhase: ShutdownPhase = .idle
    @Published private(set) var shutdownMessage: String?
    @Published private(set) var configError: String?
    private var endpoint: PiEndpoint?
    private var timer: Timer?
    private var inFlight: URLSessionDataTask?
    private var generation = 0
    private let defaults: UserDefaults
    private let session: URLSession
    private let sendShutdown: SendShutdown
    private let now: () -> Date
    private let recheckDelay: TimeInterval
    private static let shutdownKey = "shutdownSSH"

    let isDemo: Bool
    init(defaults: UserDefaults = .standard, sample: PiStats? = nil,
         config: URLSessionConfiguration = .ephemeral, now: @escaping () -> Date = Date.init,
         recheckDelay: TimeInterval = 2.1,
         sendShutdown: @escaping SendShutdown = ShutdownSSH.run) {
        self.defaults = defaults
        self.sendShutdown = sendShutdown
        self.now = now
        self.recheckDelay = recheckDelay
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        isDemo = sample != nil
        if let sample {
            snapshot = sample
            connection = "Demo · sample data only"
            return
        }
        let address = defaults.string(forKey: "endpoint") ?? ""
        draftAddress = address
        if let parsed = try? PiEndpoint(address) {
            endpoint = parsed
            configuredAddress = parsed.base.absoluteString
            connection = "Connecting…"
            if let saved = defaults.dictionary(forKey: Self.shutdownKey),
               saved["endpoint"] as? String == configuredAddress,
               let target = saved["destination"] as? String, ShutdownSSH.validDestination(target) {
                shutdownDestination = target
            }
        }
    }

    var fresh: Bool { connection == "Live" && lastReceived.map { (0..<30).contains(now().timeIntervalSince($0)) } == true }
    var current: PiStats? { isDemo || fresh ? snapshot : nil }
    var dashboardURL: URL? { endpoint?.base }
    func start() {
        guard !isDemo, timer == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }
    func stop() {
        timer?.invalidate(); timer = nil
        showShutdown = false
        cancelFetch()
    }

    private func cancelFetch() {
        generation += 1
        inFlight?.cancel()
        inFlight = nil
        busy = false
    }

    func applyAddress() {
        guard !isDemo, shutdownPhase != .sending else { return }
        do {
            let newEndpoint = try PiEndpoint(draftAddress)
            showShutdown = false
            if newEndpoint != endpoint { disableShutdown() }
            cancelFetch()
            endpoint = newEndpoint
            configuredAddress = newEndpoint.base.absoluteString
            defaults.set(configuredAddress, forKey: "endpoint")
            snapshot = nil; lastReceived = nil; configError = nil; connection = "Connecting…"
            refresh()
        } catch { configError = error.localizedDescription }
    }
    // The local setting is scoped to one metrics endpoint. No response field
    // can supply an SSH target or initiate a shutdown.
    func enableShutdown() {
        guard !isDemo, fresh, shutdownDestination == nil, shutdownPhase == .idle,
              ShutdownSSH.validDestination(draftDestination) else { return }
        defaults.set(["endpoint": configuredAddress, "destination": draftDestination], forKey: Self.shutdownKey)
        shutdownDestination = draftDestination
        draftDestination = ""
        shutdownMessage = nil
    }

    func disableShutdown() {
        guard !isDemo, shutdownPhase != .sending else { return }
        cancelShutdown()
        defaults.removeObject(forKey: Self.shutdownKey)
        shutdownDestination = nil
        draftDestination = ""
        shutdownPhase = .idle
        shutdownMessage = nil
    }

    var shutdownBlock: String? {
        guard !isDemo, let stats = current else { return "Waiting for live readings." }
        if stats.guardState == "hold" { return "Pi guard is on hold. Keep the Pi on." }
        guard let ci = stats.ci else { return "CI status is unavailable." }
        if ci.state == "running" { return "A CI job is running. Keep the Pi on." }
        return ci.allowsShutdown ? nil : "CI has not confirmed that all jobs are idle."
    }

    func beginShutdown() {
        guard showShutdown, shutdownPhase == .idle, shutdownDestination != nil,
              !busy, shutdownBlock == nil else { return }
        shutdownMessage = nil
        shutdownPhase = .confirming
    }

    func cancelShutdown() {
        if shutdownPhase == .checking { cancelFetch() }
        if shutdownPhase == .confirming || shutdownPhase == .checking { shutdownPhase = .idle }
    }

    func confirmShutdown() {
        guard showShutdown, shutdownPhase == .confirming, !busy,
              let target = shutdownDestination, shutdownBlock == nil else { return }
        shutdownPhase = .checking
        fetch(checking: target)
    }

    func refresh() { fetch(checking: nil) }

    private func fetch(checking target: String?) {
        guard !isDemo else { return }
        guard let endpoint else { connection = "Not configured"; return }
        guard inFlight == nil else { return }
        let currentGeneration = generation
        busy = true
        var request = URLRequest(url: endpoint.stats, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if target != nil { request.setValue("no-cache", forHTTPHeaderField: "Cache-Control") }
        let started = now()
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            let result: Result<PiStats, Error> = Result {
                if let error { throw error }
                guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode), let data else { throw MonitorError.unsuccessfulResponse }
                guard data.count <= 256 * 1024 else { throw MonitorError.tooLarge }
                return try PiStats.decode(data)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.inFlight = nil; self.busy = false
                switch result {
                case .success(let stats): self.snapshot = stats; self.lastReceived = self.now(); self.connection = "Live"
                case .failure(let error):
                    if let failure = error as? MonitorError { self.connection = failure.localizedDescription }
                    else if error is DecodingError { self.connection = "Unexpected metrics format" }
                    else { self.connection = "Pi unavailable" }
                }
                if let target {
                    self.finishShutdownCheck(target, started: started)
                } else if self.shutdownPhase == .confirming && self.shutdownBlock != nil {
                    self.cancelShutdown()
                }
            }
        }
        inFlight = task
        if target != nil {
            // Some monitors share a snapshot for two seconds. Reserve the request
            // slot so a polling tick cannot replace the final check during this wait.
            DispatchQueue.main.asyncAfter(deadline: .now() + recheckDelay) { [weak self, weak task] in
                guard let self, let task, self.inFlight === task else { return }
                task.resume()
            }
        } else {
            task.resume()
        }
    }

    private func finishShutdownCheck(_ target: String, started: Date) {
        guard shutdownPhase == .checking else { return } // Cancelled while the request was in flight.
        guard showShutdown, shutdownDestination == target, shutdownBlock == nil,
              (0..<6).contains(now().timeIntervalSince(started)) else {
            shutdownPhase = .idle
            shutdownMessage = "Shutdown cancelled. The final status check did not pass."
            return
        }
        shutdownPhase = .sending
        sendShutdown(target) { [weak self] accepted in
            self?.shutdownPhase = accepted ? .sent : .unconfirmed
        }
    }

    func acknowledgeShutdown() {
        if shutdownPhase == .sent || shutdownPhase == .unconfirmed { shutdownPhase = .idle }
    }
}
