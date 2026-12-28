import SwiftUI

/// `resting`: ada çentikle aynı boyda, görünmez bekler; imleç gelince açılır.
enum IslandPhase { case hidden, resting, compact, expanded, airPods, shelfCompact, shelf, downloadCompact, downloads }

/// Sürüklenen dosyanın bırakılabileceği yerler.
enum DropZone { case shelf, airDrop }

@MainActor
final class IslandModel: ObservableObject {
    /// İndirme listesi boşken ada yalnızca bağlantı kutusu kadar açılır.
    @Published var hasDownloads = false
    /// Ses düzeyi çubuğu yalnızca çalan bir şey varken yer kaplar.
    @Published var hasMusic = false
    @Published var phase: IslandPhase = .hidden
    /// İmleç adanın üstüne geldiği an, genişlemeden hemen önceki küçük "nefes".
    @Published var isHovering = false
    @Published var notch = CGSize(width: 185, height: 32)

    /// Son bağlanan AirPods. Kapanış animasyonu boyunca içerik kaybolmasın diye silinmez.
    @Published var airPods: AirPods?
    /// Şu an üzerine dosya getirilen kutu.
    @Published var dropZone: DropZone?
    /// Parça değiştirme kaydırmasında içeriğin kısa yatay kayması.
    @Published var swipeOffset: CGFloat = 0
    var onTap: () -> Void = {}
    var onSwitch: (IslandPhase) -> Void = { _ in }

    struct Metrics {
        var size: CGSize
        var topRadius: CGFloat
        var bottomRadius: CGFloat
    }

    var isShowingMusic: Bool { phase == .compact || phase == .expanded }
    /// İçinde düğmeler olan, kullanıcının etkileşimde bulunduğu büyük hâller.
    var isOpen: Bool { phase == .expanded || phase == .shelf || phase == .downloads }

    /// `x`: adanın ortasına göre yatay konum.
    func zone(atOffset x: CGFloat, _ prefs: Preferences) -> DropZone {
        let boundary = expandedWidth(prefs) / 2 - ShelfLayout.inset - ShelfLayout.airDropWidth - ShelfLayout.gap / 2
        return prefs.shelfAirDrop && x > boundary ? .airDrop : .shelf
    }

    func expandedWidth(_ prefs: Preferences) -> CGFloat { max(prefs.expandedWidth, notch.width + 160) }

    func showsVolume(_ prefs: Preferences) -> Bool { hasMusic && prefs.volumeControl }

    func metrics(_ prefs: Preferences) -> Metrics {
        let compact = CGSize(width: notch.width + 84 + prefs.extraWidth, height: notch.height + prefs.extraHeight)
        switch phase {
        case .hidden:
            // Fiziksel çentikle birebir aynı: görünmez.
            return Metrics(size: notch, topRadius: 0, bottomRadius: 9)
        case .resting:
            return Metrics(size: CGSize(width: notch.width + (isHovering ? 10 : 0), height: notch.height + (isHovering ? 4 : 0)),
                           topRadius: isHovering ? 6 : 0, bottomRadius: isHovering ? 14 : 9)
        case .airPods where prefs.airPodsStyle == .detailed:
            return Metrics(size: CGSize(width: max(360, notch.width + 150), height: notch.height + 74),
                           topRadius: 12, bottomRadius: 30)
        case .compact, .airPods, .shelfCompact, .downloadCompact:
            return Metrics(size: CGSize(width: compact.width + (isHovering ? 10 : 0), height: compact.height + (isHovering ? 4 : 0)),
                           topRadius: 6, bottomRadius: isHovering ? 14 : 12)
        case .expanded:
            return Metrics(size: CGSize(width: expandedWidth(prefs), height: notch.height + 156 + (showsVolume(prefs) ? VolumeRow.height : 0)),
                           topRadius: 14, bottomRadius: 34)
        case .shelf:
            return Metrics(size: CGSize(width: expandedWidth(prefs), height: notch.height + ShelfLayout.height),
                           topRadius: 14, bottomRadius: 34)
        case .downloads:
            return Metrics(size: CGSize(width: expandedWidth(prefs), height: notch.height + DownloadLayout.height(hasList: hasDownloads)),
                           topRadius: 14, bottomRadius: 34)
        }
    }
}

/// iPhone'daki hissi veren yaylar: açılırken hafif taşma, kapanırken daha tok.
@MainActor
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static var appear: Animation { spring(0.50, 0.62) }
    static var disappear: Animation { spring(0.42, 0.92) }
    static var expand: Animation { spring(0.44, 0.76) }
    static var collapse: Animation { spring(0.40, 0.84) }
    static var hover: Animation { spring(0.28, 0.65) }
    static var contentIn: Animation { .smooth(duration: 0.34 / speed).delay(0.07 / speed) }
    static var contentOut: Animation { .smooth(duration: 0.16 / speed) }

    private static var speed: Double { Preferences.shared.motionSpeed }

    private static func spring(_ response: Double, _ damping: Double) -> Animation {
        if reduced { return .easeOut(duration: 0.2) }
        let offset = Preferences.shared.motionStyle.dampingOffset
        return .spring(response: response / speed, dampingFraction: min(max(damping + offset, 0.45), 1))
    }
}

/// Üst köşeleri ekran kenarına içbükey akan, alt köşeleri yuvarlak çentik biçimi.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    /// Kenar çizgisi için: ekranın kenarına denk gelen üst hat çizilmez.
    var isOpen = false

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let top = max(0, min(topRadius, rect.height / 2))
        let bottom = max(0, min(bottomRadius, rect.height - top, rect.width / 2 - top))
        // Daireden daha yumuşak, Apple'ın sürekli eğrisine yakın köşe.
        let k: CGFloat = 0.64
        let left = rect.minX + top, right = rect.maxX - top

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addCurve(to: CGPoint(x: left, y: rect.minY + top),
                   control1: CGPoint(x: rect.minX + top * k, y: rect.minY),
                   control2: CGPoint(x: left, y: rect.minY + top * (1 - k)))
        p.addLine(to: CGPoint(x: left, y: rect.maxY - bottom))
        p.addCurve(to: CGPoint(x: left + bottom, y: rect.maxY),
                   control1: CGPoint(x: left, y: rect.maxY - bottom * (1 - k)),
                   control2: CGPoint(x: left + bottom * (1 - k), y: rect.maxY))
        p.addLine(to: CGPoint(x: right - bottom, y: rect.maxY))
        p.addCurve(to: CGPoint(x: right, y: rect.maxY - bottom),
                   control1: CGPoint(x: right - bottom * (1 - k), y: rect.maxY),
                   control2: CGPoint(x: right, y: rect.maxY - bottom * (1 - k)))
        p.addLine(to: CGPoint(x: right, y: rect.minY + top))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                   control1: CGPoint(x: right, y: rect.minY + top * (1 - k)),
                   control2: CGPoint(x: rect.maxX - top * k, y: rect.minY))
        if !isOpen { p.closeSubpath() }
        return p
    }
}
