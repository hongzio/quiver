import CoreGraphics
import Foundation

/// 단축키로 하는 창 관리 동작
public enum WindowAction: String, Codable, CaseIterable, Identifiable {
    case leftHalf, rightHalf, topHalf, bottomHalf, maximize, restore, nextDisplay, previousDisplay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .leftHalf: "왼쪽 절반"
        case .rightHalf: "오른쪽 절반"
        case .topHalf: "위쪽 절반"
        case .bottomHalf: "아래쪽 절반"
        case .maximize: "최대화"
        case .restore: "원래대로"
        case .nextDisplay: "다음 디스플레이"
        case .previousDisplay: "이전 디스플레이"
        }
    }

    /// 기본 단축키: ⌃⌥ + 방향키/↩/⌫, 디스플레이 이동은 ⌃⌥⌘ + →/←
    public var defaultCombo: KeyCombo {
        let ctrlOpt = KeyCombo.control | KeyCombo.option
        switch self {
        case .leftHalf: return KeyCombo(keyCode: 123, modifiers: ctrlOpt)
        case .rightHalf: return KeyCombo(keyCode: 124, modifiers: ctrlOpt)
        case .topHalf: return KeyCombo(keyCode: 126, modifiers: ctrlOpt)
        case .bottomHalf: return KeyCombo(keyCode: 125, modifiers: ctrlOpt)
        case .maximize: return KeyCombo(keyCode: 36, modifiers: ctrlOpt)
        case .restore: return KeyCombo(keyCode: 51, modifiers: ctrlOpt)
        case .nextDisplay: return KeyCombo(keyCode: 124, modifiers: ctrlOpt | KeyCombo.command)
        case .previousDisplay: return KeyCombo(keyCode: 123, modifiers: ctrlOpt | KeyCombo.command)
        }
    }
}

/// 창 관리 단축키 목록. 모든 동작이 항상 들어 있고, 지운 동작은 combo 가 없다
public struct WindowShortcuts: Equatable {
    public struct Item: Codable, Equatable, Identifiable {
        public var action: WindowAction
        public var combo: KeyCombo?
        public var id: String { action.rawValue }
    }

    public private(set) var items: [Item]

    public init() {
        items = WindowAction.allCases.map { Item(action: $0, combo: $0.defaultCombo) }
    }

    public func combo(for action: WindowAction) -> KeyCombo? {
        items.first { $0.action == action }?.combo
    }

    /// reserved 는 앱 단축키 등 다른 곳에서 쓰는 단축키와 그 이름
    public mutating func assign(_ combo: KeyCombo, to action: WindowAction, reserved: [KeyCombo: String] = [:]) -> AppShortcuts.Assignment {
        guard combo.hasModifier else { return .needsModifier }
        if let name = reserved[combo] { return .taken(by: name) }
        if let other = items.first(where: { $0.combo == combo && $0.action != action }) {
            return .taken(by: other.action.title)
        }
        if let index = items.firstIndex(where: { $0.action == action }) { items[index].combo = combo }
        return .assigned
    }

    public mutating func clear(_ action: WindowAction) {
        if let index = items.firstIndex(where: { $0.action == action }) { items[index].combo = nil }
    }

    public mutating func reset() {
        self = WindowShortcuts()
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(items)
    }

    /// 저장된 뒤에 새로 생긴 동작은 기본 단축키로 채운다. 이미 다른 동작이 그 키를 쓰면 비워 둔다
    public static func decode(_ data: Data) throws -> WindowShortcuts {
        let saved = try JSONDecoder().decode([Item].self, from: data)
        var shortcuts = WindowShortcuts()
        shortcuts.items = WindowAction.allCases.map { action in
            if let item = saved.first(where: { $0.action == action }) { return item }
            let taken = saved.contains { $0.combo == action.defaultCombo }
            return Item(action: action, combo: taken ? nil : action.defaultCombo)
        }
        return shortcuts
    }
}

/// 창 위치 계산. 모든 사각형은 화면 좌표(왼쪽 위가 원점, 아래로 갈수록 y 가 커지는 접근성 API 기준)다
public enum WindowLayout {
    /// 화면의 사용 가능한 영역(메뉴바와 Dock 을 뺀 영역) 안에서 동작에 맞는 창 위치
    public static func frame(for action: WindowAction, in area: CGRect) -> CGRect? {
        let halfWidth = (area.width / 2).rounded(.down)
        let halfHeight = (area.height / 2).rounded(.down)
        switch action {
        case .leftHalf:
            return CGRect(x: area.minX, y: area.minY, width: halfWidth, height: area.height)
        case .rightHalf:
            return CGRect(x: area.minX + halfWidth, y: area.minY, width: area.width - halfWidth, height: area.height)
        case .topHalf:
            return CGRect(x: area.minX, y: area.minY, width: area.width, height: halfHeight)
        case .bottomHalf:
            return CGRect(x: area.minX, y: area.minY + halfHeight, width: area.width, height: area.height - halfHeight)
        case .maximize:
            return area
        case .restore, .nextDisplay, .previousDisplay:
            return nil
        }
    }

    /// 창과 가장 많이 겹치는 화면. 겹치는 화면이 없으면 창 가운데와 가장 가까운 화면
    public static func screenIndex(of window: CGRect, among screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let areas = screens.map { screen -> CGFloat in
            let overlap = screen.intersection(window)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        if let best = areas.indices.max(by: { areas[$0] < areas[$1] }), areas[best] > 0 { return best }
        let center = CGPoint(x: window.midX, y: window.midY)
        return screens.indices.min { distance(center, screens[$0]) < distance(center, screens[$1]) }
    }

    /// 화면 순서: 왼쪽에서 오른쪽, x 가 같으면 위에서 아래
    public static func displayOrder(_ screens: [CGRect]) -> [Int] {
        screens.indices.sorted {
            screens[$0].minX != screens[$1].minX ? screens[$0].minX < screens[$1].minX : screens[$0].minY < screens[$1].minY
        }
    }

    /// 다음(offset 1)·이전(offset -1) 화면의 번호. 끝에서는 처음으로 돌아간다
    public static func neighbor(of index: Int, among screens: [CGRect], offset: Int) -> Int? {
        let order = displayOrder(screens)
        guard order.count > 1, let position = order.firstIndex(of: index) else { return nil }
        return order[(position + offset % order.count + order.count) % order.count]
    }

    /// 한 화면에서의 상대 위치와 크기를 그대로 다른 화면으로 옮긴다. 절반 창은 그 화면에서도 절반이 된다
    public static func move(_ window: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
        let scaleX = target.width / source.width
        let scaleY = target.height / source.height
        var frame = CGRect(x: target.minX + (window.minX - source.minX) * scaleX,
                           y: target.minY + (window.minY - source.minY) * scaleY,
                           width: window.width * scaleX,
                           height: window.height * scaleY).integral
        // 원래 화면 밖으로 삐져나온 창도 새 화면 안에 들어오게 한다
        frame.size.width = min(frame.width, target.width)
        frame.size.height = min(frame.height, target.height)
        frame.origin.x = min(max(frame.minX, target.minX), target.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, target.minY), target.maxY - frame.height)
        return frame
    }

    /// AppKit 화면 좌표(왼쪽 아래가 원점)와 접근성 좌표(왼쪽 위가 원점)는 주 화면 높이를 기준으로 뒤집힌다
    public static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func distance(_ point: CGPoint, _ rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }
}
