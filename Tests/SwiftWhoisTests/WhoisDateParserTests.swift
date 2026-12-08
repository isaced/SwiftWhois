//
//  WhoisDateParserTests.swift
//
//  Whois carries dates as free text, and every registry writes them differently. A value that
//  cannot be read has to come back as nothing rather than as a guess, because an expiry date
//  is the number a user acts on.
//

import XCTest
@testable import SwiftWhois

final class WhoisDateParserTests: XCTestCase {
    private func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: components)!
    }

    /// Verisign, SIDN, Nominet, CNNIC and nic.co, as they answer today.
    func testFormatsSeenInRealRecords() {
        let cases: [(String, Date)] = [
            ("2028-09-14T04:00:00Z", utc(2028, 9, 14, 4)),
            ("2024-05-04 18:59:17", utc(2024, 5, 4, 18, 59, 17)),
            ("1999-05-27", utc(1999, 5, 27)),
            ("14-Feb-2027", utc(2027, 2, 14)),
            ("14-Feb-1999 00:00:00", utc(1999, 2, 14)),
            ("2024.05.04", utc(2024, 5, 4)),
            ("2027-05-04T18:59:17+08:00", utc(2027, 5, 4, 10, 59, 17))
        ]

        for (value, expected) in cases {
            XCTAssertEqual(WhoisDateParser.date(from: value), expected, value)
        }
    }

    /// A name a registry answers with today must still be read after the value is trimmed, and
    /// nothing else on the line may be mistaken for a date.
    func testSurroundingTextIsIgnoredRatherThanGuessed() {
        XCTAssertEqual(WhoisDateParser.date(from: "  2027-05-04 18:59:17  "), utc(2027, 5, 4, 18, 59, 17))
        XCTAssertNil(WhoisDateParser.date(from: "Registered until expiry date."))
        XCTAssertNil(WhoisDateParser.date(from: "2027-13-45"))
        XCTAssertNil(WhoisDateParser.date(from: ""))
        XCTAssertNil(WhoisDateParser.date(from: nil))
    }

    /// The raw text stays available: a field the parser cannot read is still something to show
    /// the user, and the date they can act on is nil.
    func testDataCarriesBothTheRawValueAndTheInstant() throws {
        let record = """
        Domain Name: EXAMPLE.COM
        Registrar: Example Registrar, Inc.
        Registered on: 14-Feb-1999
        Expiry date:  14-Feb-2027
        Last Modified On: 2019-09-09T15:39:04Z
        """

        let whois = SwiftWhoisParser.parseWhoisResponse(record)

        XCTAssertEqual(whois.expirationDate, "14-Feb-2027")
        XCTAssertEqual(whois.expiresAt, utc(2027, 2, 14))
        XCTAssertEqual(whois.registeredAt, utc(1999, 2, 14))
        XCTAssertEqual(whois.updatedAt, utc(2019, 9, 9, 15, 39, 4))
    }

    /// A date that only says which day, with no clock, is read at the start of that day in UTC
    /// rather than in the device's zone, so a countdown cannot shift with the traveler.
    func testADateWithoutAClockReadsAsMidnightUTC() {
        XCTAssertEqual(WhoisDateParser.date(from: "2027-01-01"), utc(2027, 1, 1))
    }
}
