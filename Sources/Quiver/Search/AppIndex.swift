import AppKit
import QuiverCore

/// 설치된 앱 목록. 런처를 열 때마다 백그라운드에서 다시 읽어 새로 깐 앱도 바로 찾는다.
/// 이름을 읽는 데 시간이 걸려서, 바뀌지 않은 앱은 지난번에 읽은 것을 쓴다
enum AppIndex {
    private static let queue = DispatchQueue(label: "quiver.app-index", qos: .userInitiated)
    /// 경로별로 앱을 마지막으로 읽었을 때의 수정 시각과 결과. queue 에서만 쓴다
    nonisolated(unsafe) private static var cache: [String: (modified: Date, entry: AppEntry)] = [:]

    /// 경로별로 미리 그려 둔 32pt 아이콘. queue 에서만 쓴다
    nonisolated(unsafe) private static var icons: [String: CGImage] = [:]

    /// 백그라운드에서 읽고, 목록이 바뀌었을 때만 메인 스레드에서 돌려준다
    static func load(_ completion: @escaping @Sendable ([AppEntry], [String: CGImage]) -> Void) {
        queue.async {
            let (apps, changed) = scan()
            guard changed else { return }
            icons = icons.filter { path, _ in apps.contains { $0.path == path } }
            for app in apps where icons[app.path] == nil {
                icons[app.path] = render(NSWorkspace.shared.icon(forFile: app.path))
            }
            let snapshot = icons
            DispatchQueue.main.async { completion(apps, snapshot) }
        }
    }

    /// 처음 그릴 때 icns 를 푸는 시간을 없애려고 화면 배율에 맞는 비트맵으로 미리 그린다
    private static func render(_ icon: NSImage) -> CGImage? {
        var rect = CGRect(x: 0, y: 0, width: 64, height: 64)
        return icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private static var folders: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                "/System/Library/CoreServices/Applications"].map { URL(fileURLWithPath: $0) }
            + [home.appendingPathComponent("Applications")]
    }

    /// Finder 처럼 폴더 밖에 있는 앱
    private static let extras = ["/System/Library/CoreServices/Finder.app"]

    /// 지난번과 달라진 앱이 없으면 changed 가 false
    private static func scan() -> (apps: [AppEntry], changed: Bool) {
        let files = FileManager.default
        var seen: Set<String> = []
        var entries: [AppEntry] = []
        var fresh: [String: (modified: Date, entry: AppEntry)] = [:]
        var misses = 0

        func add(_ url: URL) {
            let path = url.resolvingSymlinksInPath().path
            guard seen.insert(path).inserted else { return }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if let cached = cache[path], cached.modified == modified {
                entries.append(cached.entry)
                fresh[path] = cached
                return
            }
            misses += 1
            icons[url.path] = nil
            let file = url.deletingPathExtension().lastPathComponent
            var name = files.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            var keywords: [String] = []
            for keyword in [file] + localizedNames(of: url) where keyword != name && !keywords.contains(keyword) {
                keywords.append(keyword)
            }
            let entry = AppEntry(name: name, keywords: keywords, path: url.path)
            entries.append(entry)
            fresh[path] = (modified, entry)
        }

        for folder in folders {
            // /Applications/Safari.app 처럼 숨김 표시가 붙은 링크도 있어서 숨김 파일을 건너뛰지 않는다
            guard let urls = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
            for url in urls where !url.lastPathComponent.hasPrefix(".") {
                if url.pathExtension == "app" {
                    add(url)
                } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    // Utilities, Setapp, Adobe 처럼 한 단계 안쪽 폴더에 든 앱. 겹치는 앱은 경로로 거른다
                    let inner = (try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
                    inner.filter { $0.pathExtension == "app" }.forEach(add)
                }
            }
        }
        extras.map(URL.init(fileURLWithPath:)).filter { files.fileExists(atPath: $0.path) }.forEach(add)
        // 지워진 앱은 버린다
        let changed = misses > 0 || fresh.count != cache.count
        cache = fresh
        return (entries, changed)
    }

    /// 시스템 언어와 상관없이 선호 언어(한국어 등)로 된 앱 이름도 찾게 한다. "계산기" → Calculator
    private static func localizedNames(of url: URL) -> [String] {
        let languages = Set(Locale.preferredLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier })
        guard let bundle = Bundle(url: url) else { return [] }
        var names: [String] = []
        // 시스템 앱은 모든 언어를 InfoPlist.loctable 하나에 담는다
        if let table = bundle.url(forResource: "InfoPlist", withExtension: "loctable"),
           let all = NSDictionary(contentsOf: table) as? [String: Any] {
            for language in languages {
                if let strings = all[language] as? [String: String], let name = strings["CFBundleDisplayName"] ?? strings["CFBundleName"] {
                    names.append(name)
                }
            }
        } else {
            for language in languages {
                if let file = bundle.url(forResource: "InfoPlist", withExtension: "strings", subdirectory: nil, localization: language),
                   let strings = NSDictionary(contentsOf: file) as? [String: String],
                   let name = strings["CFBundleDisplayName"] ?? strings["CFBundleName"] {
                    names.append(name)
                }
            }
        }
        return names
    }
}
