import AppKit

/// Spotify ve Apple Music dışında sistemde çalan her şey: tarayıcıdaki YouTube, Netflix, QuickTime,
/// Podcast'ler… Bilgi, `Bridge/MediaBridge.m`'nin Apple'ın perl'ü içinde çalıştırılmasıyla okunur;
/// macOS bunu uygulamalara doğrudan vermez.
@MainActor
final class MediaBridge {
    static let shared = MediaBridge()

    /// Çalan şey değişince; `nil` ise gösterilecek bir şey yok.
    var onChange: (PlayerState?) -> Void = { _ in }
    /// Aynı içerik için kapak sonradan gelince.
    var onArtwork: () -> Void = {}

    private(set) var artwork: NSImage?
    private(set) var sourceBundleID: String?
    private(set) var album = ""
    private var state: PlayerState?
    private var process: Process?
    private var input: FileHandle?
    private var restarts = 0

    /// Bunlar zaten kendi bildirimleriyle izleniyor; iki kez görünmesinler.
    private static let handledElsewhere = Set(Player.allCases.filter { $0 != .system }.map(\.bundleID))

    var isRunning: Bool { process != nil }

    func start() {
        guard process == nil,
              let library = Bundle.main.url(forResource: "MediaBridge", withExtension: "dylib"),
              let script = Bundle.main.url(forResource: "media-bridge", withExtension: "pl") else {
            if process == nil { NSLog("MediaBridge is missing from the app bundle") }
            return
        }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = [script.path(percentEncoded: false), library.path(percentEncoded: false)]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        let reader = LineReader()
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            let lines = reader.feed(data)
            DispatchQueue.main.async { MainActor.assumeIsolated { lines.forEach { self?.handle($0) } } }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.exited() } }
        }
        do {
            try process.run()
            self.process = process
            input = stdin.fileHandleForWriting
        } catch {
            NSLog("MediaBridge failed to start: %@", error.localizedDescription)
        }
    }

    func stop() {
        restarts = .max
        process?.terminate()
        process = nil
        input = nil
        update(nil)
    }

    private func exited() {
        process = nil
        input = nil
        update(nil)
        // Beklenmedik çökme: birkaç kez yeniden dene.
        guard restarts < 5 else { return }
        restarts += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.start() }
    }

    // MARK: Komutlar

    func togglePlayPause() { send("toggle") }
    func next() { send("next") }
    func previous() { send("prev") }
    func seek(to position: TimeInterval) {
        send("seek " + String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), position))
    }

    var position: TimeInterval? { state?.position(at: Date()) }

    func activateSource() {
        guard let id = sourceBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func send(_ command: String) {
        input?.write(Data((command + "\n").utf8))
    }

    // MARK: Gelen satırlar

    private func handle(_ line: String) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return }
        func string(_ key: String) -> String { (object[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        func number(_ key: String) -> Double? { (object[key] as? NSNumber)?.doubleValue }

        if let encoded = object["artwork"] as? String {
            artwork = encoded.isEmpty ? nil : Data(base64Encoded: encoded).flatMap(NSImage.init(data:))
            onArtwork()
        }

        let bundle = object["bundle"] as? String
        guard (object["active"] as? NSNumber)?.boolValue == true, !Self.handledElsewhere.contains(bundle ?? "") else {
            return update(nil)
        }
        sourceBundleID = bundle
        album = string("album")
        let appName = bundle.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .map { FileManager.default.displayName(atPath: $0.path(percentEncoded: false)).replacingOccurrences(of: ".app", with: "") }
            ?? ""
        var title = string("title"), artist = string("artist")
        if title.isEmpty { (title, artist) = (appName.isEmpty ? "Medya" : appName, "") }
        if artist.isEmpty { artist = string("album").isEmpty ? appName : string("album") }

        let isPlaying = (object["playing"] as? NSNumber)?.boolValue ?? ((number("rate") ?? 0) > 0)
        // Konum, `timestamp` anındaki konumdur.
        let stamp = number("timestamp").map { Date(timeIntervalSince1970: $0) } ?? Date()
        let rate = number("rate") ?? 1
        let elapsed = (number("elapsed") ?? 0) + (isPlaying && rate > 0 ? max(0, Date().timeIntervalSince(stamp)) * rate : 0)
        let id = string("id").isEmpty ? "\(bundle ?? "")|\(title)|\(artist)" : string("id")
        update(PlayerState(track: Track(id: id, title: title, artist: artist, duration: number("duration") ?? 0),
                           isPlaying: isPlaying, position: elapsed, positionDate: Date()))
    }

    private func update(_ new: PlayerState?) {
        let old = state
        state = new
        // Konum her satırda biraz kayar; yalnızca anlamlı değişiklikler iletilir.
        if let old, let new, old.track == new.track, old.isPlaying == new.isPlaying,
           abs(old.position(at: Date()) - new.position) < 1.5 { return }
        if old == nil, new == nil { return }
        if old?.track.id != new?.track.id {
            NSLog("Now playing (system): %@", new.map { "\($0.track.title) — \($0.track.artist), \(sourceBundleID ?? "?")" } ?? "nothing")
        }
        onChange(new)
    }
}
