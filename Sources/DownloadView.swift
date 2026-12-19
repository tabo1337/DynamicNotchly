import SwiftUI

enum DownloadLayout {
    static let fieldHeight: CGFloat = 30
    static let listHeight: CGFloat = 104
    /// Çentiğin altında kalan bölüm; liste boşken yalnızca bağlantı kutusu.
    static func height(hasList: Bool) -> CGFloat { 8 + fieldHeight + (hasList ? 6 + listHeight : 0) + 14 }
}

// MARK: - Çentikteki liste

struct DownloadsView: View {
    @ObservedObject var downloads: DownloadManager
    @ObservedObject var model: IslandModel

    var body: some View {
        VStack(spacing: 0) {
            // Çentiğin iki yanındaki düğmeler `IslandView`'dadır; müzik ve rafla ortaktır.
            Color.clear.frame(height: model.notch.height)
            LinkField(downloads: downloads)
                .frame(height: DownloadLayout.fieldHeight)
                .padding(.top, 8)
            if !downloads.items.isEmpty {
                list
                    .frame(height: DownloadLayout.listHeight)
                    .padding(.top, 6)
                    .transition(.blurReplace)
            }
        }
        .padding(.horizontal, ShelfLayout.inset)
    }

    private var list: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 2) {
                ForEach(downloads.items) { item in
                    DownloadRow(item: item, downloads: downloads)
                        .transition(.blurReplace)
                }
            }
            .padding(6)
        }
        .background(.white.opacity(0.08), in: shape)
        .clipShape(shape)
        .animation(Motion.hover, value: downloads.items.map(\.id))
    }
}

/// Adanın içindeki bağlantı kutusu: yapıştır, türü seç, Return.
private struct LinkField: View {
    @ObservedObject var downloads: DownloadManager
    @ObservedObject private var prefs = Preferences.shared
    @FocusState private var isFocused: Bool

    private var url: URL? { LinkParser.url(from: downloads.draft) }
    private var isInvalid: Bool { !downloads.draft.isEmpty && url == nil }

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: isInvalid ? "exclamationmark.triangle.fill" : "link")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isInvalid ? Color(red: 1, green: 0.62, blue: 0.3) : .white.opacity(0.5))
                    .frame(width: 14)
                TextField("", text: $downloads.draft,
                          prompt: Text("Bağlantıyı yapıştır").foregroundStyle(.white.opacity(0.35)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .focused($isFocused)
                    .onSubmit(submit)
                    .onExitCommand { isFocused = false }
                if !downloads.draft.isEmpty {
                    Button { downloads.draft = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                    .help("Temizle")
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(.white.opacity(isFocused ? 0.14 : 0.08), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(isFocused ? 0.25 : 0), lineWidth: 1) }
            .contentShape(Capsule())
            .onTapGesture { isFocused = true }

            FormatMenu(quality: $prefs.downloadQuality, audioFormat: $prefs.downloadAudioFormat,
                       isAudio: prefs.downloadKind == .audio)

            KindSwitch(kind: $prefs.downloadKind)

            Button(action: submit) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(url == nil ? 0.35 : 1), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(prefs.downloadKind == .audio ? "\(prefs.downloadAudioFormat.shortTitle) olarak indir"
                                               : "Video olarak indir (\(prefs.downloadQuality.title))")
            .accessibilityLabel("İndir")
        }
        .animation(Motion.hover, value: downloads.draft.isEmpty)
        .animation(Motion.hover, value: isFocused)
        .onChange(of: downloads.focusRequest) { isFocused = true }
        .onChange(of: isFocused) { downloads.isEditing = isFocused }
        .onDisappear { isFocused = false }
    }

    private func submit() {
        guard url != nil else { return NSSound.beep() }
        withAnimation(Motion.hover) { downloads.submitDraft() }
        isFocused = false
    }
}

/// Videoda kalite, seste biçim (MP3 ya da WAV).
private struct FormatMenu: View {
    @Binding var quality: DownloadQuality
    @Binding var audioFormat: AudioFormat
    var isAudio: Bool
    @State private var isHovering = false

