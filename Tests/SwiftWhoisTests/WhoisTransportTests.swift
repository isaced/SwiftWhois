//
//  WhoisTransportTests.swift
//
//  A query has to end: a server that accepts the connection and stays quiet must not leave
//  the caller waiting forever, and a reply that never ends must not be read into memory.
//

import XCTest
@testable import SwiftWhois

final class WhoisTransportTests: XCTestCase {
    /// Answers whatever the test hands it, so the timeout and size rules can be checked
    /// without a socket.
    private struct StubTransport: WhoisTransport {
        let reply: @Sendable (WhoisQuery) async throws -> String

        func send(_ query: WhoisQuery) async throws -> String {
            try await reply(query)
        }
    }

    private func configuration(
        timeout: TimeInterval = 5,
        maxResponseBytes: Int = 65_536
    ) -> WhoisConfiguration {
        WhoisConfiguration(timeout: timeout, maxResponseBytes: maxResponseBytes)
    }

    func testAQueryThatNeverAnswersIsCutOff() async {
        let hanging = StubTransport { _ in
            try await Task.sleep(nanoseconds: UInt64(60 * 1_000_000_000))
            return "late"
        }

        let started = Date()
        do {
            _ = try await SwiftWhois.lookup(
                domain: "example.com",
                server: "whois.example",
                transport: hanging,
                configuration: configuration(timeout: 0.2)
            )
            XCTFail("expected a timeout")
        } catch let error as WhoisError {
            XCTAssertEqual(error, .timeout)
        } catch {
            XCTFail("unexpected error \(error)")
        }
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertLessThan(elapsed, 2, "waited \(elapsed)s for a query cut off at 0.2s")
    }

    /// A reply over the cap is refused outright. A truncated record would read as a domain
    /// with no registrar and no expiry, which is a wrong answer rather than a missing one.
    func testAnOversizedReplyIsRefused() async {
        let big = StubTransport { _ in String(repeating: "x", count: 70_000) }

        do {
            _ = try await SwiftWhois.lookup(
                domain: "example.com",
                server: "whois.example",
                transport: big,
                configuration: configuration(maxResponseBytes: 65_536)
            )
            XCTFail("expected the reply to be refused")
        } catch let error as WhoisError {
            XCTAssertEqual(error, .responseTooLarge(limit: 65_536))
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testAReplyWithinTheCapIsKept() async throws {
        let reply = """
        Domain Name: example.com
        Registrar: Example Registrar, Inc.
        """
        let stub = StubTransport { _ in reply }

        let whois = try await SwiftWhois.lookup(
            domain: "example.com",
            server: "whois.example",
            transport: stub,
            configuration: configuration()
        )

        XCTAssertEqual(whois?.domainName, "example.com")
        XCTAssertEqual(whois?.registrar, "Example Registrar, Inc.")
    }

    /// The hop that asks IANA which server to use is a query like any other: a silent IANA
    /// server has to be cut off too, not left hanging in front of an unanswered question.
    func testADiscoveryQueryThatNeverAnswersIsCutOff() async {
        let hanging = StubTransport { _ in
            try await Task.sleep(nanoseconds: UInt64(60 * 1_000_000_000))
            return "late"
        }

        do {
            _ = try await SwiftWhois.lookup(
                domain: "example.com",
                transport: hanging,
                configuration: configuration(timeout: 0.2)
            )
            XCTFail("expected a timeout")
        } catch let error as WhoisError {
            XCTAssertEqual(error, .timeout)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }
}
