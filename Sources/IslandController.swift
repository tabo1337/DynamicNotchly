import AppKit
import Combine
import SwiftUI

/// Pencereyi, imleci ve adanın ne zaman görüneceğini yönetir.
@MainActor
final class IslandController {
    private let music = NowPlaying()
    private let model = IslandModel()
    private let prefs = Preferences.shared
    let shelf = ShelfStore()
    private let downloads = DownloadManager.shared
    private let airPodsMonitor = AirPodsMonitor()
    private let dragMonitor = FileDragMonitor()
    private let panel = IslandPanel()
    private var subscriptions: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var exitTimer: Timer?
    private var expandTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    /// Bildirim başladığı andan bittiği ana kadar doludur.
    private var airPodsTask: Task<Void, Never>?
    /// Pencere açıldı ama büyüme henüz başlamadı; başlayınca bu duruma geçilecek.
    private var presenting: IslandPhase?
    /// Ada büyükken bağlanan AirPods; kullanıcının elinin altındaki düğmeler kaymasın diye bekletilir.
    private var pendingAirPods: AirPods?
    private var isFullScreen = false
    private var airDropBatch: (waiting: Set<UUID>, urls: [URL]) = ([], [])
    private var swipe = SwipeTracker()

    func start() {
        let view = IslandHostingView(rootView: IslandView(model: model, music: music, shelf: shelf, prefs: prefs))
        view.sizingOptions = []
        let container = DropContainerView()
        container.addSubview(view)
        view.autoresizingMask = [.width, .height]
        container.onTarget = { [weak self] in self?.dropTargetChanged($0) ?? false }
        container.onDrop = { [weak self] in self?.drop($0, at: $1) ?? false }
        panel.contentView = container

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.placeOnNotch(); self?.refresh() }
            .store(in: &subscriptions)