    var body: some View {
        Menu {
            if isAudio {
                Picker("Biçim", selection: $audioFormat) {
                    ForEach(AudioFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } else {
                Picker("Kalite", selection: $quality) {
                    ForEach(DownloadQuality.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            HStack(spacing: 3) {
                Text(isAudio ? audioFormat.shortTitle : quality.shortTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .contentTransition(.numericText())
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(.white.opacity(0.9))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(minWidth: 54)
            .frame(height: DownloadLayout.fieldHeight)
            .background(.white.opacity(isHovering ? 0.14 : 0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovering = $0 }
        .animation(Motion.hover, value: isAudio)
        .animation(Motion.hover, value: quality)
        .animation(Motion.hover, value: audioFormat)
        .help(isAudio ? "Ses biçimi" : "Video kalitesi")
        .accessibilityLabel(isAudio ? "Ses biçimi" : "Video kalitesi")
        .accessibilityValue(isAudio ? audioFormat.title : quality.title)
    }
}

/// Video ve ses arasında geçiş yapan küçük çift düğme.
private struct KindSwitch: View {
    @Binding var kind: DownloadKind

    var body: some View {
        HStack(spacing: 0) {
            segment(.video, symbol: "film", label: "Video")
            segment(.audio, symbol: "music.note", label: "Ses")
        }
        .padding(2)
        .background(.white.opacity(0.08), in: Capsule())
    }

    private func segment(_ value: DownloadKind, symbol: String, label: String) -> some View {
        Button { withAnimation(Motion.hover) { kind = value } } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(kind == value ? 1 : 0.45))
                .frame(width: 30, height: 26)
                .background(.white.opacity(kind == value ? 0.2 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(kind == value ? .isSelected : [])
    }
}

private struct DownloadRow: View {
    @ObservedObject var item: DownloadItem
    var downloads: DownloadManager
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            thumbnail
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if item.status.isActive {
                    ProgressBar(value: item.progress)
                }
                Text(detail)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(.horizontal, 6)
        .frame(height: 50)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) { if let file = item.finishedFile { NSWorkspace.shared.open(file) } }
        .help(helpText)
        .contextMenu { menu }
    }

    private var thumbnail: some View {
        ZStack {
            if let image = item.thumbnail {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                Color.white.opacity(0.12)
                    .overlay {
                        Image(systemName: item.kind == .audio ? "music.note" : "play.rectangle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.6))
                    }
            }
        }
        .frame(width: 56, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(alignment: .bottomTrailing) { badge }
    }

    @ViewBuilder private var badge: some View {
        switch item.status {
        case .finished:
            Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .green)
                .font(.system(size: 13)).offset(x: 4, y: 4)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .red)
                .font(.system(size: 13)).offset(x: 4, y: 4)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 2) {
            switch item.status {
            case .starting, .downloading, .processing:
                RowButton(symbol: "xmark", label: "İptal et") { downloads.cancel(item) }
            case .finished(let file):
                RowButton(symbol: "play.fill", label: "Aç") { NSWorkspace.shared.open(file) }
                RowButton(symbol: "magnifyingglass", label: "Finder'da göster") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            case .failed, .cancelled:
                RowButton(symbol: "arrow.clockwise", label: "Yeniden dene") { downloads.retry(item) }
                RowButton(symbol: "xmark", label: "Listeden kaldır") { withAnimation(Motion.hover) { downloads.remove(item) } }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        if let file = item.finishedFile {
            Button("Aç") { NSWorkspace.shared.open(file) }
            Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
        Button("Bağlantıyı Kopyala") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.link.absoluteString, forType: .string)
        }
        Button("Bağlantıyı Tarayıcıda Aç") { NSWorkspace.shared.open(item.link) }
        Divider()
        if downloads.hasFinishedItems {
            Button("Bitenleri Listeden Kaldır") { withAnimation(Motion.hover) { downloads.clearFinished() } }
        }
        if item.status.isActive {
            Button("İptal Et") { downloads.cancel(item) }
        } else {
            Button("Listeden Kaldır") { downloads.remove(item) }
        }
    }

    private var detail: String {
        switch item.status {
        case .starting:
            return DownloadTools.shared.activity ?? "Hazırlanıyor…"
        case .downloading:
            var parts: [String] = []
            if let progress = item.progress { parts.append("%\(Int(progress * 100))") }
            if let speed = item.speed, speed > 0 {
                parts.append(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file) + "/sn")
            }
            if let eta = item.eta, eta > 0 { parts.append(String(format: "%d:%02d kaldı", eta / 60, eta % 60)) }
            return parts.isEmpty ? "İndiriliyor…" : parts.joined(separator: " · ")
        case .processing:
            return item.kind == .audio ? "\(item.audioFormat.shortTitle) dosyasına çevriliyor…" : "Görüntü ve ses birleştiriliyor…"
        case .finished(let file):
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
            return ["Bitti", size, file.pathExtension.uppercased()].compactMap { $0 }.joined(separator: " · ")
        case .failed(let message):
            return message
        case .cancelled:
            return "İptal edildi"
        }
    }

    private var detailColor: Color {
        switch item.status {
        case .failed: Color(red: 1, green: 0.45, blue: 0.42)
        case .finished: .white.opacity(0.55)
        default: .white.opacity(0.55)
        }
    }

    private var helpText: String {
        if case .failed(let message) = item.status { return message }
        return item.finishedFile == nil ? item.link.absoluteString : "Açmak için çift tıkla"
    }
}

private struct ProgressBar: View {
    var value: Double?

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(.white.opacity(0.18))
                .overlay(alignment: .leading) {
                    if let value {
                        Capsule().fill(.white).frame(width: max(4, geo.size.width * value))
                            .animation(.smooth(duration: 0.3), value: value)
                    } else {
                        // Boyut bilinmiyor: ileri geri giden küçük parça.
                        TimelineView(.animation) { context in
                            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                            Capsule().fill(.white.opacity(0.8))
                                .frame(width: geo.size.width * 0.3)
                                .offset(x: geo.size.width * (0.7 * (0.5 - 0.5 * cos(t * 2 * .pi))))
                        }
                    }
                }
                .clipShape(Capsule())
        }
        .frame(height: 3)
    }
}

private struct RowButton: View {
    var symbol: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 24, height: 24)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}

// MARK: - Küçük hâl

/// İndirme sürerken çentiğin iki yanında: solda ilerleme halkası, sağda yüzde.
struct DownloadCompact: View {
    @ObservedObject var downloads: DownloadManager

    var body: some View {
        HStack {
            ZStack {
                switch state {
                case .active(let progress):
                    Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
                    Circle().trim(from: 0, to: progress ?? 0.12)
                        .stroke(.white, style: .init(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.smooth(duration: 0.3), value: progress)
                    Image(systemName: "arrow.down").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                case .finished:
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 17))
                        .symbolRenderingMode(.palette).foregroundStyle(.white, .green)
                        .transition(.scale.combined(with: .opacity))
                case .failed:
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 17))
                        .symbolRenderingMode(.palette).foregroundStyle(.white, .red)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 18, height: 18)
            .frame(width: 24)
            Spacer()
            Text(trailing)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.numericText())
                .lineLimit(1)
                .fixedSize()
        }
        .animation(.smooth(duration: 0.3), value: trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }

    private enum State { case active(Double?), finished, failed }

    private var state: State {
        if downloads.activeCount > 0 { return .active(downloads.overallProgress) }
        if case .failed = downloads.lastResult?.status { return .failed }
        return .finished
    }

    private var trailing: String {
        switch state {
        case .active(let progress):
            let count = downloads.activeCount > 1 ? "\(downloads.activeCount)× " : ""
            return count + (progress.map { "%\(Int($0 * 100))" } ?? "…")
        case .finished: return "Bitti"
        case .failed: return "Hata"
        }
    }

    private var accessibility: String {
        switch state {
        case .active(let progress): "İndiriliyor, \(progress.map { "yüzde \(Int($0 * 100))" } ?? "")"
        case .finished: "İndirme bitti"
        case .failed: "İndirme başarısız"
        }
    }
}
