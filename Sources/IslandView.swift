import SwiftUI

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var music: NowPlaying
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var prefs: Preferences
    @ObservedObject var downloads = DownloadManager.shared

    private var metrics: IslandModel.Metrics { model.metrics(prefs) }
    private var isExpanded: Bool { model.phase == .expanded }
    private var accent: Color { prefs.accentColor(artwork: music.tint) }

    var body: some View {
        island
            .frame(width: metrics.size.width, height: metrics.size.height)
            .overlay { stroke }
            .clipShape(NotchShape(topRadius: metrics.topRadius, bottomRadius: metrics.bottomRadius))
            .contentShape(Rectangle())
            .onTapGesture(perform: model.onTap)
            .contextMenu { IslandMenu() }
            .shadow(color: .black.opacity(prefs.shadow && metrics.size.height > model.notch.height + 40 ? 0.35 : 0), radius: 14, y: 6)
            .animation(Motion.hover, value: [prefs.extraWidth, prefs.extraHeight, prefs.expandedWidth])
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
    }

    private var island: some View {
        Color.black
            .overlay { glow }
            .overlay(alignment: .top) { details }
            .overlay(alignment: .top) { idleDetails }
            .overlay(alignment: .topLeading) { artwork }
            .overlay(alignment: .topTrailing) { accessory }
            .overlay(alignment: .topTrailing) { idleMark }
            .overlay(alignment: .top) { airPods }
            .overlay(alignment: .top) { header }
            .overlay(alignment: .top) { shelfCompact }
            .overlay(alignment: .top) { shelfView }
            .overlay(alignment: .top) { downloadCompact }
            .overlay(alignment: .top) { downloadsView }
            .overlay(alignment: .bottom) { downloadLine }
    }

    // Kapak ve çubuklar iki durumda da aynı görünümdür; kaybolup yeniden doğmak yerine
    // adayla birlikte yer değiştirip büyürler.

    private var artwork: some View {
        let side: CGFloat = isExpanded ? 56 : 22
        let paused = isExpanded && !music.isPlaying
        return Artwork(image: music.artwork, side: side, cornerRadius: isExpanded ? 12 : 6)
            .scaleEffect(!model.isShowingMusic ? 0.3 : paused ? 0.88 : 1)
            .opacity(model.isShowingMusic ? 1 : 0)
            .blur(radius: model.isShowingMusic ? 0 : 8)
            .offset(x: isExpanded ? 32 : 13,
                    y: isExpanded ? model.notch.height + 8 : (metrics.size.height - side) / 2)
            .offset(x: model.swipeOffset)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: music.isPlaying)
            .onTapGesture { if isExpanded { music.openPlayer() } else { model.onTap() } }
    }

    private var accessory: some View {
        // Büyük hâlde süre zaten yazdığı için orada her zaman çubuklar görünür.
        let showsBars = prefs.accessory == .bars || (isExpanded && prefs.accessory == .remaining)
        return ZStack(alignment: .trailing) {
            BarsView(isPlaying: music.isPlaying && model.isShowingMusic && showsBars, color: accent)
                .scaleEffect(isExpanded ? 1.2 : 0.9)
                .opacity(showsBars ? 1 : 0)
            if prefs.accessory == .remaining {
                RemainingTime(music: music, isActive: model.phase == .compact)
                    .foregroundStyle(accent)
                    .opacity(isExpanded ? 0 : 1)
            }
        }
        .frame(height: BarsView.size.height)
        .scaleEffect(model.isShowingMusic ? 1 : 0.3)
        .opacity(model.isShowingMusic ? 1 : 0)
        .offset(x: isExpanded ? -34 : -14,
                y: isExpanded ? model.notch.height + 28 : (metrics.size.height - BarsView.size.height) / 2)
        .allowsHitTesting(false)
    }

    /// Müzik yokken ada açık kaldığında sağ tarafta duran sade uygulama işareti.
    private var idleMark: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach([CGFloat(8), 13, 10], id: \.self) { height in
                Capsule()
                    .fill(.white.opacity(0.55))
                    .frame(width: 2.5, height: height)
            }
        }
        .frame(height: 14)
        .offset(x: -16, y: (metrics.size.height - 14) / 2)
        .opacity(model.phase == .compact && music.state == nil ? 1 : 0)
        .animation(Motion.hover, value: music.state == nil)
        .allowsHitTesting(false)
    }

    private var details: some View {
        Details(music: music, isActive: isExpanded, progressColor: prefs.tintProgress ? accent : .white,
                showsVolume: model.showsVolume(prefs))
            .padding(.horizontal, 32)
            .padding(.top, model.notch.height + 8)
            .frame(width: model.expandedWidth(prefs))
            .fixedSize()
            .offset(x: model.swipeOffset)
            .modifier(Reveal(isVisible: isExpanded && music.state != nil))
    }

    /// Müzik yokken ada büyütüldüğünde gösterilen sade karşılama ve kısayollar.
    private var idleDetails: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 3) {
                ForEach([CGFloat(9), 16, 12], id: \.self) { height in
                    Capsule()
                        .fill(.white.opacity(0.8))
                        .frame(width: 3, height: height)
                }
            }
            Text("DynamicNotchly")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            Text("Müzik çalmıyor")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
            HStack(spacing: 8) {
                if prefs.downloadButton {
                    IdleAction(symbol: "arrow.down.circle", title: "Bağlantıdan İndir") {
                        DownloadManager.shared.showInput()
                    }
                }
                IdleAction(symbol: "gearshape", title: "Ayarlar") {
                    AppDelegate.shared.showSettings()
                }
            }
            .padding(.top, 2)
        }
        .padding(.top, model.notch.height + 18)
        .frame(width: model.expandedWidth(prefs))
        .fixedSize()
        .modifier(Reveal(isVisible: isExpanded && music.state == nil))
    }

    private var airPods: some View {
        ZStack(alignment: .top) {
            if let device = model.airPods {
                if prefs.airPodsStyle == .detailed {
                    AirPodsDetailed(device: device, style: prefs.batteryStyle, isVisible: model.phase == .airPods)
                        .padding(.horizontal, 30)
                        .padding(.top, model.notch.height + 4)
                        .frame(width: max(360, model.notch.width + 150))
                } else {
                    AirPodsCompact(device: device, style: prefs.batteryStyle)
                        .padding(.horizontal, 13)
                        .frame(width: model.notch.width + 84 + prefs.extraWidth, height: model.notch.height + prefs.extraHeight)
                }
            }
        }
        .fixedSize()
        .modifier(Reveal(isVisible: model.phase == .airPods))
    }

    private var shelfView: some View {
        ShelfView(shelf: shelf, model: model, prefs: prefs)
            .frame(width: model.expandedWidth(prefs))
            .fixedSize()
            .modifier(Reveal(isVisible: model.phase == .shelf))
    }

    private var shelfCompact: some View {
        ShelfCompact(count: shelf.items.count)
            .padding(.horizontal, 13)
            .frame(width: model.notch.width + 84 + prefs.extraWidth, height: model.notch.height + prefs.extraHeight)
            .fixedSize()
            .modifier(Reveal(isVisible: model.phase == .shelfCompact))
    }

    private var downloadsView: some View {
        DownloadsView(downloads: downloads, model: model)
            .frame(width: model.expandedWidth(prefs))
            .fixedSize()
            .modifier(Reveal(isVisible: model.phase == .downloads))
    }

    private var downloadCompact: some View {
        DownloadCompact(downloads: downloads)
            .padding(.horizontal, 13)
            .frame(width: model.notch.width + 84 + prefs.extraWidth, height: model.notch.height + prefs.extraHeight)
            .fixedSize()
            .modifier(Reveal(isVisible: model.phase == .downloadCompact))
    }

    /// Müzik çalarken süren indirme, küçük adanın altında ince bir çizgiyle görünür.
    private var downloadLine: some View {
        let isVisible = model.phase == .compact && downloads.activeCount > 0
        return GeometryReader { geo in
            Capsule().fill(.white.opacity(0.15))
                .overlay(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.85)).frame(width: geo.size.width * (downloads.overallProgress ?? 0.05))
                }
                .clipShape(Capsule())
        }
        .frame(width: max(0, metrics.size.width - 44), height: 2)
        .padding(.bottom, 2)
        .opacity(isVisible ? 1 : 0)
        .animation(.smooth(duration: 0.3), value: downloads.overallProgress)
        .animation(Motion.hover, value: isVisible)
        .allowsHitTesting(false)
    }

    /// Büyük hâllerde çentiğin iki yanı: solda müzik, sağda dosya rafı. İki görünümde de aynı
    /// yerde durur; geçişte kaybolup yeniden doğmaz, yalnızca seçili olan değişir.
    private var header: some View {
        let isShelf = model.phase == .shelf
        let isDownloads = model.phase == .downloads
        let hasMusic = prefs.musicEnabled && music.state != nil
        // Düğme kapalıyken de kısayolla başlatılan indirmeye buradan dönülebilsin.
        let showsDownloads = prefs.downloadButton || isDownloads || downloads.activeCount > 0
        let showsTrash = isShelf && !shelf.items.isEmpty
        let showsClear = isDownloads && downloads.hasFinishedItems
        // Çentiğin bir yanındaki boşluk. Dış kenardaki içbükey köşe (`topRadius`) görünmez;
        // düğmeler kalan görünür bölgenin ortasında durur.
        let edge = metrics.topRadius
        let side = max(0, (model.expandedWidth(prefs) - model.notch.width) / 2 - edge)
        let width = min(76, max(30, side - 14))
        let trashWidth: CGFloat = 30
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                if hasMusic {
                    HeaderButton(symbol: "music.note", label: "Müzik", isSelected: model.phase == .expanded,
                                 width: showsDownloads ? max(30, (width - 6) / 2) : width) {
                        model.onSwitch(.expanded)
                    }
                    .transition(.blurReplace)
                }
                if showsDownloads {
                    HeaderButton(symbol: downloads.activeCount > 0 ? "arrow.down.circle.fill" : "arrow.down.circle",
                                 label: "İndirmeler", count: isDownloads || downloads.activeCount == 0 ? nil : downloads.activeCount,
                                 isSelected: isDownloads, width: hasMusic ? max(30, (width - 6) / 2) : width) {
                        model.onSwitch(.downloads)
                    }
                }
            }
            .frame(width: side)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if showsTrash {
                    HeaderButton(symbol: "trash", label: "Rafı boşalt", width: trashWidth) {
                        withAnimation(Motion.hover) { shelf.clear() }
                    }
                    .transition(.blurReplace)
                }
                if showsClear {
                    HeaderButton(symbol: "trash", label: "Bitenleri listeden kaldır", width: trashWidth) {
                        withAnimation(Motion.hover) { downloads.clearFinished() }
                    }
                    .transition(.blurReplace)
                }
                if prefs.shelfEnabled {
                    HeaderButton(symbol: shelf.items.isEmpty ? "tray.fill" : "tray.full.fill", label: "Dosya rafı",
                                 count: isShelf || shelf.items.isEmpty ? nil : shelf.items.count, isSelected: isShelf,
                                 width: showsTrash || showsClear ? max(30, width - trashWidth - 6) : width) {
                        model.onSwitch(.shelf)
                    }
                }
            }
            .frame(width: side)
        }
        .animation(Motion.hover, value: isShelf)
        .animation(Motion.hover, value: isDownloads)
        .animation(Motion.hover, value: shelf.items.isEmpty)
        .padding(.horizontal, edge)
        .frame(width: model.expandedWidth(prefs), height: model.notch.height)
        .fixedSize()
        .modifier(Reveal(isVisible: model.isOpen))
    }

    private var glow: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.15), .init(color: music.tint.opacity(0.42), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .opacity(prefs.artworkGlow && isExpanded ? 1 : 0)
            .allowsHitTesting(false)
    }

    private var stroke: some View {
        let battery = model.phase == .airPods && prefs.batteryStroke ? model.airPods?.buds : nil
        let color = battery.map(BatteryGauge.color) ?? (prefs.strokeUsesArtwork ? music.tint : .white)
        let opacity = model.phase == .hidden || model.phase == .resting ? 0 : battery != nil ? 0.9 : prefs.stroke ? prefs.strokeOpacity : 0
        // Dış yarısı kırpıldığı için görünen kalınlık 1,5 puandır.
        return NotchShape(topRadius: metrics.topRadius, bottomRadius: metrics.bottomRadius, isOpen: true)
            .stroke(color.opacity(opacity), lineWidth: 3)
            .allowsHitTesting(false)
    }
}