        music.$state
            .map { $0?.isPlaying }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)

        music.$source
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)

        music.$state
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] has in withAnimation(Motion.expand) { self?.model.hasMusic = has } }
            .store(in: &subscriptions)

        prefs.objectWillChange
            .receive(on: RunLoop.main) // değişiklik yazıldıktan sonra
            .sink { [weak self] _ in self?.music.sourcesChanged(); self?.refresh() }
            .store(in: &subscriptions)

        shelf.$items.combineLatest(shelf.$pending)
            .map { $0.isEmpty && $1.isEmpty }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)

        downloads.$isAnnouncing
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)

        downloads.$items
            .map { !$0.isEmpty }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] has in withAnimation(Motion.expand) { self?.model.hasDownloads = has } }
            .store(in: &subscriptions)

        downloads.onShowInput = { [weak self] in self?.showDownloadInput() }
        downloads.onEditingEnded = { [weak self] in self?.editingEnded() }

        // Başka bir uygulamaya tıklanınca kutu klavyeyi bırakır; imleç dışarıdaysa ada kapanır.
        NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: panel)
            .sink { [weak self] _ in self?.editingEnded() }
            .store(in: &subscriptions)

        downloads.onFinished = { [weak self] file in
            guard let self, self.prefs.downloadsToShelf, self.prefs.shelfEnabled else { return }
            self.shelf.add([file])
        }

        // Raftan dışarı sürüklenen dosya, çentiğe yeni bir dosya geliyormuş gibi algılanmasın.
        NotificationCenter.default.publisher(for: FileDragView.didEndDragging)
            .sink { [weak self] _ in self?.dragMonitor.sync() }
            .store(in: &subscriptions)

        NSApp.publisher(for: \.currentSystemPresentationOptions)
            .map { $0.contains(.fullScreen) }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.isFullScreen = $0; self?.refresh() }
            .store(in: &subscriptions)

        model.onTap = { [weak self] in self?.expand() }
        model.onSwitch = { [weak self] in self?.open($0) }
        dragMonitor.isNearNotch = { [weak self] in self?.isDragNearNotch ?? false }
        dragMonitor.onMove = { [weak self] in self?.fileDragMoved() }
        airPodsMonitor.onConnect = { [weak self] in self?.airPodsConnected($0) }
        airPodsMonitor.onBattery = { [weak self] in self?.updateAirPods($0) }

        placeOnNotch()
        music.start()
        airPodsMonitor.start()
    }

    // MARK: Görünürlük

    private var notchScreen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } }

    private func placeOnNotch() {
        guard let screen = notchScreen else { return }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        }
        // Yayın taşması ve gölge için adadan büyük, saydam bir pencere.
        let size = CGSize(width: 620, height: 290)
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
    }

    private var isAllowed: Bool { notchScreen != nil && !(prefs.hideInFullScreen && isFullScreen) }
    private var canShowMusic: Bool { isAllowed && prefs.musicEnabled && music.state != nil }
    /// Çalan şey çentiğin iki yanında sürekli gösterilsin mi; değilse yalnızca adaya girince görünür.
    private var canShowBeside: Bool { canShowMusic && prefs.showsBeside(music.source) }

    /// Gösterilecek müzik yokken adanın hâli.
    private var idlePhase: IslandPhase {
        if isAllowed, downloads.isAnnouncing { return .downloadCompact }
        if isAllowed && prefs.shelfEnabled && prefs.shelfIcon && !(shelf.items.isEmpty && shelf.pending.isEmpty) {
            return .shelfCompact
        }
        // TikTok, Instagram gibi yanlarda gösterilmeyen bir ses varken ada çentiğe çekilir.
        if canShowMusic, !canShowBeside { return .resting }
        // Kullanıcı isterse ada boşken de çentikte kalır; aksi hâlde tamamen gizlenir.
        return isAllowed && prefs.alwaysVisible ? .compact : .hidden
    }

    private func refresh() {
        dragMonitor.isEnabled = prefs.shelfEnabled && isAllowed
        guard isAllowed else { return hide() }
        // AirPods bildirimi süresi dolunca kendisi karar verir (bkz. `finishAirPods`).
        guard airPodsTask == nil else { return }
        let phase = presenting ?? model.phase
        if phase == .shelf, prefs.shelfEnabled { return }
        if phase == .downloads { return }
        // Yanlarda gösterilen bir müzik yokken açılan geniş görünüm, imleç ayrılana kadar açık kalsın.
        if phase == .expanded, !canShowBeside { return }

        if canShowBeside {
            if music.isPlaying {
                hideTask?.cancel()
                hideTask = nil
                if phase != .compact, phase != .expanded { go(to: .compact) }
                return
            }
            if phase == .expanded { return }
            if phase == .compact {
                if prefs.keepWhenPaused { hideTask?.cancel() } else { hideAfterDelay() }
                return
            }
        }
        if phase != idlePhase { go(to: idlePhase) }
    }

    /// Bütün durum geçişleri buradan yapılır.
    private func go(to phase: IslandPhase) {
        panel.allowsKey = phase == .downloads
        if phase != .downloads { releaseKey() }
        guard phase != .hidden else { return hide() }
        guard model.phase != .hidden else { return present(phase) }
        let grows = phase == .expanded || phase == .shelf || phase == .downloads || phase == .airPods
        withAnimation(grows ? Motion.expand : Motion.collapse) {
            if phase == .airPods || !grows { model.isHovering = false }
            model.phase = phase
        }
    }

    // MARK: Bağlantı kutusu

    /// Kısayol, menü ya da tarayıcı düğmesi: ada indirme listesiyle açılır, kutu klavyeyi alır.
    private func showDownloadInput() {
        guard isAllowed else { return NSSound.beep() }
        open(.downloads)
        panel.allowsKey = true
        panel.makeKey()
    }

    private var isEditingLink: Bool { panel.isKeyWindow && downloads.isEditing }

    private func editingEnded() {
        guard !isEditingLink else { return }
        releaseKey()
        if model.phase == .downloads || presenting == .downloads, exitTimer != nil, !isMouseInside,
           NSEvent.pressedMouseButtons == 0 {
            mouseExited()
        }
    }

    /// Klavye, imlecin bıraktığı uygulamaya geri döner.
    private func releaseKey() {
        guard panel.isKeyWindow else { return }
        // Uygulama öne gelmediği için klavyeyi geri vermenin tek yolu pencereyi yeniden sıraya sokmak.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    private func present(_ phase: IslandPhase) {
        let isStarted = presenting != nil
        presenting = phase
        guard !isStarted else { return }
        panel.orderFrontRegardless()
        trackMouse()
        // Önce çentikle aynı boyda bir kare çizilsin, sonra oradan büyüsün.
        DispatchQueue.main.async { [self] in
            guard let phase = presenting else { return } // bu arada `hide()` çağrılmış
            presenting = nil
            withAnimation(Motion.appear) { model.phase = phase }
        }
    }

    /// Bekleme, parça geçişlerindeki kısa duraklamalarda adanın kapanıp açılmasını da önler.
    private func hideAfterDelay() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(prefs.pauseDelay))
            guard !Task.isCancelled, !music.isPlaying, !prefs.keepWhenPaused, model.phase == .compact else { return }
            go(to: idlePhase)
        }
    }

    private func hide() {
        hideTask?.cancel()
        expandTask?.cancel()
        airPodsTask?.cancel()
        airPodsTask = nil
        pendingAirPods = nil
        exitTimer?.invalidate()
        exitTimer = nil
        panel.ignoresMouseEvents = true
        panel.allowsKey = false
        if presenting != nil {
            presenting = nil
            return removePanel()
        }
        guard model.phase != .hidden else { return }
        withAnimation(Motion.disappear, completionCriteria: .removed) {
            model.isHovering = false
            model.phase = .hidden
        } completion: { [self] in
            if model.phase == .hidden, presenting == nil { removePanel() }
        }
    }

    private func removePanel() {
        panel.orderOut(nil)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    // MARK: AirPods

    /// Ayarlardaki "Çentikte Dene" düğmesi de bunu çağırır.
    func airPodsConnected(_ device: AirPods) {
        guard prefs.airPodsEnabled, isAllowed else { return }
        guard !model.isOpen, presenting != .shelf, presenting != .downloads else {
            pendingAirPods = device
            return
        }
        // İmleç takibini bırak: bildirim sırasında ada imleçle büyümez.
        stopHover()
        hideTask?.cancel()
        model.airPods = device
        go(to: .airPods)
        airPodsTask?.cancel()
        airPodsTask = Task {
            try? await Task.sleep(for: .seconds(prefs.airPodsDuration))
            guard !Task.isCancelled else { return }
            finishAirPods()
        }
    }

    private func updateAirPods(_ device: AirPods) {
        if pendingAirPods?.address == device.address { pendingAirPods = device }
        guard model.airPods?.address == device.address else { return }
        withAnimation(.smooth(duration: 0.5)) { model.airPods = device }
    }

    private func finishAirPods() {
        airPodsTask = nil
        go(to: canShowBeside && (music.isPlaying || prefs.keepWhenPaused) ? .compact : idlePhase)
    }

    // MARK: Dosya sürükleme

    /// Kapalıyken çentiğin çevresi, açıkken adanın tamamı.
    private var isDragNearNotch: Bool {
        guard let screen = notchScreen else { return false }
        let isShelf = model.phase == .shelf || presenting == .shelf
        let size = isShelf ? CGSize(width: model.expandedWidth(prefs) + 40, height: model.notch.height + ShelfLayout.height + 20)
                           : CGSize(width: model.notch.width + 160, height: model.notch.height + 36)
        return CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height + 1).contains(NSEvent.mouseLocation)
    }

    private func fileDragMoved() {
        let isShelf = model.phase == .shelf || presenting == .shelf
        if isDragNearNotch, !isShelf {
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            open(.shelf)
        } else if !isDragNearNotch, isShelf {
            mouseExited()
        }
    }

    /// `false` dönerse dosya kabul edilmez.
    private func dropTargetChanged(_ target: DropTarget?) -> Bool {
        let zone = target.map { model.zone(atOffset: $0.offset, prefs) }
        // Raftaki dosya yine rafa bırakılamaz ama AirDrop'a bırakılabilir.
        let accepted = model.phase == .shelf && !(target?.isFromShelf == true && zone == .shelf)
        let new = accepted ? zone : nil
        if model.dropZone != new { model.dropZone = new }
        return new != nil
    }

    private func drop(_ pasteboard: NSPasteboard, at target: DropTarget) -> Bool {
        defer { model.dropZone = nil }
        guard dropTargetChanged(target) else { return false }
        let zone = model.zone(atOffset: target.offset, prefs)
        let (urls, pending) = DropImporter.receive(pasteboard) { [weak self] delivery, url in
            self?.arrived(delivery, url, at: zone)
        }
        guard !urls.isEmpty || !pending.isEmpty else { return false }
        shelf.expect(pending)
        switch zone {
        case .shelf:
            if !urls.isEmpty { shelf.add(urls) }
        case .airDrop:
            airDropBatch = (Set(pending), urls)
            sendAirDropBatch()
        }
        return true
    }

    private func arrived(_ delivery: UUID, _ url: URL?, at zone: DropZone) {
        // Beklenenden fazla ya da geç gelen dosya kaybolmasın, rafa düşsün.
        guard zone == .airDrop, airDropBatch.waiting.remove(delivery) != nil else { return shelf.arrived(delivery, url) }
        shelf.arrived(delivery, nil)
        if let url { airDropBatch.urls.append(url) }
        sendAirDropBatch()
    }

    /// Birlikte bırakılan fotoğraflar tek AirDrop penceresinde gitsin diye hepsi beklenir.
    private func sendAirDropBatch() {
        guard airDropBatch.waiting.isEmpty, !airDropBatch.urls.isEmpty else { return }
        let urls = airDropBatch.urls
        airDropBatch.urls = []
        // Dosyanın geldiği uygulama, sürükleme bitene kadar bekler; pencereyi sonra aç.
        DispatchQueue.main.async { AirDrop.shared.send(urls) }
    }

    // MARK: İmleç

    private var isMouseInside: Bool {
        guard let screen = notchScreen else { return false }
        let size = model.metrics(prefs).size
        let slack: CGFloat = model.isOpen ? 8 : model.phase == .resting ? 4 : 0
        // Üst kenarda imleç tam maxY değerine ulaşır; +1 onu da içeri alır.
        let rect = CGRect(x: screen.frame.midX - size.width / 2 - slack, y: screen.frame.maxY - size.height - slack,
                          width: size.width + slack * 2, height: size.height + slack + 1)
        return rect.contains(NSEvent.mouseLocation)
    }

    /// Yalnızca ada ekrandayken izlenir; müzik yokken uygulama tamamen uyur.
    private func trackMouse() {
        guard monitors.isEmpty else { return }
        let moved: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.mouseMoved() } }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: moved),
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { moved($0); return $0 },
            // Kaydırma olayı yalnızca imleç adanın üstündeyken (pencere olayları kabul ederken) bize gelir.
            NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                let isSkip = MainActor.assumeIsolated { self?.skipsTrack(event) ?? false }
                return isSkip ? nil : event
            },
        ].compactMap { $0 }
    }

    // MARK: Parça geçişi

    /// İki parmakla sola kaydırma sonraki, sağa kaydırma önceki parçaya geçer.
    /// `true` dönerse olay tüketilir.
    private func skipsTrack(_ event: NSEvent) -> Bool {
        guard prefs.swipeToSkip, model.isShowingMusic, music.state != nil, isMouseInside,
              let direction = swipe.track(event) else { return false }
        if direction == .left { music.next() } else { music.previous() }
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
        // İçerik parmağın gittiği yöne kısaca kayıp geri gelir.
        withAnimation(.smooth(duration: 0.12)) {
            model.swipeOffset = direction == .left ? -12 : 12
        } completion: { [weak self] in
            withAnimation(Motion.hover) { self?.model.swipeOffset = 0 }
        }
        return true
    }

    private func mouseMoved() {
        guard model.isShowingMusic || model.phase == .resting || model.phase == .shelfCompact || model.phase == .downloadCompact, exitTimer == nil, isMouseInside else { return }
        mouseEntered()
    }

    private func mouseEntered() {
        panel.ignoresMouseEvents = false
        withAnimation(Motion.hover) { model.isHovering = true }
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }

        // Menü çubuğuna giderken üstünden geçmek adayı açmasın.
        expandTask?.cancel()
        if prefs.expandTrigger == .hover {
            expandTask = Task {
                try? await Task.sleep(for: .seconds(prefs.hoverDelay))
                guard !Task.isCancelled else { return }
                expand()
            }
        }

        startExitTimer()
    }

    private func startExitTimer() {
        // Yalnızca imleç içerideyken çalışır. Varsayılan kipte olduğu için sağ tık menüsü
        // açıkken ateşlenmez ve ada menünün altından kapanmaz.
        exitTimer?.invalidate()
        exitTimer = Timer.scheduledTimer(withTimeInterval: 1 / 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isMouseInside, NSEvent.pressedMouseButtons == 0, !self.isEditingLink else { return }
                self.mouseExited()
            }
        }
    }

    /// Rafta dosya varsa önce raf açılır; müziğe soldaki düğmeyle geçilir.
    private func expand() {
        switch model.phase {
        case .compact, .resting:
            if prefs.shelfEnabled && !shelf.items.isEmpty {
                open(.shelf)
            } else if music.state != nil {
                open(.expanded)
            } else if model.hasDownloads || downloads.activeCount > 0 {
                open(.downloads)
            } else {
                open(.expanded)
            }
        case .shelfCompact: open(.shelf)
        case .downloadCompact: open(.downloads)
        default: break
        }
    }

    /// Büyük hâllerden birini açar ve imleç ayrılana kadar açık tutar.
    private func open(_ phase: IslandPhase) {
        expandTask?.cancel()
        hideTask?.cancel()
        airPodsTask?.cancel()
        airPodsTask = nil
        if phase == .expanded { music.syncPosition() }
        if phase == .shelf { shelf.revalidate() }
        if phase == .downloads { downloads.fillFromPasteboard() }
        panel.ignoresMouseEvents = false
        go(to: phase)
        startExitTimer()
    }

    private func stopHover() {
        exitTimer?.invalidate()
        exitTimer = nil
        expandTask?.cancel()
        panel.ignoresMouseEvents = true
    }

    private func mouseExited() {
        let wasOpen = model.isOpen || presenting == .shelf || presenting == .downloads
        // Büyük müzik görünümü, müzik duraklamış olsa da önce küçülür; gizlenmeye `refresh` karar verir.
        let keepsMusic = canShowBeside && (music.isPlaying || prefs.keepWhenPaused || model.phase == .expanded)
        let device = pendingAirPods
        stopHover()
        model.dropZone = nil
        if wasOpen {
            go(to: keepsMusic ? .compact : idlePhase)
        } else {
            withAnimation(Motion.collapse) { model.isHovering = false }
        }
        pendingAirPods = nil
        if let device { airPodsConnected(device) } else { refresh() }
    }
}

