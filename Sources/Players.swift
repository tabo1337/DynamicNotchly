import AppKit

/// Desteklenen müzik uygulamaları. Yenisini eklemek için buraya bir `case` eklemek yeterli.
enum Player: String, CaseIterable {
    case spotify = "com.spotify.client"
    case appleMusic = "com.apple.Music"
    /// Tarayıcılar ve diğer uygulamalar (bkz. `MediaBridge`).
    case system = "system"

    var bundleID: String { rawValue }

    /// Uygulamanın çalma durumu her değiştiğinde yayınladığı sistem bildirimi.
    var notification: Notification.Name {
        switch self {
        case .spotify: .init("com.spotify.client.PlaybackStateChanged")
        case .appleMusic: .init("com.apple.Music.playerInfo")
        case .system: .init("DynamicNotchly.system.unused")
        }
    }

    var isRunning: Bool {
        if self == .system { return true } // köprü ayrıca izlenir
        return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    @MainActor func activate() {
        if self == .system { return MediaBridge.shared.activateSource() }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

struct Track: Equatable {
    var id: String
    var title: String
    var artist: String
    var duration: TimeInterval
}

struct PlayerState {
    var track: Track
    var isPlaying: Bool
    /// `position`, `positionDate` anındaki konumdur; güncel konum buradan hesaplanır.
    var position: TimeInterval
    var positionDate: Date

    func position(at date: Date) -> TimeInterval {
        let elapsed = isPlaying ? max(0, date.timeIntervalSince(positionDate)) : 0
        let value = max(0, position + elapsed)
        return track.duration > 0 ? min(value, track.duration) : value
    }
}

// MARK: - AppleScript

/// Betikler tek bir arka plan kuyruğunda çalışır; ana iş parçacığı (ve animasyon) hiç beklemez.
enum Script {
    private static let queue = DispatchQueue(label: "DynamicNotchly.applescript", qos: .userInitiated)
    static let notPermitted = -1743

    enum Outcome<T> {
        case success(T)
        case failure(code: Int)
    }

    static func run<T>(_ body: String, on player: Player,
                       transform: @escaping (NSAppleEventDescriptor) -> T?) async -> Outcome<T> {
        // `tell` kapalı bir uygulamayı açardı; bunu istemiyoruz.
        guard player != .system, player.isRunning else { return .failure(code: -600) }
        let source = "tell application id \"\(player.bundleID)\"\n\(body)\nend tell"
        return await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                if let error {
                    let code = error[NSAppleScript.errorNumber] as? Int ?? -1
                    NSLog("AppleScript error %d for %@", code, player.bundleID)
                    continuation.resume(returning: .failure(code: code))
                } else if let result, let value = transform(result) {
                    continuation.resume(returning: .success(value))
                } else {
                    continuation.resume(returning: .failure(code: -1))
                }
            }
        }
    }
}

extension Player {
    /// Uygulama açıldığında zaten çalan bir şey var mı diye bir kez sorulur.
    func fetchState() async -> PlayerState? {
        if self == .system { return nil } // köprü kendisi bildirir
        let identifier = self == .spotify ? "id" : "persistent ID"
        let body = """
        set s to "other"
        if player state is playing then set s to "playing"
        set t to current track
        return {s, \(identifier) of t, name of t, artist of t, duration of t, player position}
        """
        let outcome = await Script.run(body, on: self) { d -> PlayerState? in
            guard d.numberOfItems == 6 else { return nil }
            func string(_ i: Int) -> String { d.atIndex(i)?.stringValue ?? "" }
            let raw = d.atIndex(5)?.doubleValue ?? 0
            return PlayerState(
                track: Track(id: string(2), title: string(3), artist: string(4),
                             duration: self == .spotify ? raw / 1000 : raw),
                isPlaying: string(1) == "playing",
                position: d.atIndex(6)?.doubleValue ?? 0,
                positionDate: Date())
        }
        if case .success(let state) = outcome { return state }
        return nil
    }

    func fetchPosition() async -> TimeInterval? {
        if self == .system { return await MediaBridge.shared.position }
        let outcome = await Script.run("return player position", on: self) { $0.doubleValue }
        if case .success(let value) = outcome { return value }
        return nil
    }

    func fetchArtwork(for track: Track) async -> NSImage? {
        switch self {
        case .spotify:
            return await SpotifyArtwork.load(trackID: track.id)
        case .system:
            return await MediaBridge.shared.artwork
        case .appleMusic:
            let outcome = await Script.run("return data of artwork 1 of current track", on: self) {
                NSImage(data: $0.data)
            }
            if case .success(let image) = outcome { return image }
            return nil
        }
    }

    /// Bildirim içeriğini ortak modele çevirir. Çalan parça yoksa `nil` döner.
    func state(from info: [AnyHashable: Any], previous: PlayerState?) -> PlayerState? {
        guard let title = info["Name"] as? String, !title.isEmpty else { return nil }
        func number(_ key: String) -> Double? { (info[key] as? NSNumber)?.doubleValue }

        let artist = info["Artist"] as? String ?? ""
        let id = (info["Track ID"] as? String)
            ?? (info["PersistentID"] as? NSNumber)?.stringValue
            ?? "\(title)|\(artist)"
        let track = Track(id: id, title: title, artist: artist,
                          duration: (number("Duration") ?? number("Total Time") ?? 0) / 1000)

        // Apple Music konum göndermez: aynı parçaysa eldekini sürdür, değilse baştan başlat.
        let now = Date()
        let position = number("Playback Position")
            ?? (previous?.track.id == id ? previous?.position(at: now) : nil)
            ?? 0
        return PlayerState(track: track, isPlaying: info["Player State"] as? String == "Playing",
                           position: position, positionDate: now)
    }
}

// MARK: - Spotify kapakları

/// Spotify'ın herkese açık oEmbed adresi; izin ya da hesap gerektirmez.
enum SpotifyArtwork {
    private struct Response: Decodable { let thumbnail_url: URL }

    static func load(trackID: String) async -> NSImage? {
        let parts = trackID.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify", parts[1] == "track" || parts[1] == "episode",
              let url = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/\(parts[1])/\(parts[2])"),
              let (json, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: json),
              let (data, _) = try? await URLSession.shared.data(from: response.thumbnail_url)
        else { return nil }
        return NSImage(data: data)
    }
}
