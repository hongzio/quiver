import Foundation

/// 바꿀 수 있는 키. rawValue 는 Karabiner-Elements 의 key_code 이름을 따랐다
public enum RemapKey: String, Codable, CaseIterable, Identifiable {
    case capsLock = "caps_lock"
    case escape
    case tab
    case returnKey = "return_or_enter"
    case delete = "delete_or_backspace"
    case leftControl = "left_control"
    case leftShift = "left_shift"
    case leftOption = "left_option"
    case leftCommand = "left_command"
    case rightControl = "right_control"
    case rightShift = "right_shift"
    case rightOption = "right_option"
    case rightCommand = "right_command"
    case fn
    case f13, f14, f15, f16, f17, f18, f19, f20

    public var id: String { rawValue }

    /// hidutil 의 UserKeyMapping 에 쓰는 HID 사용 코드 (키보드 페이지 0x7 을 앞에 붙인다)
    public var usage: UInt64 {
        let keyboardPage: UInt64 = 0x7_0000_0000
        switch self {
        case .capsLock: return keyboardPage | 0x39
        case .escape: return keyboardPage | 0x29
        case .tab: return keyboardPage | 0x2B
        case .returnKey: return keyboardPage | 0x28
        case .delete: return keyboardPage | 0x2A
        case .leftControl: return keyboardPage | 0xE0
        case .leftShift: return keyboardPage | 0xE1
        case .leftOption: return keyboardPage | 0xE2
        case .leftCommand: return keyboardPage | 0xE3
        case .rightControl: return keyboardPage | 0xE4
        case .rightShift: return keyboardPage | 0xE5
        case .rightOption: return keyboardPage | 0xE6
        case .rightCommand: return keyboardPage | 0xE7
        // fn 은 Apple 전용 페이지(0xFF01)에 있다
        case .fn: return 0xFF01_0000_0003
        case .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20:
            let index = UInt64(Self.allCases.firstIndex(of: self)! - Self.allCases.firstIndex(of: .f13)!)
            return keyboardPage | (0x68 + index)
        }
    }

    public var title: String {
        switch self {
        case .capsLock: "⇪ Caps Lock"
        case .escape: "⎋ Esc"
        case .tab: "⇥ Tab"
        case .returnKey: "↩ Return"
        case .delete: "⌫ Delete"
        case .leftControl: "⌃ 왼쪽 Control"
        case .leftShift: "⇧ 왼쪽 Shift"
        case .leftOption: "⌥ 왼쪽 Option"
        case .leftCommand: "⌘ 왼쪽 Command"
        case .rightControl: "⌃ 오른쪽 Control"
        case .rightShift: "⇧ 오른쪽 Shift"
        case .rightOption: "⌥ 오른쪽 Option"
        case .rightCommand: "⌘ 오른쪽 Command"
        case .fn: "fn"
        default: rawValue.uppercased()
        }
    }
}

/// 키 하나를 다른 키 하나로 바꾼다
public struct KeyMapping: Codable, Equatable, Hashable {
    public var from: RemapKey
    public var to: RemapKey

    public init(from: RemapKey, to: RemapKey) {
        self.from = from
        self.to = to
    }
}

/// 키보드는 제조사·제품 번호로 가린다. 같은 모델 두 대는 같은 키보드로 본다
public struct KeyboardID: Codable, Hashable, Comparable {
    public var vendorID: Int
    public var productID: Int

    public init(vendorID: Int, productID: Int) {
        self.vendorID = vendorID
        self.productID = productID
    }

    public static func < (a: Self, b: Self) -> Bool {
        (a.vendorID, a.productID) < (b.vendorID, b.productID)
    }
}

/// 한 키보드에만 쓰는 매핑
public struct KeyboardProfile: Codable, Equatable, Identifiable {
    public var keyboard: KeyboardID
    public var name: String
    public var mappings: [KeyMapping]
    public var id: KeyboardID { keyboard }

    public init(keyboard: KeyboardID, name: String, mappings: [KeyMapping] = []) {
        self.keyboard = keyboard
        self.name = name
        self.mappings = mappings
    }
}

/// 모든 키보드에 쓰는 공통 매핑과 키보드별 매핑. 같은 키를 키보드별로 정하면 공통보다 앞선다
/// (Karabiner-Elements 의 profile / device simple_modifications 와 같다)
public struct KeyRemapSettings: Codable, Equatable {
    public var common: [KeyMapping]
    public var keyboards: [KeyboardProfile]