/// İçerik adanın içinden bulanıklıktan netleşerek çıkar, aynı yolla kaybolur.
private struct Reveal: ViewModifier {
    var isVisible: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(isVisible ? 1 : 0.82, anchor: .top)
            .blur(radius: isVisible ? 0 : 12)
            .opacity(isVisible ? 1 : 0)
            .animation(isVisible ? Motion.contentIn : Motion.contentOut, value: isVisible)
            .allowsHitTesting(isVisible)
    }
}

private struct RemainingTime: View {
    @ObservedObject var music: NowPlaying
    var isActive: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !isActive || !music.isPlaying)) { context in
            let left = Int(music.state.map { max(0, $0.track.duration - $0.position(at: max(context.date, $0.positionDate))) } ?? 0)
            Text(String(format: "%d:%02d", left / 60, left % 60))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
        }
    }
}

private struct Artwork: View {
    var image: NSImage?
    var side: CGFloat
    var cornerRadius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .id(ObjectIdentifier(image))
                    .transition(.blurReplace)
            } else {
                LinearGradient(colors: [Color(white: 0.30), Color(white: 0.18)], startPoint: .top, endPoint: .bottom)
                    .overlay {
                        Image(systemName: "music.note")
                            .resizable().scaledToFit()
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(side * 0.27)
                    }
                    .transition(.blurReplace)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct Details: View {
    @ObservedObject var music: NowPlaying
    var isActive: Bool
    var progressColor: Color
    var showsVolume: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(music.state?.track.title ?? "")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text(music.state?.track.artist ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            .id(music.state?.track.id)
            .transition(.blurReplace)
            .animation(.smooth(duration: 0.35), value: music.state?.track.id)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 56)
            .padding(.leading, 56 + 12)
            .padding(.trailing, 36)

            ProgressRow(music: music, isActive: isActive, color: progressColor)
                .padding(.top, 9)

            HStack(spacing: 34) {
                ControlButton(symbol: "backward.fill", size: 19, label: "Önceki parça", action: music.previous)
                ControlButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 27,
                              label: music.isPlaying ? "Duraklat" : "Çal", action: music.togglePlayPause)
                ControlButton(symbol: "forward.fill", size: 19, label: "Sonraki parça", action: music.next)
            }
            .padding(.top, 6)

            if showsVolume {
                VolumeRow(color: progressColor)
                    .padding(.top, VolumeRow.height - 16)
                    .transition(.opacity)
            }
        }
    }
}

