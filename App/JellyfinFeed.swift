import Foundation
import UIKit

/// The last film watched on a Jellyfin server, through Jellyfin's own API (no plugin
/// needed). Signs in with Quick Connect or a username and password; the access token is
/// kept in the Keychain.
enum Jellyfin {
    enum Failure: LocalizedError {
        case badAddress, notJellyfin, signIn(String), quickConnectOff, nothingWatched
        var errorDescription: String? {
            switch self {
            case .badAddress: "Check the server address, for example http://192.168.1.20:8096 or https://jellyfin.example.com."
            case .notJellyfin: "Couldn't reach a Jellyfin server at that address. Is your phone on the same network, or is the server reachable from outside?"
            case .signIn(let why): why
            case .quickConnectOff: "Quick Connect is turned off on this server. Sign in with your username and password instead, or ask the server's admin to turn it on (Dashboard > General > Quick Connect)."
            case .nothingWatched: "Signed in, but there's no watched film on this account yet."
            }
        }
    }

    static let tokenKey = "jellyfin.token"

    private static var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: "jellyfin.deviceID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "jellyfin.deviceID")
        return id
    }

    private static func authorization(token: String? = nil) -> String {
        var header = #"MediaBrowser Client="GlassMotion", Device="iPhone", DeviceId="\#(deviceID)", Version="1.0""#
        if let token { header += #", Token="\#(token)""# }
        return header
    }

    /// "192.168.1.20:8096" → "http://192.168.1.20:8096"; trailing slashes and "/web" dropped.
    static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") { text = "http://" + text }
        if let range = text.range(of: "/web", options: .caseInsensitive) { text = String(text[..<range.lowerBound]) }
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: text)
    }

    private static func call(_ server: URL, _ path: String, method: String = "GET", body: [String: Any]? = nil,
                             token: String? = nil) async throws -> (Int, Any?) {
        guard let url = URL(string: server.absoluteString + path) else { throw Failure.badAddress }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        request.setValue(authorization(token: token), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed))
    }

    /// The server's name, which also checks it's a Jellyfin server.
    static func serverName(_ server: URL) async throws -> String {
        let result: (Int, Any?)
        do { result = try await call(server, "/System/Info/Public") } catch { throw Failure.notJellyfin }
        guard result.0 == 200, let info = result.1 as? [String: Any] else { throw Failure.notJellyfin }
        return info["ServerName"] as? String ?? "Jellyfin"
    }

    private static func signedIn(_ server: URL, _ result: (Int, Any?)) throws -> JellyfinAccount {
        guard result.0 == 200, let json = result.1 as? [String: Any], let token = json["AccessToken"] as? String,
              let user = json["User"] as? [String: Any], let id = user["Id"] as? String else {
            throw Failure.signIn(result.0 == 401 ? "That username or password didn't work." : "Couldn't sign in (error \(result.0)).")
        }
        Keychain.set(token, for: tokenKey)
        var account = JellyfinAccount()
        account.server = server.absoluteString
        account.userID = id
        account.userName = user["Name"] as? String ?? ""
        return account
    }

    static func signIn(_ server: URL, username: String, password: String) async throws -> JellyfinAccount {
        try signedIn(server, try await call(server, "/Users/AuthenticateByName", method: "POST",
                                            body: ["Username": username, "Pw": password]))
    }

    // MARK: Quick Connect: a six-digit code approved from any signed-in Jellyfin app.

    struct QuickConnect {
        let code: String
        let secret: String
    }

    static func startQuickConnect(_ server: URL) async throws -> QuickConnect {
        let enabled = try await call(server, "/QuickConnect/Enabled")
        guard enabled.0 == 200, enabled.1 as? Bool ?? false else { throw Failure.quickConnectOff }
        let result = try await call(server, "/QuickConnect/Initiate", method: "POST")
        guard result.0 == 200, let json = result.1 as? [String: Any],
              let code = json["Code"] as? String, let secret = json["Secret"] as? String else {
            throw Failure.quickConnectOff
        }
        return QuickConnect(code: code, secret: secret)
    }

    /// Waits (up to five minutes) for the code to be approved, then signs in.
    static func finishQuickConnect(_ server: URL, _ quick: QuickConnect) async throws -> JellyfinAccount {
        let secret = quick.secret.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? quick.secret
        for _ in 0..<150 {
            try Task.checkCancellation()
            let state = try await call(server, "/QuickConnect/Connect?secret=\(secret)")
            if state.0 == 200, let json = state.1 as? [String: Any], json["Authenticated"] as? Bool == true {
                return try signedIn(server, try await call(server, "/Users/AuthenticateWithQuickConnect",
                                                           method: "POST", body: ["Secret": quick.secret]))
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw Failure.signIn("The code expired. Tap Quick Connect to get a new one.")
    }

    // MARK: The last film watched

    static func lastFilm(_ account: JellyfinAccount) async throws -> (MovieTicket, UIImage?) {
        guard let server = normalize(account.server), let token = Keychain.get(tokenKey) else {
            throw Failure.signIn("Sign in to Jellyfin again.")
        }
        let query = "IncludeItemTypes=Movie&Recursive=true&Filters=IsPlayed&SortBy=DatePlayed&SortOrder=Descending"
            + "&Limit=1&Fields=People,ProductionYear,ProviderIds&EnableUserData=true"
        // Newer servers (10.9 and up) take the user as a parameter; older ones in the path.
        var result = try await call(server, "/Items?userId=\(account.userID)&\(query)", token: token)
        if result.0 == 404 || result.0 == 400 {
            result = try await call(server, "/Users/\(account.userID)/Items?\(query)", token: token)
        }
        if result.0 == 401 { throw Failure.signIn("Jellyfin signed you out. Sign in again.") }
        guard result.0 == 200, let json = result.1 as? [String: Any] else { throw Failure.notJellyfin }
        guard let item = (json["Items"] as? [[String: Any]])?.first, let id = item["Id"] as? String else {
            throw Failure.nothingWatched
        }
        var ticket = MovieTicket()
        ticket.jellyfin = account
        ticket.title = item["Name"] as? String ?? ""
        if let year = item["ProductionYear"] as? Int { ticket.year = String(year) }
        ticket.director = (item["People"] as? [[String: Any]] ?? [])
            .filter { $0["Type"] as? String == "Director" }
            .compactMap { $0["Name"] as? String }
            .prefix(2).joined(separator: ", ")
        let userData = item["UserData"] as? [String: Any] ?? [:]
        ticket.watched = (userData["LastPlayedDate"] as? String).flatMap(isoDate) ?? .now
        let providers = item["ProviderIds"] as? [String: String] ?? [:]
        if let imdb = providers["Imdb"] {
            ticket.link = "https://www.imdb.com/title/\(imdb)/"
        } else if let tmdb = providers["Tmdb"] {
            ticket.link = "https://www.themoviedb.org/movie/\(tmdb)"
        } else {
            ticket.link = "\(server.absoluteString)/web/#/details?id=\(id)"
        }
        // The same film keeps the same ticket number.
        let digits = id.compactMap { $0.hexDigitValue }.map(String.init).joined()
        ticket.ticketNumber = String(digits.suffix(7))
        ticket.posterURL = "\(server.absoluteString)/Items/\(id)/Images/Primary?fillHeight=900&quality=90"

        var poster: UIImage?
        if let url = URL(string: ticket.posterURL) {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue(authorization(token: token), forHTTPHeaderField: "Authorization")
            if let response = try? await URLSession.shared.data(for: request) { poster = UIImage(data: response.0) }
        }
        return (ticket, poster)
    }

    private static func isoDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        // Jellyfin writes seven fractional digits, which the formatter refuses.
        if let dot = text.firstIndex(of: ".") {
            let trimmed = String(text[..<dot]) + "Z"
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: trimmed)
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
