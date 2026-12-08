//
//  NetworkTransportTests.swift
//
//  The socket path is where the two failures that mattered came from: a reply that arrives in
//  pieces and gets cut short, and a server that accepts a connection and then has nothing to
//  say. A local listener reproduces both without an internet.
//

import Network
import XCTest
@testable import SwiftWhois

final class NetworkTransportTests: XCTestCase {
    /// Answers a whois question however the test needs, on a port of its own.
    private final class Sink: @unchecked Sendable {
        enum Behavior {
            case parts([String])
            case silence
        }

        private let queue = DispatchQueue(label: "swiftwhois.sink")
        private let listener: NWListener
        private let behavior: Behavior
        private var openedPort: UInt16 = 0
        private var trouble: Error?
        private var heard = ""

        init(behavior: Behavior) throws {
            self.behavior = behavior
            self.listener = try NWListener(using: .tcp)
        }

        /// Opens the listener and returns the port it landed on.
        func start() throws -> UInt16 {
            let ready = DispatchSemaphore(value: 0)
            listener.newConnectionHandler = { [weak self] connection in
                self?.queue.async { self?.serve(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.queue.async {
                        self.openedPort = self.listener.port?.rawValue ?? 0
                        ready.signal()
                    }
                case .failed(let error):
                    self.queue.async {
                        self.trouble = error
                        ready.signal()
                    }
                default:
                    break
                }
            }
            listener.start(queue: queue)
            XCTAssertEqual(ready.wait(timeout: .now() + 5), .success, "the listener never came up")
            if let trouble = queue.sync(execute: { self.trouble }) { throw trouble }
            return queue.sync { openedPort }
        }

        func stop() {
            listener.cancel()
        }

        /// What arrived on the wire, so the question itself can be checked.
        var request: String {
            queue.sync { heard }
        }

        private func serve(_ connection: NWConnection) {
            connection.stateUpdateHandler = { state in
                guard case .ready = state else { return }
                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                    self.queue.async {
                        if let data { self.heard += String(decoding: data, as: UTF8.self) }
                        switch self.behavior {
                        case .silence:
                            break
                        case .parts(let chunks):
                            self.send(chunks, over: connection)
                        }
                    }
                }
            }
            connection.start(queue: queue)
        }

        private func send(_ chunks: [String], over connection: NWConnection) {
            guard let head = chunks.first else {
                connection.cancel()
                return
            }
            connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in
                self.queue.asyncAfter(deadline: .now() + 0.05) {
                    self.send(Array(chunks.dropFirst()), over: connection)
                }
            })
        }
    }

    private func query(port: UInt16, maxResponseBytes: Int = 65_536) -> WhoisQuery {
        WhoisQuery(server: "127.0.0.1", port: port, request: "example.com", maxResponseBytes: maxResponseBytes)
    }

    /// A record the server splits across writes has to arrive whole: the first read alone
    /// carries no expiry date, which reads as a domain without one.
    func testAReplyThatArrivesInPiecesIsAssembled() async throws {
        let sink = try Sink(behavior: .parts([
            "Domain Name: example.com\n",
            "Registrar: Example Registrar, Inc.\n"
        ]))
        let port = try sink.start()
        defer { sink.stop() }

        let reply = try await NetworkTransport().send(query(port: port))

        XCTAssertEqual(reply, "Domain Name: example.com\nRegistrar: Example Registrar, Inc.\n")
        XCTAssertEqual(sink.request, "example.com\r\n", "a query without the line ending is one no server answers")
    }

    func testAServerThatAcceptsAndStaysQuietIsCutOff() async throws {
        let sink = try Sink(behavior: .silence)
        let port = try sink.start()
        defer { sink.stop() }

        let started = Date()
        do {
            _ = try await WhoisLimits.withTimeout(seconds: 0.5) {
                try await NetworkTransport().send(self.query(port: port))
            }
            XCTFail("expected a timeout")
        } catch let error as WhoisError {
            XCTAssertEqual(error, .timeout)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testAReplyPastTheCapIsRefusedAtTheSocket() async throws {
        let sink = try Sink(behavior: .parts([String(repeating: "x", count: 4096)]))
        let port = try sink.start()
        defer { sink.stop() }

        do {
            _ = try await NetworkTransport().send(query(port: port, maxResponseBytes: 1_024))
            XCTFail("expected the reply to be refused")
        } catch let error as WhoisError {
            XCTAssertEqual(error, .responseTooLarge(limit: 1_024))
        }
    }
}
