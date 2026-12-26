import AppKit
import ApplicationServices
import QuiverCore

/// 클립보드를 지켜보다가 새 내용을 기록하고, 고른 항목을 다시 클립보드에 넣어 붙여넣는다
@MainActor
final class ClipboardController: ObservableObject {
    @Published private(set) var history: ClipHistory

    private static let limit = 100
    /// 이보다 큰 이미지는 기록하지 않는다
    private static let maxImageBytes = 20 * 1024 * 1024
    /// 이보다 큰 텍스트는 기록하지 않는다. 기록 전체를 메모리에 두고 복사할 때마다 저장하기 때문이다
    private static let maxTextBytes = 1024 * 1024
    private let store = ClipboardStore()
    private let pasteboard = NSPasteboard.general
    private var changeCount = -1
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        history = store.load(limit: Self.limit)
    }

    func start() {
        // 화면이 꺼지거나 잠긴 동안에는 아무도 복사하지 않으니 확인을 멈춘다
        let center = NSWorkspace.shared.notificationCenter
        for (name, on) in [(NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.sessionDidResignActiveNotification, false),
                           (NSWorkspace.screensDidWakeNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, true)] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.watch(on) }
            })
        }
        watch(true)
    }

    func shutdown() {
        watch(false)
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
    }

    /// macOS 는 클립보드 변경 알림이 없어서 changeCount 를 주기적으로 확인한다.
    /// 여유(tolerance)를 줘서 시스템이 다른 깨어남과 묶어 처리하게 한다
    private func watch(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    /// 기록 창을 열 때 타이머를 기다리지 않고 바로 반영한다
    func poll() {
        guard pasteboard.changeCount != changeCount else { return }
        changeCount = pasteboard.changeCount
        let types = pasteboard.types?.map(\.rawValue) ?? []
        let text = pasteboard.string(forType: .string)
        let content: ClipItem.Content?
        switch ClipCapture.decide(types: types, text: text) {
        case .skip: content = nil
        case .text: content = text.flatMap { $0.utf8.count <= Self.maxTextBytes ? .text($0) : nil }
        case .image:
            let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
            content = data.flatMap { $0.count <= Self.maxImageBytes ? store.saveImage($0) : nil }
        }
        guard let content else { return }
        let evicted = history.add(ClipItem(content: content))
        store.deleteImages(of: evicted)
        store.save(history)
    }

    func thumbnail(for item: ClipItem) -> NSImage? {
        item.imageFile.flatMap(store.thumbnail)
    }

    /// 클립보드에 넣는다. 기록에서는 맨 앞으로 옮겨진다
    func copy(_ item: ClipItem) {
        pasteboard.clearContents()
        switch item.content {
        case .text(let text):
            pasteboard.setString(text, forType: .string)
        case .image(let file, _, _):
            guard let data = store.imageData(file) else { return }
            pasteboard.setData(data, forType: .png)
            if let tiff = NSImage(data: data)?.tiffRepresentation {
                pasteboard.setData(tiff, forType: .tiff)
            }
        }
        poll()
    }

    /// 클립보드에 넣고 앞에 있는 앱에 ⌘V 를 보낸다. 손쉬운 사용 권한이 없으면 복사만 한다
    func paste(_ item: ClipItem) {
        copy(item)
        guard AXIsProcessTrusted() else { return }
        // 팝업이 닫히고 원래 앱이 키 입력을 받을 때까지 잠깐 기다린다
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let vKey: CGKeyCode = 9
            for keyDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: keyDown)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    func remove(_ item: ClipItem) {
        guard let removed = history.remove(id: item.id) else { return }
        store.deleteImages(of: [removed])
        store.save(history)
    }

    func clear() {
        store.deleteImages(of: history.items)
        history.removeAll()
        store.save(history)
    }
}
