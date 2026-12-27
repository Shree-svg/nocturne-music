import Foundation
import SwiftUI
import UIKit
import AuthenticationServices
import CryptoKit
import Security
import MusicKit

// MARK: - Connections: YouTube sync, Spotify import, Apple Music import
//
// Official APIs only, with the user's own accounts and their own OAuth
// app Client IDs (entered in Settings > Connections). No client secrets
// exist in this app: Google iOS and Spotify both use OAuth 2.0 PKCE.
// Access/refresh tokens are stored in the Keychain only and never logged.

// MARK: Errors

enum ConnectionError: LocalizedError {
    case message(String)
    case http(Int, String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .http(let status, let text):
            return text.isEmpty ? "Request failed (HTTP \(status))."
                                : "HTTP \(status): \(text)"
        case .cancelled: return "Sign-in was cancelled."
        }
    }
}

// MARK: Keychain

enum KeychainStore {
    private static let service = "com.example.nocturne.tokens"

    static func set(_ value: String?, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard let value = value, !value.isEmpty,
              let data = value.data(using: .utf8) else { return }
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func get(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum OAuthProvider: String {
    case google
    case spotify

    var accessAccount: String { rawValue + "AccessToken" }
    var refreshAccount: String { rawValue + "RefreshToken" }
    var expiryAccount: String { rawValue + "TokenExpiry" }
}

struct OAuthTokens: Decodable {
    var accessToken: String
    var refreshToken: String?
    var expiresIn: Double?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

enum TokenVault {
    static func save(_ tokens: OAuthTokens, provider: OAuthProvider) {
        KeychainStore.set(tokens.accessToken, account: provider.accessAccount)
        if let refresh = tokens.refreshToken, !refresh.isEmpty {
            KeychainStore.set(refresh, account: provider.refreshAccount)
        }
        let expiry = Date().addingTimeInterval(tokens.expiresIn ?? 3600)
        KeychainStore.set(String(expiry.timeIntervalSince1970),
                          account: provider.expiryAccount)
    }

    static func clear(provider: OAuthProvider) {
        KeychainStore.set(nil, account: provider.accessAccount)
        KeychainStore.set(nil, account: provider.refreshAccount)
        KeychainStore.set(nil, account: provider.expiryAccount)
    }

    static func hasRefreshToken(provider: OAuthProvider) -> Bool {
        !(KeychainStore.get(account: provider.refreshAccount) ?? "").isEmpty
    }

    static func accessToken(provider: OAuthProvider) -> String? {
        KeychainStore.get(account: provider.accessAccount)
    }

    static func refreshToken(provider: OAuthProvider) -> String? {
        KeychainStore.get(account: provider.refreshAccount)
    }

    static func accessTokenIsFresh(provider: OAuthProvider) -> Bool {
        guard accessToken(provider: provider) != nil,
              let raw = KeychainStore.get(account: provider.expiryAccount),
              let expiry = Double(raw) else { return false }
        return Date(timeIntervalSince1970: expiry)
            .timeIntervalSinceNow > 60
    }
}

// MARK: PKCE + web sign-in

enum PKCE {
    static func make() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URL(Data(bytes))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return (verifier, base64URL(Data(Array(digest))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Presents ASWebAuthenticationSession and awaits the callback URL.
/// The app never sees the user's password.
final class WebAuthPresenter: NSObject,
                              ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func presentationAnchor(for session: ASWebAuthenticationSession)
        -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let window = scene.windows.first(where: { $0.isKeyWindow }) {
                return window
            }
        }
        return scenes.first?.windows.first ?? UIWindow()
    }

    @MainActor
    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url, callbackURLScheme: callbackScheme
            ) { callbackURL, error in
                if let callbackURL = callbackURL {
                    continuation.resume(returning: callbackURL)
                } else if let authError = error as? ASWebAuthenticationSessionError,
                          authError.code == .canceledLogin {
                    continuation.resume(throwing: ConnectionError.cancelled)
                } else {
                    continuation.resume(throwing: ConnectionError.message(
                        error?.localizedDescription ?? "Sign-in failed."))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                continuation.resume(throwing: ConnectionError.message(
                    "Could not open the sign-in page."))
            }
        }
    }
}

// MARK: Small HTTP helpers

enum HTTPHelper {
    static func formEncode(_ fields: [(String, String)]) -> Data {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = fields.map { key, value in
            let encodedKey = key.addingPercentEncoding(
                withAllowedCharacters: allowed) ?? key
            let encodedValue = value.addingPercentEncoding(
                withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }

    static func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (data, status)
    }

    /// Pulls a short human message out of Google/Spotify error JSON.
    /// Never includes tokens (error bodies don't contain them).
    static func errorMessage(from data: Data) -> String {
        struct GoogleError: Decodable {
            struct Inner: Decodable {
                var message: String?
                var status: String?
                struct Detail: Decodable { var reason: String? }
                var errors: [Detail]?
            }
            var error: Inner?
        }
        struct SpotifyError: Decodable {
            struct Inner: Decodable { var message: String? }
            var error: Inner?
        }
        struct OAuthError: Decodable {
            var error: String?
            var errorDescription: String?
            enum CodingKeys: String, CodingKey {
                case error
                case errorDescription = "error_description"
            }
        }
        if let decoded = try? JSONDecoder().decode(GoogleError.self, from: data),
           let inner = decoded.error {
            if let reason = inner.errors?.first?.reason, !reason.isEmpty {
                return reason
            }
            if let message = inner.message, !message.isEmpty { return message }
            if let status = inner.status, !status.isEmpty { return status }
        }
        if let decoded = try? JSONDecoder().decode(SpotifyError.self, from: data),
           let message = decoded.error?.message, !message.isEmpty {
            return message
        }
        if let decoded = try? JSONDecoder().decode(OAuthError.self, from: data) {
            if let description = decoded.errorDescription, !description.isEmpty {
                return description
            }
            if let error = decoded.error, !error.isEmpty { return error }
        }
        return ""
    }
}

// MARK: Link / ID parsing

enum LinkParser {
    /// "123-abc.apps.googleusercontent.com" ->
    /// "com.googleusercontent.apps.123-abc". Accepts the reversed
    /// scheme pasted directly too.
    static func googleRedirectScheme(clientID: String) -> String? {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("com.googleusercontent.apps.") {
            return trimmed
        }
        let suffix = ".apps.googleusercontent.com"
        guard trimmed.hasSuffix(suffix) else { return nil }
        let prefix = String(trimmed.dropLast(suffix.count))
        guard !prefix.isEmpty else { return nil }
        return "com.googleusercontent.apps." + prefix
    }

    static func isYouTubePlaylistID(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 13 else { return false }
        let prefixes = ["PL", "UU", "OL", "RD", "FL", "LL", "WL"]
        guard prefixes.contains(where: { trimmed.hasPrefix($0) }) else {
            return false
        }
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Accepts a bare playlist ID or any YouTube/YouTube Music URL
    /// with a list= parameter.
    static func youtubePlaylistID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if isYouTubePlaylistID(trimmed) { return trimmed }
        guard let components = URLComponents(string: trimmed),
              let items = components.queryItems else { return nil }
        for item in items where item.name == "list" {
            if let value = item.value, isYouTubePlaylistID(value) {
                return value
            }
        }
        return nil
    }

    static func spotifyPlaylistID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        func isID(_ value: String) -> Bool {
            guard value.count == 22 else { return false }
            let allowed = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
            return value.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
        if isID(trimmed) { return trimmed }
        if trimmed.hasPrefix("spotify:playlist:") {
            let candidate = String(trimmed.dropFirst("spotify:playlist:".count))
                .split(separator: "?").first.map(String.init) ?? ""
            return isID(candidate) ? candidate : nil
        }
        guard let components = URLComponents(string: trimmed) else { return nil }
        let parts = components.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "playlist"),
           index + 1 < parts.count, isID(parts[index + 1]) {
            return parts[index + 1]
        }
        return nil
    }

    static func applePlaylistID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        func isID(_ value: String) -> Bool {
            guard value.hasPrefix("pl."), value.count > 3 else { return false }
            let allowed = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
            return value.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
        if isID(trimmed) { return trimmed }
        guard let components = URLComponents(string: trimmed) else { return nil }
        for part in components.path.split(separator: "/").map(String.init) {
            if isID(part) { return part }
        }
        return nil
    }
}

// MARK: OAuth (PKCE, no client secret)

enum OAuthService {
    private static var currentPresenter: WebAuthPresenter?

    @MainActor
    static func authorise(authURL: URL, callbackScheme: String,
                          expectedState: String) async throws -> String {
        let presenter = WebAuthPresenter()
        currentPresenter = presenter
        defer { currentPresenter = nil }
        let callback = try await presenter.authenticate(
            url: authURL, callbackScheme: callbackScheme)
        let items = URLComponents(url: callback,
                                  resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }
        if let error = value("error"), !error.isEmpty {
            throw ConnectionError.message("Sign-in was refused (\(error)).")
        }
        guard value("state") == expectedState else {
            throw ConnectionError.message("Sign-in response did not match. Try again.")
        }
        guard let code = value("code"), !code.isEmpty else {
            throw ConnectionError.message("Sign-in did not return a code.")
        }
        return code
    }

    static func exchangeCode(tokenURL: String,
                             fields: [(String, String)],
                             provider: OAuthProvider) async throws {
        guard let url = URL(string: tokenURL) else {
            throw ConnectionError.message("Bad token URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded",
                         forHTTPHeaderField: "Content-Type")
        request.httpBody = HTTPHelper.formEncode(fields)
        let (data, status) = try await HTTPHelper.send(request)
        guard (200...299).contains(status),
              let tokens = try? JSONDecoder().decode(OAuthTokens.self, from: data)
        else {
            throw ConnectionError.http(
                status, HTTPHelper.errorMessage(from: data))
        }
        TokenVault.save(tokens, provider: provider)
    }

    static func tokenURL(for provider: OAuthProvider) -> String {
        switch provider {
        case .google: return "https://oauth2.googleapis.com/token"
        case .spotify: return "https://accounts.spotify.com/api/token"
        }
    }

    /// Returns a usable access token, refreshing first if needed.
    static func validAccessToken(provider: OAuthProvider,
                                 clientID: String) async throws -> String {
        if TokenVault.accessTokenIsFresh(provider: provider),
           let token = TokenVault.accessToken(provider: provider) {
            return token
        }
        guard let refresh = TokenVault.refreshToken(provider: provider),
              !refresh.isEmpty else {
            throw ConnectionError.message(provider == .google
                ? "YouTube is not connected. Connect it in Settings > Connections."
                : "Spotify is not connected. Connect it in Settings > Connections.")
        }
        do {
            try await exchangeCode(
                tokenURL: tokenURL(for: provider),
                fields: [("grant_type", "refresh_token"),
                         ("refresh_token", refresh),
                         ("client_id", clientID)],
                provider: provider)
        } catch {
            // A dead refresh token means reconnecting is the only fix.
            if case ConnectionError.http(let status, _) = error,
               status == 400 || status == 401 {
                TokenVault.clear(provider: provider)
                throw ConnectionError.message(
                    "Your \(provider == .google ? "YouTube" : "Spotify") sign-in expired. Connect again in Settings > Connections.")
            }
            throw error
        }
        guard let token = TokenVault.accessToken(provider: provider) else {
            throw ConnectionError.message("Could not refresh the sign-in.")
        }
        return token
    }

    /// Forces a refresh (used after a 401 from the API).
    static func forceRefresh(provider: OAuthProvider,
                             clientID: String) async throws -> String {
        KeychainStore.set("0", account: provider.expiryAccount)
        return try await validAccessToken(provider: provider, clientID: clientID)
    }
}

// MARK: LibraryStore — connections, linking and YouTube sync

extension LibraryStore {
    /// No pre-linked playlists in the shareable build: link
    /// your own from a playlist's YouTube Music section.
    static let knownYouTubePlaylists: [String: String] = [:]

    static func isYouTubePlaylistID(_ value: String) -> Bool {
        LinkParser.isYouTubePlaylistID(value)
    }

    /// Migration for already-seeded installs: link the five known
    /// playlists by name and turn sync on for them.
    func linkKnownYouTubePlaylists() {
        var changed = false
        for index in playlists.indices {
            if playlists[index].youtubePlaylistID == nil,
               let known = Self.knownYouTubePlaylists[playlists[index].name] {
                playlists[index].youtubePlaylistID = known
                changed = true
            }
            if playlists[index].youtubePlaylistID != nil,
               playlists[index].syncToYouTube == nil,
               Self.knownYouTubePlaylists[playlists[index].name]
                   == playlists[index].youtubePlaylistID {
                playlists[index].syncToYouTube = true
                changed = true
            }
        }
        if changed { save() }
    }


    /// Shareable build: no personal audit migration.
    func migrateOfficialVersionsIfNeeded() {}

    func refreshConnectionStates() {
        googleConnected = TokenVault.hasRefreshToken(provider: .google)
        spotifyConnected = TokenVault.hasRefreshToken(provider: .spotify)
    }

    func setPlaylistSync(_ playlist: Playlist, enabled: Bool) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id })
        else { return }
        playlists[index].syncToYouTube = enabled
        save()
    }

