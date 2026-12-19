import AppKit
import UniformTypeIdentifiers

/// Sürüklenen içeriği dosyaya çevirir. Üç kaynak türü vardır:
/// 1. Diskteki dosyalar (Finder): yalnızca yerleri alınır.
/// 2. Dosya sözleri (Fotoğraflar, Safari, Chrome, Mail): kaynak uygulama dosyayı bırakılınca yazar.
/// 3. Ham resim verisi (söz vermeyen uygulamalar): PNG ya da özgün biçimiyle kaydedilir.
enum DropImporter {
    private static let imageTypes: [(type: NSPasteboard.PasteboardType, ext: String)] = [
        (.init(UTType.gif.identifier), "gif"), (.init(UTType.jpeg.identifier), "jpg"),
        (.init(UTType.heic.identifier), "heic"), (.png, "png"), (.tiff, "tiff"),
    ]
    private static let promiseTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static let acceptedTypes = [.fileURL] + promiseTypes + imageTypes.map(\.type)

    static func canImport(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: acceptedTypes) != nil
    }

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// `performDragOperation` içinde çağrılmalıdır; sözler yalnızca o sırada istenebilir.
    ///
    /// Hazır dosyalar hemen döner. Kalanların her biri için `onArrival` bir ya da daha çok kez çağrılır;
    /// dosya gelmediyse `nil` ile. `pending`, kaç teslimat beklendiğidir.
    static func receive(_ pasteboard: NSPasteboard, onArrival: @escaping @MainActor (_ delivery: UUID, URL?) -> Void)
        -> (ready: [URL], pending: [UUID]) {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return (files.map(ShelfStorage.keepIfTemporary), []) }

        let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        if !promises.isEmpty {
            return ([], promises.compactMap { promise in
                guard let folder = ShelfStorage.newFolder() else { return nil }
                let delivery = UUID()
                promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { url, error in
                    if let error { NSLog("File promise failed: %@", error.localizedDescription) }
                    let arrived = error == nil && FileManager.default.fileExists(atPath: url.path) ? url : nil
                    Task { @MainActor in onArrival(delivery, arrived) }
                }
                return delivery
            })
        }
        return ((pasteboard.pasteboardItems ?? []).compactMap(saveImage), [])
    }

    private static func saveImage(_ item: NSPasteboardItem) -> URL? {
        for (type, ext) in imageTypes {
            guard var data = item.data(forType: type) else { continue }
            var ext = ext
            if type == .tiff {
                // Panodaki TIFF sıkıştırılmamıştır; PNG aynı kalitede çok daha küçüktür.
                guard let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { continue }
                (data, ext) = (png, "png")
            }
            guard let folder = ShelfStorage.newFolder() else { return nil }
            let url = folder.appending(path: name(for: item) + "." + ext)
            return (try? data.write(to: url)) == nil ? nil : url
        }
        return nil
    }

    /// Web'deki resmin adı biliniyorsa o, yoksa saat kullanılır.
    private static func name(for item: NSPasteboardItem) -> String {
        if let string = item.string(forType: .URL), let url = URL(string: string) {
            let name = url.deletingPathExtension().lastPathComponent
                .components(separatedBy: CharacterSet(charactersIn: "/:")).joined()
            if !name.isEmpty, !name.hasPrefix("."), name.utf8.count < 120 { return name }
        }
        return "Resim " + Date().formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
                                                    timeZone: .current, calendar: .current))
    }
}

/// Diskte aslı olmayan içeriğin (web resimleri, Fotoğraflar) tutulduğu, uygulamaya ait klasör.
enum ShelfStorage {
    private static let root = URL.applicationSupportDirectory
        .appending(path: Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "DynamicNotchly")
        .appending(path: "Shelf", directoryHint: .isDirectory)

    /// Aynı adlı dosyalar çakışmasın diye her teslimat kendi klasörüne yazılır.
    static func newFolder() -> URL? {
        let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        } catch {
            NSLog("Shelf folder failed: %@", error.localizedDescription)
            return nil
        }
    }

    /// Geçici klasördeki dosyaları kaynak uygulama her an silebilir (ör. ekran görüntüsü önizlemesi).
    static func keepIfTemporary(_ url: URL) -> URL {
        let path = url.resolvingSymlinksInPath().path
        let isTemporary = ["/var/folders/", "/private/var/folders/", "/tmp/", "/private/tmp/"].contains(where: path.hasPrefix)
            || path.contains("/Data/tmp/")
        guard isTemporary, let folder = newFolder() else { return url }
        let copy = folder.appending(path: url.lastPathComponent)
        return (try? FileManager.default.copyItem(at: url, to: copy)) == nil ? url : copy
    }

    private static func folder(of url: URL) -> URL? {
        let base = root.standardizedFileURL.pathComponents, path = url.standardizedFileURL.pathComponents
        guard path.count > base.count + 1, Array(path.prefix(base.count)) == base else { return nil }
        return root.appending(path: path[base.count], directoryHint: .isDirectory)
    }

    /// Raftan kalkan dosya hemen silinmez: bırakıldığı uygulama onu hâlâ okuyor olabilir.
    static func release(_ urls: [URL]) {
        for folder in urls.compactMap(folder) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        }
    }

    /// Rafta olmayan ve bir gündür dokunulmayan kopyaları siler. Yalnızca kendi klasörüne bakar.
    static func purge(keeping urls: [URL], olderThan age: TimeInterval = 24 * 60 * 60) {
        let used = Set(urls.compactMap { folder(of: $0)?.lastPathComponent })
        let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
        for folder in folders ?? [] where !used.contains(folder.lastPathComponent) {
            guard let date = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  Date().timeIntervalSince(date) > age else { continue }
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
