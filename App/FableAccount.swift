import Foundation

/// Signing in to Fable, the way Fable's own app does: Firebase email-and-password sign-in,
/// then Fable's API with the token. Fable has no official API for other apps, so this
/// follows what the open-source ShelfSync project (MIT) found from Fable's app, and could
/// stop working if Fable changes it. Only the tokens are kept (in the Keychain), never the
/// password.
enum FableAccountAPI {
    enum Failure: LocalizedError {
        case signIn(String), signedOut, noLists
        var errorDescription: String? {
            switch self {
            case .signIn(let why): why
            case .signedOut: "Fable signed you out. Sign in again from the library card's setup."
            case .noLists: "Signed in, but couldn't find your Currently Reading list."
            }
        }
    }

    /// The Firebase project key Fable's own app sends with every sign-in. It names Fable's
    /// project rather than a person, and ships inside every copy of Fable's app.
    private static let firebaseKey = "AIzaSyDEnLDTjMQ9v-XaQ7pk6pJxKrpVbX_rr6U"
    private static let idTokenKey = "fable.idToken"
    private static let refreshTokenKey = "fable.refreshToken"
    private static let expiryKey = "fable.tokenExpires"
    private static let api = "https://api.fable.co"

    private static func json(_ request: URLRequest) async throws -> (Int, Any?) {
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, try? JSONSerialization.jsonObject(with: data))
    }

    private static func store(id: String?, refresh: String?, expiresIn: Any?) {
        if let id { Keychain.set(id, for: idTokenKey) }
        if let refresh { Keychain.set(refresh, for: refreshTokenKey) }
        let seconds = Double("\(expiresIn ?? 3600)") ?? 3600
        UserDefaults.standard.set(Date.now.addingTimeInterval(seconds - 120), forKey: expiryKey)
    }

    static func signIn(email: String, password: String) async throws -> FableAccount {
        guard let url = URL(string: "https://www.googleapis.com/identitytoolkit/v3/relyingparty/verifyPassword?key=\(firebaseKey)") else {
            throw Failure.signIn("Couldn't reach Fable.")
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["email": email, "password": password,
                                                                       "returnSecureToken": true])
        let (status, body) = try await json(request)
        let result = body as? [String: Any] ?? [:]
        guard status == 200, let id = result["idToken"] as? String, let refresh = result["refreshToken"] as? String else {
            let code = ((result["error"] as? [String: Any])?["message"] as? String) ?? ""
            if code.contains("TOO_MANY_ATTEMPTS") {
                throw Failure.signIn("Too many tries. Wait a few minutes and try again.")
            }
            throw Failure.signIn("That email or password didn't work. If you sign in to Fable with Apple or Google, there's no password to use here: connect with a share link instead.")
        }
        store(id: id, refresh: refresh, expiresIn: result["expiresIn"])
        let (profileStatus, profile) = try await call("/api/settings/profile/")
        guard profileStatus == 200, let me = profile as? [String: Any], let userID = me["id"] else {
            throw Failure.signIn("Signed in, but Fable didn't say who you are. Try again later.")
        }
        var account = FableAccount()
        account.email = email
        account.userID = "\(userID)"
        return account
    }

    static func signOut() {
        Keychain.set(nil, for: idTokenKey)
        Keychain.set(nil, for: refreshTokenKey)
    }

    /// A current token, refreshed when it has run out (they last an hour).
    private static func token() async throws -> String {
        if let id = Keychain.get(idTokenKey), let expires = UserDefaults.standard.object(forKey: expiryKey) as? Date,
           expires > .now {
            return id
        }
        guard let refresh = Keychain.get(refreshTokenKey),
              let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(firebaseKey)") else {
            throw Failure.signedOut
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let encoded = refresh.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? refresh
        request.httpBody = Data("grant_type=refresh_token&refresh_token=\(encoded)".utf8)
        let (status, body) = try await json(request)
        guard status == 200, let result = body as? [String: Any], let id = result["id_token"] as? String else {
            throw Failure.signedOut
        }
        store(id: id, refresh: result["refresh_token"] as? String, expiresIn: result["expires_in"])
        return id
    }

    private static func call(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> (Int, Any?) {
        guard let url = URL(string: api + path) else { return (0, nil) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("JWT \(try await token())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let result = try await json(request)
        if result.0 == 401 { throw Failure.signedOut }
        return result
    }

    /// The account's own lists by kind: current_reading, finished, want_to_read, did_not_finish.
    private static func systemLists(_ userID: String) async throws -> [String: String] {
        let (status, body) = try await call("/api/v2/users/\(userID)/book_lists?limit=20&offset=0&media_type=book")
        guard status == 200, let results = (body as? [String: Any])?["results"] as? [[String: Any]] else { return [:] }
        var lists: [String: String] = [:]
        for list in results where list["type"] as? String == "system" {
            if let kind = list["system_type"] as? String, let id = list["id"] { lists[kind] = "\(id)" }
        }
        return lists
    }

    private static func books(_ userID: String, list: String) async throws -> [PassFeeds.FableBook] {
        var books: [PassFeeds.FableBook] = []
        var offset = 0
        while offset < 300 {
            let (status, body) = try await call("/api/v2/users/\(userID)/book_lists/\(list)/books?limit=100&offset=\(offset)")
            guard status == 200 else { break }
            let entries = (body as? [String: Any])?["results"] as? [[String: Any]] ?? body as? [[String: Any]] ?? []
            books += PassFeeds.fableBooks(entries)
            if entries.count < 100 { break }
            offset += 100
        }
        return books
    }

    /// Fable's book records leave the page count empty; its editions have it.
    private static func pageCount(_ bookID: String) async -> Int? {
        guard let result = try? await call("/api/books/\(bookID)/editions/"), result.0 == 200,
              let editions = (result.1 as? [String: Any])?["results"] as? [[String: Any]] else { return nil }
        let counted = editions.filter { ($0["page_count"] as? Int ?? 0) > 0 }
        return (counted.first { $0["is_current_book"] as? Bool == true } ?? counted.first)?["page_count"] as? Int
    }

    static func update(_ card: LibraryCard, account: FableAccount) async throws -> LibraryCard {
        let lists = try await systemLists(account.userID)
        guard let readingList = lists["current_reading"] else { throw Failure.noLists }
        var updated = card
        let reading = try await books(account.userID, list: readingList)
        if let current = reading.first {
            if current.title != card.title {
                var pages = current.pages
                if pages == 0 { pages = await pageCount(current.id) ?? 0 }
                updated.startBook(title: current.title, author: current.author, pages: pages, now: current.added ?? .now)
            } else if updated.totalPages == 0 {
                updated.totalPages = await pageCount(current.id) ?? 0
            }
            updated.fableBookID = current.id
            if let page = current.currentPage, page > updated.pagesRead {
                updated.pagesRead = page
                updated.logProgress()
            }
        }
        if let finishedList = lists["finished"] {
            let finished = try await books(account.userID, list: finishedList)
            let known = Dictionary(card.history.map { ($0.text, $0) }, uniquingKeysWith: { a, _ in a })
            let entries = finished.filter { $0.title != updated.title }.prefix(12).map { book in
                known[book.title] ?? LibraryCard.Entry(date: book.added ?? .now, text: book.title)
            }
            if !entries.isEmpty { updated.history = Array(entries) }
        }
        return updated
    }

    /// Sends the page logged in GlassMotion to Fable, so both stay in step.
    static func sendProgress(_ card: LibraryCard) async {
        guard card.fableAccount != nil, !card.fableBookID.isEmpty, card.pagesRead > 0 else { return }
        var body: [String: Any] = ["status": "reading", "social_accounts": [Any]()]
        guard card.totalPages > 0 else { return }
        body["current_page"] = card.pagesRead
        body["page_count"] = card.totalPages
        body["selected_mode"] = "page_count"
        _ = try? await call("/api/books/\(card.fableBookID)/reading_progress", method: "POST", body: body)
    }
}
