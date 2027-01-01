import AppKit
import Carbon
import QuiverCore

/// 단축키(⌥Space)로 화면 가운데에 여는 앱 검색 창. "dic" 으로 네이버 사전 모드에 들어갈 수 있다.
/// 수식을 치면 첫 줄에 계산 결과를 보인다.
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
    private var mode = Mode.apps
    private var results: [Row] = []
    /// 사전 모드에서 지금 보이는 낱말들. 첫 줄은 친 글자 그대로 찾기
    private var words: [NaverDictionary.Suggestion] = []
    private var suggestions: [NaverDictionary.Suggestion] = []
    private var suggestionTask: URLSessionDataTask?
    private var selection = 0
    private var rowCount: Int { mode == .apps ? results.count : words.count }

    private enum Mode { case apps, dictionary }
    /// 앱 검색에서 보이는 한 줄
    private enum Row {
        case answer(Calculator.Answer)
        case app(AppEntry)
    }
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
        if mode == .dictionary { leaveDictionary() } else { setQuery("") }
    }

    // MARK: 검색

    private func update(apps: [AppEntry], icons rendered: [String: CGImage]) {
        index = SearchIndex(apps + [NaverDictionary.command])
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
        // "dic apple" 처럼 치면 바로 사전으로 들어간다
        if mode == .apps, let rest = NaverDictionary.inlineQuery(query) {
            enterDictionary(rest)
            return
        }
        self.query = query
        search()
    }

    private func search() {
        guard mode == .apps else {
            searchDictionary()
            return
        }
        var results: [Row] = []
        if let answer = Calculator.answer(query) { results.append(.answer(answer)) }
        results += index.rank(query, launches: launches, limit: SearchContentView.maxRows - results.count).map(Row.app)
        let countChanged = results.count != self.results.count
        self.results = results
        selection = 0
        if countChanged { resize() }
        content?.show(results.map { row in
            switch row {
            case .answer(let answer): (answer.display, "결과 복사", SearchIcons.equal)
            case .app(let app): (app.name, "", icon(for: app))
            }
        }, selection: selection)
    }

    private func icon(for app: AppEntry) -> NSImage {
        if app.path == NaverDictionary.command.path { return SearchIcons.dictionary }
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
        guard mode == .apps else {
            lookUp(at: row)
            return
        }
        guard results.indices.contains(row) else { return }
        switch results[row] {
        case .answer(let answer): copy(answer)
        case .app(let app): open(app)
        }
    }

    private func copy(_ answer: Calculator.Answer) {
        close()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answer.plain, forType: .string)
    }

    private func open(_ app: AppEntry) {
        launches[app.path, default: 0] += 1
        UserDefaults.standard.set(launches, forKey: Self.launchesKey)
        if app.path == NaverDictionary.command.path {
            enterDictionary("")
            return
        }
        close()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: configuration)
    }

    private func handle(code: Int, command: Bool, digit: Int?) -> Bool {
        let count = rowCount
        switch code {
        case kVK_Escape:
            // 사전에서는 한 번 누르면 앱 검색으로 돌아간다
            if mode == .dictionary { leaveDictionary() } else { close() }
        case kVK_Delete where mode == .dictionary && query.isEmpty:
            leaveDictionary()
        case kVK_DownArrow:
            if count > 0 { select((selection + 1) % count) }
        case kVK_UpArrow:
            if count > 0 { select((selection - 1 + count) % count) }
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

    // MARK: 네이버 사전

    private func enterDictionary(_ text: String) {
        guard let content else { return }
        mode = .dictionary
        content.setMode(dictionary: true)
        content.field.stringValue = text
        // 입력란 내용을 바꾸면 커서가 처음으로 가서 끝으로 옮긴다
        content.field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        query = text
        suggestions = []
        // 첫 요청이 연결을 맺느라 늦지 않게 미리 이어 둔다
        if text.isEmpty { URLSession.shared.dataTask(with: NaverDictionary.suggestionsURL("a")).resume() }
        search()
        // 앱 결과 수에 맞춰 둔 높이를 사전 결과 수에 맞춘다
        resize()
    }

    private func leaveDictionary() {
        suggestionTask?.cancel()
        suggestionTask = nil
        suggestions = []
        words = []
        mode = .apps
        content?.setMode(dictionary: false)
        content?.field.stringValue = ""
        query = ""
        search()
        resize()
    }

    /// 친 글자를 첫 줄에 바로 보여 주고 자동완성은 받는 대로 아래에 붙인다
    private func searchDictionary() {
        let text = query.trimmingCharacters(in: .whitespaces)
        showWords()
        suggestionTask?.cancel()
        guard !text.isEmpty else {
            suggestions = []
            showWords()
            return
        }
        var request = URLRequest(url: NaverDictionary.suggestionsURL(text), timeoutInterval: 5)
        request.cachePolicy = .returnCacheDataElseLoad
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data else { return }
            let suggestions = NaverDictionary.parse(data)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.mode == .dictionary,
                          self.query.trimmingCharacters(in: .whitespaces) == text else { return }
                    self.suggestions = suggestions
                    self.showWords()
                }
            }
        }
        suggestionTask = task
        task.resume()
    }

    private func showWords() {
        let text = query.trimmingCharacters(in: .whitespaces)
        var words: [NaverDictionary.Suggestion] = []
        if !text.isEmpty {
            // 받아 둔 자동완성 중 지금 친 글자로 시작하는 것만 남겨 다음 응답 전까지 깜빡이지 않게 한다
            let lower = text.lowercased()
            let matching = suggestions.filter { $0.word.lowercased().hasPrefix(lower) || $0.word.lowercased().contains(lower) }
            let exact = matching.first { $0.word.lowercased() == lower }
            words.append(.init(word: text, meaning: exact?.meaning ?? "사전에서 찾기"))
            words += matching.filter { $0.word.lowercased() != lower }
        }
        words = Array(words.prefix(SearchContentView.maxRows))
        let countChanged = words.count != self.words.count
        let changed = words != self.words
        self.words = words
        if changed { selection = 0 }
        if countChanged { resize() }
        content?.show(words.enumerated().map { ($1.word, $1.meaning, $0 == 0 ? SearchIcons.magnifier : SearchIcons.book) },
                      selection: selection)
    }

    private func lookUp(at row: Int) {
        guard words.indices.contains(row) else { return }
        let url = NaverDictionary.searchURL(words[row].word)
        close()
        NSWorkspace.shared.open(url)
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
        let height = SearchContentView.height(rows: rowCount)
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

        glass.image = SearchIcons.fieldGlass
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

    /// 사전 모드에서는 돋보기 대신 책 모양과 다른 안내 글자를 보인다
    func setMode(dictionary: Bool) {
        glass.image = dictionary ? SearchIcons.fieldBook : SearchIcons.fieldGlass
        field.placeholderString = dictionary ? "네이버 사전 검색" : "앱 검색"
    }

    func show(_ items: [(name: String, detail: String, icon: NSImage)], selection: Int) {
        divider.isHidden = items.isEmpty
        for (row, view) in rows.enumerated() {
            guard row < items.count else {
                view.isHidden = true
                continue
            }
            view.set(name: items[row].name, detail: items[row].detail, icon: items[row].icon)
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
    private var title = ""
    private var detail = ""

    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            background.isHidden = !isSelected
            iconView.contentTintColor = isSelected ? .white : .secondaryLabelColor
            shortcut.textColor = isSelected ? .white.withAlphaComponent(0.8) : .secondaryLabelColor
            render()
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
        iconView.contentTintColor = .secondaryLabelColor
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

    func set(name text: String, detail: String, icon: NSImage) {
        if iconView.image !== icon { iconView.image = icon }
        guard text != title || detail != self.detail else { return }
        title = text
        self.detail = detail
        render()
    }

    /// 이름 뒤에 설명(사전 뜻)을 흐린 글자로 붙인다
    private func render() {
        guard !detail.isEmpty else {
            name.stringValue = title
            name.textColor = isSelected ? .white : .labelColor
            return
        }
        let font = NSFont.systemFont(ofSize: 15)
        let text = NSMutableAttributedString(string: title, attributes: [
            .font: font, .foregroundColor: isSelected ? NSColor.white : .labelColor,
        ])
        text.append(NSAttributedString(string: "   " + detail, attributes: [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: isSelected ? NSColor.white.withAlphaComponent(0.8) : .secondaryLabelColor,
        ]))
        name.attributedStringValue = text
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    /// 창 배경을 끌어 옮기지 않고 클릭을 받는다
    override var mouseDownCanMoveWindow: Bool { false }
}

/// 런처에 쓰는 기호 그림. 한 번만 만든다
@MainActor
private enum SearchIcons {
    static let fieldGlass = symbol("magnifyingglass", size: 20)
    static let fieldBook = symbol("character.book.closed", size: 20)
    static let magnifier = symbol("magnifyingglass", size: 18)
    static let book = symbol("text.book.closed", size: 18)
    static let equal = symbol("equal", size: 18)

    /// 앱 목록에 섞이는 사전 명령. 앱 아이콘처럼 보이게 초록 바탕에 흰 책을 그린다
    static let dictionary: NSImage = {
        let size = NSSize(width: 32, height: 32)
        let glyph = NSImage(systemSymbolName: "character.book.closed.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 17, weight: .regular).applying(.init(paletteColors: [.white]))) ?? NSImage()
        return NSImage(size: size, flipped: false) { rect in
            NSColor(calibratedRed: 0.0, green: 0.74, blue: 0.33, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7).fill()
            let g = glyph.size
            glyph.draw(in: NSRect(x: (rect.width - g.width) / 2, y: (rect.height - g.height) / 2, width: g.width, height: g.height))
            return true
        }
    }()

    private static func symbol(_ name: String, size: CGFloat) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular)) ?? NSImage()
    }
}
