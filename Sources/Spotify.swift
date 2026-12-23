import SwiftUI

@main
struct CarPlayerApp: App {
    @StateObject private var spotify = Spotify()

    var body: some Scene {
        WindowGroup {
            Group {
                if spotify.loggedIn {
                    PlayerView()
                } else {
                    LoginView()
                }
            }
            .environmentObject(spotify)
            .preferredColorScheme(.dark)
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var spotify: Spotify
    @AppStorage("client") private var clientID = ""

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.08, blue: 0.12), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "car.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.white)
                    .padding(18)
                    .background(.ultraThinMaterial, in: Circle())

                Text("CarPlayer")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                TextField("Spotify Client ID", text: $clientID)
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .frame(maxWidth: 420)

                Button {
                    spotify.login(clientID: clientID)
                } label: {
                    Text("Přihlásit přes Spotify")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: 420, minHeight: 54)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
                .disabled(clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0)

                if !spotify.message.isEmpty {
                    Text(spotify.message)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .padding()
        }
    }
}

struct PlayerView: View {
    @EnvironmentObject var spotify: Spotify
    @Environment(\.openURL) private var openURL
    @State private var showList = false

    var body: some View {
        let track = spotify.playback?.item
        let playing = spotify.playback?.is_playing ?? false
        let artworkURL = track?.album?.images?.first?.url
        let progress = spotify.playback?.progress_ms ?? 0
        let duration = track?.duration_ms ?? 0

        ZStack {
            backgroundLayer(url: artworkURL)

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    HStack(spacing: 12) {
                        topIconButton(systemName: "music.note.list", label: "Playlisty") {
                            showList = true
                        }
                        topIconButton(systemName: "arrow.up.forward.app", label: "Otevřít Spotify") {
                            if let url = URL(string: "spotify:") {
                                openURL(url)
                            }
                        }
                    }
                }
                .padding(.horizontal, 36)
                .padding(.top, 16)

                HStack(spacing: 42) {
                    artworkView(url: artworkURL, isPlaying: playing)

                    VStack(alignment: .leading, spacing: 0) {
                        Spacer()

                        VStack(alignment: .leading, spacing: 6) {
                            Text(track?.name ?? "Nic nehraje")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)

                            Text(track?.artists?.map(\.name).joined(separator: ", ") ?? "Spotify")
                                .font(.system(size: 22, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }

                        if duration > 0 {
                            progressBar(progress: progress, duration: duration)
                                .padding(.top, 20)
                        }

                        Spacer()

                        HStack(spacing: 22) {
                            skipButton(systemName: "backward.fill", label: "Předchozí") {
                                await spotify.send("previous", "POST")
                            }

                            playPauseButton(isPlaying: playing) {
                                await spotify.send(playing ? "pause" : "play", "PUT")
                            }

                            skipButton(systemName: "forward.fill", label: "Další") {
                                await spotify.send("next", "POST")
                            }
                        }

                        if !spotify.message.isEmpty {
                            Text(spotify.message)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.orange)
                                .padding(.top, 12)
                        }

                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 44)
                .padding(.bottom, 24)
            }
        }
        .task {
            while !Task.isCancelled {
                await spotify.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: playing)
        .sheet(isPresented: $showList) {
            NavigationStack {
                List(spotify.playlists, id: \.uri) { list in
                    Button {
                        showList = false
                        Task { await spotify.send("play", "PUT", context: list.uri) }
                    } label: {
                        Text(list.name)
                            .font(.title3.weight(.medium))
                            .frame(minHeight: 54)
                    }
                }
                .navigationTitle("Playlisty")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Zavřít") { showList = false }
                    }
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Odhlásit") {
                            showList = false
                            spotify.logout()
                        }
                    }
                }
                .task {
                    await spotify.loadPlaylists()
                }
            }
            .preferredColorScheme(.dark)
        }
    }

    @ViewBuilder
    private func backgroundLayer(url: URL?) -> some View {
        ZStack {
            Color.black

            if let url {
                AsyncImage(url: url) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Color.black
                }
                .blur(radius: 58)
                .saturation(1.35)
                .opacity(0.55)
            }

            LinearGradient(
                colors: [.black.opacity(0.22), .black.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    private func artworkView(url: URL?, isPlaying: Bool) -> some View {
        AsyncImage(url: url) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.white.opacity(0.08))
                Image(systemName: "music.note")
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .frame(width: 260, height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: isPlaying ? 28 : 12, x: 0, y: 14)
        .scaleEffect(isPlaying ? 1.0 : 0.92)
    }

    private func progressBar(progress: Int, duration: Int) -> some View {
        let ratio = min(max(Double(progress) / Double(max(duration, 1)), 0), 1)
        return VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.2))
                    Capsule()
                        .fill(.white.opacity(0.9))
                        .frame(width: geo.size.width * ratio)
                }
            }
            .frame(height: 5)

            HStack {
                Text(formatTime(progress))
                Spacer()
                Text(formatTime(duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: 320)
    }

    private func formatTime(_ ms: Int) -> String {
        let totalSeconds = max(ms / 1000, 0)
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func topIconButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label)
    }

    private func skipButton(systemName: String, label: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 84, height: 84)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label)
    }

    private func playPauseButton(isPlaying: Bool, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 38, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 98, height: 98)
                .background(.white, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 14, x: 0, y: 6)
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(isPlaying ? "Pauza" : "Přehrát")
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
