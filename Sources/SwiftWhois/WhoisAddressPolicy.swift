//
//  WhoisAddressPolicy.swift
//
//  A Whois server name arrives from a registry's text, so it is input rather than
//  configuration. These are the rules that keep an answer from pointing a connection at the
//  user's own network.
//

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// Turns a server name into the addresses it stands for.
public protocol WhoisHostResolving: Sendable {
    func addresses(for host: String) -> [String]
}

/// Judges a server before anything connects to it, refusing the addresses that are not a public
/// registry.
public protocol WhoisAddressPolicy: Sendable {
    func validate(server: String) throws
}

/// Addresses with no assignment to a network the public could reach: the user's own machine,
/// their LAN, a carrier-grade NAT gateway, a link-local or multicast address, or a block kept
/// for documentation and testing.
public struct PublicAddressPolicy: WhoisAddressPolicy {
    private let resolver: any WhoisHostResolving

    public init(resolver: any WhoisHostResolving = SystemHostAddresses()) {
        self.resolver = resolver
    }

    public func validate(server: String) throws {
        let host = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { throw WhoisError.blockedAddress(server) }

        // A literal is judged as it stands. A name is judged by what it resolves to; resolving
        // again to connect is the same window the app's HTTP client has, and no wider.
        if Self.isPrivateOrReserved(host) { throw WhoisError.blockedAddress(host) }
        for address in resolver.addresses(for: host) where Self.isPrivateOrReserved(address) {
            throw WhoisError.blockedAddress(address)
        }
    }

    static func isPrivateOrReserved(_ address: String) -> Bool {
        switch scope(of: address) {
        case .public, .unknown: return false
        default: return true
        }
    }

    static func scope(of address: String) -> WhoisAddressScope {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)

        var ipv4 = in_addr()
        if inet_pton(AF_INET, trimmed, &ipv4) == 1 {
            return scope(ofIPv4: UInt32(bigEndian: ipv4.s_addr))
        }

        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, trimmed, &ipv6) == 1 {
            return scope(ofIPv6: ipv6)
        }

        return .unknown
    }

    static func scope(ofIPv4 value: UInt32) -> WhoisAddressScope {
        let first = UInt8((value >> 24) & 0xFF)
        let second = UInt8((value >> 16) & 0xFF)
        let third = UInt8((value >> 8) & 0xFF)

        switch first {
        case 0: return .reserved
        case 10: return .privateNetwork
        case 100: return (64 ... 127).contains(second) ? .cgnat : .public
        case 127: return .loopback
        case 169: return second == 254 ? .linkLocal : .public
        case 172: return (16 ... 31).contains(second) ? .privateNetwork : .public
        case 192:
            if second == 0, third == 0 || third == 2 { return .documentation }
            if second == 168 { return .privateNetwork }
            return .public
        case 198:
            if second == 18 || second == 19 { return .reserved }
            if second == 51 && third == 100 { return .documentation }
            return .public
        case 203: return second == 0 && third == 113 ? .documentation : .public
        case 224 ... 239: return .multicast
        case 240 ... 255: return .reserved
        default: return .public
        }
    }

    static func scope(ofIPv6 address: in6_addr) -> WhoisAddressScope {
        let bytes = withUnsafeBytes(of: address) { Array($0) }
        guard bytes.count == 16 else { return .reserved }

        if bytes.allSatisfy({ $0 == 0 }) { return .reserved }
        if bytes[0 ... 14].allSatisfy({ $0 == 0 }) && bytes[15] == 1 { return .loopback }
        if bytes[0] == 0xFF { return .multicast }
        if (bytes[0] & 0xFE) == 0xFC { return .privateNetwork }
        if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return .linkLocal }
        if bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0x0D && bytes[3] == 0xB8 { return .documentation }

        // An IPv4 address written in IPv6 form carries its own rules.
        let isMapped = bytes[0 ... 9].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF
        let isCompatible = bytes[0 ... 11].allSatisfy({ $0 == 0 })
        if isMapped || isCompatible {
            let value = UInt32(bytes[12]) << 24 | UInt32(bytes[13]) << 16 | UInt32(bytes[14]) << 8 | UInt32(bytes[15])
            return scope(ofIPv4: value)
        }
        return .public
    }
}

/// Connects to whatever it is given. For a caller that has already judged the address, and for
/// a test that aims at an address no registry holds.
public struct UncheckedAddressPolicy: WhoisAddressPolicy {
    public init() {}

    public func validate(server: String) throws {}
}

public enum WhoisAddressScope: Equatable, Sendable {
    case `public`
    /// RFC 1918 and RFC 4193: the user's own network.
    case privateNetwork
    /// RFC 6598, where a carrier-grade NAT gateway answers.
    case cgnat
    /// 169.254/16 and fe80::/10, where a cloud instance's gateway sits.
    case linkLocal
    case loopback
    /// RFC 5737.
    case documentation
    case multicast
    /// Blocks with no assignment: 0/8, 198.18/15, 240/4, `::`.
    case reserved
    /// Not an address at all, so a host name to resolve.
    case unknown
}

/// What the system resolver says a host stands for.
public struct SystemHostAddresses: WhoisHostResolving {
    public init() {}

    public func addresses(for host: String) -> [String] {
        var hints = addrinfo(
            ai_flags: AI_ADDRCONFIG,
            ai_family: AF_UNSPEC,
            ai_socktype: SOCK_STREAM,
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let head = result else { return [] }
        defer { freeaddrinfo(head) }

        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = head
        while let current = pointer {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(
                current.pointee.ai_addr,
                current.pointee.ai_addrlen,
                &buffer,
                socklen_t(buffer.count),
                nil,
                0,
                NI_NUMERICHOST
            ) == 0 {
                let address = String(cString: buffer)
                if !addresses.contains(address) { addresses.append(address) }
            }
            pointer = current.pointee.ai_next
        }
        return addresses
    }
}
