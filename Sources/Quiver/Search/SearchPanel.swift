import AppKit
import Carbon
import QuiverCore

/// 단축키(⌥Space)로 화면 가운데에 여는 앱 검색 창.
/// 앱을 활성화하지 않는 패널이라 닫으면 원래 앱이 그대로 앞에 남는다.
/// 바로 뜨도록 패널과 결과 줄은 미리 만들어 두고 닫아도 버리지 않는다. 글자를 칠 때는 줄 내용만 바꾼다.
/// SwiftUI 는 결과가 바뀔 때마다 줄을 새로 만들어 느려서 AppKit 으로 그린다
@MainActor
final class SearchPanel: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private var panel: NSPanel?
    private var content: SearchContentView?
    private var keyMonitor: Any?
    private var index = SearchIndex()
    private var rendered: [String: CGImage] = [:]
    private var icons: [String: NSImage] = [:]
    private var query = ""
    private var results: [AppEntry] = []
    private var selection = 0
    /// 앱 경로별 실행 횟수
    private var launches = UserDefaults.standard.dictionary(forKey: SearchPanel.launchesKey) as? [String: Int] ?? [:]

    private static let launchesKey = "searchLaunches"

    private var isOpen: Bool { panel?.isVisible == true }

    /// 패널을 만들고 앱 목록과 아이콘을 읽어 둔 뒤 화면 밖에서 한 번 그린다. 처음 열 때도 기다리지 않는다
    func warmUp() {
        let content = SearchContentView()
        content.field.delegate = self
        content.onClick = { [weak self] row in self?.launch(at: row) }
        let panel = makePanel(content)
        self.panel = panel
        self.content = content
        AppIndex.load { [weak self] apps, icons in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.update(apps: apps, icons: icons)
                guard !self.isOpen else { return }
                self.setQuery("a")
                panel.setFrameOrigin(NSPoint(x: -20000, y: -20000))
                panel.orderFrontRegardless()
                panel.display()
                panel.orderOut(nil)
                self.setQuery("")
            }
        }
    }

    func toggle() {
        isOpen ? close() : open()
    }

    private func open() {
        guard let panel, let content else { return }
        panel.setFrameOrigin(origin(for: panel.frame.size))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(content.field)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // 로컬 모니터는 메인 스레드에서 불린다
            let code = Int(event.keyCode)
            let command = event.modifierFlags.contains(.command)
            let digit = event.charactersIgnoringModifiers.flatMap(Int.init)
            let handled = MainActor.assumeIsolated { self?.handle(code: code, command: command, digit: digit) == true }
            return handled ? nil : event
        }
        // 지난번 목록으로 바로 찾고, 새로 깔거나 지운 앱이 있을 때만 목록을 바꾼다
        AppIndex.load { [weak self] apps, icons in
            MainActor.assumeIsolated { self?.update(apps: apps, icons: icons) }
        }
    }

    /// 다음에 열 때 바로 빈 입력란이 보이도록 닫으면서 비워 둔다
    private func close() {
        guard let panel, panel.isVisible else { return }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel.orderOut(nil)
        panel.makeFirstResponder(nil)
        content?.field.stringValue = ""
        setQuery("")
    }

    // MARK: 검색

    private func update(apps: [AppEntry], icons rendered: [String: CGImage]) {
        index = SearchIndex(apps)
        self.rendered = rendered
        icons = [:]
        search()
    }

    nonisolated func controlTextDidChange(_ notification: Notification) {
        // 입력 편집기의 문자열에는 한글 조합 중인 글자도 들어 있다
        MainActor.assumeIsolated {
            guard let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView else { return }
            setQuery(editor.string)
        }
    }

    private func setQuery(_ query: String) {
        guard query != self.query else { return }
        self.query = query
        search()
    }

    private func search() {
        let results = index.rank(query, launches: launches, limit: SearchContentView.maxRows)
        let countChanged = results.count != self.results.count
        self.results = results
        selection = 0
        if countChanged { resize() }
        content?.show(results.map { ($0.name, icon(for: $0)) }, selection: selection)
    }

    private func icon(for app: AppEntry) -> NSImage {
        if let icon = icons[app.path] { return icon }
        let icon = rendered[app.path].map { NSImage(cgImage: $0, size: NSSize(width: 32, height: 32)) }
            ?? NSWorkspace.shared.icon(forFile: app.path)
        icons[app.path] = icon
        return icon
    }

    private func select(_ row: Int) {
        selection = row
        content?.select(row)
    }

    private func launch(at row: Int) {
        guard results.indices.contains(row) else { return }
        let app = results[row]
        launches[app.path, default: 0] += 1
        UserDefaults.standard.set(launches, forKey: Self.launchesKey)
        close()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: configuration)
    }

    private func handle(code: Int, command: Bool, digit: Int?) -> Bool {
        switch code {
        case kVK_Escape:
            close()
        case kVK_DownArrow:
            if !results.isEmpty { select((selection + 1) % results.count) }
        case kVK_UpArrow:
            if !results.isEmpty { select((selection - 1 + results.count) % results.count) }
        case kVK_Return, kVK_ANSI_KeypadEnter:
            launch(at: selection)
        default:
            // ⌘1 ~ ⌘9 로 바로 열기
            if command, let digit, (1...9).contains(digit) {
                launch(at: digit - 1)
                return true
            }
            return false
        }
        return true
    }

    nonisolated func windowDidResignKey(_ notification: Notification) {
        MainActor.assumeIsolated { close() }
    }

    // MARK: 창

    private func makePanel(_ content: NSView) -> NSPanel {
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: SearchContentView.width, height: SearchContentView.height(rows: 0)),
                                 styleMask: [.nonactivatingPanel, .borderless],
                                 backing: .buffered, defer: false)
        // 제목 막대 자리가 생기지 않게 테두리 없는 창에 둥근 배경을 직접 그린다
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // 나타나고 사라질 때 애니메이션 없이 바로
        panel.animationBehavior = .none
        panel.delegate = self
        panel.contentView = content
        return panel
    }

    /// 위쪽 가장자리를 그대로 두고 결과 수만큼 아래로 늘린다
    private func resize() {
        guard let panel else { return }
        let height = SearchContentView.height(rows: results.count)
        guard panel.frame.height != height else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size.height = height
        panel.setFrame(frame, display: false)
        // 크기가 바뀌면 그림자 모양도 다시 계산한다
        panel.invalidateShadow()
    }

    /// 마우스가 있는 화면의 가운데, 위에서 1/4 쯤에 둔다
    private func origin(for size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return mouse }
        return NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - frame.height / 4 - size.height)
    }
}

