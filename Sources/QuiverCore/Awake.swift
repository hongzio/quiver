/// 전원 상태(충전 중 / 배터리)별 잠자기 설정
public struct PowerProfile: Codable, Equatable {
    public var preventSleep: Bool
    public var preventLidSleep: Bool
    public var keepDisplayOn: Bool

    public init(preventSleep: Bool = false, preventLidSleep: Bool = false, keepDisplayOn: Bool = false) {
        self.preventSleep = preventSleep
        self.preventLidSleep = preventLidSleep
        self.keepDisplayOn = keepDisplayOn
    }
}

public struct AwakeSettings: Codable, Equatable {
    public var isEnabled = true
    public var onAC = PowerProfile(preventSleep: true)
    public var onBattery = PowerProfile()
    /// 배터리가 이 값(%) 이하이면 잠자기 방지를 모두 해제
    public var batteryMinimum = 20

    public init() {}
}

public struct PowerState: Equatable {
    public var isOnAC: Bool
    public var batteryPercent: Int?
    public var isOverheating: Bool

    public init(isOnAC: Bool, batteryPercent: Int?, isOverheating: Bool = false) {
        self.isOnAC = isOnAC
        self.batteryPercent = batteryPercent
        self.isOverheating = isOverheating
    }
}

public struct AwakePlan: Equatable {
    public enum Limit: Equatable { case lowBattery, overheating }

    public var preventSleep = false
    public var preventLidSleep = false
    public var keepDisplayOn = false
    /// 설정은 켜져 있지만 안전장치 때문에 제한된 이유
    public var limit: Limit?

    public init(preventSleep: Bool = false, preventLidSleep: Bool = false,
                keepDisplayOn: Bool = false, limit: Limit? = nil) {
        self.preventSleep = preventSleep
        self.preventLidSleep = preventLidSleep
        self.keepDisplayOn = keepDisplayOn
        self.limit = limit
    }

    public static func make(settings: AwakeSettings, state: PowerState) -> AwakePlan {
        let profile = state.isOnAC ? settings.onAC : settings.onBattery
        guard settings.isEnabled, profile.preventSleep else { return AwakePlan() }

        if !state.isOnAC, let percent = state.batteryPercent, percent <= settings.batteryMinimum {
            return AwakePlan(limit: .lowBattery)
        }

        var plan = AwakePlan(preventSleep: true,
                             preventLidSleep: profile.preventLidSleep,
                             keepDisplayOn: profile.keepDisplayOn)
        // 덮개를 닫은 채 과열되면 위험하므로 덮개 잠자기 방지만 해제
        if state.isOverheating && plan.preventLidSleep {
            plan.preventLidSleep = false
            plan.limit = .overheating
        }
        return plan
    }
}

/// `pmset disablesleep`을 언제 바꿀지 결정. Quiver가 직접 켠 경우에만 끈다.
public enum LidSleepAction: Equatable {
    case disableSleep, restoreSleep, releaseOwnership, none

    public static func decide(wanted: Bool, isDisabled: Bool, isOwned: Bool) -> LidSleepAction {
        if wanted { return isDisabled ? .none : .disableSleep }
        if !isOwned { return .none }
        return isDisabled ? .restoreSleep : .releaseOwnership
    }

    /// `pmset -g` 출력에서 SleepDisabled 값을 읽는다
    public static func parseSleepDisabled(_ output: String) -> Bool {
        output.split(whereSeparator: \.isNewline).contains { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            return fields.count >= 2 && fields[0] == "SleepDisabled" && fields[1] == "1"
        }
    }
}

/// 덮개와 외부 화면의 변화를 받아 내장 화면에 할 일을 정한다
public struct LidDisplay {
    public enum Action: Equatable { case none, sleep, lockAndSleep }

    /// 덮개가 닫혀 있고 쓰는 화면이 없는 상태였는지
    private var wasCovered = false

    public init() {}

    /// 화면 잠금과 끄기는 모든 화면에 적용되므로 외부 화면이 있으면 아무것도 하지 않는다
    public mutating func update(lidClosed: Bool, hasExternalDisplay: Bool) -> Action {
        let covered = lidClosed && !hasExternalDisplay
        defer { wasCovered = covered }
        guard covered else { return .none }
        return wasCovered ? .sleep : .lockAndSleep
    }
}
