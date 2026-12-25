import AppKit
import CryptoKit
import ImageIO
import QuiverCore

/// 기록을 ~/Library/Application Support/Quiver/Clipboard 에 저장한다.
/// 텍스트는 history.json 에, 이미지는 내용 해시 이름의 PNG 파일로 둔다
final class ClipboardStore {
    private let folder: URL
    private let images: URL
    private var historyURL: URL { folder.appendingPathComponent("history.json") }
    private let thumbnails = NSCache<NSString, NSImage>()

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appendingPathComponent("Quiver/Clipboard", isDirectory: true)
        images = folder.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    }

    func load(limit: Int) -> ClipHistory {
        let saved = (try? Data(contentsOf: historyURL))
            .flatMap { try? JSONDecoder().decode(ClipHistory.self, from: $0) }
        let kept = (saved?.items ?? []).filter { item in
            item.imageFile.map { FileManager.default.fileExists(atPath: imageURL($0).path) } ?? true
        }
        let history = ClipHistory(items: kept, limit: limit)
        removeOrphans(keeping: history)
        return history
    }

    func save(_ history: ClipHistory) {
        do {
            try JSONEncoder().encode(history).write(to: historyURL, options: .atomic)
        } catch {
            NSLog("Quiver: 클립보드 기록 저장 실패: \(error)")
        }
    }

    /// PNG 로 바꿔 저장하고 파일 이름과 크기를 돌려준다
    func saveImage(_ data: Data) -> ClipItem.Content? {
        guard let rep = NSBitmapImageRep(data: data),
              let png = data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? data : rep.representation(using: .png, properties: [:])
        else { return nil }
        let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        let file = hash + ".png"
        let url = imageURL(file)
        if !FileManager.default.fileExists(atPath: url.path) {
            do {
                try png.write(to: url, options: .atomic)
            } catch {
                NSLog("Quiver: 이미지 저장 실패: \(error)")
                return nil
            }
        }
        return .image(file: file, width: rep.pixelsWide, height: rep.pixelsHigh)
    }

    func imageData(_ file: String) -> Data? {
        try? Data(contentsOf: imageURL(file))
    }

    func deleteImages(of items: [ClipItem]) {
        for file in items.compactMap(\.imageFile) {
            thumbnails.removeObject(forKey: file as NSString)
            try? FileManager.default.removeItem(at: imageURL(file))
        }
    }

    /// 목록용 작은 이미지. 원본을 통째로 풀지 않도록 ImageIO 로 줄인다
    func thumbnail(_ file: String) -> NSImage? {
        if let cached = thumbnails.object(forKey: file as NSString) { return cached }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let source = CGImageSourceCreateWithURL(imageURL(file) as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        thumbnails.setObject(image, forKey: file as NSString)
        return image
    }

    private func imageURL(_ file: String) -> URL {
        images.appendingPathComponent(file)
    }

    private func removeOrphans(keeping history: ClipHistory) {
        let used = Set(history.items.compactMap(\.imageFile))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: images.path)) ?? []
        for file in files where !used.contains(file) {
            try? FileManager.default.removeItem(at: imageURL(file))
        }
    }
}
