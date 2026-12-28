import AppKit

/// Çalan şeyin nereden geldiği. Adanın çentiğin yanlarında açılıp açılmayacağına buna göre karar verilir.
enum MediaSource { case spotify, appleMusic, youTube, other }

/// macOS yalnızca "Chrome çalıyor" der, hangi site olduğunu söylemez. YouTube'u TikTok ya da
/// Instagram'dan ayırmak için tarayıcının açık sekmelerine bakılır. Yalnızca YouTube ve Spotify
/// sekmelerinin başlığı okunur; hiçbir şey saklanmaz ya da gönderilmez.
@MainActor
enum BrowserTabs {
    private static let safari: Set = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    private static let chromium: Set = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
        "company.thebrowser.Browser", "org.chromium.Chromium",
    ]

    private struct Tab { var host: String; var title: String }

    /// Başlık sekmeye medyadan biraz sonra yansıyabildiği için birkaç kez bakılır.
    static func source(of title: String, album: String, bundleID: String) async -> MediaSource {
        // Uygulama olarak yüklenmiş YouTube ya da YouTube Music.
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           app.deletingPathExtension().lastPathComponent.hasPrefix("YouTube") { return .youTube }
        guard safari.contains(bundleID) || chromium.contains(bundleID) else { return .other }

        for delay in [0, 1.0, 1.5] {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, let tabs = await openTabs(in: bundleID) else { return .other }
            if let source = match(title, album: album, in: tabs) { return source }
        }
        return .other
    }

    private static func match(_ title: String, album: String, in tabs: [Tab]) -> MediaSource? {
        func isHost(_ tab: Tab, _ domain: String) -> Bool { tab.host == domain || tab.host.hasSuffix("." + domain) }
        let wanted = normalized(title)
        if !wanted.isEmpty, let tab = tabs.first(where: { normalized($0.title).contains(wanted) }) {
            if isHost(tab, "youtube.com") { return .youTube }
            if isHost(tab, "spotify.com") { return .spotify }
        }
        // YouTube Music sekme başlığına her zaman parça adını yazmaz ama albüm bilgisi verir.
        if !album.isEmpty, tabs.contains(where: { $0.host == "music.youtube.com" }) { return .youTube }
        return nil
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// `nil`: tarayıcı kapalı, yanıt vermiyor ya da kullanıcı izin vermemiş.
    private static func openTabs(in bundleID: String) async -> [Tab]? {
        // `tell` kapalı tarayıcıyı açardı.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { return nil }
        let name = safari.contains(bundleID) ? "name" : "title"
        let script = """
        set out to ""
        set separator to character id 9 -- `tell` içinde `tab`, tarayıcı sekmesi demektir
        with timeout of 5 seconds
            tell application id "\(bundleID)"
                repeat with w in windows
                    try
                        set theURLs to URL of tabs of w
                        set theTitles to \(name) of tabs of w
                        repeat with i from 1 to count of theURLs
                            try
                                set u to (item i of theURLs) as text
                                if u contains "youtube.com" or u contains "spotify.com" then
                                    set out to out & u & separator & (item i of theTitles) & linefeed
                                end if
                            end try
                        end repeat
                    on error number n
                        if n is -1743 then error number n
                    end try
                end repeat
            end tell
        end timeout
        return out
        """
        // Ayrı süreç: yavaş bir tarayıcı ya da bekleyen izin penceresi Spotify betiklerini tıkamasın.
        guard let result = try? await ProcessRunner.run(URL(filePath: "/usr/bin/osascript"), ["-e", script],
                                                        environment: ProcessInfo.processInfo.environment),
              result.status == 0 else { return nil }
        return result.output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let host = URL(string: String(parts[0]))?.host()?.lowercased() else { return nil }
            return Tab(host: host, title: String(parts[1]))
        }
    }
}
