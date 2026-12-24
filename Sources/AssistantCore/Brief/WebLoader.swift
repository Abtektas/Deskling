import Foundation

public enum FeedError: Error, Equatable, LocalizedError {
    case notSecure, notPublic, otherSite, badStatus(Int), tooLarge, notAFeed, noConnection, tooSlow

    public var errorDescription: String? {
        switch self {
        case .notSecure: String(localized: "Enter an address that starts with https://.")
        case .notPublic: String(localized: "This address is not on the public internet.")
        case .otherSite: String(localized: "This address leads to another website. Enter the feed's own address.")
        case .badStatus(let status): String(localized: "The website answered with error \(status).")
        case .tooLarge: String(localized: "This feed is too large.")
        case .notAFeed: String(localized: "This address is not an RSS or Atom feed.")
        case .noConnection: String(localized: "Couldn't connect to this website.")
        case .tooSlow: String(localized: "This feed takes too long to read.")
        }
    }
}

/// The app's only network code. It sends no cookies, credentials or identifiers, and reaches only the public
/// website of a source that the user chose, never another site or a device on the local network.
public struct WebLoader: Sendable {
    public enum Kind: Sendable, Equatable {
        case feed
        /// An article page. Its address comes from a feed, so it has to be on the feed's own website.
        case page(of: URL)
    }

    static let maxFeedBytes = 2_000_000
    /// The page's summary is near the top, so the rest is not read.
    static let maxPageBytes = 100_000

    var resolve: @Sendable (String) async -> [String] = Self.addresses
    var protocols: [URLProtocol.Type] = []

    public init() {}

    public func load(_ url: URL, as kind: Kind) async throws -> Data {
        if case .page(let feed) = kind, !Self.isSameSite(url, feed) { throw FeedError.otherSite }
        try await check(url)
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = kind == .feed ? 10 : 5
        settings.timeoutIntervalForResource = kind == .feed ? 20 : 8
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        // The default would list the user's languages.
        settings.httpAdditionalHeaders = ["Accept-Language": "*"]
        if !protocols.isEmpty { settings.protocolClasses = protocols }
        let download = Download(loader: self, url: url, kind: kind)
        let session = URLSession(configuration: settings, delegate: download, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return try await download.run(in: session)
    }

    /// Checks the address, and every network address that its name stands for right now.
    func check(_ url: URL) async throws {
        guard Self.isPlain(url), let host = Self.host(url) else { throw FeedError.notSecure }
        let localNames = [".local", ".localhost", ".internal", ".lan", ".home.arpa"]
        guard host.contains("."), !localNames.contains(where: host.hasSuffix) else { throw FeedError.notPublic }
        let addresses = await resolve(host)
        try Task.checkCancellation()
        guard !addresses.isEmpty else { throw FeedError.noConnection }
        guard addresses.allSatisfy(Self.isPublic) else { throw FeedError.notPublic }
    }

    /// An https address without a user name, which could pose as the host: "https://bank.example@evil.example".
    static func isPlain(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.user() == nil && url.password() == nil && url.port ?? 443 == 443 && host(url) != nil
    }

    static func host(_ url: URL) -> String? {
        var host = url.host()?.lowercased() ?? ""
        if host.hasSuffix(".") { host.removeLast() }
        return host.isEmpty ? nil : host
    }

    /// The same host name, with or without "www.". Stricter than comparing domains, which needs a list of
    /// the endings under which strangers can register names.
    static func isSameSite(_ first: URL, _ second: URL) -> Bool {
        let hosts = [first, second].map { host($0).map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } }
        return hosts[0] != nil && hosts[0] == hosts[1]
    }

