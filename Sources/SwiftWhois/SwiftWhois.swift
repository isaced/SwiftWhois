//
//  SwiftWhois.swift
//
//
//  Created by isaced on 2023/12/20.
//

import Foundation

/**
    The main class for SwiftWhois. Use this to query the Whois server for a domain.
*/
public struct SwiftWhois {

    /// IANA answers which server holds a TLD, and is the one address this library always knows.
    static let ianaServer = "whois.iana.org"

    /**
        Cache of TLDs and their Whois servers
        - Note: This list is not exhaustive, more will be auto-discovered
    */
    static let cacheTldWhoisServer: [String: String] = [
        "com": "whois.verisign-grs.com",
        "net": "whois.verisign-grs.com",
        "org": "whois.publicinterestregistry.org",
        "cn": "whois.cnnic.cn",
        "ai": "whois.nic.ai",
        "au": "whois.auda.org.au",
        "co": "whois.nic.co",
        "ca": "whois.cira.ca",
        "do": "whois.nic.do",
        "gl": "whois.nic.gl",
        "in": "whois.registry.in",
        "io": "whois.nic.io",
        "it": "whois.nic.it",
        "me": "whois.nic.me",
        "ro": "whois.rotld.ro",
        "rs": "whois.rnids.rs",
        "so": "whois.nic.so",
        "us": "whois.nic.us",
        "ws": "whois.website.ws",
        "agency": "whois.nic.agency",
        "app": "whois.nic.google",
        "biz": "whois.nic.biz",
        "dev": "whois.nic.google",
        "house": "whois.nic.house",
        "info": "whois.nic.info",
        "link": "whois.uniregistry.net",
        "live": "whois.nic.live",
        "nyc": "whois.nic.nyc",
        "one": "whois.nic.one",
        "online": "whois.nic.online",
        "shop": "whois.nic.shop",
        "site": "whois.nic.site",
        "xyz": "whois.nic.xyz"
    ]

    /**
        Lookup the Whois data for the domain
        - Parameter domain: The domain to query, e.g. "google.com"
        - Parameter server: The Whois server to use, will be found automatically if not provided
        - Parameter transport: How a query reaches a server. The default opens a socket.
        - Parameter configuration: How long each hop may take and how large a reply may be
        - Returns: The Whois data
     */
    public static func lookup(
        domain: String,
        server: String? = nil,
        transport: any WhoisTransport = NetworkTransport(),
        configuration: WhoisConfiguration = .default,
        addressPolicy: any WhoisAddressPolicy = PublicAddressPolicy()
    ) async throws -> WhoisData? {
        var whoisServer = server

        // Find the Whois server if not provided
        if whoisServer == nil {
            if let cachedWhoisServer = findCachedWhoisServer(for: domain) {
                whoisServer = cachedWhoisServer
            } else {
                whoisServer = try await findWhoisServer(
                    for: domain,
                    transport: transport,
                    configuration: configuration,
                    addressPolicy: addressPolicy
                )
            }
        }

        // Return nil if no Whois server was found
        guard let whoisServer = whoisServer else { return nil }

        let reply = try await ask(
            whoisServer,
            domain: domain,
            transport: transport,
            configuration: configuration,
            addressPolicy: addressPolicy
        )
        return SwiftWhoisParser.parseWhoisResponse(reply)
    }

    /// One hop, with the limits applied: the address is judged before anything connects to it,
    /// a server that stalls is cut off, and a reply that goes past the cap is refused rather
    /// than handed back in pieces.
    static func ask(
        _ server: String,
        domain: String,
        transport: any WhoisTransport,
        configuration: WhoisConfiguration = .default,
        addressPolicy: any WhoisAddressPolicy = PublicAddressPolicy()
    ) async throws -> String {
        try addressPolicy.validate(server: server)

        let query = WhoisQuery(
            server: server,
            request: domain,
            maxResponseBytes: configuration.maxResponseBytes
        )
        let reply = try await WhoisLimits.withTimeout(seconds: configuration.timeout) {
            try await transport.send(query)
        }
        try WhoisLimits.guardSize(reply, limit: configuration.maxResponseBytes)
        return reply
    }

    /**
        Query the IANA server for the domain
        - Parameter domain: The domain to query
        - Returns: The raw IANA data
    */
    static func queryIANA(
        for domain: String,
        transport: any WhoisTransport = NetworkTransport(),
        configuration: WhoisConfiguration = .default,
        addressPolicy: any WhoisAddressPolicy = PublicAddressPolicy()
    ) async throws -> String {
        try await ask(
            ianaServer,
            domain: domain,
            transport: transport,
            configuration: configuration,
            addressPolicy: addressPolicy
        )
    }

    /**
        Find the Whois server for the domain
        - Parameter domain: The domain to query
        - Returns: The Whois server for the domain
    */
    static func findWhoisServer(
        for domain: String,
        transport: any WhoisTransport = NetworkTransport(),
        configuration: WhoisConfiguration = .default,
        addressPolicy: any WhoisAddressPolicy = PublicAddressPolicy()
    ) async throws -> String? {
        let ianaResponse = try await queryIANA(
            for: domain,
            transport: transport,
            configuration: configuration,
            addressPolicy: addressPolicy
        )
        return SwiftWhoisParser.extractWhoisServer(from: ianaResponse)
    }

    static func findCachedWhoisServer(for domain: String) -> String? {
        let tld = domain.components(separatedBy: ".").last ?? ""
        return cacheTldWhoisServer[tld]
    }
}
