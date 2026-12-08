//
//  SwiftWhoisNetwork.swift
//
//
//  Created by isaced on 2023/12/20.
//

import Foundation
import Network

/// The real transport: a TCP connection to port 43, read until the server closes.
public struct NetworkTransport: WhoisTransport {
    /// One read asks for this much. A reply is assembled from as many reads as it needs.
    static let readChunkBytes = 32_768

    public init() {}

    public func send(_ query: WhoisQuery) async throws -> String {
        let connection = NWConnection(
            host: NWEndpoint.Host(query.server),
            port: NWEndpoint.Port(integerLiteral: query.port),
            using: .tcp
        )
        // Everything about one attempt is touched on this one serial queue, which is what lets
        // the class below skip locking and what makes the first result win.
        let queue = DispatchQueue(label: "com.swiftwhois.transport")
        let attempt = Attempt(limit: query.maxResponseBytes)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                func settle(_ result: Result<String, Error>) {
                    queue.async {
                        guard attempt.claim() else { return }
                        connection.cancel()
                        continuation.resume(with: result)
                    }
                }

                /// A reply arrives in pieces, so nothing is handed back until the server says it
                /// is done: a record cut short reads as a domain with no registrar in it.
                func receive() {
                    connection.receive(
                        minimumIncompleteLength: 1,
                        maximumLength: min(Self.readChunkBytes, max(query.maxResponseBytes, 1))
                    ) { data, _, isComplete, error in
                        queue.async {
                            if attempt.settled { return }
                            if let error {
                                settle(.failure(error))
                                return
                            }
                            do {
                                if let data, !data.isEmpty { try attempt.append(data) }
                            } catch {
                                settle(.failure(error))
                                return
                            }
                            if isComplete {
                                settle(.success(attempt.text))
                            } else {
                                receive()
                            }
                        }
                    }
                }

                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        let payload = Data((query.request + "\r\n").utf8)
                        connection.send(content: payload, completion: .contentProcessed { error in
                            if let error {
                                settle(.failure(error))
                            } else {
                                receive()
                            }
                        })
                    case .failed(let error):
                        settle(.failure(error))
                    case .waiting(let error):
                        settle(.failure(error))
                    case .cancelled:
                        settle(.failure(CancellationError()))
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
            }
        } onCancel: {
            connection.cancel()
        }
    }
}

/// The bytes of one reply, and whether anything is still waiting to hear about them.
private final class Attempt: @unchecked Sendable {
    /// Confined to the transport's serial queue, so these need no lock.
    private var isSettled = false
    private var received = Data()
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    /// Takes the single result this attempt may produce.
    func claim() -> Bool {
        if isSettled { return false }
        isSettled = true
        return true
    }

    var settled: Bool { isSettled }

    func append(_ data: Data) throws {
        guard received.count + data.count <= limit else {
            throw WhoisError.responseTooLarge(limit: limit)
        }
        received.append(data)
    }

    var text: String {
        String(decoding: received, as: UTF8.self)
    }
}