    public init(common: [KeyMapping] = [], keyboards: [KeyboardProfile] = []) {
        self.common = common
        self.keyboards = keyboards
    }

    /// 처음 실행할 때: 모든 키보드에서 Caps Lock 을 Esc 로
    public static let defaults = KeyRemapSettings(common: [KeyMapping(from: .capsLock, to: .escape)])

    public var isEmpty: Bool {
        common.isEmpty && keyboards.allSatisfy { $0.mappings.isEmpty }
    }

    /// 그 키보드에 실제로 쓸 매핑. 자기 자신으로 바꾸는 매핑은 공통 매핑을 끄는 데만 쓰고 빠진다
    public func mappings(for keyboard: KeyboardID) -> [KeyMapping] {
        let own = keyboards.first { $0.keyboard == keyboard }?.mappings ?? []
        let ownSources = Set(own.map(\.from))
        return (common.filter { !ownSources.contains($0.from) } + own).filter { $0.from != $0.to }
    }

    /// 어느 키보드에서든 Quiver 가 바꾸는 키
    public var sources: Set<RemapKey> {
        Set(common.map(\.from) + keyboards.flatMap { $0.mappings.map(\.from) })
    }

    public func profile(for keyboard: KeyboardID) -> KeyboardProfile? {
        keyboards.first { $0.keyboard == keyboard }
    }

    /// keyboard 가 nil 이면 공통 매핑. to 가 nil 이면 그 키의 매핑을 지운다
    public mutating func set(_ to: RemapKey?, from: RemapKey, keyboard: KeyboardID?, name: String = "") {
        func apply(_ list: inout [KeyMapping]) {
            if let index = list.firstIndex(where: { $0.from == from }) {
                if let to { list[index].to = to } else { list.remove(at: index) }
            } else if let to {
                list.append(KeyMapping(from: from, to: to))
            }
        }
        guard let keyboard else { return apply(&common) }
        if let index = keyboards.firstIndex(where: { $0.keyboard == keyboard }) {
            apply(&keyboards[index].mappings)
        } else if to != nil {
            var profile = KeyboardProfile(keyboard: keyboard, name: name)
            apply(&profile.mappings)
            keyboards.append(profile)
            keyboards.sort { $0.keyboard < $1.keyboard }
        }
    }

    public mutating func removeKeyboard(_ keyboard: KeyboardID) {
        keyboards.removeAll { $0.keyboard == keyboard }
    }
}

/// hidutil 의 UserKeyMapping 한 쌍 (HID 사용 코드)
public struct UsagePair: Equatable, Hashable {
    public var src: UInt64
    public var dst: UInt64

    public init(src: UInt64, dst: UInt64) {
        self.src = src
        self.dst = dst
    }

    public init(_ mapping: KeyMapping) {
        self.init(src: mapping.from.usage, dst: mapping.to.usage)
    }
}

public enum UserKeyMapping {
    /// 키보드에 이미 걸린 매핑에 Quiver 매핑을 합친다. 다른 앱(입력기 등)이 건 매핑은 남기고,
    /// managed(Quiver 가 지금 바꾸거나 전에 바꿨던 키)에 해당하는 것만 Quiver 것으로 바꾼다
    public static func merged(existing: [UsagePair], ours: [KeyMapping], managed: Set<UInt64>) -> [UsagePair] {
        let replaced = managed.union(ours.map(\.from.usage))
        return existing.filter { !replaced.contains($0.src) } + ours.map(UsagePair.init)
    }

    /// IORegistry 의 HIDEventServiceProperties > UserKeyMapping 값을 읽는다
    public static func parse(_ value: Any?) -> [UsagePair] {
        guard let list = value as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let src = (entry["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.uint64Value,
                  let dst = (entry["HIDKeyboardModifierMappingDst"] as? NSNumber)?.uint64Value else { return nil }
            return UsagePair(src: src, dst: dst)
        }
    }

    /// hidutil property --set 에 넘기는 JSON
    public static func json(_ pairs: [UsagePair]) -> String {
        let items = pairs.map {
            "{\"HIDKeyboardModifierMappingSrc\":\($0.src),\"HIDKeyboardModifierMappingDst\":\($0.dst)}"
        }
        return "{\"UserKeyMapping\":[\(items.joined(separator: ","))]}"
    }
}
