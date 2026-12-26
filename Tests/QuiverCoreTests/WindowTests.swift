import CoreGraphics
import XCTest
@testable import QuiverCore

final class WindowTests: XCTestCase {
    private let area = CGRect(x: 0, y: 25, width: 1001, height: 775)

    func testHalvesFillTheArea() {
        XCTAssertEqual(WindowLayout.frame(for: .leftHalf, in: area), CGRect(x: 0, y: 25, width: 500, height: 775))
        XCTAssertEqual(WindowLayout.frame(for: .rightHalf, in: area), CGRect(x: 500, y: 25, width: 501, height: 775))
        XCTAssertEqual(WindowLayout.frame(for: .topHalf, in: area), CGRect(x: 0, y: 25, width: 1001, height: 387))
        XCTAssertEqual(WindowLayout.frame(for: .bottomHalf, in: area), CGRect(x: 0, y: 412, width: 1001, height: 388))
        XCTAssertEqual(WindowLayout.frame(for: .maximize, in: area), area)
        XCTAssertNil(WindowLayout.frame(for: .restore, in: area))
    }

    func testScreenWithMostOverlapWins() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        XCTAssertEqual(WindowLayout.screenIndex(of: CGRect(x: 900, y: 0, width: 300, height: 300), among: screens), 1)
        XCTAssertEqual(WindowLayout.screenIndex(of: CGRect(x: 800, y: 0, width: 300, height: 300), among: screens), 0)
        // 어느 화면과도 안 겹치면 가까운 화면
        XCTAssertEqual(WindowLayout.screenIndex(of: CGRect(x: 2500, y: 0, width: 100, height: 100), among: screens), 1)
        XCTAssertNil(WindowLayout.screenIndex(of: .zero, among: []))
    }

    func testNeighborsGoLeftToRightAndWrap() {
        // 주 화면이 가운데, 왼쪽과 오른쪽에 하나씩
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800),
                       CGRect(x: 1000, y: 0, width: 800, height: 600),
                       CGRect(x: -1200, y: 0, width: 1200, height: 900)]
        XCTAssertEqual(WindowLayout.neighbor(of: 0, among: screens, offset: 1), 1)
        XCTAssertEqual(WindowLayout.neighbor(of: 1, among: screens, offset: 1), 2)
        XCTAssertEqual(WindowLayout.neighbor(of: 0, among: screens, offset: -1), 2)
        XCTAssertEqual(WindowLayout.neighbor(of: 2, among: screens, offset: -1), 1)
        XCTAssertNil(WindowLayout.neighbor(of: 0, among: [screens[0]], offset: 1))
    }

    func testMoveKeepsRelativeFrame() {
        let source = CGRect(x: 0, y: 25, width: 1000, height: 800)
        let target = CGRect(x: 1000, y: 0, width: 2000, height: 1000)
        let left = CGRect(x: 0, y: 25, width: 500, height: 800)
        XCTAssertEqual(WindowLayout.move(left, from: source, to: target), CGRect(x: 1000, y: 0, width: 1000, height: 1000))
        // 화면 밖으로 나간 창은 안으로 들어온다
        let off = CGRect(x: 900, y: 25, width: 400, height: 400)
        let moved = WindowLayout.move(off, from: source, to: target)
        XCTAssertEqual(moved.maxX, target.maxX)
        XCTAssertEqual(moved.width, 800)
    }

    func testFlip() {
        XCTAssertEqual(WindowLayout.flip(CGRect(x: 0, y: 0, width: 1000, height: 775), primaryHeight: 800),
                       CGRect(x: 0, y: 25, width: 1000, height: 775))
        // 주 화면 위에 놓인 화면은 y 가 음수가 된다
        XCTAssertEqual(WindowLayout.flip(CGRect(x: 0, y: 800, width: 1000, height: 600), primaryHeight: 800),
                       CGRect(x: 0, y: -600, width: 1000, height: 600))
    }

    func testDefaultShortcuts() {
        XCTAssertEqual(WindowShortcuts().items.map { $0.combo?.display ?? "" },
                       ["⌃⌥←", "⌃⌥→", "⌃⌥↑", "⌃⌥↓", "⌃⌥↩", "⌃⌥⌫", "⌃⌥⌘→", "⌃⌥⌘←"])
    }

    func testAssignAndConflicts() {
        var shortcuts = WindowShortcuts()
        let left = WindowAction.leftHalf.defaultCombo
        XCTAssertEqual(shortcuts.assign(left, to: .rightHalf), .taken(by: "왼쪽 절반"))
        XCTAssertEqual(shortcuts.assign(KeyCombo(keyCode: 0, modifiers: 0), to: .rightHalf), .needsModifier)
        let optionC = KeyCombo(keyCode: 8, modifiers: KeyCombo.option)
        XCTAssertEqual(shortcuts.assign(optionC, to: .rightHalf, reserved: [optionC: "Chrome"]), .taken(by: "Chrome"))
        shortcuts.clear(.leftHalf)
        XCTAssertNil(shortcuts.combo(for: .leftHalf))
        XCTAssertEqual(shortcuts.assign(left, to: .rightHalf), .assigned)
        XCTAssertEqual(shortcuts.combo(for: .rightHalf), left)
        shortcuts.reset()
        XCTAssertEqual(shortcuts, WindowShortcuts())
    }

    func testDecodeFillsNewActions() throws {
        var shortcuts = WindowShortcuts()
        shortcuts.clear(.maximize)
        XCTAssertEqual(try WindowShortcuts.decode(shortcuts.encoded()), shortcuts)
        // 예전 버전에 없던 동작은 기본값으로, 그 키를 다른 동작이 쓰고 있으면 비워 둔다
        let old = [WindowShortcuts.Item(action: .leftHalf, combo: WindowAction.nextDisplay.defaultCombo)]
        let decoded = try WindowShortcuts.decode(JSONEncoder().encode(old))
        XCTAssertEqual(decoded.combo(for: .leftHalf), WindowAction.nextDisplay.defaultCombo)
        XCTAssertNil(decoded.combo(for: .nextDisplay))
        XCTAssertEqual(decoded.combo(for: .maximize), WindowAction.maximize.defaultCombo)
    }
}
