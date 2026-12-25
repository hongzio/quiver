import SwiftUI

@main
struct QuiverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            RootView(awake: appDelegate.awake, clipboard: appDelegate.clipboard)
        } label: {
            MenuBarIcon(controller: appDelegate.awake)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor lazy var awake = AwakeController()
    @MainActor lazy var clipboard = ClipboardController()
    @MainActor private var clipboardPanel: ClipboardPanel?

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        awake.start()
        clipboard.start()
        clipboardPanel = ClipboardPanel(controller: clipboard)
        // 필요한 권한은 처음 실행할 때 한 번에 묻는다. 메뉴바 아이콘이 먼저 뜨도록 실행이 끝난 뒤에 연다
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                awake.requestPermissionOnFirstLaunch()
                clipboard.requestPermissionOnFirstLaunch()
            }
        }
    }

    @MainActor func applicationWillTerminate(_ notification: Notification) {
        awake.shutdown()
        clipboard.shutdown()
    }
}

private struct RootView: View {
    enum Tab: String { case awake, clipboard }

    @ObservedObject var awake: AwakeController
    @ObservedObject var clipboard: ClipboardController
    @AppStorage("menuTab") private var tab = Tab.awake

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("잠자기 방지").tag(Tab.awake)
                Text("클립보드").tag(Tab.clipboard)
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
            }
        }
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var controller: AwakeController

    var body: some View {
        Image(systemName: controller.isActive ? "bolt.fill" : "bolt.slash")
    }
}
