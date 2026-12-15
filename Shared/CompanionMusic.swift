import AppIntents
import CryptoKit
import Foundation
import MediaPlayer
import WidgetKit

/// What you're listening to, so the companion can put its headphones on too. It looks at
/// Apple Music (once you allow it), Spotify (with a Spotify app you make, see the Companion
/// tab), or is told by a Shortcuts automation ("When Music is opened → Companion Listens
/// Along").
enum CompanionMusic {
    struct Track: Codable, Equatable {
        var title: String
        var artist: String?
        /// When the song ends (or, from Shortcuts, when to stop assuming you're listening).
        var until: Date
        /// "music" (Apple Music), "spotify" or "shortcut".
        var source: String

        /// "♪ Song – Artist"
        var line: String {
            title.isEmpty ? "♪ Listening along with you" : "♪ \(title)" + (artist.map { " – \($0)" } ?? "")
        }
    }

    static let redirect = "glassmotion://spotify"
    static let refreshKey = "spotify.refresh"
    private static let accessKey = "spotify.access"

    static var isConnected: Bool { SharedSecrets.get(refreshKey) != nil }

    /// Allowed to see what the Music app is playing.
    static var canSeeAppleMusic: Bool { MPMediaLibrary.authorizationStatus() == .authorized }

    /// Whether the widget can find out what's playing by itself.
    static var canCheck: Bool { canSeeAppleMusic || isConnected }

    // MARK: Apple Music

    /// What the Music app is playing: a track, `.none` inside when nothing is.
    static func appleMusicNowPlaying() async -> Track?? {
        guard canSeeAppleMusic else { return nil }
        return await MainActor.run {
            let player = MPMusicPlayerController.systemMusicPlayer
            guard player.playbackState == .playing else { return .some(nil) }
            let item = player.nowPlayingItem
            let duration = item?.playbackDuration ?? 180
            let elapsed = player.currentPlaybackTime.isFinite ? player.currentPlaybackTime : 0
            return .some(Track(title: item?.title ?? "", artist: item?.artist,
                               until: Date().addingTimeInterval(max(30, duration - elapsed) + 15), source: "music"))
        }
    }

    // MARK: Signing in (PKCE: no secret needed)

    /// A random verifier and its challenge.
    static func makeVerifier() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64url(Data(bytes))
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        return (verifier, challenge)
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func authorizeURL(clientID: String, challenge: String) -> URL? {
        var parts = URLComponents(string: "https://accounts.spotify.com/authorize")
        parts?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: "user-read-currently-playing user-read-playback-state"),
        ]
        return parts?.url
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Swaps the code from the sign-in for tokens, and keeps them.
    static func finishSignIn(callback: URL, verifier: String, clientID: String) async throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value else {
            let reason = items.first(where: { $0.name == "error" })?.value ?? "no code"
            throw Failure(message: "Spotify didn't sign in (\(reason)).")
        }
        try await token(["grant_type": "authorization_code", "code": code, "redirect_uri": redirect,
                         "client_id": clientID, "code_verifier": verifier])
    }

    static func disconnect() {
        SharedSecrets.set(nil, for: refreshKey)
        SharedSecrets.set(nil, for: accessKey)
    }

    @discardableResult
    private static func token(_ form: [String: String]) async throws -> String {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String else {
            throw Failure(message: "Spotify didn't accept the sign-in. Check the Client ID and the Redirect URI.")
        }
        if let refresh = json["refresh_token"] as? String { SharedSecrets.set(refresh, for: refreshKey) }
        let expires = Date().addingTimeInterval((json["expires_in"] as? Double ?? 3600) - 60)
        SharedSecrets.set("\(expires.timeIntervalSince1970)|\(access)", for: accessKey)
        return access
    }

    /// A working access token, refreshed when it has run out.
    private static func accessToken(clientID: String) async throws -> String {
        if let saved = SharedSecrets.get(accessKey), let bar = saved.firstIndex(of: "|"),
           let expires = Double(saved[..<bar]), Date().timeIntervalSince1970 < expires {
            return String(saved[saved.index(after: bar)...])
        }
        guard let refresh = SharedSecrets.get(refreshKey) else { throw Failure(message: "Not connected to Spotify.") }
        return try await token(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID])
    }

    // MARK: What's playing

    /// What Spotify is playing now: a track, `.none` inside when nothing is, or nil when it
    /// couldn't tell (not connected, no network).
    static func spotifyNowPlaying(clientID: String) async -> Track?? {
        guard isConnected, let token = try? await accessToken(clientID: clientID) else { return nil }
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/currently-playing")!, timeoutInterval: 10)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
        if status == 204 { return .some(nil) }
        guard status == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard json["is_playing"] as? Bool == true, let item = json["item"] as? [String: Any] else { return .some(nil) }
        let duration = (item["duration_ms"] as? Double ?? 180_000) / 1000
        let progress = (json["progress_ms"] as? Double ?? 0) / 1000
        let artist = (item["artists"] as? [[String: Any]])?.first?["name"] as? String
            ?? (item["show"] as? [String: Any])?["name"] as? String
        return .some(Track(title: item["name"] as? String ?? "", artist: artist,
                           until: Date().addingTimeInterval(max(30, duration - progress) + 15), source: "spotify"))
    }

    /// Asks Apple Music and Spotify (whichever it may) and keeps the answer in the
    /// companion's state. Returns the state as updated.
    @discardableResult
    static func refresh() async -> CompanionState {
        var state = CompanionStore.load()
        var answers: [(source: String, track: Track?)] = []
        if let answer = await appleMusicNowPlaying() { answers.append(("music", answer)) }
        if let clientID = state.spotifyClientID, !clientID.isEmpty,
           let answer = await spotifyNowPlaying(clientID: clientID) {
            answers.append(("spotify", answer))
        }
        guard !answers.isEmpty else { return state }
        state = CompanionStore.load()
        if let playing = answers.compactMap(\.track).first {
            state.listening = playing
        } else if let source = state.listening?.source, answers.contains(where: { $0.source == source }) {
            // What it was listening to has stopped.
            state.listening = nil
        }
        CompanionStore.save(state, reload: false)
        return state
    }
}

/// For a Shortcuts automation: "When Spotify (or Music) is opened → Companion Listens
/// Along", and "is closed → … Playing: off".
struct CompanionListeningIntent: AppIntent {
    static let title: LocalizedStringResource = "Companion Listens Along"
    static let description = IntentDescription("Tell your companion you're listening to music, so it puts its headphones on too. Use it in a Shortcuts automation when your music app opens or closes.")

    @Parameter(title: "Playing", default: true)
    var playing: Bool

    @Parameter(title: "Song")
    var song: String?

    @Parameter(title: "For how many minutes", default: 60, inclusiveRange: (5, 240))
    var minutes: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Music is playing: \(\.$playing)") {
            \.$song
            \.$minutes
        }
    }

    func perform() async throws -> some IntentResult {
        CompanionStore.update { state in
            state.listening = playing
                ? CompanionMusic.Track(title: song ?? "", artist: nil,
                                       until: Date().addingTimeInterval(Double(minutes) * 60), source: "shortcut")
                : nil
        }
        return .result()
    }
}