/// İzleme dörtgenindeki iki parmak kaydırmasını, her hareket için tek bir yöne çevirir.
struct SwipeTracker {
    /// Parmakların gittiği yön.
    enum Direction { case left, right }

    private var distance = CGSize.zero
    private var isDone = false
    private static let threshold: CGFloat = 36

    mutating func track(_ event: NSEvent) -> Direction? {
        // Fare tekerleğinde hareket aşaması yoktur; parmak kalktıktan sonraki kayma (momentum) da sayılmaz.
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return nil }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            distance = .zero
            isDone = false
        }
        guard event.phase.contains(.changed), !isDone else { return nil }
        // "Doğal kaydırma" açıkken değer parmağın yönündedir, kapalıyken tersidir.
        let x = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        distance.width += x
        distance.height += event.scrollingDeltaY
        // Dikey kaydırmayı ya da çapraz, kararsız hareketleri yok say.
        guard abs(distance.width) > Self.threshold, abs(distance.width) > abs(distance.height) * 1.5 else { return nil }
        isDone = true // bir harekette yalnızca bir parça geçilir
        return distance.width < 0 ? .left : .right
    }
}

struct DropTarget {
    /// Adanın ortasına göre yatay konum.
    var offset: CGFloat
    var isFromShelf: Bool
}

