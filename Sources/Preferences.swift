import SwiftUI

/// Kullanıcının bütün tercihleri. `@Stored` sayesinde anında kaydedilir ve adaya yansır.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    // Genel
    @Stored("menuBarIcon") var menuBarIcon = false
    @Stored("hideInFullScreen") var hideInFullScreen = false
    /// Müzik ya da başka bir içerik yokken de ada çentikte görünür kalsın.
    @Stored("alwaysVisible") var alwaysVisible = true

    // Görünüm
    @Stored("extraWidth") var extraWidth = 0.0
    @Stored("extraHeight") var extraHeight = 0.0
    @Stored("expandedWidth") var expandedWidth = 388.0
    @Stored("stroke") var stroke = false
    @Stored("strokeOpacity") var strokeOpacity = 0.25
    @Stored("strokeUsesArtwork") var strokeUsesArtwork = false
    @Stored("shadow") var shadow = true
    @Stored("motionStyle") var motionStyle = MotionStyle.balanced
    @Stored("motionSpeed") var motionSpeed = 1.0

    // Etkileşim
    @Stored("expandTrigger") var expandTrigger = ExpandTrigger.hover
    @Stored("hoverDelay") var hoverDelay = 0.14
    @Stored("haptics") var haptics = true
    @Stored("swipeToSkip") var swipeToSkip = true

    // Müzik
    @Stored("musicEnabled") var musicEnabled = true
    @Stored("spotifyEnabled") var spotifyEnabled = true
    @Stored("appleMusicEnabled") var appleMusicEnabled = true
    /// YouTube ve tarayıcılar, QuickTime, Podcast'ler…
    @Stored("systemMediaEnabled") var systemMediaEnabled = true
    // Çalarken çentiğin iki yanında açılan kaynaklar; ötekiler yalnızca adanın üzerine gelince görünür.
    @Stored("spotifyBeside") var spotifyBeside = true
    @Stored("youTubeBeside") var youTubeBeside = true
    @Stored("appleMusicBeside") var appleMusicBeside = false
    @Stored("otherBeside") var otherBeside = false
    /// Büyük müzik görünümündeki ses düzeyi çubuğu.
    @Stored("volumeControl") var volumeControl = true
    @Stored("keepWhenPaused") var keepWhenPaused = false
    @Stored("pauseDelay") var pauseDelay = 1.5
    @Stored("accessory") var accessory = CompactAccessory.bars
    @Stored("accent") var accent = AccentSource.artwork
    @Stored("customAccent") var customAccent = "#FF375F"
    @Stored("tintProgress") var tintProgress = false
    @Stored("artworkGlow") var artworkGlow = false

    // AirPods
    @Stored("airPodsEnabled") var airPodsEnabled = true
    @Stored("airPodsStyle") var airPodsStyle = AirPodsStyle.detailed
    @Stored("batteryStyle") var batteryStyle = BatteryStyle.ring
    @Stored("batteryStroke") var batteryStroke = false
    @Stored("airPodsDuration") var airPodsDuration = 4.0

    // Dosya rafı
    @Stored("shelfEnabled") var shelfEnabled = true
    @Stored("shelfIcon") var shelfIcon = true
    @Stored("shelfAirDrop") var shelfAirDrop = true
    @Stored("shelfRemoveAfterDrag") var shelfRemoveAfterDrag = true
    @Stored("shelfDragMode") var shelfDragMode = ShelfDragMode.move

    // İndirici
    @Stored("downloadKind") var downloadKind = DownloadKind.video
    @Stored("downloadQuality") var downloadQuality = DownloadQuality.best
    @Stored("downloadAudioFormat") var downloadAudioFormat = AudioFormat.mp3
    /// Boşsa İndirilenler klasörü.
    @Stored("downloadFolder") var downloadFolder = ""
    @Stored("downloadCookies") var downloadCookies = CookieBrowser.none
    @Stored("downloadsToShelf") var downloadsToShelf = true
    @Stored("downloadHotKey") var downloadHotKey = true
    /// Adaya girince çıkan indirme düğmesi.
    @Stored("downloadButton") var downloadButton = true

    var downloadDirectory: URL {
        downloadFolder.isEmpty ? .downloadsDirectory : URL(filePath: downloadFolder, directoryHint: .isDirectory)
    }

    /// Bir ayar değil, LaunchAgents'taki dosyadır; buradan geçince menü ve ayarlar penceresi birlikte yenilenir.
    var launchesAtLogin: Bool {
        get { LoginItem.isEnabled }
        set {
            guard newValue != LoginItem.isEnabled else { return }
            objectWillChange.send()
            LoginItem.toggle()
        }
    }

    func isEnabled(_ player: Player) -> Bool {
        switch player {
        case .spotify: spotifyEnabled
        case .appleMusic: appleMusicEnabled
        case .system: systemMediaEnabled
        }
    }

    func showsBeside(_ source: MediaSource?) -> Bool {
        switch source {
        case .spotify: spotifyBeside
        case .appleMusic: appleMusicBeside
        case .youTube: youTubeBeside
        case .other: otherBeside
        case nil: false
        }
    }

    func accentColor(artwork: Color) -> Color {
        switch accent {
        case .artwork: artwork
        case .white: .white
        case .custom: Color(hex: customAccent) ?? .white
        }
    }

    func reset() {
        guard let domain = Bundle.main.bundleIdentifier,
              let keys = UserDefaults.standard.persistentDomain(forName: domain)?.keys else { return }
        objectWillChange.send()
        // Raftaki dosyalar bir ayar değildir; sıfırlanınca kaybolmaz.
        keys.filter { $0 != ShelfStore.storageKey }.forEach(UserDefaults.standard.removeObject)
    }
}