    @discardableResult
    func linkPlaylist(_ playlist: Playlist, input: String) -> Bool {
        guard let youtubeID = LinkParser.youtubePlaylistID(from: input),
              let index = playlists.firstIndex(where: { $0.id == playlist.id })
        else { return false }
        playlists[index].youtubePlaylistID = youtubeID
        if playlists[index].syncToYouTube == nil {
            playlists[index].syncToYouTube = true
        }
        save()
        return true
    }

    func unlinkPlaylist(_ playlist: Playlist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id })
        else { return }
        playlists[index].youtubePlaylistID = nil
        playlists[index].syncToYouTube = false
        save()
    }

    func pendingSyncCount(for playlist: Playlist) -> Int {
        pendingYouTubeSync.filter { $0.localPlaylistID == playlist.id }.count
    }

    /// Queues a manual add for YouTube sync. Bulk imports/merges do not
    /// call this, so importing a playlist never floods YouTube (or the
    /// API quota) with songs that are already there.
    func enqueueYouTubeSync(track: Track, playlist: Playlist) {
        guard playlist.syncEnabled,
              let youtubeID = playlist.youtubePlaylistID,
              !youtubeID.isEmpty else { return }
        let key = Self.importKey(for: track)
        let alreadyQueued = pendingYouTubeSync.contains {
            $0.localPlaylistID == playlist.id
                && Self.importKey(for: $0.track) == key
        }
        if !alreadyQueued {
            pendingYouTubeSync.append(PendingYouTubeSync(
                id: UUID().uuidString,
                localPlaylistID: playlist.id,
                youtubePlaylistID: youtubeID,
                track: track,
                createdAt: Date().timeIntervalSince1970,
                attempts: 0,
                lastError: nil))
            save()
        }
        youtubeSyncMessage = googleConnected
            ? "Syncing “\(track.title)” to YouTube…"
            : "\(pendingYouTubeSync.count) song(s) waiting. Connect YouTube in Settings > Connections to sync them."
        Task { await self.syncPendingYouTube() }
    }

    private func updateTrackExternalURL(trackID: String, url: String) {
        for pIndex in playlists.indices {
            for tIndex in playlists[pIndex].tracks.indices
            where playlists[pIndex].tracks[tIndex].id == trackID {
                playlists[pIndex].tracks[tIndex].externalURL = url
            }
        }
        for index in favourites.indices where favourites[index].id == trackID {
            favourites[index].externalURL = url
        }
        for index in history.indices where history[index].id == trackID {
            history[index].externalURL = url
        }
    }

    static func youtubeVideoID(for track: Track) -> String? {
        if track.id.hasPrefix("yt-") {
            let candidate = String(track.id.dropFirst(3))
            if isYouTubeVideoID(candidate) { return candidate }
        }
        if let external = track.externalURL {
            return youtubeVideoID(from: external)
        }
        return nil
    }

    /// Sends queued adds to YouTube. Safe to call repeatedly: items are
    /// removed only on success (or "already in playlist"), everything
    /// else stays queued with its error for the next attempt.
    @MainActor
    func syncPendingYouTube(allowRetryAfterRefresh: Bool = true) async {
        guard !youtubeSyncing, !pendingYouTubeSync.isEmpty else { return }
        guard googleConnected else {
            youtubeSyncMessage =
                "\(pendingYouTubeSync.count) song(s) waiting. Connect YouTube in Settings > Connections to sync them."
            return
        }
        youtubeSyncing = true
        defer { youtubeSyncing = false }

        var token: String
        do {
            token = try await OAuthService.validAccessToken(
                provider: .google, clientID: googleClientID)
        } catch {
            refreshConnectionStates()
            youtubeSyncMessage = error.localizedDescription
            return
        }

        var synced = 0
        var refreshedAfter401 = false
        var needsRetryAfterRefresh = false
        var stopMessage: String?

        for item in pendingYouTubeSync {
            var videoID = Self.youtubeVideoID(for: item.track)

            if videoID == nil {
                guard autoMatchYouTube else {
                    markPending(item, error:
                        "No YouTube link for this song. Turn on auto-match in Settings > Connections, or add it in YouTube Music yourself.")
                    continue
                }
                do {
                    videoID = try await YouTubeAPI.searchVideoID(
                        title: item.track.title, artist: item.track.artist,
                        token: token)
                } catch let error as ConnectionError {
                    if case .http(let status, let message) = error {
                        if status == 401, !refreshedAfter401 {
                            refreshedAfter401 = true
                            if let newToken = try? await OAuthService.forceRefresh(
                                provider: .google, clientID: googleClientID) {
                                token = newToken
                                needsRetryAfterRefresh = true
                                continue
                            }
                        }
                        if status == 403 {
                            stopMessage = "YouTube quota or permission limit hit (\(message)). Songs stay queued — try again tomorrow."
                            break
                        }
                    }
                    markPending(item, error: error.localizedDescription)
                    continue
                } catch {
                    markPending(item, error: error.localizedDescription)
                    continue
                }
                guard let matchedID = videoID else {
                    markPending(item, error:
                        "No YouTube match found for “\(item.track.title)”.")
                    continue
                }
                updateTrackExternalURL(
                    trackID: item.track.id,
                    url: "https://music.youtube.com/watch?v=\(matchedID)")
                save()
            }

            guard let finalVideoID = videoID else { continue }
            do {
                try await YouTubeAPI.insert(
                    videoID: finalVideoID,
                    playlistID: item.youtubePlaylistID, token: token)
                pendingYouTubeSync.removeAll { $0.id == item.id }
                synced += 1
                save()
            } catch let error as ConnectionError {
                if case .http(let status, let message) = error {
                    if status == 409 {
                        // Already in the YouTube playlist: done.
                        pendingYouTubeSync.removeAll { $0.id == item.id }
                        synced += 1
                        save()
                        continue
                    }
                    if status == 401, !refreshedAfter401 {
                        refreshedAfter401 = true
                        if let newToken = try? await OAuthService.forceRefresh(
                            provider: .google, clientID: googleClientID) {
                            token = newToken
                            needsRetryAfterRefresh = true
                            continue
                        }
                    }
                    if status == 403 {
                        stopMessage = "YouTube quota or permission limit hit (\(message)). Songs stay queued — try again tomorrow."
                        markPending(item, error: message)
                        break
                    }
                    markPending(item, error: "HTTP \(status): \(message)")
                } else {
                    markPending(item, error: error.localizedDescription)
                }
            } catch {
                // Offline etc: keep queued, try again later.
                markPending(item, error: error.localizedDescription)
            }
        }

        if needsRetryAfterRefresh, allowRetryAfterRefresh,
           stopMessage == nil, !pendingYouTubeSync.isEmpty {
            youtubeSyncing = false
            await syncPendingYouTube(allowRetryAfterRefresh: false)
            return
        }
        refreshConnectionStates()
        if let stopMessage = stopMessage {
            youtubeSyncMessage = stopMessage
        } else if pendingYouTubeSync.isEmpty {
            youtubeSyncMessage = synced > 0
                ? "Synced \(synced) song(s) to YouTube."
                : "YouTube sync is up to date."
        } else {
            youtubeSyncMessage =
                "\(pendingYouTubeSync.count) song(s) still waiting to sync. \(pendingYouTubeSync.first?.lastError ?? "")"
        }
        save()
    }

    private func markPending(_ item: PendingYouTubeSync, error: String) {
        if let index = pendingYouTubeSync.firstIndex(where: { $0.id == item.id }) {
            pendingYouTubeSync[index].attempts += 1
            pendingYouTubeSync[index].lastError = error
            save()
        }
    }

    // MARK: Connect / disconnect

    @MainActor
    func connectGoogle() async throws {
        let clientID = googleClientID.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard let scheme = LinkParser.googleRedirectScheme(clientID: clientID)
        else {
            throw ConnectionError.message(
                "Enter your Google iOS OAuth Client ID first (it ends in .apps.googleusercontent.com).")
        }
        let pkce = PKCE.make()
        let state = UUID().uuidString
        let redirectURI = "\(scheme):/oauth2redirect"
        var components = URLComponents(
            string: "https://accounts.google.com/o/oauth2/v2/auth")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope",
                         value: "https://www.googleapis.com/auth/youtube.force-ssl"),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]
        guard let authURL = components?.url else {
            throw ConnectionError.message("Could not build the Google sign-in URL.")
        }
        let code = try await OAuthService.authorise(
            authURL: authURL, callbackScheme: scheme, expectedState: state)
        try await OAuthService.exchangeCode(
            tokenURL: OAuthService.tokenURL(for: .google),
            fields: [("code", code),
                     ("client_id", clientID),
                     ("redirect_uri", redirectURI),
                     ("grant_type", "authorization_code"),
                     ("code_verifier", pkce.verifier)],
            provider: .google)
        refreshConnectionStates()
        youtubeSyncMessage = "YouTube connected."
        await syncPendingYouTube()
    }

    @MainActor
    func disconnectGoogle() async {
        // Best-effort revoke, then always delete locally.
        if let token = TokenVault.refreshToken(provider: .google)
            ?? TokenVault.accessToken(provider: .google),
           let url = URL(string: "https://oauth2.googleapis.com/revoke") {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded",
                             forHTTPHeaderField: "Content-Type")
            request.httpBody = HTTPHelper.formEncode([("token", token)])
            _ = try? await HTTPHelper.send(request)
        }
        TokenVault.clear(provider: .google)
        refreshConnectionStates()
        youtubeSyncMessage = "YouTube disconnected. Queued songs are kept."
    }

    @MainActor
    func connectSpotify() async throws {
        let clientID = spotifyClientID.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            throw ConnectionError.message(
                "Enter your Spotify Client ID first (Settings > Connections).")
        }
        let pkce = PKCE.make()
        let state = UUID().uuidString
        var components = URLComponents(
            string: "https://accounts.spotify.com/authorize")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri",
                         value: "nocturne://spotify-callback"),
            URLQueryItem(name: "scope",
                         value: "playlist-read-private playlist-read-collaborative"),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "state", value: state)
        ]
        guard let authURL = components?.url else {
            throw ConnectionError.message("Could not build the Spotify sign-in URL.")
        }
        let code = try await OAuthService.authorise(
            authURL: authURL, callbackScheme: "nocturne",
            expectedState: state)
        try await OAuthService.exchangeCode(
            tokenURL: OAuthService.tokenURL(for: .spotify),
            fields: [("grant_type", "authorization_code"),
                     ("code", code),
                     ("redirect_uri", "nocturne://spotify-callback"),
                     ("client_id", clientID),
                     ("code_verifier", pkce.verifier)],
            provider: .spotify)
        refreshConnectionStates()
    }

    func disconnectSpotify() {
        TokenVault.clear(provider: .spotify)
        refreshConnectionStates()
    }

    /// Shared by Spotify / Apple Music import: merge by playlist name
    /// with the same dedupe as Apollo import.
    @discardableResult
    func importExternalPlaylist(name: String, tracks: [Track],
                                sourceLabel: String) -> String {
        var preview = ApolloImportPreview()
        preview.groups = [ApolloImportGroup(name: name, tracks: tracks)]
        return applyApolloImport(preview, summaryPrefix: sourceLabel)
    }
}

