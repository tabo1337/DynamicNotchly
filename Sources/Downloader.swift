import AppKit
import Carbon.HIToolbox
import Combine
import CryptoKit

// MARK: - Seçenekler

enum DownloadKind: String, CaseIterable, Identifiable {
    case video, audio
    var id: Self { self }
    var title: String { self == .video ? "Video" : "Ses" }
}

enum AudioFormat: String, CaseIterable, Identifiable {
    case mp3, wav
    var id: Self { self }
    var title: String {
        switch self {
        case .mp3: "MP3 (kapaklı)"
        case .wav: "WAV (kayıpsız dönüşüm)"
        }
    }
    var shortTitle: String { rawValue.uppercased() }
}

enum DownloadQuality: String, CaseIterable, Identifiable {
    case best, p2160, p1080, p720, p480
    var id: Self { self }
    var title: String {
        switch self {
        case .best: "En iyi (uyumlu)"
        case .p2160: "4K'ya kadar"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        }
    }
    /// Adadaki küçük düğmede.
    var shortTitle: String {
        switch self {
        case .best: "En iyi"
        case .p2160: "4K"
        default: title
        }
    }

    /// yt-dlp'nin biçim sıralaması. H.264 ve AAC öne alınır; dosya QuickTime ve Fotoğraflar'da açılır.
    var sort: String {
        switch self {
        case .best: "vcodec:h264,res,acodec:aac"
        case .p2160: "res:2160,acodec:aac"
        case .p1080: "res:1080,vcodec:h264,acodec:aac"
        case .p720: "res:720,vcodec:h264,acodec:aac"
        case .p480: "res:480,vcodec:h264,acodec:aac"
        }
    }
}

enum CookieBrowser: String, CaseIterable, Identifiable {
    case none, safari, chrome, firefox, brave, edge
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "Kullanma"
        case .safari: "Safari"
        case .chrome: "Chrome"
        case .firefox: "Firefox"
        case .brave: "Brave"
        case .edge: "Edge"
        }
    }
}

/// Bağlantı metnini indirilebilir bir adrese çevirir; `youtube.com/...` gibi şemasız yazımı da kabul eder.
enum LinkParser {
    static func url(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.lowercased().hasPrefix("http://"), !text.lowercased().hasPrefix("https://") {
            guard text.contains("."), !text.contains("://") else { return nil }
            text = "https://" + text
        }
        guard let url = URL(string: text), let host = url.host(), host.contains(".") else { return nil }
        return url
    }

    /// Panoda bağlantı varsa onu döner.
    static func fromPasteboard() -> URL? {
        NSPasteboard.general.string(forType: .string).flatMap(url)
    }
}

/// Spotify bağlantısını, DRM'li yayını çözmeye çalışmadan YouTube aramasına çevirir.
/// Bilgiler Spotify'ın herkese açık embed sayfasından okunur; ses yt-dlp ile YouTube'dan iner.
enum SpotifyLink {
    struct Track: Sendable {
        let id: String
        let title: String
        let artist: String
        let thumbnail: URL?

        var pageURL: URL { URL(string: "https://open.spotify.com/track/\(id)")! }
        var searchQuery: String { artist.isEmpty ? title : "\(artist) - \(title)" }
        var displayTitle: String { artist.isEmpty ? title : "\(title) — \(artist)" }
    }

    enum Kind {
        case track(String)
        case collection(type: String, id: String)
        case unsupported
    }

    static func parse(_ url: URL) -> Kind? {
        guard let host = url.host()?.lowercased(), host == "spotify.com" || host.hasSuffix(".spotify.com")
        else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        let types = ["track", "album", "playlist", "artist", "episode", "show"]
        guard let index = parts.firstIndex(where: { types.contains($0) }), index + 1 < parts.count else {
            return .unsupported
        }
        let type = parts[index], id = parts[index + 1]
        if type == "track" { return .track(id) }
        if type == "album" || type == "playlist" || type == "artist" { return .collection(type: type, id: id) }
        return .unsupported
    }

