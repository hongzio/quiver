import IOKit.pwr_mgt

/// 유휴 상태 잠자기를 막는 IOKit 전원 assertion 하나
final class SleepAssertion {
    private let type: String
    private var id: IOPMAssertionID?

    init(type: String) { self.type = type }

    var isActive: Bool { id != nil }

    func set(_ active: Bool) {
        if active, id == nil {
            var newID = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Quiver Awake" as CFString, &newID)
            if result == kIOReturnSuccess { id = newID }
        } else if !active, let current = id {
            IOPMAssertionRelease(current)
            id = nil
        }
    }
}
