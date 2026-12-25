import Foundation
import IOKit.ps
import QuiverCore

/// 전원 연결, 배터리 잔량, 발열 상태의 변화를 알려준다
final class PowerMonitor {
    var onChange: (() -> Void)?
    private var source: CFRunLoopSource?
    private var thermalObserver: NSObjectProtocol?

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue().onChange?()
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }

        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.onChange?() }
    }

    var current: PowerState {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let type = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]

        var percent: Int?
        for item in list {
            guard let description = IOPSGetPowerSourceDescription(info, item)?
                    .takeUnretainedValue() as? [String: Any],
                  let now = description[kIOPSCurrentCapacityKey] as? Int,
                  let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            percent = now * 100 / max
        }

        let thermal = ProcessInfo.processInfo.thermalState
        return PowerState(isOnAC: type == kIOPSACPowerValue,
                          batteryPercent: percent,
                          isOverheating: thermal == .serious || thermal == .critical)
    }
}
