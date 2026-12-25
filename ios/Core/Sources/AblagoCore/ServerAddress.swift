import Foundation

/// The address of someone's own Ablago: scheme, host, port and – behind some reverse proxies – a path.
///
/// Plain `http://` is only accepted for hosts at home. Everywhere else the key would travel readable for anyone on the way.
public struct ServerAddress: Hashable, Sendable, Codable {
    public let url: URL

    public enum Problem: Error, Equatable, Sendable {
        case unreadable
        case credentials
        case insecure
    }

    /// Reads what a person typed or what the QR code holds. Without a scheme it is `https://`.
    public init(_ input: String) throws {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard var parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty, !host.contains(" ")
        else { throw Problem.unreadable }
        if parts.user != nil || parts.password != nil { throw Problem.credentials }
        if scheme == "http", !Self.isAtHome(host) { throw Problem.insecure }
        parts.scheme = scheme
        parts.host = host.lowercased()
        parts.query = nil
        parts.fragment = nil
        parts.path = Self.basePath(parts.path)
        guard let url = parts.url else { throw Problem.unreadable }
        self.url = url
    }

    /// The addresses to try for an input: as typed, and at home without a scheme also `http://`.
    public static func candidates(for input: String) throws -> [ServerAddress] {
        let first = try ServerAddress(input)
        guard !input.contains("://"), let host = first.url.host, isAtHome(host),
              let second = try? ServerAddress("http://" + input.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return [first] }
        return [first, second]
    }

    /// For people: without `https://`, but with a visible `http://`.
    public var display: String {
        let text = url.absoluteString
        return text.hasPrefix("https://") ? String(text.dropFirst("https://".count)) : text
    }

    public var isEncrypted: Bool { url.scheme == "https" }

    /// Cuts a copied path of the web interface (`/ablage/…`, `/profil/…`) back to where Ablago lives.
    private static func basePath(_ path: String) -> String {
        var kept: [Substring] = []
        for part in path.split(separator: "/") {
            if ["api", "ablage", "profil", "werkbank", "anmelden"].contains(part) { break }
            kept.append(part)
        }
        return kept.isEmpty ? "" : "/" + kept.joined(separator: "/")
    }

    /// Hosts that only exist in a home network or a private tunnel. The same names stand in `Config/App-Info.plist`,
    /// where iOS wants to know them too.
    static func isAtHome(_ host: String) -> Bool {
        let name = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if name.contains(":") {
            return name == "::1" || name.hasPrefix("fe80:") || name.hasPrefix("fc") || name.hasPrefix("fd")
        }
        let numbers = name.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        if numbers.count == 4, !numbers.contains(nil) {
            let (a, b) = (numbers[0]!, numbers[1]!)
            return a == 10 || a == 127 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
                || (a == 169 && b == 254) || (a == 100 && (64...127).contains(b))
        }
        if !name.contains(".") { return !name.allSatisfy(\.isNumber) }
        return ["local", "home.arpa", "fritz.box", "lan", "internal"].contains { name.hasSuffix("." + $0) }
    }

    public init(from decoder: Decoder) throws {
        try self.init(decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(url.absoluteString)
    }
}

/// `ablago://verbinden?adresse=https%3A%2F%2F…&einladung=…`: what the QR code under "My devices" holds. The invitation is
/// for one device and ten minutes, and the person still confirms it in the browser. An older Ablago only gives the address.
public struct ConnectLink: Hashable, Sendable {
    public let address: String
    public let invitation: String?

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "ablago", url.host?.lowercased() == "verbinden",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let address = items.first(where: { $0.name == "adresse" })?.value, !address.isEmpty
        else { return nil }
        self.address = address
        invitation = items.first { $0.name == "einladung" }?.value.nonEmpty
    }
}
