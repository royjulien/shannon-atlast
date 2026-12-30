import dnssd
import Foundation
import Network

/// The short road: the same Wi-Fi. Nothing in between, so it's there at once.
public enum NearRoad {
    public static let service = "_shannon-phone._tcp"

    static var settings: NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 2
        tcp.connectionTimeout = 5
        let all = NWParameters(tls: nil, tcp: tcp) // everything in it is sealed (Pair)
        all.includePeerToPeer = false
        return all
    }
}

/// One end of a connection. On the main queue, as whoever uses it is.
@MainActor
public final class NearLine {
    public private(set) var isUp = false
    /// Which phone it is, once it has shown it has the key.
    public var pair: UUID?
    public var onParcel: ((Parcel) -> Void)?
    public var onUp: (() -> Void)?
    public var onEnd: (() -> Void)?

    private let connection: NWConnection
    private var unpacker = Unpacker()
    private var isOver = false
    /// Bytes given to the system that haven't left: a phone that went out of reach mustn't pile them up.
    private var leaving = 0

    public init(_ connection: NWConnection) { self.connection = connection }

    public convenience init(to endpoint: NWEndpoint) { self.init(NWConnection(to: endpoint, using: NearRoad.settings)) }

    public func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    self.isUp = true
                    self.onUp?()
                    self.read()
                case .failed, .cancelled: self.end()
                // No way there now: iCloud has it, and this is tried again.
                case .waiting: self.end()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    public var isBehind: Bool { leaving > 3_000_000 }

    /// Something big is still on its way.
    public var isBusy: Bool { leaving > 100_000 }

    public func send(_ parcel: Parcel) {
        guard isUp, !isOver, let data = try? Unpacker.pack(parcel) else { return }
        leaving += data.count
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
                self?.leaving -= data.count
                if error != nil { self?.end() }
            }
        })
    }

    public func end() {
        guard !isOver else { return }
        isOver = true
        isUp = false
        connection.cancel()
        onEnd?()
        (onParcel, onUp, onEnd) = (nil, nil, nil)
    }

    private func read() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, !self.isOver else { return }
                if let data, !data.isEmpty {
                    guard let parcels = self.unpacker.take(data) else { return self.end() }
                    for parcel in parcels { self.onParcel?(parcel) }
                }
                if isComplete || error != nil { self.end() } else { self.read() }
            }
        }
    }
}

/// The Mac's end: waits for phones on the Wi-Fi.
@MainActor
public final class NearHost {
    public var onLine: ((NearLine) -> Void)?
    /// macOS doesn't let it, or there's no network.
    public private(set) var problem: String?
    public private(set) var port: UInt16?
    private var listener: NWListener?
    private var again: Task<Void, Never>?
    private let isKnown: Bool
    private let wanted: UInt16?

    /// `announced`: phones find it by themselves. `port`: one that's always the same, for tests.
    public init(announced: Bool = true, port: UInt16? = nil) { isKnown = announced; wanted = port }

    public func start() {
        guard listener == nil else { return }
        let settings = NearRoad.settings
        settings.allowLocalEndpointReuse = true
        if !isKnown { settings.requiredInterfaceType = .loopback }
        guard let listener = try? wanted.flatMap({ NWEndpoint.Port(rawValue: $0) }).map({ try NWListener(using: settings, on: $0) }) ?? NWListener(using: settings) else { return retry() }
        // Not the Mac's name: anyone on the Wi-Fi can read it.
        if isKnown { listener.service = NWListener.Service(name: String(UUID().uuidString.prefix(8)), type: NearRoad.service) }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.onLine?(NearLine(connection)) }
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            MainActor.assumeIsolated {
                guard let self, let listener, listener === self.listener else { return }
                switch state {
                case .ready: (self.problem, self.port) = (nil, listener.port?.rawValue)
                case .waiting(let error): self.problem = error.localizedDescription
                case .failed(let error):
                    self.problem = error.localizedDescription
                    self.listener = nil
                    self.retry()
                default: break
                }
            }
        }
        self.listener = listener
        listener.start(queue: .main)
    }

    public func stop() {
        again?.cancel()
        listener?.cancel()
        (listener, port) = (nil, nil)
    }

    private func retry() {
        again?.cancel()
        again = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.start() }
        }
    }
}

/// The phone's end: looks for its Mac on the Wi-Fi, and keeps a line to it.
@MainActor
public final class NearFinder {
    public var onUp: ((NearLine) -> Void)?
    public var onDown: (() -> Void)?
    public private(set) var line: NearLine?
    /// iOS doesn't let it look: you said no, or haven't answered yet.
    public private(set) var isRefused = false

    /// The first thing said on a new line: who it is. Whoever answers with something sealed for this pair is its Mac.
    private let hello: () -> Parcel?
    private let accepts: (Parcel) -> Bool
    private var browser: NWBrowser?
    private var trying: [NearLine] = []
    private var found: Set<NWEndpoint> = []
    private var again: Task<Void, Never>?
    private let fixed: NWEndpoint?
    public var onParcel: ((Parcel) -> Void)?

    /// `at`: where it is, for tests; it's looked for otherwise.
    public init(at endpoint: NWEndpoint? = nil, hello: @escaping () -> Parcel?, accepts: @escaping (Parcel) -> Bool) {
        fixed = endpoint; self.hello = hello; self.accepts = accepts
    }

    public func start() {
        stop()
        if let fixed { found = [fixed]; return tryAll() }
        look()
    }

    private func look() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: NearRoad.service, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.found = Set(results.map(\.endpoint))
                if self.line == nil { self.tryAll() }
            }
        }
        // One that iOS stopped, or that lost its network, doesn't always go on by itself.
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, browser === self.browser else { return }
                switch state {
                case .ready: self.isRefused = false
                case .waiting(let error), .failed(let error):
                    if case .dns(let code) = error { self.isRefused = code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) } else { self.isRefused = false }
                    Task { [weak self, weak browser] in
                        try? await Task.sleep(for: .seconds(2))
                        guard let self, let browser, browser === self.browser else { return }
                        if case .ready = browser.state { return }
                        self.look()
                    }
                default: break
                }
            }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    public func stop() {
        again?.cancel()
        browser?.cancel()
        browser = nil
        found = []
        let lines = trying + [line].compactMap { $0 }
        (trying, line) = ([], nil)
        lines.forEach { $0.end() }
    }

    private func tryAll() {
        guard line == nil, trying.isEmpty else { return }
        for endpoint in found {
            let new = NearLine(to: endpoint)
            trying.append(new)
            new.onUp = { [weak self, weak new] in if let hello = self?.hello() { new?.send(hello) } }
            new.onParcel = { [weak self, weak new] parcel in
                guard let self, let new else { return }
                if self.line !== new {
                    guard self.line == nil, self.accepts(parcel) else { return }
                    self.line = new
                    self.trying.removeAll { $0 === new }
                    self.onUp?(new)
                }
                self.onParcel?(parcel)
            }
            new.onEnd = { [weak self, weak new] in
                guard let self else { return }
                self.trying.removeAll { $0 === new }
                if self.line === new { self.line = nil; self.onDown?() }
                self.tryAgain()
            }
            new.start()
        }
        // One that takes the line and says nothing isn't its Mac, or the Mac is asleep.
        tryAgain(after: 10)
    }

    private func tryAgain(after wait: TimeInterval = 3) {
        guard line == nil, browser != nil || fixed != nil else { return }
        again?.cancel()
        again = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            if self.line == nil { let old = self.trying; self.trying = []; old.forEach { $0.onEnd = nil; $0.end() }; self.tryAll() }
        }
    }
}