    /// False for this Mac, local networks, reserved ranges and anything that is not an address.
    static func isPublic(_ address: String) -> Bool {
        var v4 = in_addr(), v6 = in6_addr()
        if inet_pton(AF_INET, address, &v4) == 1 { return isPublic(v4: withUnsafeBytes(of: v4) { Array($0) }) }
        guard inet_pton(AF_INET6, address, &v6) == 1 else { return false }
        let bytes = withUnsafeBytes(of: v6) { Array($0) }
        // An IPv4 address inside IPv6: mapped, or translated by the network (64:ff9b::/96).
        if bytes.prefix(12) == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF] || bytes.prefix(12) == [0, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0] {
            return isPublic(v4: Array(bytes.suffix(4)))
        }
        // Only 2000::/3 is public. Left out of it: 2001::/23 and 2002::/16 (tunnels), and documentation ranges.
        guard bytes[0] & 0xE0 == 0x20 else { return false }
        if bytes[0] == 0x20 && bytes[1] == 0x01 { return bytes[2] >= 2 && !(bytes[2] == 0x0D && bytes[3] == 0xB8) }
        return !(bytes[0] == 0x20 && bytes[1] == 0x02) && !(bytes[0] == 0x3F && bytes[1] == 0xFF)
    }

    private static func isPublic(v4 b: [UInt8]) -> Bool {
        switch (b[0], b[1], b[2]) {
        case (0, _, _), (10, _, _), (127, _, _), (169, 254, _), (192, 168, _), (224..., _, _): false
        case (100, 64...127, _), (172, 16...31, _), (198, 18...19, _): false
        case (192, 0, 0), (192, 0, 2), (192, 88, 99), (198, 51, 100), (203, 0, 113): false
        default: true
        }
    }

    /// Asks the system's resolver, which also turns forms such as "0x7f.1" into an address.
    private static func addresses(of host: String) async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
                hints.ai_socktype = SOCK_STREAM
                defer { if let list { freeaddrinfo(list) } }
                guard getaddrinfo(host, "443", &hints, &list) == 0 else { return continuation.resume(returning: []) }
                let found = sequence(first: list) { $0?.pointee.ai_next }.prefix { $0 != nil }.compactMap { entry -> String? in
                    guard let info = entry?.pointee else { return nil }
                    var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    guard getnameinfo(info.ai_addr, info.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0
                    else { return "unknown" }
                    return String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
                }
                continuation.resume(returning: found)
            }
        }
    }
}

/// One download with its limits. All callbacks come on the session's own serial queue.
private final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let loader: WebLoader
    private let url: URL
    private let kind: WebLoader.Kind
    private var data = Data()
    private var failure: FeedError?
    private var isComplete = false
    private var continuation: CheckedContinuation<Data, any Error>?

    init(loader: WebLoader, url: URL, kind: WebLoader.Kind) {
        (self.loader, self.url, self.kind) = (loader, url, kind)
    }

    func run(in session: URLSession) async throws -> Data {
        let task = session.dataTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                continuation = $0
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    private func stop(_ task: URLSessionTask, _ error: FeedError) {
        failure = failure ?? error
        task.cancel()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        do {
            guard let target = request.url, WebLoader.isSameSite(target, url) else { throw FeedError.otherSite }
            try await loader.check(target)
            return request
        } catch {
            stop(task, error as? FeedError ?? .noConnection)
            return nil
        }
    }

    func urlSession(_ session: URLSession, dataTask task: URLSessionDataTask, didReceive response: URLResponse) async
        -> URLSession.ResponseDisposition {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 { stop(task, .badStatus(status)) }
        if kind == .feed && response.expectedContentLength > Int64(WebLoader.maxFeedBytes) { stop(task, .tooLarge) }
        return failure == nil ? .allow : .cancel
    }

    func urlSession(_ session: URLSession, dataTask task: URLSessionDataTask, didReceive part: Data) {
        guard failure == nil, !isComplete else { return }
        data.append(part)
        if kind == .feed {
            if data.count > WebLoader.maxFeedBytes { stop(task, .tooLarge) }
        } else if data.count >= WebLoader.maxPageBytes {
            data = data.prefix(WebLoader.maxPageBytes)
            isComplete = true
            task.cancel()
        }
    }

    /// The name was checked before connecting, but could have changed since. Then the answer is thrown away.
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        for part in metrics.transactionMetrics where !part.isProxyConnection {
            if let address = part.remoteAddress, !WebLoader.isPublic(address) { failure = .notPublic }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let failure { continuation?.resume(throwing: failure) }
        else if error == nil || isComplete { continuation?.resume(returning: data) }
        else if (error as? URLError)?.code == .cancelled { continuation?.resume(throwing: CancellationError()) }
        else { continuation?.resume(throwing: FeedError.noConnection) }
        continuation = nil
    }
}
