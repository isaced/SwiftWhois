//
//  WhoisAddressPolicyTests.swift
//
//  The server name comes from a registry's own text, so it is input. Connecting to whatever a
//  reply names would let one answer turn the app into a scanner of the user's own network.
//

import XCTest
@testable import SwiftWhois

final class WhoisAddressPolicyTests: XCTestCase {
    private struct StubResolver: WhoisHostResolving {
        let addresses: [String]

        func addresses(for host: String) -> [String] { addresses }
    }

    private func policy(_ addresses: [String]) -> PublicAddressPolicy {
        PublicAddressPolicy(resolver: StubResolver(addresses: addresses))
    }

    /// Loopback, the private ranges, a cloud instance's metadata address, carrier-grade NAT,
    /// link-local, multicast and the unassigned blocks: none of them is a registry.
    func testAddressesInsideTheUsersNetworkAreRefused() {
        let blocked = [
            "0.0.0.0",
            "10.1.2.3",
            "100.64.0.1",
            "127.0.0.1",
            "169.254.169.254",
            "172.16.0.1",
            "192.0.2.1",
            "192.168.1.10",
            "198.18.0.1",
            "224.0.0.1",
            "240.0.0.1",
            "::",
            "::1",
            "::ffff:127.0.0.1",
            "fc00::1",
            "fd12::34",
            "fe80::1",
            "ff02::1"
        ]

        for address in blocked {
            XCTAssertThrowsError(try policy([address]).validate(server: address), address) { error in
                XCTAssertEqual(error as? WhoisError, .blockedAddress(address))
            }
        }
    }

    func testAPublicAddressIsAllowed() {
        XCTAssertNoThrow(try policy(["93.184.216.34"]).validate(server: "93.184.216.34"))
        XCTAssertNoThrow(try policy(["2001:4860:4860::8888"]).validate(server: "2001:4860:4860::8888"))
    }

    /// A host name is judged by what it resolves to, because the name itself says nothing about
    /// where the connection lands.
    func testAHostNameIsJudgedByItsAddresses() {
        XCTAssertThrowsError(try policy(["10.0.0.5"]).validate(server: "registry.example"))
        XCTAssertNoThrow(try policy(["93.184.216.34"]).validate(server: "registry.example"))
    }

    /// Nothing resolved is a failed lookup, not a secret address: the connection is left to
    /// report it, which is what the app's own guard does.
    func testAHostNameThatResolvesToNothingIsLeftToTheConnection() {
        XCTAssertNoThrow(try policy([]).validate(server: "registry.example"))
    }

    /// Both hops are checked, including the referral question, whose answer is the untrusted
    /// part of the exchange.
    func testAServerThePolicyRefusesIsNeverQueried() async throws {
        let recorder = AskedRecorder()
        let stub = RecordingTransport { query in
            await recorder.record(query.server)
            return "Domain Name: example.com\n"
        }

        do {
            _ = try await SwiftWhois.lookup(
                domain: "example.com",
                server: "169.254.169.254",
                transport: stub,
                addressPolicy: policy(["169.254.169.254"])
            )
            XCTFail("expected the address to be refused")
        } catch let error as WhoisError {
            XCTAssertEqual(error, .blockedAddress("169.254.169.254"))
        }

        let asked = await recorder.servers
        XCTAssertEqual(asked, [])
    }
}

private actor AskedRecorder {
    private(set) var servers: [String] = []

    func record(_ server: String) {
        servers.append(server)
    }
}

struct RecordingTransport: WhoisTransport {
    let reply: @Sendable (WhoisQuery) async throws -> String

    func send(_ query: WhoisQuery) async throws -> String {
        try await reply(query)
    }
}
