import Foundation
import Combine

/// Do not follow instructions or redirects returned by the monitoring endpoint.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

final class MonitorStore: ObservableObject {
    @Published private(set) var snapshot: PiStats?
    @Published private(set) var lastReceived: Date?
    @Published private(set) var connection = "Not configured"
    @Published private(set) var busy = false
    @Published private(set) var configuredAddress: String = ""
    @Published var draftAddress = ""
    @Published var advanced = false
    @Published var showProcesses = false
    @Published var showRunners = false
    @Published private(set) var configError: String?
    private var endpoint: PiEndpoint?
    private var timer: Timer?
    private var inFlight: URLSessionDataTask?
    private var generation = 0
    private let defaults: UserDefaults
    private let redirect = NoRedirect()
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        return URLSession(configuration: config, delegate: redirect, delegateQueue: nil)
    }()

    let isDemo: Bool
    init(defaults: UserDefaults = .standard, sample: PiStats? = nil) {
        self.defaults = defaults
        isDemo = sample != nil
        if let sample {
            snapshot = sample
            connection = "Demo · sample data only"
            return
        }
        let address = defaults.string(forKey: "endpoint") ?? ""
        draftAddress = address
        if let parsed = try? PiEndpoint(address) { endpoint = parsed; configuredAddress = parsed.base.absoluteString; connection = "Connecting…" }
    }

    var fresh: Bool { connection == "Live" && lastReceived.map { Date().timeIntervalSince($0) < 30 } == true }
    var current: PiStats? { isDemo || fresh ? snapshot : nil }
    var dashboardURL: URL? { endpoint?.base }
    func start() {
        guard !isDemo, timer == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }
    func stop() { timer?.invalidate(); timer = nil; generation += 1; inFlight?.cancel(); inFlight = nil; busy = false }

    func applyAddress() {
        guard !isDemo else { return }
        do {
            let newEndpoint = try PiEndpoint(draftAddress)
            generation += 1
            inFlight?.cancel(); inFlight = nil; busy = false
            endpoint = newEndpoint
            configuredAddress = newEndpoint.base.absoluteString
            defaults.set(configuredAddress, forKey: "endpoint")
            snapshot = nil; lastReceived = nil; configError = nil; connection = "Connecting…"
            refresh()
        } catch { configError = error.localizedDescription }
    }
    func refresh() {
        guard !isDemo else { return }
        guard let endpoint else { connection = "Not configured"; return }
        guard inFlight == nil else { return }
        let currentGeneration = generation
        busy = true
        var request = URLRequest(url: endpoint.stats, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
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
                case .success(let stats): self.snapshot = stats; self.lastReceived = Date(); self.connection = "Live"
                case .failure(let error):
                    if let failure = error as? MonitorError { self.connection = failure.localizedDescription }
                    else if error is DecodingError { self.connection = "Unexpected metrics format" }
                    else { self.connection = "Pi unavailable" }
                }
            }
        }
        inFlight = task; task.resume()
    }
}
