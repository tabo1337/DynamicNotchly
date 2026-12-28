import AppKit
import SwiftUI

/// Hangi uygulamada ne çaldığını bilen tek yer.
@MainActor
final class NowPlaying: ObservableObject {
    @Published private(set) var player: Player?
    @Published private(set) var state: PlayerState?
    /// Tarayıcıda hangi sitenin çaldığı anlaşılana kadar `.other`.
    @Published private(set) var source: MediaSource?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var tint: Color = .white

    var isPlaying: Bool { state?.isPlaying ?? false }

    private var states: [Player: PlayerState] = [:]
    private var artworkTask: Task<Void, Never>?
    private var sourceTask: Task<Void, Never>?
    /// `source`un hangi içerik için bulunduğu; aynı içerik yeniden sorulmaz.
    private var sourceKey: [String] = []

    func start() {
        MediaBridge.shared.onChange = { [weak self] in self?.update($0, for: .system) }
        MediaBridge.shared.onArtwork = { [weak self] in
            guard let self, self.player == .system else { return }
            self.loadArtwork()
        }
        if Preferences.shared.systemMediaEnabled { MediaBridge.shared.start() }
        for player in Player.allCases where player != .system {
            DistributedNotificationCenter.default().addObserver(
                forName: player.notification, object: nil, queue: .main
            ) { [weak self] note in
                let info = note.userInfo ?? [:]
                MainActor.assumeIsolated { self?.receive(info, from: player) }
            }
            Task {
                // Cevap gelene kadar bildirim ulaştıysa o daha günceldir.
                if let state = await player.fetchState(), states[player] == nil {
                    update(state, for: player)
                }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let player = app?.bundleIdentifier.flatMap(Player.init(rawValue:)) else { return }
            MainActor.assumeIsolated { self?.update(nil, for: player) }
        }
    }

    private func receive(_ info: [AnyHashable: Any], from player: Player) {
        if let new = player.state(from: info, previous: states[player]) {
            update(new, for: player)
        } else if var stopped = states[player] {
            stopped.position = stopped.position(at: Date())
            stopped.isPlaying = false
            update(stopped, for: player)
        }
    }

    private func update(_ new: PlayerState?, for source: Player) {
        states[source] = new
        choose(started: new?.isPlaying == true ? source : nil, updated: new == nil ? nil : source)
    }

    /// Kaynak ayarları değiştiğinde yeniden seçim yapar.
    func sourcesChanged() {
        let wanted = Preferences.shared.musicEnabled && Preferences.shared.systemMediaEnabled
        if wanted != MediaBridge.shared.isRunning {
            if wanted { MediaBridge.shared.start() } else { MediaBridge.shared.stop() }
        }
        choose(started: nil, updated: nil)
    }

    /// Öncelik: az önce çalmaya başlayan > şu an gösterilen ve çalan > başka çalan > en son gösterilen.
    private func choose(started: Player?, updated: Player?) {
        let available = Player.allCases.filter { states[$0] != nil && Preferences.shared.isEnabled($0) }
        let playing = available.filter { states[$0]?.isPlaying == true }
        let candidates = [started, player].compactMap { $0 }.filter(playing.contains)
            + playing
            + [player, updated].compactMap { $0 }.filter(available.contains)
        let chosen = candidates.first

        let next = chosen.flatMap { states[$0] }
        let trackChanged = chosen != player || next?.track.id != state?.track.id
        player = chosen
        state = next
        if trackChanged { loadArtwork() }
        updateSource()
    }

    private func updateSource() {
        let prefs = Preferences.shared
        let track = state?.track
        // Ayarda YouTube ötekilerle aynıysa ayırt etmeye, dolayısıyla tarayıcı iznine gerek yok.
        let asksBrowser = player == .system && prefs.youTubeBeside != prefs.otherBeside
        let bundle = player == .system ? MediaBridge.shared.sourceBundleID ?? "" : player?.bundleID ?? ""
        let key = track.map { [bundle, $0.title, $0.artist, "\(asksBrowser)"] } ?? []
        guard key != sourceKey else { return }
        let isSameApp = key.first == sourceKey.first
        sourceKey = key
        sourceTask?.cancel()
        switch player {
        case nil: source = nil
        case .spotify: source = .spotify
        case .appleMusic: source = .appleMusic
        case .system:
            // Aynı tarayıcıda sıradaki videoya geçerken ada kapanıp açılmasın: yanıt gelene kadar eskisi kalır.
            if !isSameApp || source == nil || !asksBrowser { source = .other }
            guard asksBrowser, let track else { return }
            sourceTask = Task {
                let found = await BrowserTabs.source(of: track.title, album: MediaBridge.shared.album, bundleID: bundle)
                guard !Task.isCancelled else { return }
                source = found
            }
        }
    }

    private func loadArtwork() {
        artworkTask?.cancel()
        guard let player, let track = state?.track else {
            artwork = nil
            return
        }
        artworkTask = Task {
            let image = await player.fetchArtwork(for: track)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.45)) {
                artwork = image
                tint = image?.vividColor ?? .white
            }
        }
    }

    /// Ayarlar penceresindeki önizleme için hiçbir uygulamaya bağlı olmayan örnek parça.
    static func sample() -> NowPlaying {
        let music = NowPlaying()
        music.state = PlayerState(track: Track(id: "sample", title: "Gece Yolculuğu", artist: "Örnek Sanatçı", duration: 214),
                                  isPlaying: true, position: 68, positionDate: Date())
        music.artwork = NSImage(size: CGSize(width: 120, height: 120), flipped: false) { rect in
            NSGradient(colors: [.systemIndigo, .systemPink, .systemOrange])?.draw(in: rect, angle: 60)
            return true
        }
        music.tint = Color(red: 1, green: 0.48, blue: 0.45)
        return music
    }

    // MARK: Kontroller

    func togglePlayPause() { player == .system ? MediaBridge.shared.togglePlayPause() : send("playpause") }
    func next() { player == .system ? MediaBridge.shared.next() : send("next track") }
    func previous() { player == .system ? MediaBridge.shared.previous() : send("previous track") }

    func seek(to position: TimeInterval) {
        guard let player else { return }
        setPosition(position, for: player)
        if player == .system { return MediaBridge.shared.seek(to: position) }
        send("set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), position))")
    }

    /// Uygulama içinde ileri sarılmış olabilir; ada açılırken gerçek konumla eşitle.
    func syncPosition() {
        guard let player, let trackID = state?.track.id else { return }
        Task {
            if let position = await player.fetchPosition(), states[player]?.track.id == trackID {
                setPosition(position, for: player)
            }
        }
    }

    func openPlayer() { player?.activate() }

    private func setPosition(_ position: TimeInterval, for target: Player) {
        states[target]?.position = position
        states[target]?.positionDate = Date()
        if target == player { state = states[target] }
    }

    private func send(_ command: String) {
        guard let player else { return }
        Task {
            let outcome = await Script.run(command, on: player) { _ in true }
            if case .failure(Script.notPermitted) = outcome {
                // Kullanıcı izni reddetmiş: düğme sessizce bozuk kalmasın, doğru ayarı aç.
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        }
    }
}

private extension NSImage {
    /// Kapağın en canlı rengi; siyah zeminde okunacak kadar parlatılır.
    var vividColor: Color? {
        let side = 24
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        var sum = SIMD3<Double>(), total = 0.0
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            let rgb = SIMD3(Double(data[i]), Double(data[i + 1]), Double(data[i + 2])) / 255
            let high = rgb.max(), low = rgb.min()
            let saturation = high > 0 ? (high - low) / high : 0
            let weight = saturation * saturation * high + 0.001
            sum += rgb * weight
            total += weight
        }
        let mean = sum / total
        let color = NSColor(srgbRed: mean.x, green: mean.y, blue: mean.z, alpha: 1)
        return Color(hue: color.hueComponent,
                     saturation: min(color.saturationComponent, 0.7),
                     brightness: max(color.brightnessComponent, 0.85))
    }
}
