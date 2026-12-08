# SwiftWhois <a href="https://github.com/isaced/SwiftWhois/actions/workflows/test.yml"><img src="https://github.com/isaced/SwiftWhois/actions/workflows/test.yml/badge.svg"></a> <a href="https://swift.org/package-manager/"><img src="https://img.shields.io/badge/SPM-supported-DE5C43.svg?style=flat"></a> <a href="https://raw.githubusercontent.com/isaced/SwiftWhois/master/LICENSE"><img src="https://img.shields.io/badge/license-MIT-black"></a>

SwiftWhois is a Swift package that provides a straightforward mechanism for querying Whois information using Apple's Network framework via [NWConnection](https://developer.apple.com/documentation/network/nwconnection). The package aims to abstract the complexity of network communication and parsing to give developers an easy way to implement Whois lookup functionality.

## Features

- [x] Automatically select WHOIS server, no need to specify the WHOIS server
- [x] Structured WHOIS data, easy to use
- [x] Async/await support
- [x] Support for custom WHOIS server
- [x] Time and size limits on every query, so a stalled server cannot hang a lookup
- [x] Dates parsed into `Date`, alongside the raw text the registry wrote
- [x] Registry hostnames checked before connecting, so a name cannot point at your own network
- [x] Pluggable transport, so the whole path can be tested without an internet

## Requirements

iOS 13.0+ / macOS 10.15+

## Installation

### SPM

```swift
.package(url: "https://github.com/isaced/SwiftWhois.git", from: "0.0.1")
```

## Usage

### Basic

```swift
import SwiftWhois

let result = try await SwiftWhois.lookup(domain: "google.com")
print(result?.domainName) // google.com
print(result?.registrar) // MarkMonitor Inc.
print(result?.nameServers) // ["ns1.google.com", "ns2.google.com", "ns3.google.com", "ns4.google.com"]
print(result?.creationDate) // 1997-09-15T00:00:00Z
print(result?.expiresAt) // 1997-09-15 00:00:00 +0000 — the same date as a Date
print(result?.expirationDate) // 2028-09-14T00:00:00Z
print(result?.domainStatus) // ["clientDeleteProhibited", "clientTransferProhibited", ...]
print(result?.rawData) // Raw WHOIS data
```

`lookup` returns `nil` when no WHOIS server answers for the name. Date fields keep the registry's
own text (`creationDate`, `expirationDate`, `updateDate`) and add the parsed instant
(`registeredAt`, `expiresAt`, `updatedAt`), which is `nil` when the text cannot be read rather than
guessed.

### Limits

Every hop is given a time and a size: a server that neither answers nor closes is cut off, and a
reply that would not fit is refused instead of handed back in pieces — a truncated record reads as
a domain with no registrar and no expiry date.

```swift
try await SwiftWhois.lookup(
    domain: "google.com",
    configuration: WhoisConfiguration(timeout: 5, maxResponseBytes: 65_536)
)
```

Both hops of a lookup — the referral question and the registry question — get the full timeout, so
a name with no registry behind it takes twice as long to fail than a single query.

Failures arrive as `WhoisError`: `.timeout`, `.responseTooLarge(limit:)`, `.blockedAddress(_)`.

### Custom WHOIS server

Usually, you don't need to specify the WHOIS server, SwiftWhois will automatically select the WHOIS server for you. But if you want to specify the WHOIS server, you can do it like this:

```swift
try await SwiftWhois.lookup(domain: "google.com", server: "whois.verisign-grs.com")
```

### Addresses that are never a registry

Which server to ask comes from a referral, that is, from the network. So the name is resolved and
judged before anything connects to it: a referral that points at loopback, a private range, a
link-local address, or a cloud metadata address is refused with `.blockedAddress` rather than
queried. `UncheckedAddressPolicy` switches the check off, which is what the tests that aim at a
listener of their own use.

### Testing without an internet

`WhoisTransport` is the seam. A stub answers queries so the limits, the referral reading, and the
parsing can be checked on a machine that is offline:

```swift
struct Stub: WhoisTransport {
    func send(_ query: WhoisQuery) async throws -> String {
        "Domain Name: EXAMPLE.COM\nRegistrar: Example Registrar, Inc.\n"
    }
}

let data = try await SwiftWhois.lookup(domain: "example.com", transport: Stub())
print(data?.registrar) // Example Registrar, Inc.
```

## Principle

SwiftWhois leverages NWConnection to perform network operations for Whois protocol interactions. It simplifies the process of fetching and interpreting Whois data, encapsulating the logic required to manage network connectivity and data handling.

### How it works

1. Server Discovery: Uses the built-in table of common TLDs, and otherwise determines the appropriate Whois server for a given domain or IP address by querying `whois.iana.org`, unless an alternative Whois server is specified.
2. Address check: Resolves the server name and refuses it when it lands inside the user's own network.
3. Connection: Initiates an NWConnection to the determined Whois server, typically on port 43.
   Query Assembly: Creates a properly formatted Whois query for the given domain or IP address based on the server's requirements.
4. Dispatch: Sends the assembled query asynchronously to the Whois server and awaits a response.
5. Reception & Parsing: A reply arrives in pieces, so reading continues until the server says it is done — a record cut short reads as a domain with no registrar and no expiry date. The whole reply is then parsed to extract meaningful data into a structured representation.
6. Closure: Completes the operation by delivering the parsed Whois information or an error, if encountered, then terminates the network connection.

## TODO

- [ ] WHOIS server cache (in-memory, for speed up)
- [ ] More TLDs (Top-Level Domains) test and support

## Contributing & Support

- Any TLDs (Top-Level Domains) that are not supported, please open an [issue](https://github.com/isaced/SwiftWhois/issues/new) or [PR](https://github.com/isaced/SwiftWhois/pulls).
- Any bugs or feature requests, please open an [issue](https://github.com/isaced/SwiftWhois/issues/new).

## License

MIT
