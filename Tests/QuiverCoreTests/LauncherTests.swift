import XCTest
@testable import QuiverCore

final class LauncherTests: XCTestCase {
    private let optionOne = KeyCombo(keyCode: 18, modifiers: KeyCombo.option)

    func testDisplay() {
        XCTAssertEqual(optionOne.display, "⌥1")
        XCTAssertEqual(KeyCombo(keyCode: 9, modifiers: KeyCombo.command | KeyCombo.shift).display, "⇧⌘V")
        XCTAssertEqual(KeyCombo(keyCode: 8, modifiers: KeyCombo.control | KeyCombo.option).display, "⌃⌥C")
        XCTAssertEqual(KeyCombo(keyCode: 200, modifiers: KeyCombo.option).display, "⌥#200")
    }

    func testAssignNeedsModifierOtherThanShift() {
        var shortcuts = AppShortcuts([AppShortcut(bundleID: "a")])
        XCTAssertEqual(shortcuts.assign(KeyCombo(keyCode: 18, modifiers: 0), to: "a"), .needsModifier)
        XCTAssertEqual(shortcuts.assign(KeyCombo(keyCode: 18, modifiers: KeyCombo.shift), to: "a"), .needsModifier)
        XCTAssertNil(shortcuts.items[0].combo)
        XCTAssertEqual(shortcuts.assign(optionOne, to: "a"), .assigned)
        XCTAssertEqual(shortcuts.items[0].combo, optionOne)
    }

    func testSameComboCannotGoToTwoApps() {
        var shortcuts = AppShortcuts([AppShortcut(bundleID: "a", combo: optionOne), AppShortcut(bundleID: "b")])
        XCTAssertEqual(shortcuts.assign(optionOne, to: "b"), .taken(by: "a"))
        XCTAssertNil(shortcuts.items[1].combo)
        // 같은 앱에 다시 주는 건 괜찮다
        XCTAssertEqual(shortcuts.assign(optionOne, to: "a"), .assigned)
        let clipboard = KeyCombo(keyCode: 9, modifiers: KeyCombo.command | KeyCombo.shift)
        XCTAssertEqual(shortcuts.assign(clipboard, to: "b", reserved: [clipboard: "클립보드 기록"]), .taken(by: "클립보드 기록"))
    }

    func testAddRemoveClear() {
        var shortcuts = AppShortcuts()
        shortcuts.add("a")
        shortcuts.add("b")
        shortcuts.add("a")
        XCTAssertEqual(shortcuts.items.map(\.bundleID), ["a", "b"])
        _ = shortcuts.assign(optionOne, to: "a")
        shortcuts.clear("a")
        XCTAssertNil(shortcuts.items[0].combo)
        shortcuts.remove("a")
        XCTAssertEqual(shortcuts.items.map(\.bundleID), ["b"])
    }

    func testCodableRoundTrip() throws {
        let shortcuts = AppShortcuts([AppShortcut(bundleID: "a", combo: optionOne), AppShortcut(bundleID: "b")])
        XCTAssertEqual(try AppShortcuts.decode(shortcuts.encoded()), shortcuts)
    }

    func testFrontmostAppIsHidden() {
        XCTAssertEqual(LaunchAction.decide(isFrontmost: true), .hide)
        XCTAssertEqual(LaunchAction.decide(isFrontmost: false), .open)
    }
}