/// 검색창 내용. 위에서부터 놓으려고 좌표계를 뒤집고, 자리는 직접 계산한다
private final class SearchContentView: NSVisualEffectView {
    static let width: CGFloat = 620
    static let maxRows = 9
    private static let fieldHeight: CGFloat = 56
    private static let rowHeight: CGFloat = 44
    private static let inset: CGFloat = 6

    static func height(rows: Int) -> CGFloat {
        fieldHeight + (rows == 0 ? 0 : CGFloat(rows) * rowHeight + inset * 2)
    }

    let field = NSTextField()
    var onClick: ((Int) -> Void)?
    private let glass = NSImageView()
    private let divider = NSBox()
    private var rows: [SearchRowView] = []

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height(rows: 0)))
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        autoresizingMask = [.width, .height]

        glass.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 20, weight: .regular))
        glass.contentTintColor = .secondaryLabelColor
        glass.frame = NSRect(x: 16, y: (Self.fieldHeight - 24) / 2, width: 24, height: 24)
        addSubview(glass)

        field.placeholderString = "앱 검색"
        field.font = .systemFont(ofSize: 22)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.usesSingleLineMode = true
        field.cell?.lineBreakMode = .byTruncatingTail
        let fieldHeight = field.fittingSize.height
        field.frame = NSRect(x: 50, y: (Self.fieldHeight - fieldHeight) / 2, width: Self.width - 66, height: fieldHeight)
        addSubview(field)

        divider.boxType = .separator
        divider.frame = NSRect(x: 0, y: Self.fieldHeight - 1, width: Self.width, height: 1)
        divider.isHidden = true
        addSubview(divider)

        for row in 0..<Self.maxRows {
            let view = SearchRowView(index: row)
            view.frame = NSRect(x: Self.inset, y: Self.fieldHeight + Self.inset + CGFloat(row) * Self.rowHeight,
                                width: Self.width - Self.inset * 2, height: Self.rowHeight)
            view.isHidden = true
            view.onClick = { [weak self] in self?.onClick?(row) }
            rows.append(view)
            addSubview(view)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ items: [(name: String, icon: NSImage)], selection: Int) {
        divider.isHidden = items.isEmpty
        for (row, view) in rows.enumerated() {
            guard row < items.count else {
                view.isHidden = true
                continue
            }
            view.set(name: items[row].name, icon: items[row].icon)
            view.isSelected = row == selection
            view.isHidden = false
        }
    }

    func select(_ selection: Int) {
        for (row, view) in rows.enumerated() { view.isSelected = row == selection }
    }
}

/// 결과 한 줄: 아이콘, 이름, ⌘숫자. 고른 줄은 강조색 배경
private final class SearchRowView: NSView {
    var onClick: (() -> Void)?
    private let background = NSBox()
    private let iconView = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let shortcut: NSTextField

    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            background.isHidden = !isSelected
            name.textColor = isSelected ? .white : .labelColor
            shortcut.textColor = isSelected ? .white.withAlphaComponent(0.8) : .secondaryLabelColor
        }
    }

    override var isFlipped: Bool { true }

    init(index: Int) {
        shortcut = NSTextField(labelWithString: "⌘\(index + 1)")
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 44))
        autoresizingMask = [.width]

        background.boxType = .custom
        background.fillColor = .controlAccentColor
        background.borderWidth = 0
        background.cornerRadius = 6
        background.frame = bounds
        background.autoresizingMask = [.width, .height]
        background.isHidden = true
        addSubview(background)

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = NSRect(x: 10, y: 6, width: 32, height: 32)
        addSubview(iconView)

        name.font = .systemFont(ofSize: 15)
        name.lineBreakMode = .byTruncatingTail
        let nameHeight = name.fittingSize.height
        name.frame = NSRect(x: 52, y: (44 - nameHeight) / 2, width: bounds.width - 52 - 50, height: nameHeight)
        name.autoresizingMask = [.width]
        addSubview(name)

        shortcut.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        shortcut.textColor = .secondaryLabelColor
        shortcut.alignment = .right
        let shortcutHeight = shortcut.fittingSize.height
        shortcut.frame = NSRect(x: bounds.width - 50, y: (44 - shortcutHeight) / 2, width: 40, height: shortcutHeight)
        shortcut.autoresizingMask = [.minXMargin]
        addSubview(shortcut)
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(name text: String, icon: NSImage) {
        if name.stringValue != text { name.stringValue = text }
        if iconView.image !== icon { iconView.image = icon }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    /// 창 배경을 끌어 옮기지 않고 클릭을 받는다
    override var mouseDownCanMoveWindow: Bool { false }
}