    static func track(id: String) async -> Track? {
        guard let entity = await entity(type: "track", id: id),
              let title = (entity["name"] as? String) ?? (entity["title"] as? String), !title.isEmpty
        else { return nil }
        let artists = (entity["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        let artist = artists.isEmpty ? (entity["subtitle"] as? String ?? "") : artists.joined(separator: ", ")
        let images = (entity["visualIdentity"] as? [String: Any])?["image"] as? [[String: Any]]
        let thumbnail = (images?.first?["url"] as? String).flatMap(URL.init(string:))
        return Track(id: id, title: title, artist: artist, thumbnail: thumbnail)
    }

    static func tracks(type: String, id: String) async -> [Track] {
        guard let entity = await entity(type: type, id: id),
              let list = entity["trackList"] as? [[String: Any]] else { return [] }
        return list.compactMap { item in
            guard let uri = item["uri"] as? String, uri.hasPrefix("spotify:track:") else { return nil }
            let trackID = String(uri.dropFirst("spotify:track:".count))
            let title = (item["title"] as? String) ?? (item["name"] as? String) ?? ""
            guard !title.isEmpty else { return nil }
            return Track(id: trackID, title: title, artist: item["subtitle"] as? String ?? "", thumbnail: nil)
        }
    }

    private static func entity(type: String, id: String) async -> [String: Any]? {
        guard let url = URL(string: "https://open.spotify.com/embed/\(type)/\(id)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("tr-TR,tr;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8),
              let start = html.range(of: "<script id=\"__NEXT_DATA__\" type=\"application/json\">"),
              let end = html.range(of: "</script>", range: start.upperBound..<html.endIndex),
              let json = String(html[start.upperBound..<end.lowerBound]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: json),
              let root = object as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let state = pageProps["state"] as? [String: Any],
              let data = state["data"] as? [String: Any]
        else { return nil }
        return data["entity"] as? [String: Any]
    }
}

// MARK: - İndirme

@MainActor
final class DownloadItem: ObservableObject, Identifiable {
    enum Status: Equatable {
        case starting, downloading, processing, finished(URL), failed(String), cancelled

        var isActive: Bool {
            switch self {
            case .starting, .downloading, .processing: true
            default: false
            }
        }
    }

    let id = UUID()
    let link: URL
    let kind: DownloadKind
    let quality: DownloadQuality
    let audioFormat: AudioFormat
    @Published var title: String
    @Published var thumbnail: NSImage?
    @Published var status: Status = .starting
    /// 0...1; boyut bilinmiyorsa `nil`.
    @Published var progress: Double?
    /// Bayt/sn.
    @Published var speed: Double?
    @Published var eta: Int?
    fileprivate var process: Process?
    fileprivate var lastError: String?
    fileprivate var file: URL?
    fileprivate var spotifyTrack: SpotifyLink.Track?

    init(link: URL, kind: DownloadKind, quality: DownloadQuality, audioFormat: AudioFormat = .mp3,
         spotify: SpotifyLink.Track? = nil) {
        self.link = link
        self.kind = kind
        self.quality = quality
        self.audioFormat = audioFormat
        spotifyTrack = spotify
        title = spotify?.displayTitle ?? link.host()?.replacingOccurrences(of: "www.", with: "") ?? link.absoluteString
    }

    var finishedFile: URL? { if case .finished(let url) = status { url } else { nil } }
}

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var items: [DownloadItem] = []
    @Published private(set) var activeCount = 0
    /// Ada küçük indirme hâlini göstersin mi: indirme sürüyor ya da az önce bitti.
    @Published private(set) var isAnnouncing = false
    /// Az önce biten ya da hata veren indirme; küçük hâlde gösterilir.
    @Published private(set) var lastResult: DownloadItem?
    /// İndirme bitince dosyayla çağrılır (ör. rafa eklemek için).
    var onFinished: (URL) -> Void = { _ in }

    /// Adadaki bağlantı kutusunun yazısı.
    @Published var draft = ""
    /// Arttıkça bağlantı kutusu klavye odağını alır.
    @Published private(set) var focusRequest = 0
    /// Adayı indirme listesiyle açar (bkz. `IslandController`).
    var onShowInput: () -> Void = {}
    /// Kutuya yazılırken ada, imleç dışarı çıksa da açık kalır.
    var isEditing = false { didSet { if oldValue, !isEditing { onEditingEnded() } } }
    var onEditingEnded: () -> Void = {}

    /// Adayı açıp bağlantı kutusuna odaklanır; kutu boşsa panodaki bağlantıyı koyar.
    func showInput(link: URL? = nil) {
        if let link { draft = link.absoluteString } else { fillFromPasteboard() }
        onShowInput()
        focusRequest += 1
    }

    /// Kutu boşsa panodaki bağlantıyı koyar.
    func fillFromPasteboard() {
        if draft.isEmpty, let copied = LinkParser.fromPasteboard(),
           !items.contains(where: { $0.link == copied }) { // az önce indirileni yeniden önerme
            draft = copied.absoluteString
        }
    }

    /// Kutudaki bağlantıyı indirmeye başlar.
    func submitDraft() {
        guard let url = LinkParser.url(from: draft) else { return NSSound.beep() }
        start(url)
        draft = ""
    }

    private let tools = DownloadTools.shared
    private let prefs = Preferences.shared
    private var announceTask: Task<Void, Never>?
    private var subscriptions: [UUID: AnyCancellable] = [:]

    /// Uzun bir Spotify listesi onlarca yt-dlp'yi birden açıp hepsini yavaşlatmasın.
    private static let maxRunning = 3
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    private func acquireSlot() async {
        if running < Self.maxRunning { running += 1; return }
        // Yer, `releaseSlot` tarafından doğrudan sıradakine devredilir.
        await withCheckedContinuation { waiting.append($0) }
    }

    private func releaseSlot() {
        if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
    }

    /// Etkin indirmelerin ortalama ilerlemesi.
    var overallProgress: Double? {
        let values = items.filter(\.status.isActive).compactMap(\.progress)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    var hasFinishedItems: Bool { items.contains { !$0.status.isActive } }

    @discardableResult
    func start(_ link: URL, kind: DownloadKind? = nil, quality: DownloadQuality? = nil,
               audioFormat: AudioFormat? = nil, spotify: SpotifyLink.Track? = nil) -> DownloadItem {
        // Spotify bir müzik kaynağı; video seçili olsa da ses olarak iner.
        let isSpotify = spotify != nil || SpotifyLink.parse(link) != nil
        let item = DownloadItem(link: link, kind: isSpotify ? .audio : kind ?? prefs.downloadKind,
                                quality: quality ?? prefs.downloadQuality,
                                audioFormat: audioFormat ?? prefs.downloadAudioFormat, spotify: spotify)
        // Satırlar kendi durumlarını yayınlar; listenin ve adanın da haberi olsun.
        subscriptions[item.id] = item.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.objectWillChange.send() }
        }
        items.insert(item, at: 0)
        trimHistory()
        updateActivity()
        Task { await run(item) }
        return item
    }