// MARK: YouTube Data API (official)

enum YouTubeAPI {
    private struct SearchResponse: Decodable {
        struct Item: Decodable {
            struct ID: Decodable { var videoId: String? }
            var id: ID?
        }
        var items: [Item]?
    }

    /// search.list costs 100 quota units.
    static func searchVideoID(title: String, artist: String,
                              token: String) async throws -> String? {
        var components = URLComponents(
            string: "https://www.googleapis.com/youtube/v3/search")
        let query = artist.isEmpty ? title : "\(artist) \(title)"
        components?.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "videoCategoryId", value: "10"),
            URLQueryItem(name: "maxResults", value: "1"),
            URLQueryItem(name: "q", value: query)
        ]
        guard let url = components?.url else {
            throw ConnectionError.message("Could not build the search URL.")
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await HTTPHelper.send(request)
        guard (200...299).contains(status) else {
            throw ConnectionError.http(status, HTTPHelper.errorMessage(from: data))
        }
        let decoded = try? JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded?.items?.first?.id?.videoId
    }

    /// playlistItems.insert costs 50 quota units.
    static func insert(videoID: String, playlistID: String,
                       token: String) async throws {
        var components = URLComponents(
            string: "https://www.googleapis.com/youtube/v3/playlistItems")
        components?.queryItems = [URLQueryItem(name: "part", value: "snippet")]
        guard let url = components?.url else {
            throw ConnectionError.message("Could not build the insert URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "snippet": [
                "playlistId": playlistID,
                "resourceId": ["kind": "youtube#video", "videoId": videoID]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let (data, status) = try await HTTPHelper.send(request)
        guard (200...299).contains(status) else {
            throw ConnectionError.http(status, HTTPHelper.errorMessage(from: data))
        }
    }
}

// MARK: Spotify Web API (official, metadata import only)

struct SpotifyPlaylistSummary: Identifiable {
    var id: String
    var name: String
    var artworkURL: String?
    var trackCount: Int
    var ownerName: String
}

enum SpotifyAPI {
    private struct Image: Decodable { var url: String? }
    private struct Owner: Decodable { var displayName: String?
        enum CodingKeys: String, CodingKey { case displayName = "display_name" } }
    private struct TrackCount: Decodable { var total: Int? }
    private struct PlaylistItem: Decodable {
        var id: String?
        var name: String?
        var images: [Image]?
        var tracks: TrackCount?
        var owner: Owner?
    }
    private struct PlaylistsPage: Decodable {
        var items: [PlaylistItem]?
        var next: String?
    }
    private struct Artist: Decodable { var name: String? }
    private struct Album: Decodable { var name: String?; var images: [Image]? }
    private struct ExternalURLs: Decodable { var spotify: String? }
    private struct SpotifyTrack: Decodable {
        var id: String?
        var name: String?
        var artists: [Artist]?
        var album: Album?
        var durationMs: Double?
        var externalURLs: ExternalURLs?
        var isLocal: Bool?
        enum CodingKeys: String, CodingKey {
            case id, name, artists, album
            case durationMs = "duration_ms"
            case externalURLs = "external_urls"
            case isLocal = "is_local"
        }
    }
    private struct TrackEntry: Decodable { var track: SpotifyTrack? }
    private struct TracksPage: Decodable {
        var items: [TrackEntry]?
        var next: String?
    }
    private struct PlaylistMeta: Decodable {
        var name: String?
        var images: [Image]?
        var tracks: TrackCount?
    }

    private static func get(url: URL, token: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await HTTPHelper.send(request)
        guard (200...299).contains(status) else {
            let detail = HTTPHelper.errorMessage(from: data)
            let lower = detail.lowercased()
            if status == 403 || lower.contains("premium")
                || lower.contains("development") {
                throw ConnectionError.message(
                    "Spotify blocked this request (HTTP \(status)). "
                    + "Your Spotify app is in Development Mode and "
                    + "Spotify showed a Premium banner when it was "
                    + "created \u{2014} Web API access may be limited "
                    + "until your Spotify account has Premium. "
                    + (detail.isEmpty ? "" : "Spotify said: \(detail)"))
            }
            throw ConnectionError.http(status, detail)
        }
        return data
    }

    static func myPlaylists(clientID: String) async throws
        -> [SpotifyPlaylistSummary] {
        let token = try await OAuthService.validAccessToken(
            provider: .spotify, clientID: clientID)
        var summaries: [SpotifyPlaylistSummary] = []
        var nextURL: URL? = URL(
            string: "https://api.spotify.com/v1/me/playlists?limit=50")
        var pages = 0
        while let url = nextURL, pages < 20 {
            pages += 1
            let data = try await get(url: url, token: token)
            guard let page = try? JSONDecoder().decode(
                PlaylistsPage.self, from: data) else {
                throw ConnectionError.message("Spotify returned an unreadable playlist list.")
            }
            for item in page.items ?? [] {
                guard let id = item.id, let name = item.name else { continue }
                summaries.append(SpotifyPlaylistSummary(
                    id: id, name: name,
                    artworkURL: item.images?.first?.url,
                    trackCount: item.tracks?.total ?? 0,
                    ownerName: item.owner?.displayName ?? ""))
            }
            nextURL = page.next.flatMap { URL(string: $0) }
        }
        return summaries
    }

    static func playlist(id: String, clientID: String) async throws
        -> (name: String, tracks: [Track]) {
        let token = try await OAuthService.validAccessToken(
            provider: .spotify, clientID: clientID)
        var name = "Spotify Playlist"
        if let metaURL = URL(
            string: "https://api.spotify.com/v1/playlists/\(id)?fields=name,images,tracks.total"),
           let data = try? await get(url: metaURL, token: token),
           let meta = try? JSONDecoder().decode(PlaylistMeta.self, from: data),
           let metaName = meta.name, !metaName.isEmpty {
            name = metaName
        }
        var tracks: [Track] = []
        var components = URLComponents(
            string: "https://api.spotify.com/v1/playlists/\(id)/items")
        components?.queryItems = [
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "fields",
                         value: "items(track(id,name,artists(name),album(name,images),duration_ms,external_urls,is_local)),next")
        ]
        var nextURL = components?.url
        var pages = 0
        while let url = nextURL, pages < 50 {
            pages += 1
            let data = try await get(url: url, token: token)
            guard let page = try? JSONDecoder().decode(
                TracksPage.self, from: data) else {
                throw ConnectionError.message("Spotify returned unreadable playlist tracks.")
            }
            for entry in page.items ?? [] {
                guard let spotifyTrack = entry.track,
                      let title = spotifyTrack.name, !title.isEmpty else {
                    continue
                }
                let artist = (spotifyTrack.artists ?? [])
                    .compactMap { $0.name }.joined(separator: ", ")
                tracks.append(Track(
                    id: spotifyTrack.id.map { "spotify-\($0)" }
                        ?? "imported-\(UUID().uuidString)",
                    title: title,
                    artist: artist,
                    album: spotifyTrack.album?.name ?? "",
                    duration: spotifyTrack.durationMs.map { $0 / 1000 },
                    artworkURL: spotifyTrack.album?.images?.first?.url,
                    artworkFileName: nil,
                    source: .metadata,
                    fileName: nil,
                    streamURL: nil,
                    externalURL: nil,
                    spotifyURL: spotifyTrack.externalURLs?.spotify))
            }
            nextURL = page.next.flatMap { URL(string: $0) }
        }
        return (name, tracks)
    }
}

