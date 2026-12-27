import XCTest
@testable import QuiverCore

final class KeyRemapTests: XCTestCase {
    private let external = KeyboardID(vendorID: 1155, productID: 20783)
    private let builtIn = KeyboardID(vendorID: 1452, productID: 835)

    func testUsages() {
        XCTAssertEqual(RemapKey.capsLock.usage, 0x700000039)
        XCTAssertEqual(RemapKey.rightCommand.usage, 0x7000000E7)
        XCTAssertEqual(RemapKey.f13.usage, 0x700000068)
        XCTAssertEqual(RemapKey.f17.usage, 0x70000006C)
        XCTAssertEqual(RemapKey.f20.usage, 0x70000006F)
        XCTAssertEqual(RemapKey.fn.usage, 0xFF0100000003)
    }

    func testKeyboardMappingOverridesCommon() {
        var settings = KeyRemapSettings()
        settings.set(.escape, from: .capsLock, keyboard: nil)
        settings.set(.leftOption, from: .leftCommand, keyboard: external, name: "Ext")
        settings.set(.leftControl, from: .capsLock, keyboard: external)
        XCTAssertEqual(Set(settings.mappings(for: external)),
                       [KeyMapping(from: .leftCommand, to: .leftOption), KeyMapping(from: .capsLock, to: .leftControl)])
        XCTAssertEqual(settings.mappings(for: builtIn), [KeyMapping(from: .capsLock, to: .escape)])
        XCTAssertEqual(settings.profile(for: external)?.name, "Ext")
    }

    func testMappingToItselfTurnsCommonOff() {
        var settings = KeyRemapSettings()
        settings.set(.escape, from: .capsLock, keyboard: nil)
        settings.set(.capsLock, from: .capsLock, keyboard: external)
        XCTAssertEqual(settings.mappings(for: external), [])
        XCTAssertEqual(settings.sources, [.capsLock])
    }

    func testSettingNilRemoves() {
        var settings = KeyRemapSettings()
        settings.set(.escape, from: .capsLock, keyboard: nil)
        settings.set(.tab, from: .capsLock, keyboard: nil)
        XCTAssertEqual(settings.common, [KeyMapping(from: .capsLock, to: .tab)])
        settings.set(nil, from: .capsLock, keyboard: nil)
        XCTAssertTrue(settings.isEmpty)
        // 없는 키보드의 매핑을 지워도 프로필이 생기지 않는다
        settings.set(nil, from: .capsLock, keyboard: external)
        XCTAssertEqual(settings.keyboards, [])
    }

    func testMergeKeepsOtherAppsMappings() {
        // 입력기가 건 오른쪽 ⌘ → F20 은 남긴다
        let other = UsagePair(src: RemapKey.rightCommand.usage, dst: RemapKey.f20.usage)
        let stale = UsagePair(src: RemapKey.tab.usage, dst: RemapKey.escape.usage)
        let ours = [KeyMapping(from: .capsLock, to: .escape)]
        XCTAssertEqual(UserKeyMapping.merged(existing: [other, stale], ours: ours, managed: [RemapKey.tab.usage]),
                       [other, UsagePair(src: RemapKey.capsLock.usage, dst: RemapKey.escape.usage)])
        // 다시 적용해도 같다
        let once = UserKeyMapping.merged(existing: [other], ours: ours, managed: [])
        XCTAssertEqual(UserKeyMapping.merged(existing: once, ours: ours, managed: [RemapKey.capsLock.usage]), once)
        // 같은 키를 Quiver 가 바꾸면 Quiver 것이 이긴다
        let mine = [KeyMapping(from: .rightCommand, to: .f17)]
        XCTAssertEqual(UserKeyMapping.merged(existing: [other], ours: mine, managed: []),
                       [UsagePair(src: RemapKey.rightCommand.usage, dst: RemapKey.f17.usage)])
    }

    func testParseRegistryValueAndJSON() {
        let value: [[String: Any]] = [["HIDKeyboardModifierMappingSrc": NSNumber(value: 30064771303 as UInt64),
                                       "HIDKeyboardModifierMappingDst": NSNumber(value: 30064771183 as UInt64)]]
        let pairs = UserKeyMapping.parse(value)
        XCTAssertEqual(pairs, [UsagePair(src: 0x7000000E7, dst: 0x70000006F)])
        XCTAssertEqual(UserKeyMapping.parse(nil), [])
        XCTAssertEqual(UserKeyMapping.json(pairs),
                       "{\"UserKeyMapping\":[{\"HIDKeyboardModifierMappingSrc\":30064771303,\"HIDKeyboardModifierMappingDst\":30064771183}]}")
        XCTAssertEqual(UserKeyMapping.json([]), "{\"UserKeyMapping\":[]}")
    }

    func testCodable() throws {
        var settings = KeyRemapSettings()
        settings.set(.f17, from: .rightOption, keyboard: external, name: "Ext")
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(KeyRemapSettings.self, from: data), settings)
    }

    func testDefaultsMapCapsLockToEscapeEverywhere() {
        XCTAssertEqual(KeyRemapSettings.defaults.mappings(for: external), [KeyMapping(from: .capsLock, to: .escape)])
        XCTAssertEqual(KeyRemapSettings.defaults.keyboards, [])
    }
}