    func retry(_ item: DownloadItem) {
        remove(item)
        start(item.link, kind: item.kind, quality: item.quality, audioFormat: item.audioFormat)
    }

    func cancel(_ item: DownloadItem) {
        guard item.status.isActive else { return }
        item.status = .cancelled
        item.process?.terminate()
        updateActivity()
    }

    func remove(_ item: DownloadItem) {
        cancel(item)
        items.removeAll { $0.id == item.id }
        subscriptions[item.id] = nil
        if lastResult?.id == item.id { lastResult = nil }
    }

    func clearFinished() {
        items.filter { !$0.status.isActive }.forEach(remove)
    }

    func cancelAll() { items.forEach(cancel) }

    /// Ayarlardaki önizleme için.
    static func sample() -> DownloadManager {
        let manager = DownloadManager()
        let running = DownloadItem(link: URL(string: "https://www.youtube.com/watch?v=sample")!, kind: .video, quality: .best)
        running.title = "Doğada 4K Yürüyüş"
        running.status = .downloading
        running.progress = 0.62
        running.speed = 4_800_000
        running.eta = 14
        let done = DownloadItem(link: URL(string: "https://www.instagram.com/reel/sample")!, kind: .audio, quality: .best)
        done.title = "Reel sesi"
        done.status = .finished(URL(filePath: "/Reel sesi.mp3"))
        let failed = DownloadItem(link: URL(string: "https://x.com/user/status/1")!, kind: .video, quality: .best)
        failed.title = "x.com"
        failed.status = .failed("Bu içerik oturum istiyor. Ayarlar > İndirici'den tarayıcı çerezlerini aç.")
        manager.items = [running, done, failed]
        manager.activeCount = 1
        manager.isAnnouncing = true
        return manager
    }