// MARK: Apple Music import (MusicKit)

enum AppleMusicImport {
    static func authorise() async throws {
        let status = await MusicAuthorization.request()
        switch status {
        case .authorized:
            return
        case .denied, .restricted:
            throw ConnectionError.message(
                "Apple Music access was not allowed. You can change it in iPhone Settings > Nocturne > Media & Apple Music.")
        case .notDetermined:
            throw ConnectionError.message(
                "Apple Music access was not decided. Try again.")
        @unknown default:
            throw ConnectionError.message(
                "Apple Music access is unavailable. MusicKit may need to be enabled for this app's bundle ID in the Apple Developer portal (usually a paid developer account).")
        }
    }

    static func libraryPlaylists() async throws -> [MusicKit.Playlist] {
        try await authorise()
        let request = MusicLibraryRequest<MusicKit.Playlist>()
        let response = try await request.response()
        return Array(response.items)
    }

    static func tracks(for playlist: MusicKit.Playlist) async throws -> [Track] {
        let detailed = try await playlist.with([.tracks])
        return convert(detailed.tracks)
    }

    static func catalogPlaylist(id: String) async throws
        -> (name: String, tracks: [Track]) {
        try await authorise()
        var request = MusicCatalogResourceRequest<MusicKit.Playlist>(
            matching: \.id, equalTo: MusicItemID(id))
        request.properties = [.tracks]
        let response = try await request.response()
        guard let playlist = response.items.first else {
            throw ConnectionError.message(
                "That Apple Music playlist could not be found. Check the link, or paste its tracklist in Library > Import Playlist instead.")
        }
        return (playlist.name, convert(playlist.tracks))
    }

