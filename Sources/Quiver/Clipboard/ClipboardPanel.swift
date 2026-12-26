import AppKit
import Carbon
import SwiftUI
import QuiverCore

/// 단축키(⌘⇧V)로 마우스 근처에 여는 기록 창.
/// 앱을 활성화하지 않는 패널이라 원래 앱이 앞에 남아 있어 바로 붙여넣을 수 있다
@MainActor
final class ClipboardPanel: NSObject, NSWindowDelegate {
    private let controller: ClipboardController
    private let state = ClipboardListState()
    private let hotKey = HotKey(keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey)
    private var panel: NSPanel?
    private var keyMonitor: Any?

    init(controller: ClipboardController) {
        self.controller = controller
        super.init()
        hotKey.onPress = { [weak self] in
            MainActor.assumeIsolated { self?.toggle() }
        }
    }

    private var isOpen: Bool { panel?.isVisible == true }

    func toggle() {
        isOpen ? close() : open()
    }

    private func open() {
        controller.poll()
        state.query = ""
        state.selection = controller.history.items.first?.id
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // 열 때마다 새로 만들어 검색창에 포커스가 가게 한다
        panel.contentView = NSHostingView(rootView: ClipboardListView(controller: controller, state: state) { [weak self] item in
            self?.pick(item)
        }
        .padding(10)
        .frame(width: 360, height: 420))
        panel.setFrameOrigin(origin(for: panel.frame.size))
        panel.makeKeyAndOrderFront(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // 로컬 모니터는 메인 스레드에서 불린다
            let key = Key(event)
            let handled = MainActor.assumeIsolated { self?.handle(key) == true }
            return handled ? nil : event
        }
    }

    private func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel?.orderOut(nil)
        // 닫혀 있는 동안 SwiftUI 화면과 썸네일을 들고 있지 않는다
        panel?.contentView = nil
        MemoryRelief.later()
    }

    private func pick(_ item: ClipItem) {
        close()
        controller.paste(item)
    }

    nonisolated func windowDidResignKey(_ notification: Notification) {
        MainActor.assumeIsolated { close() }
    }

    private func makePanel() -> NSPanel {
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 440),
                                 styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                                 backing: .buffered, defer: true)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        return panel
    }

    /// 마우스 오른쪽 아래에 두되 화면 밖으로 나가지 않게 한다
    private func origin(for size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return mouse }
        let x = min(max(mouse.x, frame.minX), frame.maxX - size.width)
        let y = min(max(mouse.y - size.height, frame.minY), frame.maxY - size.height)
        return NSPoint(x: x, y: y)
    }

    /// 처리한 키는 true 를 돌려 검색창으로 넘기지 않는다
    private struct Key: Sendable {
        let code: Int
        let command: Bool
        let digit: Int?

        init(_ event: NSEvent) {
            code = Int(event.keyCode)
            command = event.modifierFlags.contains(.command)
            digit = event.charactersIgnoringModifiers.flatMap(Int.init)
        }
    }

    private func handle(_ key: Key) -> Bool {
        let items = controller.history.search(state.query)
        let index = items.firstIndex { $0.id == state.selection }
        let command = key.command

        switch key.code {
        case kVK_Escape:
            close()
        case kVK_DownArrow:
            guard !items.isEmpty else { return true }
            state.selection = items[min((index ?? -1) + 1, items.count - 1)].id
        case kVK_UpArrow:
            guard !items.isEmpty else { return true }
            state.selection = items[max((index ?? 1) - 1, 0)].id
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let index { pick(items[index]) }
        case kVK_Delete where command:
            guard let index else { return true }
            controller.remove(items[index])
            let rest = controller.history.search(state.query)
            state.selection = rest.isEmpty ? nil : rest[min(index, rest.count - 1)].id
        default:
            // ⌘1 ~ ⌘9 로 바로 붙여넣기
            if command, let digit = key.digit, (1...9).contains(digit) {
                if digit <= items.count { pick(items[digit - 1]) }
                return true
            }
            return false
        }
        return true
    }
}

/// 제목 막대 없는 패널도 키 입력을 받게 한다
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