    private func trimHistory() {
        let old = items.filter { !$0.status.isActive }.dropFirst(25)
        old.forEach(remove)
    }

    private func updateActivity() {
        let count = items.filter(\.status.isActive).count
        if activeCount != count { activeCount = count }
        if count > 0 {
            announceTask?.cancel()
            announceTask = nil
            if !isAnnouncing { isAnnouncing = true }
        } else if isAnnouncing, announceTask == nil {
            // Sonuç birkaç saniye görünsün.
            announceTask = Task {
                try? await Task.sleep(for: .seconds(lastResult.map { if case .failed = $0.status { 5.0 } else { 3.0 } } ?? 0.5))
                guard !Task.isCancelled else { return }
                announceTask = nil
                isAnnouncing = false
            }
        }
    }

    // MARK: Çalıştırma

    private func run(_ item: DownloadItem) async {
        guard item.status == .starting else { return }
        var target = item.link.absoluteString

        if let spotify = SpotifyLink.parse(item.link) {
            if item.spotifyTrack == nil {
                switch spotify {
                case .track(let id):
                    guard let track = await SpotifyLink.track(id: id) else {
                        return finish(item, error: "Spotify parçası bulunamadı ya da erişilemiyor.")
                    }
                    item.spotifyTrack = track
                case .collection(let type, let id):
                    let tracks = await SpotifyLink.tracks(type: type, id: id)
                    guard item.status == .starting else { return } // bu arada iptal edildi
                    guard !tracks.isEmpty else { return finish(item, error: "Spotify listesinde indirilebilir parça yok.") }
                    remove(item)
                    // Yeni satırlar listenin başına eklenir; sıra korunsun diye sondan başa.
                    for track in tracks.reversed() {
                        start(track.pageURL, kind: .audio, quality: item.quality,
                              audioFormat: item.audioFormat, spotify: track)
                    }
                    return
                case .unsupported:
                    return finish(item, error: "Spotify'da parça, albüm ve çalma listesi bağlantıları destekleniyor.")
                }
            }
            if let track = item.spotifyTrack {
                target = "ytsearch1:\(track.searchQuery)"
                item.title = track.displayTitle
                if item.thumbnail == nil, let url = track.thumbnail,
                   let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data) {
                    item.thumbnail = image
                }
            }
        }
        guard item.status == .starting else { return } // bu arada iptal edildi

        let executable: URL
        do {
            executable = try await tools.ensureYtDlp()
        } catch {
            return finish(item, error: "yt-dlp kurulamadı: \(error.localizedDescription)")
        }
        await acquireSlot()
        guard item.status == .starting else { return releaseSlot() } // bu arada iptal edildi