/// UserDefaults'ta saklanan tercih. `@AppStorage`, silinen değerleri fark etmeyip eskisini bellekte
/// tuttuğu için "Sıfırla" ile çalışmıyor; bu sarmalayıcı her zaman kayıtlı değeri okur.
@propertyWrapper
struct Stored<Value> {
    private let key: String
    private let fallback: Value
    private let decode: (Any) -> Value?
    private let encode: (Value) -> Any

    init(wrappedValue: Value, _ key: String) {
        self.key = key
        fallback = wrappedValue
        decode = { $0 as? Value }
        encode = { $0 }
    }

    init(wrappedValue: Value, _ key: String) where Value: RawRepresentable {
        self.key = key
        fallback = wrappedValue
        decode = { ($0 as? Value.RawValue).flatMap(Value.init) }
        encode = { $0.rawValue }
    }

    @available(*, unavailable, message: "Yalnızca Preferences içinde kullanılır")
    var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }

    static subscript(
        _enclosingInstance preferences: Preferences,
        wrapped _: ReferenceWritableKeyPath<Preferences, Value>,
        storage storage: ReferenceWritableKeyPath<Preferences, Self>
    ) -> Value {
        get {
            let stored = preferences[keyPath: storage]
            return UserDefaults.standard.object(forKey: stored.key).flatMap(stored.decode) ?? stored.fallback
        }
        set {
            let stored = preferences[keyPath: storage]
            preferences.objectWillChange.send()
            UserDefaults.standard.set(stored.encode(newValue), forKey: stored.key)
        }
    }
}

enum MotionStyle: String, CaseIterable, Identifiable {
    case calm, balanced, bouncy
    var id: Self { self }
    var title: String {
        switch self {
        case .calm: "Sakin"
        case .balanced: "Dengeli"
        case .bouncy: "Zıplak"
        }
    }
    /// Yay sönümüne eklenir: küçüldükçe daha çok zıplar.
    var dampingOffset: Double {
        switch self {
        case .calm: 0.3
        case .balanced: 0
        case .bouncy: -0.14
        }
    }
}

enum ExpandTrigger: String, CaseIterable, Identifiable {
    case hover, click
    var id: Self { self }
    var title: String { self == .hover ? "Üzerine gelince" : "Tıklayınca" }
}

enum CompactAccessory: String, CaseIterable, Identifiable {
    case bars, remaining, none
    var id: Self { self }
    var title: String {
        switch self {
        case .bars: "Ses çubukları"
        case .remaining: "Kalan süre"
        case .none: "Boş"
        }
    }
}

enum AccentSource: String, CaseIterable, Identifiable {
    case artwork, white, custom
    var id: Self { self }
    var title: String {
        switch self {
        case .artwork: "Albüm kapağından"
        case .white: "Beyaz"
        case .custom: "Özel renk"
        }
    }
}

enum AirPodsStyle: String, CaseIterable, Identifiable {
    case compact, detailed
    var id: Self { self }
    var title: String { self == .compact ? "Küçük" : "Ayrıntılı" }
}

/// Raftan bir klasöre sürüklenen dosyaya ne olacağı.
enum ShelfDragMode: String, CaseIterable, Identifiable {
    case move, copy, alias
    var id: Self { self }
    var title: String {
        switch self {
        case .move: "Asıl dosya taşınsın"
        case .copy: "Kopyası oluşturulsun"
        case .alias: "Kısayolu (arma) oluşturulsun"
        }
    }

    /// Bırakılan uygulamaya izin verilen işlemler. Bırakılan yer (ör. Finder) aralarından seçer.
    var operations: NSDragOperation {
        switch self {
        // Kopya da izinli: yalnızca kopya kabul eden uygulamalar (Mail, Mesajlar) dosyayı yine alabilsin.
        // Finder aynı diskte taşır, başka diske kopyalar; ⌘ basılı tutulursa her durumda taşır.
        case .move: [.move, .generic, .copy]
        case .copy: .copy
        case .alias: .link
        }
    }
}

enum BatteryStyle: String, CaseIterable, Identifiable {
    case ring, percent
    var id: Self { self }
    var title: String { self == .ring ? "Halka" : "Yüzde" }
}

extension Color {
    init?(hex: String) {
        guard hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
    var hex: String? {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}
