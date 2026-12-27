import ApplicationServices
import CoreGraphics

/// 마우스 휠의 세로 스크롤 방향만 뒤집는다. 트랙패드와 Magic Mouse 는 연속 스크롤(isContinuous)을 보내서
/// 그대로 두므로, 트랙패드는 "자연스러운 스크롤"로 두고 휠 마우스만 반대로 쓸 수 있다.
/// 이벤트 탭이라 손쉬운 사용 권한이 필요하다. 어느 마우스에서 왔는지는 알 수 없어서 모든 휠 마우스에 적용된다
@MainActor
final class ScrollFlipper {
    /// 탭 콜백(C 함수)에서 탭을 다시 켜려고 들고 있는 상자
    private final class Box { var tap: CFMachPort? }

    private let box = Box()
    private var source: CFRunLoopSource?
    private var retryTimer: Timer?

    var isRunning: Bool { box.tap != nil }

    func setEnabled(_ enabled: Bool) {
        enabled ? start() : stop()
    }

    private func start() {
        guard box.tap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                // 시스템이 탭을 끄면 바로 다시 켠다
                if let tap = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            if type == .scrollWheel, event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 {
                event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
                event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: callback,
                                          userInfo: Unmanaged.passUnretained(box).toOpaque()) else {
            // 손쉬운 사용 권한이 없으면 만들 수 없다. 권한을 켤 때까지 가끔 다시 해 본다
            scheduleRetry()
            return
        }
        retryTimer?.invalidate()
        retryTimer = nil
        box.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        guard let tap = box.tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        box.tap = nil
        source = nil
    }

    private func scheduleRetry() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard AXIsProcessTrusted() else { return }
                self?.retryTimer?.invalidate()
                self?.retryTimer = nil
                self?.start()
            }
        }
        retryTimer?.tolerance = 2
    }
}
