import XCTest
@testable import QuiverCore

final class MenuBarTests: XCTestCase {
    private func entry(_ id: String, allowed: Bool) -> [[String: Any]] {
        let bundle: [String: Any] = ["bundle": ["_0": id]]
        return [bundle, ["location": bundle, "menuItemLocations": [bundle], "isAllowed": allowed]]
    }

    private func data(_ items: [Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: items, format: .binary, options: 0)
    }

    func testParseSkipsEntriesWithoutSetting() throws {
        let plist = try data(entry("a.app", allowed: true) + entry("b.app", allowed: false))
        XCTAssertEqual(try MenuBarApps.parse(plist),
                       [MenuBarApp(bundleID: "a.app", isAllowed: true), MenuBarApp(bundleID: "b.app", isAllowed: false)])
    }

    func testSettingChangesOnlyThatApp() throws {
        let plist = try data(entry("a.app", allowed: true) + entry("b.app", allowed: true))
        let changed = try MenuBarApps.setting(["b.app": false, "gone.app": true], in: plist)
        XCTAssertEqual(try MenuBarApps.parse(changed),
                       [MenuBarApp(bundleID: "a.app", isAllowed: true), MenuBarApp(bundleID: "b.app", isAllowed: false)])
        // 다른 값은 그대로 남는다
        let array = try PropertyListSerialization.propertyList(from: changed, format: nil) as? [Any]
        XCTAssertEqual(array?.count, 4)
        XCTAssertEqual((array?[3] as? [String: Any])?["menuItemLocations"] as? [[String: [String: String]]],
                       [["bundle": ["_0": "b.app"]]])
    }

    func testSettingUnknownAppFails() throws {
        let plist = try data(entry("a.app", allowed: true))
        XCTAssertThrowsError(try MenuBarApps.setting(["x.app": false], in: plist))
        XCTAssertThrowsError(try MenuBarApps.parse(Data("nope".utf8)))
    }

    func testModes() {
        var layout = MenuBarLayout()
        XCTAssertEqual(layout.mode(of: MenuBarApp(bundleID: "a", isAllowed: true)), .visible)
        XCTAssertEqual(layout.mode(of: MenuBarApp(bundleID: "a", isAllowed: false)), .off)
        XCTAssertFalse(layout.set(.hidden, for: "a"))
        XCTAssertEqual(layout.mode(of: MenuBarApp(bundleID: "a", isAllowed: false)), .hidden)
        XCTAssertTrue(layout.set(.visible, for: "a"))
        XCTAssertEqual(layout.hidden, [])
        _ = layout.set(.hidden, for: "a")
        XCTAssertFalse(layout.set(.off, for: "a"))
        XCTAssertEqual(layout.hidden, [])
    }

    func testRevealTurnsHiddenAppsOnAndOff() {
        var layout = MenuBarLayout(hidden: ["a", "b"])
        XCTAssertEqual(layout.reveal(true), ["a": true, "b": true])
        // 펼친 동안 숨김으로 바꾼 앱은 바로 보인다
        XCTAssertTrue(layout.set(.hidden, for: "c"))
        XCTAssertEqual(layout.reveal(false), ["a": false, "b": false, "c": false])
    }

    func testAppTurnedOnInSystemSettingsBecomesVisible() {
        var layout = MenuBarLayout(hidden: ["a", "b"])
        layout.adopt([MenuBarApp(bundleID: "a", isAllowed: true), MenuBarApp(bundleID: "b", isAllowed: false)])
        XCTAssertEqual(layout.hidden, ["b"])
        // 펼친 동안에는 Quiver 가 켠 것이므로 그대로 둔다
        layout = MenuBarLayout(hidden: ["a"], isRevealed: true)
        layout.adopt([MenuBarApp(bundleID: "a", isAllowed: true)])
        XCTAssertEqual(layout.hidden, ["a"])
    }
}
