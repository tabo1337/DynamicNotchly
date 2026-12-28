import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case music, airPods, shelf, downloads, appearance, interaction, general
    var id: Self { self }

    var title: String {
        switch self {
        case .music: "Müzik"
        case .airPods: "AirPods"
        case .shelf: "Dosya Rafı"
        case .downloads: "İndirici"
        case .appearance: "Görünüm"
        case .interaction: "Etkileşim"
        case .general: "Genel"
        }
    }
    var symbol: String {
        switch self {
        case .music: "music.note"
        case .airPods: "airpodspro"
        case .shelf: "tray.full.fill"
        case .downloads: "arrow.down.circle.fill"
        case .appearance: "paintbrush.fill"
        case .interaction: "hand.tap.fill"
        case .general: "gearshape.fill"
        }
    }
    var color: Color {
        switch self {
        case .music: .pink
        case .airPods: .gray
        case .shelf: .blue
        case .downloads: .green
        case .appearance: .indigo
        case .interaction: .orange
        case .general: .gray
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @State private var page: SettingsPage
    @State private var confirmsReset = false

    init(page: SettingsPage = .music) { _page = State(initialValue: page) }

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: Binding(get: { page }, set: { page = $0 ?? page })) { item in
                Label {
                    Text(item.title)
                } icon: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(item.color.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .tag(item)
            }
            .navigationSplitViewColumnWidth(190)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            VStack(spacing: 0) {
                if page != .general {
                    IslandPreview(prefs: prefs, page: page)
                        .padding([.horizontal, .top], 20)
                }
                Form { content }
                    .formStyle(.grouped)
            }
            .navigationTitle(page.title)
        }
        .frame(width: 760, height: 640)
        // Otomatik başlatma dosyası uygulamanın dışında da değişebilir; pencere öne gelince yeniden okunur.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            prefs.objectWillChange.send()
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .music: music
        case .airPods: airPods
        case .shelf: shelf
        case .downloads: DownloadSettings(prefs: prefs)
        case .appearance: appearance
        case .interaction: interaction
        case .general: general
        }
    }

    // MARK: Sayfalar

    @ViewBuilder private var music: some View {
        Section {
            Toggle("Müzik çalarken göster", isOn: $prefs.musicEnabled)
            Group {
                Toggle("Spotify", isOn: $prefs.spotifyEnabled)
                Toggle("Apple Music", isOn: $prefs.appleMusicEnabled)
                Toggle("Tarayıcılar ve diğerleri (YouTube, QuickTime, Podcast…)", isOn: $prefs.systemMediaEnabled)
            }
            .disabled(!prefs.musicEnabled)
        }
        Section {
            Toggle("Spotify", isOn: $prefs.spotifyBeside).disabled(!prefs.spotifyEnabled)
            Toggle("YouTube", isOn: $prefs.youTubeBeside).disabled(!prefs.systemMediaEnabled)
            Toggle("Apple Music", isOn: $prefs.appleMusicBeside).disabled(!prefs.appleMusicEnabled)
            Toggle("Diğerleri (TikTok, Instagram, QuickTime…)", isOn: $prefs.otherBeside).disabled(!prefs.systemMediaEnabled)
        } header: {
            Text("Çalarken çentiğin yanlarında göster")
        } footer: {
            Text("Kapalı olanlar çalarken ada, her zaman görünsün seçili olsa da çentiğe çekilir; yalnızca üzerine gelince açılır. YouTube'u öteki sitelerden ayırmak için tarayıcının sekme başlıklarına bakılır; macOS bunun için bir kez izin sorar. Safari ve Chrome tabanlı tarayıcılarda çalışır, Firefox \"Diğerleri\" sayılır.")
        }
        .disabled(!prefs.musicEnabled)
        Section("Duraklatınca") {
            Toggle("Ada açık kalsın", isOn: $prefs.keepWhenPaused)
            ValueSlider(title: "Kapanmadan önce bekle", value: $prefs.pauseDelay, range: 0.5...30, step: 0.5, unit: .seconds)
                .disabled(prefs.keepWhenPaused)
        }
        Section("Oynatıcı") {
            Toggle("Ses düzeyi çubuğunu göster", isOn: $prefs.volumeControl)
            Picker("Küçük hâlde sağ taraf", selection: $prefs.accessory) {
                ForEach(CompactAccessory.allCases) { Text($0.title).tag($0) }
            }
            Picker("Vurgu rengi", selection: $prefs.accent) {
                ForEach(AccentSource.allCases) { Text($0.title).tag($0) }
            }
            if prefs.accent == .custom {
                ColorPicker("Renk", selection: Binding(
                    get: { Color(hex: prefs.customAccent) ?? .white },
                    set: { prefs.customAccent = $0.hex ?? prefs.customAccent }
                ), supportsOpacity: false)
            }
            Toggle("İlerleme çubuğu vurgu renginde olsun", isOn: $prefs.tintProgress)
            Toggle("Arka planda kapak renginde ışıma", isOn: $prefs.artworkGlow)
        }
    }

    @ViewBuilder private var airPods: some View {
        Section {
            Toggle("AirPods bağlanınca göster", isOn: $prefs.airPodsEnabled)
        }
        Section("Bildirim") {
            Picker("Boyut", selection: $prefs.airPodsStyle) {
                ForEach(AirPodsStyle.allCases) { Text($0.title).tag($0) }
            }
            Picker("Şarj göstergesi", selection: $prefs.batteryStyle) {
                ForEach(BatteryStyle.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Kenar çizgisi şarj renginde olsun", isOn: $prefs.batteryStroke)
            ValueSlider(title: "Ekranda kalma süresi", value: $prefs.airPodsDuration, range: 2...10, step: 0.5, unit: .seconds)
        }
        .disabled(!prefs.airPodsEnabled)
        Section {
            LabeledContent("Örnek bir bağlantı bildirimi göster") {
                Button("Çentikte Dene") { AppDelegate.shared.controller.airPodsConnected(.sample) }
            }
        }
        .disabled(!prefs.airPodsEnabled)
    }

    @ViewBuilder private var shelf: some View {
        Section {
            Toggle("Dosyaları çentiğe bırakabileyim", isOn: $prefs.shelfEnabled)
        }
        Section {
            Toggle("AirDrop kutusunu göster", isOn: $prefs.shelfAirDrop)
            Picker("Raftan bir klasöre sürükleyince", selection: $prefs.shelfDragMode) {
                ForEach(ShelfDragMode.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Dışarı sürüklediğim dosya raftan kalksın", isOn: $prefs.shelfRemoveAfterDrag)
            Toggle("Rafta dosya varken küçük simge göster", isOn: $prefs.shelfIcon)
        } footer: {
            Text("Simge kapalıyken rafa, büyük müzik görünümünden ya da çentiğe yeni bir dosya sürükleyerek ulaşırsın. Raf dosyaların yalnızca yerini tutar; asıllarına yalnızca \"taşınsın\" seçiliyken, sen bir klasöre sürüklediğinde dokunur. Tarayıcıdan ya da Fotoğraflar'dan gelen resimlerin bir kopyası saklanır; raftan kalktıktan bir gün sonra silinebilir.")
        }
        .disabled(!prefs.shelfEnabled)
    }

    @ViewBuilder private var appearance: some View {
        Section("Boyut") {
            ValueSlider(title: "Küçük hâlin genişliği", value: $prefs.extraWidth, range: 0...80, step: 2, unit: .extraPoints)
            ValueSlider(title: "Küçük hâlin yüksekliği", value: $prefs.extraHeight, range: 0...12, step: 1, unit: .extraPoints)
            ValueSlider(title: "Büyük hâlin genişliği", value: $prefs.expandedWidth, range: 360...500, step: 4, unit: .points)
        }
        Section("Kenar") {
            Toggle("Kenar çizgisi", isOn: $prefs.stroke)
            Group {
                ValueSlider(title: "Belirginlik", value: $prefs.strokeOpacity, range: 0.1...1, step: 0.05, unit: .percent)
                Toggle("Kapak renginde olsun", isOn: $prefs.strokeUsesArtwork)
            }
            .disabled(!prefs.stroke)
            Toggle("Büyükken gölge", isOn: $prefs.shadow)
        }
        Section("Animasyon") {
            Picker("Karakter", selection: $prefs.motionStyle) {
                ForEach(MotionStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            ValueSlider(title: "Hız", value: $prefs.motionSpeed, range: 0.5...1.6, step: 0.1, unit: .times)
        }
    }

    @ViewBuilder private var interaction: some View {
        Section("Büyütme") {
            Picker("Ada ne zaman büyüsün", selection: $prefs.expandTrigger) {
                ForEach(ExpandTrigger.allCases) { Text($0.title).tag($0) }
            }
            ValueSlider(title: "Üzerinde bekleme süresi", value: $prefs.hoverDelay, range: 0...1, step: 0.02, unit: .seconds)
                .disabled(prefs.expandTrigger == .click)
        }
        Section {
            Toggle("İki parmakla sağa sola kaydırınca parça değişsin", isOn: $prefs.swipeToSkip)
        } footer: {
            Text("İmleç müzik adasının üzerindeyken izleme dörtgeninde iki parmağını sola kaydır, sonraki parçaya geç; sağa kaydır, öncekine dön.")
        }
        Section {
            Toggle("Üzerine gelince dokunsal titreşim", isOn: $prefs.haptics)
        }
    }

    @ViewBuilder private var general: some View {
        Section {
            Toggle("Girişte otomatik başlat", isOn: $prefs.launchesAtLogin)
            Toggle("Menü çubuğunda simge göster", isOn: $prefs.menuBarIcon)
            Toggle("Ada her zaman görünsün", isOn: $prefs.alwaysVisible)
            Toggle("Tam ekran uygulamalarda gizle", isOn: $prefs.hideInFullScreen)
        }
        Section {
            LabeledContent("Bütün ayarları başlangıç hâline getir") {
                Button("Sıfırla…", role: .destructive) { confirmsReset = true }
            }
            .confirmationDialog("Bütün ayarlar sıfırlansın mı?", isPresented: $confirmsReset) {
                Button("Sıfırla", role: .destructive) { prefs.reset() }
                Button("Vazgeç", role: .cancel) {}
            }
            LabeledContent("DynamicNotchly'ı kapat") {
                Button("Çık") { NSApp.terminate(nil) }
            }
        }
    }
}

// MARK: - Parçalar

private struct ValueSlider: View {
    enum Unit { case seconds, points, extraPoints, percent, times }

    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var unit: Unit

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                // `step` verilseydi macOS kaydırıcının altına onlarca çentik çizerdi.
                Slider(value: Binding(get: { value }, set: { value = ($0 / step).rounded() * step }), in: range)
                    .labelsHidden()
                    .frame(width: 170)
                    .accessibilityLabel(title)
                Text(text)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .trailing)
            }
        }
    }

    private var text: String {
        switch unit {
        case .seconds: value.formatted(.number.precision(.fractionLength(step < 0.1 ? 2 : 1)).locale(Locale(identifier: "tr"))) + " sn"
        case .points: "\(Int(value)) pt"
        case .extraPoints: value == 0 ? "Normal" : "+\(Int(value)) pt"
        case .percent: "%\(Int((value * 100).rounded()))"
        case .times: value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "tr"))) + "×"
        }
    }
}