        do {
            item.process = try ProcessRunner.stream(executable, arguments(for: item, target: target), environment: tools.environment,
                                                    onLine: { [weak self, weak item] line in
                                                        guard let item else { return }
                                                        self?.handle(line, for: item)
                                                    },
                                                    onExit: { [weak self, weak item] status in
                                                        self?.releaseSlot()
                                                        guard let item else { return }
                                                        self?.exited(item, status: status)
                                                    })
        } catch {
            releaseSlot()
            finish(item, error: error.localizedDescription)
        }
    }

    private func arguments(for item: DownloadItem, target: String) -> [String] {
        let outputTitle = item.spotifyTrack?.displayTitle
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-") ?? "%(title).120B"
        var args = [
            // X, TikTok gibi parçalı yayınlarda aynı anda birkaç parça iner.
            "--concurrent-fragments", "4",
            "--no-playlist", "--newline", "--progress", "--no-simulate", "--no-colors", "--no-mtime",
            "-P", prefs.downloadDirectory.path(percentEncoded: false),
            "-o", "\(outputTitle) [%(id)s].%(ext)s",
            "--print", "before_dl:NI_TITLE|%(title)s",
            "--print", "before_dl:NI_THUMB|%(thumbnail)s",
            "--print", "after_move:NI_FILE|%(filepath)s",
            "--progress-template", "download:NI_P|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s",
            "--progress-template", "postprocess:NI_PP|%(progress.status)s",
        ]
        let ffmpeg = tools.ffmpeg
        if let ffmpeg { args += ["--ffmpeg-location", ffmpeg.path(percentEncoded: false)] }
        switch item.kind {
        case .video:
            args += ["-S", item.quality.sort]
            if ffmpeg != nil {
                args += ["-f", "bv*+ba/b", "--merge-output-format", "mp4"]
            } else {
                // ffmpeg yoksa birleştirme gerektirmeyen tek dosyalık biçim.
                args += ["-f", "b[ext=mp4]/b"]
            }
        case .audio:
            if ffmpeg != nil {
                args += ["-f", "ba/b", "-x", "--audio-format", item.audioFormat.rawValue, "--embed-metadata"]
                switch item.audioFormat {
                case .mp3: args += ["--audio-quality", "0", "--embed-thumbnail"]
                case .wav: break // WAV kapak resmi taşımaz
                }
            } else {
                args += ["-f", "ba[ext=m4a]/ba/b"]
            }
        }
        if prefs.downloadCookies != .none { args += ["--cookies-from-browser", prefs.downloadCookies.rawValue] }
        args += ["--", target]
        return args
    }

    private func handle(_ line: String, for item: DownloadItem) {
        guard item.status.isActive else { return }
        if line.hasPrefix("NI_P|") {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { Double($0) }
            guard parts.count >= 6 else { return }
            let done = parts[1], total = parts[2] ?? parts[3]
            if let done, let total, total > 0 { item.progress = min(done / total, 1) }
            item.speed = parts[4]
            item.eta = parts[5].map { Int($0) }
            item.status = .downloading
        } else if line.hasPrefix("NI_PP|") {
            item.status = .processing
            item.progress = nil
        } else if line.hasPrefix("NI_TITLE|") {
            let title = String(line.dropFirst(9))
            // Spotify'da başlık parça bilgisinden gelir; YouTube'un "(Official Video)" eki yazılmasın.
            if item.spotifyTrack == nil, !title.isEmpty, title != "NA" { item.title = title }
        } else if line.hasPrefix("NI_THUMB|") {
            loadThumbnail(String(line.dropFirst(9)), for: item)
        } else if line.hasPrefix("NI_FILE|") {
            item.file = URL(filePath: String(line.dropFirst(8)))
        } else if line.hasPrefix("ERROR:") {
            item.lastError = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("[Merger]") || line.hasPrefix("[ExtractAudio]") || line.hasPrefix("[FixupM") {
            item.status = .processing
        }
    }

    private func exited(_ item: DownloadItem, status: Int32) {
        item.process = nil
        guard item.status != .cancelled else { return updateActivity() }
        NSLog("Download exited: status %d, file %@, error %@", status, item.file?.path ?? "-", item.lastError ?? "-")
        if status == 0, let file = item.file, FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            item.status = .finished(file)
            item.progress = 1
            lastResult = item
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            onFinished(file)
            updateActivity()
        } else {
            finish(item, error: Self.explain(item.lastError ?? "yt-dlp \(status) koduyla durdu."))
        }
    }

    private func finish(_ item: DownloadItem, error: String) {
        item.status = .failed(error)
        lastResult = item
        updateActivity()
    }

    private func loadThumbnail(_ string: String, for item: DownloadItem) {
        guard item.thumbnail == nil, let url = URL(string: string), url.scheme?.hasPrefix("http") == true else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data) else { return }
            item.thumbnail = image
        }
    }

    /// yt-dlp'nin İngilizce hatalarını, ne yapılacağını söyleyen kısa açıklamalara çevirir.
    static func explain(_ error: String) -> String {
        let lower = error.lowercased()
        if lower.contains("drm") && (lower.contains("protection") || lower.contains("protected") || lower.contains("not be supported")) {
            return "Bu site DRM korumalı (ör. Spotify); şifreli yayın indirilemez."
        }
        if lower.contains("unsupported url") { return "Bu bağlantı desteklenmiyor." }
        if lower.contains("private video") || lower.contains("this video is private") { return "Video gizli." }
        if lower.contains("sign in") || lower.contains("login") || lower.contains("log in") || lower.contains("cookies")
            || lower.contains("rate-limit") || lower.contains("not available") && lower.contains("instagram") {
            return "Bu içerik oturum istiyor. Ayarlar > İndirici'den tarayıcı çerezlerini aç."
        }
        if lower.contains("no video could be found") || lower.contains("no video in this") { return "Bu gönderide video yok." }
        if lower.contains("unable to download") && lower.contains("http error 404") { return "İçerik bulunamadı (404)." }
        if lower.contains("timed out") || lower.contains("network is unreachable") || lower.contains("nodename nor servname") {
            return "İnternet bağlantısı yok ya da site yanıt vermiyor."
        }
        let trimmed = error.replacingOccurrences(of: #"^\[[^\]]+\]\s*[^:]*:\s*"#, with: "", options: .regularExpression)
        return String(trimmed.prefix(160))
    }
}

