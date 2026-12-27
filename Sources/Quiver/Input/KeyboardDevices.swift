import Foundation
import IOKit
import QuiverCore

/// 연결된 키보드 하나의 HID 이벤트 서비스. 키보드 하나에 서비스가 여럿일 수 있다
struct KeyboardService {
    /// 어느 포트에 꽂혔는지. 같은 모델 두 대를 가린다
    var locationID: Int?
    var keyboard: KeyboardID
    var name: String
    var isBuiltIn: Bool
    /// 지금 걸려 있는 UserKeyMapping (다른 앱이 건 것 포함)
    var mapping: [UsagePair]
}

/// IORegistry 에서 키보드를 찾고, hidutil 로 키보드별 UserKeyMapping 을 건다. 권한이 필요 없다.
/// 걸어 둔 매핑은 재부팅하거나 키보드를 다시 연결하면 사라지므로 연결될 때마다 다시 건다
enum KeyboardDevices {
    static func services() -> [KeyboardService] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var found: [KeyboardService] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let keyboard = keyboardService(service) { found.append(keyboard) }
        }
        return found
    }

    private static func keyboardService(_ service: io_object_t) -> KeyboardService? {
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        // 키보드(Generic Desktop 1 / Keyboard 6)를 내는 서비스만
        let pairs = property("DeviceUsagePairs") as? [[String: Any]] ?? []
        guard pairs.contains(where: { $0["DeviceUsagePage"] as? Int == 1 && $0["DeviceUsage"] as? Int == 6 }),
              let vendor = property("VendorID") as? Int, let product = property("ProductID") as? Int else { return nil }
        let name = property("Product") as? String ?? "키보드 \(vendor):\(product)"
        // Karabiner 의 가상 키보드에 걸면 이중으로 바뀐다
        guard !name.localizedCaseInsensitiveContains("Karabiner") else { return nil }
        let properties = property("HIDEventServiceProperties") as? [String: Any]
        return KeyboardService(locationID: property("LocationID") as? Int,
                               keyboard: KeyboardID(vendorID: vendor, productID: product),
                               name: name,
                               isBuiltIn: property("Built-In") as? Bool ?? false,
                               mapping: UserKeyMapping.parse(properties?["UserKeyMapping"]))
    }

    /// 서비스 하나에 매핑을 건다. 빈 목록이면 매핑을 지운다
    @discardableResult
    static func set(_ pairs: [UsagePair], on service: KeyboardService) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        // hidutil 의 RegistryID 찾기는 맞을 때도 안 맞을 때도 있어서 제조사·제품·위치로 찾는다
        var keys = ["\"VendorID\":\(service.keyboard.vendorID)", "\"ProductID\":\(service.keyboard.productID)"]
        if let location = service.locationID { keys.append("\"LocationID\":\(location)") }
        let matching = "{" + keys.joined(separator: ",") + "}"
        process.arguments = ["property", "--matching", matching, "--set", UserKeyMapping.json(pairs)]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

/// HID 이벤트 서비스가 생기거나 없어질 때 알린다 (키보드 연결·해제, 블루투스 재연결 등)
final class HIDServiceWatcher {
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        port = IONotificationPortCreate(kIOMainPortDefault)
        IONotificationPortSetDispatchQueue(port, .main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { context, iterator in
            // 다음 알림을 받으려면 목록을 끝까지 비워야 한다
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            guard let context else { return }
            Unmanaged<HIDServiceWatcher>.fromOpaque(context).takeUnretainedValue().onChange()
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            if IOServiceAddMatchingNotification(port, type, IOServiceMatching("IOHIDEventService"), callback, context, &iterator) == KERN_SUCCESS {
                while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
                iterators.append(iterator)
            }
        }
    }

    deinit {
        iterators.forEach { IOObjectRelease($0) }
        IONotificationPortDestroy(port)
    }
}