/// Gerçek adanın aynısı; ayarlar değiştikçe burada canlı görünür.
private struct IslandPreview: View {
    @ObservedObject var prefs: Preferences
    var page: SettingsPage

    @StateObject private var model: IslandModel = {
        let model = IslandModel()
        model.airPods = .sample
        model.hasDownloads = true
        model.hasMusic = true
        return model
    }()
    @StateObject private var music = NowPlaying.sample()
    @StateObject private var shelf = ShelfStore.sample()
    @StateObject private var emptyShelf = ShelfStore(isPersistent: false)
    @StateObject private var downloads = DownloadManager.sample()
    @State private var isLarge = false

    var body: some View {
        IslandView(model: model, music: music, shelf: page == .shelf ? shelf : emptyShelf, prefs: prefs, downloads: downloads)
            .allowsHitTesting(false)
            .frame(height: 232)
            .background {
                LinearGradient(colors: [Color(red: 0.36, green: 0.45, blue: 0.78), Color(red: 0.78, green: 0.56, blue: 0.68)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                if page != .airPods, page != .shelf, page != .downloads {
                    Button(isLarge ? "Küçült" : "Büyüt", systemImage: isLarge ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                        isLarge.toggle()
                    }
                    .labelStyle(.iconOnly)
                    .help(isLarge ? "Küçük hâli göster" : "Büyük hâli göster")
                    .padding(10)
                }
            }
            .onAppear { model.phase = target }
            .onChange(of: target) { old, new in
                withAnimation(new != .compact ? Motion.expand : Motion.collapse) { model.phase = new }
            }
            // Animasyon ayarı değişince yeni hareketi hemen göster.
            .onChange(of: prefs.motionStyle) { isLarge.toggle() }
            .accessibilityHidden(true)
    }

    private var target: IslandPhase {
        switch page {
        case .airPods: .airPods
        case .shelf: .shelf
        case .downloads: .downloads
        default: isLarge ? .expanded : .compact
        }
    }
}

// MARK: - İndirici

private struct DownloadSettings: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject private var tools = DownloadTools.shared

    var body: some View {
        Section {
            LabeledContent("Bir bağlantıyı indir") {
                Button("Bağlantıdan İndir…") { DownloadManager.shared.showInput() }
            }
            Toggle("Adaya girince indirme düğmesini göster", isOn: $prefs.downloadButton)
            Toggle("\(GlobalHotKey.shortcut) ile bağlantı kutusunu aç", isOn: $prefs.downloadHotKey)
        } footer: {
            Text("Bağlantıyı kopyala, \(GlobalHotKey.shortcut) tuşlarına bas; ada, kutuda panodaki bağlantıyla açılır, Return ile iner. İlerleme çentikte görünür. Adaya sağ tıklayarak ya da büyük hâldeki indirme düğmesiyle de açabilirsin.")
        }
        Section("Biçim") {
            Picker("Varsayılan tür", selection: $prefs.downloadKind) {
                ForEach(DownloadKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Video kalitesi", selection: $prefs.downloadQuality) {
                ForEach(DownloadQuality.allCases) { Text($0.title).tag($0) }
            }
            Picker("Ses biçimi", selection: $prefs.downloadAudioFormat) {
                ForEach(AudioFormat.allCases) { Text($0.title).tag($0) }
            }
        }
        Section {
            LabeledContent("Kayıt klasörü") {
                HStack {
                    Text(prefs.downloadDirectory.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Değiştir…", action: chooseFolder)
                }
            }
            Toggle("Biten indirmeler rafa eklensin", isOn: $prefs.downloadsToShelf)
                .disabled(!prefs.shelfEnabled)
        }
        Section {
            Picker("Tarayıcı çerezlerini kullan", selection: $prefs.downloadCookies) {
                ForEach(CookieBrowser.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Giriş gerektiren içerik")
        } footer: {
            Text("Instagram ve X'teki bazı gönderiler oturum ister. Seçtiğin tarayıcıda o sitelere giriş yapmış olman yeterli; çerezler yalnızca bu Mac'te yt-dlp'ye verilir. Safari için DynamicNotchly'a Tam Disk Erişimi, Chrome için anahtar zinciri izni gerekir.")
        }
        Section {
            ToolRow(name: "yt-dlp", detail: tools.ytDlp == nil ? nil : (tools.ytDlpVersion ?? "kurulu") + (tools.isManaged ? "" : " · Homebrew")) {
                if tools.ytDlp == nil {
                    Button("Kur") { tools.install() }
                } else {
                    Button("Güncelle") { tools.updateIfNeeded(force: true) }
                }
            }
            ToolRow(name: "ffmpeg", detail: tools.ffmpeg.map { _ in "kurulu" }) { EmptyView() }
            ToolRow(name: "deno", detail: tools.deno.map { _ in "kurulu" }) { EmptyView() }
            if tools.ffmpeg == nil || tools.deno == nil {
                LabeledContent("Eksikleri kur") {
                    if tools.brew != nil {
                        Button("Homebrew ile Kur") { tools.installExtrasWithHomebrew() }
                    } else {
                        Text("Önce Homebrew'u kur: brew.sh").foregroundStyle(.secondary)
                    }
                }
            }
            if let activity = tools.activity {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(activity).foregroundStyle(.secondary)
                }
            } else if let message = tools.lastMessage {
                Text(message).foregroundStyle(.secondary)
            }
        } header: {
            Text("Araçlar")
        } footer: {
            Text("yt-dlp indirmeyi yapar ve her gün kendini günceller. ffmpeg görüntüyle sesi birleştirir, sesi MP3 ya da WAV'a çevirir; olmadan kalite sınırlı kalır. deno, YouTube'un yeni korumalarını çözmek için gerekir.")
        }
        .onAppear { tools.refresh() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = prefs.downloadDirectory
        panel.prompt = "Seç"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        prefs.downloadFolder = url.path(percentEncoded: false)
    }
}

private struct ToolRow<Action: View>: View {
    var name: String
    var detail: String?
    @ViewBuilder var action: Action

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Text(detail ?? "kurulu değil").foregroundStyle(detail == nil ? .orange : .secondary)
                action
            }
        } label: {
            Label {
                Text(name)
            } icon: {
                Image(systemName: detail == nil ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(detail == nil ? .orange : .green)
            }
        }
    }
}