// MARK: - Araçlar

/// yt-dlp, ffmpeg ve deno'yu bulur; yt-dlp yoksa resmî sürümünü uygulamanın klasörüne indirir.
///
/// Tek dosyalık `yt-dlp_macos` her çalıştığında kendini geçici klasöre açar ve macOS onu yeniden
/// denetler; bu, her indirmeye yaklaşık 15 saniye ekliyordu. Klasör sürümü (`yt-dlp_macos.zip`)
/// yarım saniyenin altında açılır ama `-U` ile güncellenemez; güncellemeyi burası yapar.
@MainActor
final class DownloadTools: ObservableObject {
    static let shared = DownloadTools()

    @Published private(set) var ytDlp: URL?
    @Published private(set) var ytDlpVersion: String?
    @Published private(set) var ffmpeg: URL?
    @Published private(set) var deno: URL?
    @Published private(set) var brew: URL?
    /// Kurulum ya da güncelleme sürerken ne yapıldığı.
    @Published private(set) var activity: String?
    @Published private(set) var lastMessage: String?

    private var installTask: Task<URL, Error>?

    static let folder = URL.applicationSupportDirectory
        .appending(path: Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "DynamicNotchly")
        .appending(path: "bin", directoryHint: .isDirectory)
    /// Eski sürümlerin indirdiği, yavaş açılan tek dosya. Klasör sürümü kurulunca silinir.
    private static var legacyYtDlp: URL { folder.appending(path: "yt-dlp") }
    private static let bundlePrefix = "yt-dlp-"
    private static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    private static let latestURL = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest")!
    private static let assetName = "yt-dlp_macos.zip"

    init() {
        // Açılışta süren indirme yoktur; eski sürümler güvenle silinebilir.
        Self.installedBundles.dropLast().forEach { try? FileManager.default.removeItem(at: $0) }
        refresh() // sürüm sorgusu yt-dlp'yi ısıtır: macOS'un uzun süren ilk denetimi indirmeye kalmaz
    }

