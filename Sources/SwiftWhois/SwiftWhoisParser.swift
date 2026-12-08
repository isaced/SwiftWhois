//
//  SwiftWhoisParser.swift
//  
//
//  Created by isaced on 2023/12/20.
//

import Foundation

struct SwiftWhoisParser {
    /// Extract the Whois server from the IANA response. A TLD is pointed at with `refer:` and
    /// the root database with `whois:`, so either one names a server; a comment line or a web
    /// address that repeats those words does not.
    static func extractWhoisServer(from response: String) -> String? {
        for line in response.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("%") else { continue }

            let parts = trimmed.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }

            let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard key == "refer" || key == "whois" else { continue }

            let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !value.isEmpty, !value.contains("://") else { continue }
            return value.hasSuffix(".") ? String(value.dropLast()) : value
        }

        return nil
    }
    
    /// Parse the raw Whois response into a WhoisData object
    static func parseWhoisResponse(_ response: String) -> WhoisData {
        var whoisData = WhoisData()
        let standardizedResponse = response.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = standardizedResponse.split(separator: "\n")
        for line in lines {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count == 2 else { continue }
            
            let key = parts[0].lowercased()
            let value = parts[1]
            
            switch key {
            case "domain name":
                if whoisData.domainName == nil { whoisData.domainName = value }
            case "registrant":
                if whoisData.registrant == nil { whoisData.registrant = value }
            case "registrant contact email", "registrant email":
                if whoisData.registrantContactEmail == nil { whoisData.registrantContactEmail = value }
            case "registrar whois server":
                if whoisData.registrarWhoisServer == nil { whoisData.registrarWhoisServer = value }
            case "registrar", "sponsoring registrar":
                if whoisData.registrar == nil { whoisData.registrar = value }
            case "creation date", "created", "creation time", "registration time", "registered on", "domain create date":
                if whoisData.creationDate == nil { whoisData.creationDate = value }
            case "expiration date", "expiry date", "expires", "expires on", "expires at",
                 "expiration time", "registry expiry date", "registrar registration expiration date":
                if whoisData.expirationDate == nil { whoisData.expirationDate = value }
            case "updated date", "last updated", "last modified", "last modified on", "changed":
                if whoisData.updateDate == nil { whoisData.updateDate = value }
            case "name server":
                var nameServers = whoisData.nameServers ?? []
                nameServers.append(value.lowercased())
                whoisData.nameServers = nameServers
            case "domain status":
                var domainStatus = whoisData.domainStatus ?? []

                // "clientDeleteProhibited https://icann.org/epp#clientDeleteProhibited"
                if let status = value.split(separator: " ").first, !status.isEmpty {
                    domainStatus.append(String(status))
                }

                whoisData.domainStatus = domainStatus
            default:
                break
            }
        }
        whoisData.rawData = response
        return whoisData
    }
}
