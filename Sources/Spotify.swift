import SwiftUI
import AuthenticationServices
import CryptoKit

struct Track: Decodable {
    struct Artist: Decodable { let name: String }
    struct Album: Decodable { let images: [Img]? }
    let name: String
    let artists: [Artist]?
    let album: Album?
    let duration_ms: Int?
}

struct Img: Decodable { let url: URL }

struct Playback: Decodable {
    let is_playing: Bool
    let progress_ms: Int?
    let item: Track?
}

struct Playlist: Decodable {
    let name: String
    let uri: String
}

struct Playlists: Decodable { let items: [Playlist?] }
struct Device: Decodable { let id: String? }
struct Devices: Decodable { let devices: [Device] }
struct Token: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Double
}

@MainActor
final class Spotify: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    let redirect = "cz.ondra.carplayer://callback"

    @Published var loggedIn = UserDefaults.standard.string(forKey: "refresh") != nil
    @Published var playback: Playback?
    @Published var playlists: [Playlist] = []
    @Published var message = ""

    private var access = ""
    private var expires = Date.distantPast
    private var session: ASWebAuthenticationSession?
    private var store: UserDefaults { .standard }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first ?? ASPresentationAnchor()
    }

    private func base64(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func query(_ values: [String: String]) -> String {
        var c = URLComponents()
        c.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.percentEncodedQuery ?? ""
    }

    func login(clientID: String) {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        store.set(id, forKey: "client")

        let verifier = base64(Data((0..<48).map { _ in UInt8.random(in: 0...255) }))
        let challenge = base64(Data(SHA256.hash(data: Data(verifier.utf8))))

        let url = "https://accounts.spotify.com/authorize?" + query([
            "client_id": id,
            "response_type": "code",
            "redirect_uri": redirect,
            "code_challenge_method": "S256",
            "code_challenge": challenge,
            "scope": "user-read-playback-state user-modify-playback-state playlist-read-private"
        ])

        session = ASWebAuthenticationSession(
            url: URL(string: url)!,
            callbackURLScheme: "cz.ondra.carplayer"
        ) { callback, _ in
            guard let callback,
                  let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "code" })?.value else { return }
            Task { @MainActor in
                await self.token([
                    "grant_type": "authorization_code",
                    "code": code,
                    "redirect_uri": self.redirect,
                    "code_verifier": verifier
                ])
            }
        }
        session?.presentationContextProvider = self
        session?.start()
    }

    private func token(_ values: [String: String]) async {
        var body = values
        body["client_id"] = store.string(forKey: "client") ?? ""
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(query(body).utf8)

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let t = try JSONDecoder().decode(Token.self, from: data)
            access = t.access_token
            expires = Date().addingTimeInterval(t.expires_in - 60)
            if let r = t.refresh_token { store.set(r, forKey: "refresh") }
            loggedIn = true
            message = ""
        } catch {
            message = "Přihlášení selhalo"
        }
    }

    private func call(_ path: String, _ method: String = "GET", body: Data? = nil) async -> (Data, Int) {
        if Date() > expires, let r = store.string(forKey: "refresh") {
            await token(["grant_type": "refresh_token", "refresh_token": r])
        }
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/" + path)!)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return (Data(), 0) }
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func refresh() async {
        let (data, status) = await call("me/player")
        if status == 200 {
            playback = try? JSONDecoder().decode(Playback.self, from: data)
        } else if status == 204 {
            playback = nil
        }
    }

    func loadPlaylists() async {
        let (data, _) = await call("me/playlists?limit=30")
        playlists = (try? JSONDecoder().decode(Playlists.self, from: data))?.items.compactMap { $0 } ?? []
    }

    func send(_ action: String, _ method: String, context: String? = nil) async {
        let body = context.flatMap { try? JSONEncoder().encode(["context_uri": $0]) }
        var (_, status) = await call("me/player/" + action, method, body: body)
        if status == 404 {
            let (data, _) = await call("me/player/devices")
            if let id = (try? JSONDecoder().decode(Devices.self, from: data))?.devices.first?.id {
                (_, status) = await call("me/player/\(action)?device_id=\(id)", method, body: body)
            }
        }
        message = (200..<300).contains(status) ? "" : status == 404 ? "Otevři Spotify a pusť hudbu" : "Chyba \(status)"
        try? await Task.sleep(for: .milliseconds(450))
        await refresh()
    }

    func logout() {
        store.removeObject(forKey: "refresh")
        access = ""
        expires = .distantPast
        playback = nil
        loggedIn = false
    }
}
