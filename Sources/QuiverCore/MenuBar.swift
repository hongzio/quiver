import Foundation

/// 시스템 설정 > 메뉴 막대의 "메뉴 막대에서 허용" 한 줄. 아이콘이 아니라 앱 단위다
public struct MenuBarApp: Equatable, Identifiable {
    public var bundleID: String
    public var isAllowed: Bool
    public var id: String { bundleID }

    public init(bundleID: String, isAllowed: Bool) {
        self.bundleID = bundleID
        self.isAllowed = isAllowed
    }
}

/// Control Center 가 `trackedApplications` 에 넣어 두는 바이너리 plist 를 읽고 고친다.
/// 배열 안에 `{location: {bundle: {_0: id}}, isAllowed: Bool, ...}` 항목이 앱마다 있다
public enum MenuBarApps {
    public enum Failure: Error { case unreadable, notFound }

    public static func parse(_ data: Data) throws -> [MenuBarApp] {
        try entries(data).compactMap { entry in
            guard let id = bundleID(of: entry), let allowed = entry["isAllowed"] as? Bool else { return nil }
            return MenuBarApp(bundleID: id, isAllowed: allowed)
        }
    }

    /// 다른 값은 그대로 두고 주어진 앱들의 isAllowed 만 바꾼 plist 를 돌려준다.
    /// 목록에 없는 앱(지운 앱 등)은 건너뛰고, 하나도 없으면 실패한다
    public static func setting(_ changes: [String: Bool], in data: Data) throws -> Data {
        var found = false
        let changed: [Any] = try array(data).map { item in
            guard var entry = item as? [String: Any], entry["isAllowed"] != nil,
                  let id = bundleID(of: entry), let allowed = changes[id] else { return item }
            entry["isAllowed"] = allowed
            found = true
            return entry
        }
        guard found || changes.isEmpty else { throw Failure.notFound }
        return try PropertyListSerialization.data(fromPropertyList: changed, format: .binary, options: 0)
    }

    private static func array(_ data: Data) throws -> [Any] {
        guard let array = try PropertyListSerialization.propertyList(from: data, format: nil) as? [Any] else {
            throw Failure.unreadable
        }
        return array
    }

    private static func entries(_ data: Data) throws -> [[String: Any]] {
        try array(data).compactMap { $0 as? [String: Any] }
    }

    private static func bundleID(of entry: [String: Any]) -> String? {
        let location = entry["location"] as? [String: Any]
        let bundle = location?["bundle"] as? [String: Any]
        return bundle?["_0"] as? String
    }
}

/// 앱마다 메뉴 막대에 어떻게 둘지
public enum MenuBarMode: String, CaseIterable {
    /// 늘 보인다
    case visible
    /// 평소에는 꺼 두고 펼칠 때만 보인다
    case hidden
    /// 늘 꺼 둔다
    case off
}

/// "숨김"은 시스템에 없는 상태라 Quiver 가 따로 기억하고, 평소엔 허용을 꺼 두었다가 펼칠 때만 켠다
public struct MenuBarLayout: Equatable {
    public var hidden: Set<String>
    public var isRevealed = false

    public init(hidden: Set<String> = [], isRevealed: Bool = false) {
        self.hidden = hidden
        self.isRevealed = isRevealed
    }

    public func mode(of app: MenuBarApp) -> MenuBarMode {
        if hidden.contains(app.bundleID) { return .hidden }
        return app.isAllowed ? .visible : .off
    }

    /// 모드를 바꾸고 그 앱에 써야 할 허용 값을 돌려준다
    public mutating func set(_ mode: MenuBarMode, for bundleID: String) -> Bool {
        switch mode {
        case .visible:
            hidden.remove(bundleID)
            return true
        case .off:
            hidden.remove(bundleID)
            return false
        case .hidden:
            hidden.insert(bundleID)
            return isRevealed
        }
    }

    /// 펼치거나 접을 때 숨긴 앱들에 써야 할 허용 값
    public mutating func reveal(_ revealed: Bool) -> [String: Bool] {
        isRevealed = revealed
        return Dictionary(uniqueKeysWithValues: hidden.map { ($0, revealed) })
    }

    /// 접힌 상태인데 숨긴 앱이 허용되어 있다면 시스템 설정에서 직접 켠 것이므로 "늘 보임"으로 본다
    public mutating func adopt(_ apps: [MenuBarApp]) {
        guard !isRevealed else { return }
        for app in apps where app.isAllowed { hidden.remove(app.bundleID) }
    }
}
