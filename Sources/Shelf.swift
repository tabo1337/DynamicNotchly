import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    var image: NSImage
    /// Dosya taşınsa ya da adı değişse bile onu bulur.
    var bookmark: Data?

    var name: String { url.lastPathComponent }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.url == b.url && a.image === b.image }
}

/// Çentiğe bırakılan dosyalar. Diskteki dosyaların yalnızca yerleri saklanır; raf asıllarını kopyalamaz,
/// silmez. Raftan dışarı sürüklenen dosya ayara göre taşınır (`ShelfDragMode`); yer imi onu yeni
/// yerinde bulur. Diskte aslı olmayanlar `ShelfStorage`'da tutulur.
@MainActor
final class ShelfStore: ObservableObject {
    static let storageKey = "shelfFiles"

    @Published private(set) var items: [ShelfItem] = []
    /// Kaynak uygulamanın hâlâ hazırladığı dosyalar (ör. iCloud'dan inen fotoğraf).
    @Published private(set) var pending: Set<UUID> = []
    private let isPersistent: Bool

    init(isPersistent: Bool = true) {
        self.isPersistent = isPersistent
        guard isPersistent, let saved = UserDefaults.standard.array(forKey: Self.storageKey) as? [Data] else {
            if isPersistent { ShelfStorage.purge(keeping: []) }
            return
        }
        append(saved.compactMap(Self.resolve))
        ShelfStorage.purge(keeping: urls)
    }

    var urls: [URL] { items.map(\.url) }

    func add(_ urls: [URL]) {
        let known = Set(items.map(\.url.standardizedFileURL.path))
        var seen = known
        append(urls.filter { seen.insert($0.standardizedFileURL.path).inserted })
        save()
        if isPersistent { ShelfStorage.purge(keeping: self.urls) }
    }

    func expect(_ deliveries: [UUID]) {
        guard !deliveries.isEmpty else { return }
        pending.formUnion(deliveries)
        // Kaynak uygulama hiç cevap vermezse gösterge sonsuza dek dönmesin; dosya geç gelirse yine eklenir.
        Task {
            try? await Task.sleep(for: .seconds(120))
            pending.subtract(deliveries)
        }
    }

    func arrived(_ delivery: UUID, _ url: URL?) {
        pending.remove(delivery)
        if let url { add([url]) }
    }

    func remove(_ ids: Set<ShelfItem.ID>) {
        if isPersistent { ShelfStorage.release(items.filter { ids.contains($0.id) }.map(\.url)) }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    func clear() { remove(Set(items.map(\.id))) }

    /// Raf açılırken çağrılır: taşınanları yeni yerinde bulur, silinenleri listeden düşürür.
    func revalidate() {
        let current = items.compactMap { item -> ShelfItem? in
            guard let data = item.bookmark else { return Self.exists(item.url) ? item : nil }
            guard let url = Self.resolve(data) else { return nil }
            var item = item
            item.url = url
            return item
        }
        guard current != items else { return }
        items = current
        save()
    }

    private func append(_ urls: [URL]) {
        for url in urls {
            let item = ShelfItem(url: url, image: NSWorkspace.shared.icon(forFile: url.path), bookmark: try? url.bookmarkData())
            items.append(item)
            loadThumbnail(for: item)
        }
    }

    private func loadThumbnail(for item: ShelfItem) {
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 48, height: 48), scale: 2,
                                                   representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] thumbnail, _ in
            guard let image = thumbnail?.nsImage else { return } // önizlemesi yoksa simgesi kalır
            Task { @MainActor in
                guard let self, let index = self.items.firstIndex(where: { $0.id == item.id }) else { return }
                self.items[index].image = image
            }
        }
    }

    private func save() {
        guard isPersistent else { return }
        UserDefaults.standard.set(items.compactMap(\.bookmark), forKey: Self.storageKey)
    }

    private static func resolve(_ bookmark: Data) -> URL? {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                 bookmarkDataIsStale: &isStale), exists(url) else { return nil }
        return url
    }

    private static func exists(_ url: URL) -> Bool {
        !url.pathComponents.contains(".Trash") && FileManager.default.fileExists(atPath: url.path)
    }

    /// Ayarlardaki önizleme için.
    static func sample() -> ShelfStore {
        let store = ShelfStore(isPersistent: false)
        store.items = [("Sunum.key", "key"), ("Fotoğraf.jpg", "jpg"), ("Rapor.pdf", "pdf")].map { name, type in
            ShelfItem(url: URL(filePath: "/\(name)"), image: NSWorkspace.shared.icon(for: UTType(filenameExtension: type) ?? .data))
        }
        return store
    }
}

// MARK: - AirDrop

@MainActor
final class AirDrop: NSObject, NSSharingServiceDelegate {
    static let shared = AirDrop()
    /// Pencere açıkken hizmet bellekte kalmalı.
    private var service: NSSharingService?

    func send(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            NSSound.beep()
            return
        }
        service.delegate = self
        self.service = service
        NSApp.activate()
        service.perform(withItems: urls)
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) { service = nil }
    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) { service = nil }
}

// MARK: - Sürükleme algılama

/// Başka bir uygulamada sürüklenen dosya ve resimleri izler; hiçbir izin gerektirmez.
@MainActor
final class FileDragMonitor {
    /// İmleç her oynadığında, yalnızca dosya sürükleniyorken çağrılır.
    var onMove: () -> Void = {}
    /// Pano yalnızca imleç çentiğe yakınken okunur.
    var isNearNotch: () -> Bool = { false }

    private var monitor: Any?
    private let pasteboard = NSPasteboard(name: .drag)
    private var baseline = 0
    private var isDraggingFiles = false

    var isEnabled: Bool {
        get { monitor != nil }
        set {
            guard newValue != isEnabled else { return }
            if newValue {
                sync()
                monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                    MainActor.assumeIsolated { self?.handle(event.type) }
                }
            } else {
                monitor.map(NSEvent.removeMonitor)
                monitor = nil
            }
        }
    }

    /// Sürükleme panosunda eski bir sürüklemenin dosyaları kalır; yalnızca sonradan değişen sayılır.
    func sync() {
        baseline = pasteboard.changeCount
        isDraggingFiles = false
    }

    func handle(_ type: NSEvent.EventType) {
        guard type == .leftMouseDragged else { return sync() }
        if !isDraggingFiles {
            guard isNearNotch(), pasteboard.changeCount != baseline,
                  DropImporter.canImport(pasteboard) else { return }
            isDraggingFiles = true
        }
        onMove()
    }
}
