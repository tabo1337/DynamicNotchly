import AppKit
import Combine
import SwiftUI

/// Otomatik başlatma, kullanıcının LaunchAgents klasöründeki tek bir dosyadır.
/// SMAppService, Apple geliştirici imzası olmayan bu uygulamanın kaydını reddediyor.
enum LoginItem {
    private static let label = "local.dynamicnotchly"
    private static let file = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/LaunchAgents/\(label).plist")
    private static var executable: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    /// Uygulama taşındıysa eski yolu gösteren dosya "açık" sayılmaz.
    static var isEnabled: Bool {
        guard let data = try? Data(contentsOf: file),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }
        return (plist["ProgramArguments"] as? [String])?.first == executable
    }

    static func enable() throws {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable],
            "AssociatedBundleIdentifiers": [label],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
        ]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file, options: .atomic)
    }

    static func toggle() {
        do {
            if isEnabled { try FileManager.default.removeItem(at: file) } else { try enable() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Adaya sağ tıklayınca çıkan menü.
/// Seçili olanların yanında tik görünür; değerler ayarlar penceresiyle ortaktır.
struct IslandMenu: View {
    @ObservedObject var prefs = Preferences.shared

    var body: some View {
        Button("Bağlantıdan İndir…  \(GlobalHotKey.shortcut)") { DownloadManager.shared.showInput() }
        Divider()
        Button("Ayarlar…") { AppDelegate.shared.showSettings() }
        Divider()
        if prefs.shelfEnabled {
            Picker("Raftan Sürükleyince", selection: $prefs.shelfDragMode) {
                ForEach(ShelfDragMode.allCases) { Text($0.title).tag($0) }
            }
        }
        Toggle("Girişte Otomatik Başlat", isOn: $prefs.launchesAtLogin)
        Divider()
        Button("DynamicNotchly'dan Çık") { NSApp.terminate(nil) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()

    let controller = IslandController()
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var subscription: AnyCancellable?
    private let hotKey = GlobalHotKey()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        controller.start()
        updateStatusItem()
        updateHotKey()
        subscription = Preferences.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItem(); self?.updateHotKey() }
        // Siteler sık değiştiği için yt-dlp kendiliğinden güncel tutulur.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { DownloadTools.shared.updateIfNeeded() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        DownloadManager.shared.cancelAll()
    }

    @objc func showLinkWindow() { DownloadManager.shared.showInput() }

    /// `dynamicnotchly://download?url=…&kind=audio` hemen indirir; `dynamicnotchly://link?url=…` pencereyi açar.
    /// Tarayıcıdaki yer imi düğmesi (README'de) bunu kullanır.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "dynamicnotchly" {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let link = query.first { $0.name == "url" }?.value.flatMap(LinkParser.url)
            let kind = query.first { $0.name == "kind" }?.value.flatMap(DownloadKind.init)
            let format = query.first { $0.name == "format" }?.value.flatMap(AudioFormat.init)
            if url.host() == "download", let link {
                DownloadManager.shared.start(link, kind: format != nil ? .audio : kind, audioFormat: format)
            } else {
                DownloadManager.shared.showInput(link: link)
            }
        }
    }

    private func updateHotKey() {
        if Preferences.shared.downloadHotKey {
            hotKey.register { DownloadManager.shared.showInput() }
        } else {
            hotKey.unregister()
        }
    }

    /// Müzik çalmıyorken ada görünmez; uygulamayı yeniden açmak ayarları getirir.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "DynamicNotchly Ayarları"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.setContentSize(CGSize(width: 760, height: 640))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func updateStatusItem() {
        guard Preferences.shared.menuBarIcon != (statusItem != nil) else { return }
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "DynamicNotchly")
        let menu = NSMenu()
        menu.addItem(withTitle: "Bağlantıdan İndir…", action: #selector(showLinkWindow), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Ayarlar…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "DynamicNotchly'dan Çık", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    /// Görünmez ama ayarlar penceresinde ⌘W ve ⌘Q'nun çalışmasını sağlar.
    private func makeMainMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Pencereyi Kapat", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        menu.addItem(withTitle: "Çık", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        // Metin alanlarında ⌘V, ⌘C, ⌘A ve geri alma ancak bu menüyle çalışır.
        let edit = NSMenu(title: "Düzen")
        edit.addItem(withTitle: "Geri Al", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Yinele", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Kes", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopyala", action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Tümünü Seç", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let root = NSMenu()
        for submenu in [menu, edit] {
            let item = NSMenuItem()
            item.submenu = submenu
            root.addItem(item)
        }
        return root
    }
}

// `DynamicNotchly --enable-login-item`: otomatik başlatmayı arayüz olmadan açar.
if CommandLine.arguments.contains("--enable-login-item") {
    do { try LoginItem.enable() } catch { print("Hata: \(error)") }
    print("Otomatik başlatma:", LoginItem.isEnabled ? "açık" : "kapalı")
    exit(LoginItem.isEnabled ? 0 : 1)
}

MainActor.assumeIsolated { NSApplication.shared.delegate = AppDelegate.shared }
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