    /// Kurulu klasör sürümleri, eskiden yeniye. Her sürüm ayrı klasördedir ki güncelleme süren indirmeyi bozmasın.
    private static var installedBundles: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(bundlePrefix) && isExecutable(executable(in: $0)) }
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedAscending }
    }
    private static func executable(in bundle: URL) -> URL { bundle.appending(path: "yt-dlp_macos") }
    private static func isExecutable(_ url: URL) -> Bool {
        FileManager.default.isExecutableFile(atPath: url.path(percentEncoded: false))
    }

    /// Arayüz uygulamaları kullanıcının kabuk PATH'ini almaz; Homebrew klasörleri elle eklenir.
    var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let existing = env["PATH"].map { [$0] } ?? []
        env["PATH"] = ([Self.folder.path(percentEncoded: false)] + Self.searchPaths + existing).joined(separator: ":")
        env["PYTHONUNBUFFERED"] = "1"
        return env
    }

    func refresh() {
        ytDlp = Self.installedBundles.last.map(Self.executable)
            ?? (Self.isExecutable(Self.legacyYtDlp) ? Self.legacyYtDlp : Self.find("yt-dlp"))
        ffmpeg = Self.find("ffmpeg")
        deno = Self.find("deno")
        brew = Self.find("brew")
        Task { await loadVersion() }
    }

    private static func find(_ name: String) -> URL? {
        searchPaths.map { URL(filePath: $0).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) }
    }

    private func loadVersion() async {
        guard let ytDlp else { return ytDlpVersion = nil }
        let result = try? await ProcessRunner.run(ytDlp, ["--version"], environment: environment)
        ytDlpVersion = result?.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isManaged: Bool { ytDlp?.path(percentEncoded: false).hasPrefix(Self.folder.path(percentEncoded: false)) ?? false }

    /// İlk indirmede kendiliğinden kurar; aynı anda gelen indirmeler aynı kurulumu bekler.
    func ensureYtDlp() async throws -> URL {
        if let ytDlp { return ytDlp }
        if let installTask { return try await installTask.value }
        let task = Task { try await downloadYtDlp() }
        installTask = task
        defer { installTask = nil }
        return try await task.value
    }

    private func downloadYtDlp() async throws -> URL {
        activity = "yt-dlp indiriliyor…"
        defer { activity = nil }
        let target = try await Self.installBundle(version: Self.latestVersion())
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "ytDlpUpdated")
        // İlk çalıştırma macOS denetimi yüzünden uzun sürer; indirmeyi değil burayı bekletsin.
        activity = "yt-dlp hazırlanıyor…"
        _ = try? await ProcessRunner.run(target, ["--version"], environment: environment)
        try? FileManager.default.removeItem(at: Self.legacyYtDlp)
        ytDlp = target
        lastMessage = "yt-dlp kuruldu."
        await loadVersion()
        return target
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "DynamicNotchly", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    /// GitHub, `releases/latest` adresini `releases/tag/<sürüm>` adresine yönlendirir.
    private static func latestVersion() async throws -> String {
        var request = URLRequest(url: latestURL)
        request.httpMethod = "HEAD"
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let version = response.url?.lastPathComponent, version.first?.isNumber == true,
              version.allSatisfy({ $0.isNumber || $0 == "." }) else { throw failure("Son sürüm öğrenilemedi.") }
        return version
    }

    /// Sürümü indirir, özetini doğrular ve kendi klasörüne açar.
    private nonisolated static func installBundle(version: String) async throws -> URL {
        let files = FileManager.default
        let base = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/download/\(version)")!
        let (folder, prefix, asset) = await (Self.folder, Self.bundlePrefix, Self.assetName)
        let target = folder.appending(path: prefix + version, directoryHint: .isDirectory)
        let installed = await executable(in: target)
        if await isExecutable(installed) { return installed } // süren indirmenin klasörüne dokunma
        async let sums = URLSession.shared.data(from: base.appending(path: "SHA2-256SUMS"))
        let (archive, response) = try await URLSession.shared.download(from: base.appending(path: asset))
        defer { try? files.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw await failure("GitHub'dan indirilemedi.") }

        let lines = String(decoding: try await sums.0, as: UTF8.self).split(separator: "\n")
        let expected = lines.first { $0.hasSuffix(" " + asset) }?.prefix { $0 != " " }
        let digest = SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe))
            .map { String(format: "%02x", $0) }.joined()
        guard let expected, digest == String(expected) else { throw await failure("İndirilen dosya doğrulanamadı.") }

        // Yarım kalan kurulum geçerli sayılmasın: önce ayrı yere aç, sonra tek adımda yerine koy.
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let staging = folder.appending(path: "staging-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: staging) }
        let unzip = try await ProcessRunner.run(URL(filePath: "/usr/bin/ditto"),
                                                ["-x", "-k", archive.path(percentEncoded: false), staging.path(percentEncoded: false)],
                                                environment: [:])
        guard unzip.status == 0, await isExecutable(executable(in: staging)) else { throw await failure("Arşiv açılamadı.") }
        try? files.removeItem(at: target)
        try files.moveItem(at: staging, to: target)
        return installed
    }

    func install() {
        Task {
            do { _ = try await ensureYtDlp() } catch { lastMessage = "Kurulamadı: \(error.localizedDescription)" }
        }
    }

    /// Siteler sık değiştiği için yt-dlp güncel tutulmalı. Kendi kopyamız günde en çok bir kez güncellenir.
    func updateIfNeeded(force: Bool = false) {
        guard activity == nil, let ytDlp else { return }
        guard isManaged else {
            if force { lastMessage = "yt-dlp Homebrew ile kurulmuş; Terminal'de `brew upgrade yt-dlp` ile güncelle." }
            return
        }
        let isLegacy = ytDlp == Self.legacyYtDlp
        let last = UserDefaults.standard.double(forKey: "ytDlpUpdated")
        guard force || isLegacy || Date().timeIntervalSince1970 - last > 24 * 60 * 60 else { return }
        activity = "yt-dlp güncelleniyor…"
        Task {
            defer { activity = nil }
            do {
                let latest = try await Self.latestVersion()
                if !isLegacy, latest == ytDlpVersion {
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "ytDlpUpdated")
                    if force { lastMessage = "yt-dlp zaten güncel." }
                    return
                }
                _ = try await downloadYtDlp()
                lastMessage = "yt-dlp güncellendi."
            } catch {
                NSLog("yt-dlp update failed: %@", error.localizedDescription)
                if force { lastMessage = "Güncellenemedi: \(error.localizedDescription)" }
            }
        }
    }

    /// ffmpeg ve deno'yu Homebrew ile kurar.
    func installExtrasWithHomebrew() {
        guard let brew, activity == nil else { return }
        let missing = [ffmpeg == nil ? "ffmpeg" : nil, deno == nil ? "deno" : nil].compactMap { $0 }
        guard !missing.isEmpty else { return }
        activity = "Homebrew ile \(missing.joined(separator: " ve ")) kuruluyor… (birkaç dakika sürebilir)"
        Task {
            var env = environment
            env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
            env["HOMEBREW_NO_ENV_HINTS"] = "1"
            let result = try? await ProcessRunner.run(brew, ["install"] + missing, environment: env)
            activity = nil
            refresh()
            lastMessage = result?.status == 0 ? "Kuruldu: \(missing.joined(separator: ", "))." :
                "Kurulamadı. Terminal'de `brew install \(missing.joined(separator: " "))` komutunu dene."
        }
    }
}