private struct ProgressRow: View {
    @ObservedObject var music: NowPlaying
    var isActive: Bool
    var color: Color
    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !isActive || !music.isPlaying)) { context in
            let duration = music.state?.track.duration ?? 0
            let position = dragFraction.map { $0 * duration }
                ?? music.state?.position(at: max(context.date, music.state?.positionDate ?? .distantPast)) ?? 0
            HStack(spacing: 10) {
                label(position).frame(width: 40, alignment: .leading)
                bar(fraction: duration > 0 ? position / duration : 0, duration: duration)
                label(position - duration).frame(width: 40, alignment: .trailing)
            }
        }
        .frame(height: 16)
    }

    private func label(_ seconds: TimeInterval) -> some View {
        let total = Int(abs(seconds).rounded(.down))
        let text = String(format: "%d:%02d", total / 60, total % 60)
        return Text(seconds < 0 ? "-" + text : text)
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func bar(fraction: Double, duration: TimeInterval) -> some View {
        CapsuleSlider(fraction: fraction, color: color, isDragging: dragFraction != nil) { value in
            guard duration > 0 else { return }
            withAnimation(Motion.hover) { dragFraction = value }
        } onEnd: {
            if let dragFraction { music.seek(to: dragFraction * duration) }
            withAnimation(Motion.hover) { dragFraction = nil }
        }
    }
}