    private static func convert(
        _ collection: MusicItemCollection<MusicKit.Track>?) -> [Track] {
        guard let collection = collection else { return [] }
        var tracks: [Track] = []
        for item in collection {
            switch item {
            case .song(let song):
                tracks.append(Track(
                    id: "apple-\(song.id.rawValue)",
                    title: song.title,
                    artist: song.artistName,
                    album: song.albumTitle ?? "",
                    duration: song.duration,
                    artworkURL: song.artwork?.url(width: 300, height: 300)?
                        .absoluteString,
                    artworkFileName: nil,
                    source: .metadata,
                    fileName: nil,
                    streamURL: nil,
                    externalURL: nil,
                    spotifyURL: nil,
                    appleMusicURL: song.url?.absoluteString))
            case .musicVideo(let video):
                tracks.append(Track(
                    id: "apple-\(video.id.rawValue)",
                    title: video.title,
                    artist: video.artistName,
                    album: "",
                    duration: video.duration,
                    artworkURL: video.artwork?.url(width: 300, height: 300)?
                        .absoluteString,
                    artworkFileName: nil,
                    source: .metadata,
                    fileName: nil,
                    streamURL: nil,
                    externalURL: nil,
                    spotifyURL: nil,
                    appleMusicURL: video.url?.absoluteString))
            @unknown default:
                continue
            }
        }
        return tracks
    }
}

