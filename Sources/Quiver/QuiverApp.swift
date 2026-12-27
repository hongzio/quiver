import AppKit
import Combine
import SwiftUI

/// SwiftUI App 의 Settings 장면은 앱을 앞으로 가져올 때 빈 "Quiver Settings" 창을 띄워서,
/// 메뉴바 아이콘과 창을 모두 AppKit 으로 만들고 앱도 AppKit 으로 시작한다
@main
enum QuiverMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.mainMenu = editMenu()
        withExtendedLifetime(delegate) { app.run() }
    }

    /// 메뉴는 보이지 않지만, 있어야 검색창에서 ⌘C·⌘V·⌘A·⌘Z 가 동작한다
    @MainActor private static func editMenu() -> NSMenu {
        let main = NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(NSMenuItem())
        main.addItem(item)
        return main
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    @MainActor lazy var awake = AwakeController()
    @MainActor lazy var clipboard = ClipboardController()
    @MainActor lazy var menuBar = MenuBarController()
    @MainActor lazy var launcher = LauncherController()
    @MainActor lazy var input = InputController()
    @MainActor lazy var permissions = PermissionsController(awake: awake)
    @MainActor private var clipboardPanel: ClipboardPanel?
    @MainActor private let searchPanel = SearchPanel()
    @MainActor private var statusItem: NSStatusItem?
    @MainActor private let popover = NSPopover()
    private var awakeObserver: AnyCancellable?

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        // Quiver 아이콘을 다른 아이콘보다 먼저 만들어 예전 자리(Item-0)를 이어받는다
        setUpStatusItem()
        awake.start()
        clipboard.start()
        menuBar.start()
        launcher.onSearch = { [weak self] in self?.searchPanel.toggle() }
        launcher.start()
        input.start()
        clipboardPanel = ClipboardPanel(controller: clipboard)
        // 필요한 권한은 처음 실행할 때 한 번에 묻는다. 메뉴바 아이콘이 먼저 뜨도록 실행이 끝난 뒤에 연다
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                permissions.requestOnFirstLaunch()
                searchPanel.warmUp()
            }
        }
    }

    /// SwiftUI MenuBarExtra 창은 내용 높이가 바뀌면 아래쪽 기준으로 줄어 메뉴바에서 떨어진다.
    /// 팝오버는 크기가 바뀌어도 아이콘에 붙어 있다
    @MainActor private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        updateIcon()
        awakeObserver = awake.objectWillChange.sink { [weak self] _ in
            // objectWillChange 는 값이 바뀌기 전에 오므로 다음 차례에 읽는다
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.updateIcon() } }
        }
    }

    @MainActor private func updateIcon() {
        statusItem?.button?.image = QuiverIcon.image
        // 잠자기 방지가 꺼져 있으면 아이콘을 흐리게 한다
        statusItem?.button?.appearsDisabled = !awake.isActive
    }

    @MainActor @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // 열 때마다 새로 만들어 각 탭이 최신 상태를 읽게 한다
        permissions.refresh()
        let controller = NSHostingController(rootView: RootView(awake: awake, clipboard: clipboard, menuBar: menuBar, launcher: launcher, input: input, permissions: permissions))
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        // 검색창 등에 입력할 수 있게 앱을 앞으로 가져온다
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// 닫혀 있는 동안 SwiftUI 화면을 들고 있지 않는다. 열 때마다 새로 만든다
    nonisolated func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            popover.contentViewController = nil
            MemoryRelief.later()
        }
    }

    @MainActor func applicationWillTerminate(_ notification: Notification) {
        awake.shutdown()
        clipboard.shutdown()
        menuBar.shutdown()
        launcher.shutdown()
        input.shutdown()
    }
}

private struct RootView: View {
    enum Tab: String { case awake, clipboard, menuBar, launcher, input, permissions }

    @ObservedObject var awake: AwakeController
    @ObservedObject var clipboard: ClipboardController
    @ObservedObject var menuBar: MenuBarController
    @ObservedObject var launcher: LauncherController
    @ObservedObject var input: InputController
    @ObservedObject var permissions: PermissionsController
    @AppStorage("menuTab") private var tab = Tab.awake

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("잠자기").tag(Tab.awake)
                Text("클립보드").tag(Tab.clipboard)
                Text("메뉴바").tag(Tab.menuBar)
                Text("단축키").tag(Tab.launcher)
                Text("입력").tag(Tab.input)
                // 빠진 권한이 있으면 탭 이름에 표시한다
                Text(permissions.missingCount == 0 ? "권한" : "권한 ⚠︎").tag(Tab.permissions)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top])

            switch tab {
            case .awake:
                AwakeView(controller: awake)
            case .clipboard:
                ClipboardMenuView(controller: clipboard)
                    .padding()
                    .frame(width: 280)
            case .menuBar:
                MenuBarView(controller: menuBar)
                    .padding()
                    .frame(width: 280)
            case .launcher:
                LauncherView(controller: launcher)
                    .padding()
                    .frame(width: 280)
            case .input:
                // 키 이름이 잘리지 않게 넓힌다. 탭 막대가 이보다 넓어서 창 크기는 그대로다
                InputView(controller: input)
                    .padding()
                    .frame(width: 400)
            case .permissions:
                PermissionsView(controller: permissions)
                    .padding()
                    .frame(width: 280)
            }
        }
    }
}