/// Konum ve ses düzeyi için ortak, sürüklenebilir ince çubuk.
private struct CapsuleSlider: View {
    var fraction: Double
    var color: Color
    var isDragging: Bool
    var onDrag: (Double) -> Void
    var onEnd: () -> Void

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(.white.opacity(0.22))
                .overlay(alignment: .leading) {
                    Rectangle().fill(color.opacity(isDragging ? 1 : 0.8))
                        .frame(width: geo.size.width * min(max(fraction, 0), 1))
                }
                .clipShape(Capsule())
                .frame(height: isDragging ? 8 : 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { onDrag(min(max($0.location.x / geo.size.width, 0), 1)) }
                    .onEnded { _ in onEnd() })
        }
    }
}

/// Mac'in ses düzeyi: çubuk sürüklenir, soldaki simge sesi kapatıp açar.
struct VolumeRow: View {
    /// Büyük görünüme eklediği yükseklik.
    static let height: CGFloat = 24

    @ObservedObject private var volume = SystemVolume.shared
    var color: Color
    @State private var isDragging = false

    private var level: Double { volume.isMuted ? 0 : volume.level ?? 0 }

    var body: some View {
        HStack(spacing: 10) {
            Button { volume.toggleMute() } label: {
                Image(systemName: level == 0 ? "speaker.slash.fill" : "speaker.fill")
                    .frame(width: 40, height: 16, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(volume.isMuted ? "Sesi aç" : "Sesi kapat")
            .accessibilityLabel(volume.isMuted ? "Sesi aç" : "Sesi kapat")
            CapsuleSlider(fraction: level, color: color, isDragging: isDragging) { value in
                withAnimation(Motion.hover) { isDragging = true }
                volume.set(value)
            } onEnd: {
                withAnimation(Motion.hover) { isDragging = false }
            }
            .accessibilityElement()
            .accessibilityLabel("Ses düzeyi")
            .accessibilityValue("%\(Int((level * 100).rounded()))")
            .accessibilityAdjustableAction { volume.set(level + ($0 == .increment ? 0.1 : -0.1)) }
            Image(systemName: "speaker.wave.3.fill")
                .frame(width: 40, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.white.opacity(0.5))
        .frame(height: 16)
        .opacity(volume.level == nil ? 0.35 : 1)
        .disabled(volume.level == nil)
        .help(volume.level == nil ? "Bu ses çıkışının düzeyi Mac'ten ayarlanamıyor" : "")
    }
}

private struct IdleAction: View {
    var symbol: String
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct ControlButton: View {
    var symbol: String
    var size: CGFloat
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace.downUp))
                .frame(width: 44, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.16 : 0)).frame(width: 44, height: 44))
                .scaleEffect(configuration.isPressed ? 0.84 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
        }
    }
}
