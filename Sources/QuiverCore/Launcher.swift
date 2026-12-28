import Foundation

/// 키 하나와 수식키 조합. 수식키는 Carbon RegisterEventHotKey 값(cmdKey 등)을 그대로 쓴다
public struct KeyCombo: Codable, Hashable {
    public static let command = 0x100
    public static let shift = 0x200
    public static let option = 0x800
    public static let control = 0x1000

    public var keyCode: Int
    public var modifiers: Int

    public init(keyCode: Int, modifiers: Int) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// ⇧ 만으로는 글자 입력과 겹치므로 ⌘ ⌥ ⌃ 중 하나가 있어야 한다
    public var hasModifier: Bool {
        modifiers & (Self.command | Self.option | Self.control) != 0
    }

    /// 메뉴와 같은 순서(⌃⌥⇧⌘)로 적는다. 예: ⌥1, ⌘⇧V
    public var display: String {
        var text = ""
        if modifiers & Self.control != 0 { text += "⌃" }
        if modifiers & Self.option != 0 { text += "⌥" }
        if modifiers & Self.shift != 0 { text += "⇧" }
        if modifiers & Self.command != 0 { text += "⌘" }
        return text + Self.keyName(keyCode)
    }

    /// 미국 자판 기준 이름. 자판 배치가 달라도 키 위치는 같다
    public static func keyName(_ keyCode: Int) -> String {
        names[keyCode] ?? "#\(keyCode)"
    }

    private static let names: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        117: "⌦", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
}

/// 단축키로 여는 앱 하나. 단축키를 아직 정하지 않았으면 combo 가 없다
public struct AppShortcut: Codable, Equatable, Identifiable {
    public var bundleID: String
    public var combo: KeyCombo?
    public var id: String { bundleID }

    public init(bundleID: String, combo: KeyCombo? = nil) {
        self.bundleID = bundleID
        self.combo = combo
    }
}

/// 앱별 단축키 목록. 같은 단축키를 두 앱에 줄 수 없다
public struct AppShortcuts: Equatable {
    public enum Assignment: Equatable {
        case assigned
        /// ⌘ ⌥ ⌃ 없이 누른 키
        case needsModifier
        /// 다른 앱이나 Quiver 의 다른 기능이 쓰는 단축키. 그쪽 이름(번들 ID 등)을 준다
        case taken(by: String)
    }

    public private(set) var items: [AppShortcut]

    public init(_ items: [AppShortcut] = []) {
        self.items = items
    }

    /// 이미 있는 앱이면 그대로 둔다
    public mutating func add(_ bundleID: String) {
        guard !items.contains(where: { $0.bundleID == bundleID }) else { return }
        items.append(AppShortcut(bundleID: bundleID))
    }

    public mutating func remove(_ bundleID: String) {
        items.removeAll { $0.bundleID == bundleID }
    }

    /// reserved 는 Quiver 의 다른 기능이 쓰는 단축키와 그 이름
    public mutating func assign(_ combo: KeyCombo, to bundleID: String, reserved: [KeyCombo: String] = [:]) -> Assignment {
        guard combo.hasModifier else { return .needsModifier }
        if let name = reserved[combo] { return .taken(by: name) }
        if let other = items.first(where: { $0.combo == combo && $0.bundleID != bundleID }) {
            return .taken(by: other.bundleID)
        }
        guard let index = items.firstIndex(where: { $0.bundleID == bundleID }) else { return .assigned }
        items[index].combo = combo
        return .assigned
    }

    public mutating func clear(_ bundleID: String) {
        guard let index = items.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        items[index].combo = nil
    }

    /// 처음 실행할 때 넣는 기본 단축키. 설치된 앱만 넣고, 이미 있는 앱이나 이미 쓰는 단축키는 건너뛴다
    public mutating func addDefaults(_ defaults: [DefaultShortcut] = DefaultShortcut.all, isInstalled: (String) -> Bool) {
        for shortcut in defaults {
            guard let id = shortcut.bundleIDs.first(where: isInstalled),
                  !items.contains(where: { $0.bundleID == id || $0.combo == shortcut.combo }) else { continue }
            items.append(AppShortcut(bundleID: id, combo: shortcut.combo))
        }
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(items)
    }

    public static func decode(_ data: Data) throws -> AppShortcuts {
        AppShortcuts(try JSONDecoder().decode([AppShortcut].self, from: data))
    }
}

/// 기본 단축키 하나. 같은 앱이 배포처에 따라 번들 ID 가 다르면 앞의 것부터 찾는다
public struct DefaultShortcut {
    public var bundleIDs: [String]
    public var combo: KeyCombo

    public init(_ bundleIDs: [String], keyCode: Int, modifiers: Int = KeyCombo.option) {
        self.bundleIDs = bundleIDs
        self.combo = KeyCombo(keyCode: keyCode, modifiers: modifiers)
    }

    public static let all = [
        DefaultShortcut(["com.1password.1password", "com.agilebits.onepassword7"], keyCode: 18), // ⌥1
        DefaultShortcut(["com.google.Chrome"], keyCode: 8), // ⌥C
        DefaultShortcut(["com.brave.Browser"], keyCode: 11), // ⌥B
        DefaultShortcut(["com.mitchellh.ghostty"], keyCode: 5), // ⌥G
        DefaultShortcut(["com.linear"], keyCode: 37), // ⌥L
        DefaultShortcut(["notion.id"], keyCode: 45), // ⌥N
        DefaultShortcut(["com.tinyspeck.slackmacgap"], keyCode: 1), // ⌥S
        DefaultShortcut(["ru.keepcoder.Telegram", "org.telegram.desktop"], keyCode: 17), // ⌥T
        DefaultShortcut(["org.mozilla.firefox"], keyCode: 3), // ⌥F
        DefaultShortcut(["com.bitwarden.desktop"], keyCode: 13), // ⌥W
        DefaultShortcut(["md.obsidian"], keyCode: 31), // ⌥O
        DefaultShortcut(["com.kakao.KakaoTalkMac"], keyCode: 40), // ⌥K
    ]
}

/// 단축키를 눌렀을 때 할 일. 이미 맨 앞에 있는 앱이면 숨겨서 같은 키로 오갈 수 있게 한다
public enum LaunchAction: Equatable {
    case open
    case hide

    public static func decide(isFrontmost: Bool) -> LaunchAction {
        isFrontmost ? .hide : .open
    }
}
