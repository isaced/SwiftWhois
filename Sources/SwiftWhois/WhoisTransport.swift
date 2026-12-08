//
//  WhoisTransport.swift
//
//  Two rules a Whois query needs and a socket does not give it for free: a hop that stops
//  answering has to be cut off, and a reply that never ends has to be refused rather than
//  read into memory.
//

import Foundation

/// How long a query may take and how much it may return.
public struct WhoisConfiguration: Sendable {
    /// The time one hop is given to answer. Both hops of a lookup — the referral question and
    /// the registry question — get it.
    public var timeout: TimeInterval

    /// The largest reply that will be read. A truncated record would read as a domain with no
    /// registrar and no expiry date, so an oversized reply is refused rather than trimmed.
    public var maxResponseBytes: Int

    public init(timeout: TimeInterval = 10, maxResponseBytes: Int = 262_144) {
        self.timeout = timeout
        self.maxResponseBytes = maxResponseBytes
    }

    public static let `default` = WhoisConfiguration()
}

/// One request to one server.
public struct WhoisQuery: Sendable {
    /// The port a Whois server answers on.
    public static let standardPort: UInt16 = 43

    /// The host to connect to, e.g. whois.cnnic.cn
    public let server: String
    /// The port to connect to. Every registry is asked on 43; a test aims at a listener of its
    /// own so the socket path can be checked without an internet.
    public let port: UInt16
    /// The name to ask about, sent as a single line.
    public let request: String
    /// Reading stops here, and a reply that would pass it is refused.
    public let maxResponseBytes: Int

    public init(server: String, port: UInt16 = WhoisQuery.standardPort, request: String, maxResponseBytes: Int) {
        self.server = server
        self.port = port
        self.request = request
        self.maxResponseBytes = maxResponseBytes
    }
}

/// How a query reaches a server. The default opens a TCP connection to port 43; tests supply
/// a stub so the limits can be checked without a network.
public protocol WhoisTransport: Sendable {
    func send(_ query: WhoisQuery) async throws -> String
}

public enum WhoisError: Error, Equatable {
    /// The server neither answered nor closed within the time allowed.
    case timeout
    /// The reply passed the size limit, so nothing in it can be trusted to be complete.
    case responseTooLarge(limit: Int)
    /// The server resolves inside the user's own network, so it is not a public registry.
    case blockedAddress(String)
}

enum WhoisLimits {
    /// Refuses a reply the caller cannot have read whole.
    static func guardSize(_ reply: String, limit: Int) throws {
        guard reply.utf8.count > limit else { return }
        throw WhoisError.responseTooLarge(limit: limit)
    }

    /// Runs `body` with a deadline, cancelling it when the deadline is reached first.
    static func withTimeout<T: Sendable>(
        seconds: TimeInterval,
        _ body: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await body() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
                throw WhoisError.timeout
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}