// MARK: Import preview (Spotify / Apple Music)

struct ExternalImportPreview: Identifiable {
    var id = UUID()
    var name: String
    var tracks: [Track]
    var sourceLabel: String
}

struct ExternalImportPreviewView: View {
    var preview: ExternalImportPreview
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section(preview.name) {
                    Text("\(preview.tracks.count) tracks")
                    Text("Songs are imported as a list with exact links. A playlist you already have with this name gains only songs that aren't in it yet.")
                        .font(.caption).foregroundColor(.secondary)
                    ForEach(Array(preview.tracks.prefix(8).enumerated()),
                            id: \.offset) { _, track in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).lineLimit(1)
                            if !track.artist.isEmpty {
                                Text(track.artist)
                                    .font(.caption).foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    if preview.tracks.count > 8 {
                        Text("+ \(preview.tracks.count - 8) more")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Section {
                    Button {
                        store.importExternalPlaylist(
                            name: preview.name, tracks: preview.tracks,
                            sourceLabel: preview.sourceLabel)
                        dismiss()
                    } label: {
                        Label("Import playlist",
                              systemImage: "tray.and.arrow.down")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(store.theme.color)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .navigationTitle("Import Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Cancel") { dismiss() }
            }
        }
    }
}

// MARK: Settings > Connections

struct ConnectionsSection: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var busy = false
    @State private var message: String?

    private var googleScheme: String? {
        LinkParser.googleRedirectScheme(clientID: store.googleClientID)
    }

    var body: some View {
        Section("Connections") {
            // YouTube
            VStack(alignment: .leading, spacing: 6) {
                Label("YouTube Music sync", systemImage: "play.rectangle.fill")
                    .font(.headline)
                Text(store.googleConnected ? "Connected" : "Not connected")
                    .font(.caption)
                    .foregroundColor(store.googleConnected ? .green : .secondary)
                TextField("Google iOS OAuth Client ID",
                          text: $store.googleClientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                if let scheme = googleScheme {
                    Text("In Xcode, add this exact URL scheme once: target > Info > URL Types > + : \(scheme)")
                        .font(.caption).foregroundColor(.secondary)
                        .textSelection(.enabled)
                }
                Text("One-time setup: sign in to Google Cloud Console with the account that owns your YouTube playlists, create a project in Personal mode (not External/Testing, whose login expires after 7 days), enable YouTube Data API v3, then Credentials > Create OAuth client ID > iOS, bundle ID com.example.nocturne (or your own changed bundle ID). Paste the Client ID above, add the URL scheme in Xcode, then Connect. Adding a song to a linked playlist then adds it to YouTube too. Deletions are never synced.")
                    .font(.caption).foregroundColor(.secondary)
                if store.googleConnected {
                    HStack {
                        Button("Sync Now") {
                            Task { await store.syncPendingYouTube() }
                        }
                        .disabled(store.youtubeSyncing)
                        Button("Disconnect", role: .destructive) {
                            Task { await store.disconnectGoogle() }
                        }
                    }
                } else {
                    Button("Connect YouTube") {
                        run { try await store.connectGoogle() }
                    }
                    .disabled(busy)
                }
                Toggle("Auto-match songs without a YouTube link",
                       isOn: $store.autoMatchYouTube)
                LabeledContent("Waiting to sync",
                               value: "\(store.pendingYouTubeSync.count)")
                if let syncMessage = store.youtubeSyncMessage {
                    Text(syncMessage).font(.caption).foregroundColor(.secondary)
                }
                Text("Quota: each add uses 50 units, each auto-match search 100; the free daily quota is 10,000.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(.vertical, 4)

            // Spotify
            VStack(alignment: .leading, spacing: 6) {
                Label("Spotify import", systemImage: "music.note")
                    .font(.headline)
                Text(store.spotifyConnected ? "Connected" : "Not connected")
                    .font(.caption)
                    .foregroundColor(store.spotifyConnected ? .green : .secondary)
                TextField("Spotify Client ID", text: $store.spotifyClientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                Text("Create your own free Spotify Developer app (2 minutes, steps in the README), paste its Client ID above, then tap Connect Spotify. Note: Spotify Development Mode may require the app owner to have Spotify Premium; if Connect or import fails with a Premium/development-mode error, that is why.")
                    .font(.caption).foregroundColor(.secondary)
                if store.spotifyConnected {
                    Button("Disconnect Spotify", role: .destructive) {
                        store.disconnectSpotify()
                    }
                } else {
                    Button("Connect Spotify") {
                        run { try await store.connectSpotify() }
                    }
                    .disabled(busy)
                }
            }
            .padding(.vertical, 4)

            // TuneMyMusic (optional Premium API key for share links)
            TuneMyMusicSettingsSection()

            if busy {
                HStack { ProgressView(); Text("Working…") }
            }
            if let message = message {
                Text(message).font(.caption).foregroundColor(.secondary)
            }
        }
        .onAppear { store.refreshConnectionStates() }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        message = nil
        Task {
            do {
                try await action()
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: Playlist detail — YouTube link & sync

struct PlaylistSyncSection: View {
    var playlistID: String
    @EnvironmentObject private var store: LibraryStore
    @State private var linkInput = ""
    @State private var message: String?

    private var playlist: Playlist? {
        store.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        if let playlist = playlist {
            Section("YouTube Music") {
                if let youtubeID = playlist.youtubePlaylistID {
                    LabeledContent("Linked playlist", value: youtubeID)
                        .font(.caption)
                    Toggle("Add new songs to YouTube too",
                           isOn: Binding(
                               get: { playlist.syncEnabled },
                               set: { store.setPlaylistSync(playlist,
                                                            enabled: $0) }))
                    let pending = store.pendingSyncCount(for: playlist)
                    if pending > 0 {
                        LabeledContent("Waiting to sync", value: "\(pending)")
                        Button(store.youtubeSyncing ? "Syncing…" : "Sync Now") {
                            Task { await store.syncPendingYouTube() }
                        }
                        .disabled(store.youtubeSyncing)
                    }
                    if !store.googleConnected {
                        Text("Connect YouTube in Settings > Connections so adds can sync. Songs you add meanwhile stay queued.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Button("Unlink YouTube Playlist", role: .destructive) {
                        store.unlinkPlaylist(playlist)
                    }
                } else {
                    Text("Link this playlist to a YouTube playlist and songs you add here will be added there too. Deletions are never synced.")
                        .font(.caption).foregroundColor(.secondary)
                    TextField("YouTube playlist link or ID", text: $linkInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption)
                    Button("Link YouTube Playlist") {
                        if store.linkPlaylist(playlist, input: linkInput) {
                            message = "Linked. New adds will sync to YouTube."
                            linkInput = ""
                        } else {
                            message = "That doesn't look like a YouTube playlist link or ID (it starts with PL)."
                        }
                    }
                    .disabled(linkInput.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
                if let message = message {
                    Text(message).font(.caption).foregroundColor(.secondary)
                }
                if let syncMessage = store.youtubeSyncMessage {
                    Text(syncMessage).font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }
}

// MARK: Import from Spotify

struct SpotifyImportView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var playlists: [SpotifyPlaylistSummary] = []
    @State private var pasteInput = ""
    @State private var loading = false
    @State private var message: String?
    @State private var preview: ExternalImportPreview?

    var body: some View {
        NavigationStack {
            List {
                Section("Paste a Spotify playlist link") {
                    TextField("open.spotify.com/playlist/…",
                              text: $pasteInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption)
                    Button("Fetch Playlist") {
                        Task { await fetchPasted() }
                    }
                    .disabled(loading || pasteInput.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
                Section("Your Spotify playlists") {
                    if !store.spotifyConnected {
                        Text("Connect Spotify in Settings > Connections first (create your own Spotify Developer app and paste its Client ID \u{2014} README has the steps), then come back here.")
                            .font(.caption).foregroundColor(.secondary)
                    } else if playlists.isEmpty {
                        Button("Load My Playlists") {
                            Task { await loadMine() }
                        }
                        .disabled(loading)
                    }
                    ForEach(playlists) { summary in
                        Button {
                            Task { await fetch(id: summary.id) }
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(track: nil,
                                            artworkURL: summary.artworkURL,
                                            size: 48)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(summary.name).lineLimit(1)
                                        .foregroundColor(.primary)
                                    Text("\(summary.trackCount) tracks\(summary.ownerName.isEmpty ? "" : " · \(summary.ownerName)")")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .disabled(loading)
                    }
                }
                if loading {
                    Section { HStack { ProgressView(); Text("Loading…") } }
                }
                if let message = message {
                    Section {
                        Text(message).font(.caption).foregroundColor(.secondary)
                    }
                }
                Section {
                    Text("Imported songs are a list with exact Spotify links. Spotify showed a Premium banner when your app was created, so Web API access may be limited until your account has Premium \u{2014} if import fails with a Premium/development-mode error, that is why.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Import from Spotify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(item: $preview) { preview in
                ExternalImportPreviewView(preview: preview)
                    .environmentObject(store)
            }
            .onAppear { store.refreshConnectionStates() }
        }
    }

    private func loadMine() async {
        loading = true
        message = nil
        do {
            playlists = try await SpotifyAPI.myPlaylists(
                clientID: store.spotifyClientID)
            if playlists.isEmpty {
                message = "No playlists found on this Spotify account."
            }
        } catch {
            message = error.localizedDescription
        }
        loading = false
    }

    private func fetchPasted() async {
        guard let id = LinkParser.spotifyPlaylistID(from: pasteInput) else {
            message = "That doesn't look like a Spotify playlist link."
            return
        }
        await fetch(id: id)
    }

    private func fetch(id: String) async {
        loading = true
        message = nil
        do {
            let result = try await SpotifyAPI.playlist(
                id: id, clientID: store.spotifyClientID)
            if result.tracks.isEmpty {
                message = "No tracks found in that playlist."
            } else {
                preview = ExternalImportPreview(
                    name: result.name, tracks: result.tracks,
                    sourceLabel: "Spotify import")
            }
        } catch {
            message = error.localizedDescription
        }
        loading = false
    }
}

// MARK: Import from Apple Music

struct AppleMusicImportView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var playlists: [MusicKit.Playlist] = []
    @State private var pasteInput = ""
    @State private var loading = false
    @State private var message: String?
    @State private var preview: ExternalImportPreview?

    var body: some View {
        NavigationStack {
            List {
                Section("Paste an Apple Music playlist link") {
                    TextField("music.apple.com/…/playlist/…/pl.…",
                              text: $pasteInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption)
                    Button("Fetch Playlist") {
                        Task { await fetchPasted() }
                    }
                    .disabled(loading || pasteInput.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
                Section("Your Apple Music library") {
                    if playlists.isEmpty {
                        Button("Load My Playlists") {
                            Task { await loadMine() }
                        }
                        .disabled(loading)
                    }
                    ForEach(playlists, id: \.id) { playlist in
                        Button {
                            Task { await fetch(playlist) }
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(
                                    track: nil,
                                    artworkURL: playlist.artwork?
                                        .url(width: 200, height: 200)?
                                        .absoluteString,
                                    size: 48)
                                Text(playlist.name).lineLimit(1)
                                    .foregroundColor(.primary)
                            }
                        }
                        .disabled(loading)
                    }
                }
                if loading {
                    Section { HStack { ProgressView(); Text("Loading…") } }
                }
                if let message = message {
                    Section {
                        Text(message).font(.caption).foregroundColor(.secondary)
                    }
                }
                Section {
                    Text("Apple Music import uses MusicKit. It may need MusicKit enabled for this app's bundle ID in the Apple Developer portal, which generally needs a paid developer account — with free signing it can fail. If it does, paste the playlist's tracklist in Library > Import Playlist (CSV / Paste) instead.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Import from Apple Music")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(item: $preview) { preview in
                ExternalImportPreviewView(preview: preview)
                    .environmentObject(store)
            }
        }
    }

    private func loadMine() async {
        loading = true
        message = nil
        do {
            playlists = try await AppleMusicImport.libraryPlaylists()
            if playlists.isEmpty {
                message = "No playlists found in your Apple Music library."
            }
        } catch {
            message = error.localizedDescription
        }
        loading = false
    }

    private func fetch(_ playlist: MusicKit.Playlist) async {
        loading = true
        message = nil
        do {
            let tracks = try await AppleMusicImport.tracks(for: playlist)
            if tracks.isEmpty {
                message = "No tracks found in that playlist."
            } else {
                preview = ExternalImportPreview(
                    name: playlist.name, tracks: tracks,
                    sourceLabel: "Apple Music import")
            }
        } catch {
            message = error.localizedDescription
        }
        loading = false
    }

    private func fetchPasted() async {
        guard let id = LinkParser.applePlaylistID(from: pasteInput) else {
            message = "That doesn't look like an Apple Music playlist link (it ends in pl.…)."
            return
        }
        loading = true
        message = nil
        do {
            let result = try await AppleMusicImport.catalogPlaylist(id: id)
            if result.tracks.isEmpty {
                message = "No tracks found in that playlist."
            } else {
                preview = ExternalImportPreview(
                    name: result.name, tracks: result.tracks,
                    sourceLabel: "Apple Music import")
            }
        } catch {
            message = error.localizedDescription
        }
        loading = false
    }
}
