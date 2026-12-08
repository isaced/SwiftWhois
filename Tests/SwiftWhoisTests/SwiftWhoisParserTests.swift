//
//  SwiftWhoisParserTest.swift
//
//
//  Created by isaced on 2023/12/20.
//

import XCTest
@testable import SwiftWhois

final class SwiftWhoisParserTests: XCTestCase {
    func testExtractWhoisServer() throws {
        let whoisServer = SwiftWhoisParser.extractWhoisServer(from: """

whois:        whois.verisign-grs.com

status:       ACTIVE
""")
        XCTAssert(whoisServer == "whois.verisign-grs.com")
    }

    /// IANA points at a TLD's server with `refer:`. Reading only `whois:` left every suffix
    /// outside the built-in cache with no server found, which looked like a name that could not
    /// be checked rather than a registry that was never asked.
    func testExtractWhoisServerFromAReferralLine() throws {
        let server = try XCTUnwrap(SwiftWhoisParser.extractWhoisServer(from: """
        % IANA WHOIS server
        % for more information on IANA, visit http://www.iana.org
        % This query returned 1 object

        refer:        whois.cnnic.cn

        domain:       CN

        organisation: China Internet Network Information Center (CNNIC)
        """))

        XCTAssertEqual(server, "whois.cnnic.cn")
    }

    /// Comment lines and web addresses carry the same keys in prose. Following one of those
    /// would open a socket to a host the registry never named.
    func testReferralReadingSkipsCommentsAndWebAddresses() {
        XCTAssertNil(SwiftWhoisParser.extractWhoisServer(from: """
        % refer: whois.example.com
        web: https://www.iana.org/domains/root/db/xxx
        """))
        XCTAssertNil(SwiftWhoisParser.extractWhoisServer(from: "whois:\n"))
        XCTAssertNil(SwiftWhoisParser.extractWhoisServer(from: ""))
    }

    /// An answer with a trailing dot or in capitals is still the same host.
    func testReferralValueIsNormalised() throws {
        XCTAssertEqual(SwiftWhoisParser.extractWhoisServer(from: "refer: WHOIS.Example.COM."), "whois.example.com")
    }
    func testWhoisParse() throws {
        let whoisResponse = """
        Domain Name: GOOGLE.COM
        Registry Domain ID: 2138514_DOMAIN_COM-VRSN
        Registrar WHOIS Server: whois.markmonitor.com
        Registrar URL: http://www.markmonitor.com
        Updated Date: 2019-09-09T15:39:04Z
        Creation Date: 1997-09-15T04:00:00Z
        Registry Expiry Date: 2028-09-14T04:00:00Z
        Registrar: MarkMonitor Inc.
        Name Server: NS1.GOOGLE.COM
        Name Server: NS2.GOOGLE.COM
        """

        let whoisInfo = SwiftWhoisParser.parseWhoisResponse(whoisResponse)
        XCTAssert(whoisInfo.domainName?.lowercased() == "google.com")
        XCTAssert(whoisInfo.registrar?.lowercased() == "markmonitor inc.")
        XCTAssert(whoisInfo.creationDate?.description == "1997-09-15T04:00:00Z")
        XCTAssert(whoisInfo.updateDate?.description == "2019-09-09T15:39:04Z")
        XCTAssert(whoisInfo.expirationDate?.description == "2028-09-14T04:00:00Z")
        XCTAssert(whoisInfo.nameServers?.count ?? 0 == 2)
        XCTAssert(whoisInfo.nameServers?[0] == "ns1.google.com")
        XCTAssert(whoisInfo.nameServers?[1] == "ns2.google.com")
    }
}