// MARK: - Süreç

enum ProcessRunner {
    /// Çıktıyı satır satır ana iş parçacığında verir. `onExit`, bütün satırlardan sonra çağrılır.
    static func stream(_ executable: URL, _ arguments: [String], environment: [String: String],
                       onLine: @escaping @MainActor (String) -> Void,
                       onExit: @escaping @MainActor (Int32) -> Void) throws -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = FileHandle.nullDevice
        let group = DispatchGroup()
        let output = Pipe(), error = Pipe()
        process.standardOutput = output
        process.standardError = error
        for pipe in [output, error] {
            let reader = LineReader()
            group.enter()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                let lines = data.isEmpty ? reader.flush() : reader.feed(data)
                if !lines.isEmpty {
                    DispatchQueue.main.async { MainActor.assumeIsolated { lines.forEach(onLine) } }
                }
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    group.leave()
                }
            }
        }
        try process.run()
        group.notify(queue: .global(qos: .utility)) {
            process.waitUntilExit()
            let status = process.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { onExit(status) } }
        }
        return process
    }

    /// Kısa komutlar için: bütün çıktıyı bekler.
    @MainActor
    static func run(_ executable: URL, _ arguments: [String], environment: [String: String]) async throws -> (status: Int32, output: String) {
        try await withCheckedThrowingContinuation { continuation in
            var output: [String] = []
            do {
                _ = try stream(executable, arguments, environment: environment,
                               onLine: { output.append($0) },
                               onExit: { continuation.resume(returning: ($0, output.joined(separator: "\n"))) })
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

/// Gelen veriyi satırlara böler; yarım kalan satır bir sonrakine eklenir. `\r` de satır sonu sayılır.
final class LineReader {
    private var buffer = Data()

    func feed(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        while let index = buffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            let line = buffer[buffer.startIndex..<index]
            buffer.removeSubrange(buffer.startIndex...index)
            if !line.isEmpty { lines.append(String(decoding: line, as: UTF8.self)) }
        }
        return lines
    }

    func flush() -> [String] {
        defer { buffer = Data() }
        return buffer.isEmpty ? [] : [String(decoding: buffer, as: UTF8.self)]
    }
}

// MARK: - Kısayol

/// Erişilebilirlik izni gerektirmeyen genel klavye kısayolu.
@MainActor
final class GlobalHotKey {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static var action: () -> Void = {}

    /// ⌃⌥D
    static let shortcut = "⌃⌥D"

    func register(action: @escaping () -> Void) {
        guard reference == nil else { return }
        Self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { GlobalHotKey.action() } }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x4E49_444C), id: 1) // "NIDL"
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &reference)
        if status != noErr { NSLog("Hot key %@ could not be registered: %d", Self.shortcut, status) }
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        reference = nil
        handler = nil
    }
}
