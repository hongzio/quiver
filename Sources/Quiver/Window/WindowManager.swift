import AppKit
import ApplicationServices
import QuiverCore

/// 맨 앞 앱의 창을 손쉬운 사용(접근성) API 로 옮기고 크기를 바꾼다
@MainActor
final class WindowManager {
    /// Quiver 로 처음 옮기기 전의 창 위치. "원래대로"에서 되돌린다
    private var original: [(window: AXUIElement, frame: CGRect)] = []

    func perform(_ action: WindowAction) {
        guard AXIsProcessTrusted() else {
            // 권한 목록에 Quiver 를 올리고 설정을 열게 한다
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              let window = Self.focusedWindow(of: app.processIdentifier),
              let current = Self.frame(of: window) else {
            NSSound.beep()
            return
        }
        original.removeAll { Self.isGone($0.window) }

        if action == .restore {
            guard let index = original.firstIndex(where: { CFEqual($0.window, window) }) else {
                NSSound.beep()
                return
            }
            Self.setFrame(original[index].frame, of: window, pid: app.processIdentifier)
            original.remove(at: index)
            return
        }

        let screens = Self.screenAreas()
        guard let index = WindowLayout.screenIndex(of: current, among: screens) else { return }
        let target: CGRect
        switch action {
        case .nextDisplay, .previousDisplay:
            guard let next = WindowLayout.neighbor(of: index, among: screens, offset: action == .nextDisplay ? 1 : -1) else {
                NSSound.beep()
                return
            }
            target = WindowLayout.move(current, from: screens[index], to: screens[next])
        default:
            guard let frame = WindowLayout.frame(for: action, in: screens[index]) else { return }
            target = frame
        }
        // 여러 번 옮겨도 맨 처음 위치를 기억한다
        if !original.contains(where: { CFEqual($0.window, window) }) {
            original.append((window, current))
        }
        Self.setFrame(target, of: window, pid: app.processIdentifier)
    }

    // MARK: 접근성 API

    /// 각 화면에서 메뉴바와 Dock 을 뺀 영역. 접근성 좌표(왼쪽 위 원점)로 바꾼다
    private static func screenAreas() -> [CGRect] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.map { WindowLayout.flip($0.visibleFrame, primaryHeight: primaryHeight) }
    }

    private static func focusedWindow(of pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, attribute as CFString, &value) == .success, let value,
               CFGetTypeID(value) == AXUIElementGetTypeID() {
                return (value as! AXUIElement)
            }
        }
        return nil
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var position = CGPoint.zero
        var size = CGSize.zero
        guard let positionValue = copyValue(window, kAXPositionAttribute),
              let sizeValue = copyValue(window, kAXSizeAttribute),
              AXValueGetValue(positionValue, .cgPoint, &position),
              AXValueGetValue(sizeValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private static func copyValue(_ element: AXUIElement, _ attribute: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }

    /// 창이 닫혔으면 속성을 읽을 수 없다
    private static func isGone(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &value) == .invalidUIElement
    }

    private static func setFrame(_ frame: CGRect, of window: AXUIElement, pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        // 이 속성이 켜진 앱(VoiceOver 등이 켜 둠)은 창 이동이 애니메이션되며 어긋나서 잠시 끈다
        let enhanced = "AXEnhancedUserInterface" as CFString
        var enhancedValue: CFTypeRef?
        let wasEnhanced = AXUIElementCopyAttributeValue(app, enhanced, &enhancedValue) == .success
            && (enhancedValue as? Bool) == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanFalse) }
        defer { if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) } }

        // 다른 화면으로 옮길 때 지금 화면보다 큰 크기는 거부되므로 크기 → 위치 → 크기 순으로 한다
        var size = frame.size
        var origin = frame.origin
        guard let sizeValue = AXValueCreate(.cgSize, &size), let originValue = AXValueCreate(.cgPoint, &origin) else { return }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, originValue)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
    }
}