/// Adaya bırakılan dosyaları karşılar.
final class DropContainerView: NSView {
    var onTarget: (DropTarget?) -> Bool = { _ in false }
    var onDrop: (NSPasteboard, DropTarget) -> Bool = { _, _ in false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(DropImporter.acceptedTypes)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func target(_ info: any NSDraggingInfo) -> DropTarget {
        DropTarget(offset: convert(info.draggingLocation, from: nil).x - bounds.midX, isFromShelf: info.draggingSource is FileDragView)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard onTarget(target(sender)) else { return [] }
        // Kaynağın izin verdiği bir işlem seçilmeli; dosyanın aslına hiçbir durumda dokunulmaz.
        let allowed = sender.draggingSourceOperationMask
        return allowed.contains(.copy) ? .copy : allowed.contains(.generic) ? .generic : allowed.intersection(.link)
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { _ = onTarget(nil) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { _ = onTarget(nil) }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onDrop(sender.draggingPasteboard, target(sender))
    }
}

final class IslandPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        animationBehavior = .none
        level = .mainMenu + 3
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    /// Yalnızca indirme listesi açıkken: bağlantı kutusuna yazılabilsin.
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Uygulama öne gelmediği için Düzen menüsü çalışmaz; kısayollar doğrudan kutuya gider.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isKeyWindow, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased() else { return super.performKeyEquivalent(with: event) }
        let action: Selector? = switch key {
        case "v": #selector(NSText.paste(_:))
        case "c": #selector(NSText.copy(_:))
        case "x": #selector(NSText.cut(_:))
        case "a": #selector(NSText.selectAll(_:))
        case "z": Selector(("undo:"))
        default: nil
        }
        if let action, let responder = firstResponder, responder.tryToPerform(action, with: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
    /// AppKit pencereleri menü çubuğunun altına iter; bizimki tam orada olmalı.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class IslandHostingView<Content: View>: NSHostingView<Content> {
    // Uygulama hiçbir zaman öne gelmediği için ilk tıklama doğrudan düğmeye gitmeli.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private extension NSWindow.Level {
    static func + (level: NSWindow.Level, offset: Int) -> NSWindow.Level { .init(rawValue: level.rawValue + offset) }
}
