//
//  SwiftWhoisTests.swift
//
//
//  Created by isaced on 2023/12/20.
//

import XCTest
@testable import SwiftWhois

/// These put questions to real registries, so they stay off unless asked for: a registry
/// having a bad day is not a library bug, and a suite that hangs on one is not a suite.
/// Set `SWIFTWHOIS_NETWORK_TESTS=1` to run them.
final class SwiftWhoisLiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SWIFTWHOIS_NETWORK_TESTS"] == "1",
            "set SWIFTWHOIS_NETWORK_TESTS=1 to query live registries"
        )
    }

    func testFindWhoisServer() async throws {
        let whoisServer = try await SwiftWhois.findWhoisServer(for: "google.com")
        XCTAssertEqual(whoisServer, "whois.verisign-grs.com")
    }

    func testIANAQuery() async throws {
        let response = try await SwiftWhois.queryIANA(for: "google.com")
        XCTAssertTrue(response.hasPrefix("% IANA WHOIS server"))
    }

    func testComQuery() async throws {
        let whoisInfo = try await SwiftWhois.lookup(domain: "google.com")
        XCTAssertEqual(whoisInfo?.domainName?.lowercased(), "google.com")
        XCTAssertEqual(whoisInfo?.registrar?.lowercased(), "markmonitor inc.")
        XCTAssertNotNil(whoisInfo?.expiresAt)
        XCTAssertTrue((whoisInfo?.nameServers?.count ?? 0) > 0)
    }

    func testCnQuery() async throws {
        let whoisInfo = try await SwiftWhois.lookup(domain: "google.cn")
        XCTAssertEqual(whoisInfo?.domainName?.lowercased(), "google.cn")
        XCTAssertNotNil(whoisInfo?.expiresAt, "CNNIC dates must parse: \(whoisInfo?.expirationDate ?? "nil")")
    }

    func testChineseDomainQuery() async throws {
        let whoisInfo = try await SwiftWhois.lookup(domain: "你好.中国")
        XCTAssertEqual(whoisInfo?.domainName?.lowercased(), "你好.中国")
    }

    func testWrongDomainQuery() async throws {
        let whoisInfo = try await SwiftWhois.lookup(domain: "abc.defghijkerror")
        XCTAssertNil(whoisInfo)
    }
}

/// The socket path itself, with the limits switched down so a stall cannot hang the run.
final class LiveNetworkTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SWIFTWHOIS_NETWORK_TESTS"] == "1",
            "set SWIFTWHOIS_NETWORK_TESTS=1 to query live registries"
        )
    }

    func testASocketAssemblesAReplyLongerThanOneRead() async throws {
        let reply = try await SwiftWhois.ask(
            "whois.verisign-grs.com",
            domain: "google.com",
            transport: NetworkTransport(),
            configuration: WhoisConfiguration(timeout: 20, maxResponseBytes: 262_144)
        )

        XCTAssertTrue(reply.contains("Domain Name: GOOGLE.COM"))
        XCTAssertTrue(reply.contains("Registry Expiry Date:"), "a short reply means a read was dropped")
    }

    /// A port that accepts and says nothing must be cut off, not waited on. The address is one
    /// no registry holds, so the policy that would refuse it is switched off for the test.
    func testAServerThatNeverAnswersIsCutOff() async throws {
        let started = Date()
        do {
            _ = try await SwiftWhois.ask(
                "10.255.255.1",
                domain: "example.com",
                transport: NetworkTransport(),
                configuration: WhoisConfiguration(timeout: 2),
                addressPolicy: UncheckedAddressPolicy()
            )
            XCTFail("expected a timeout")
        } catch let error as WhoisError {
            XCTAssertEqual(error, .timeout)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }
}
