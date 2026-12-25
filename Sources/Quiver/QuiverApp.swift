import SwiftUI

@main
struct QuiverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            AwakeView(controller: appDelegate.awake)
        } label: {
            MenuBarIcon(controller: appDelegate.awake)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor lazy var awake = AwakeController()

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        awake.start()
    }

    @MainActor func applicationWillTerminate(_ notification: Notification) {
        awake.shutdown()
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var controller: AwakeController

    var body: some View {
        Image(systemName: controller.isActive ? "bolt.fill" : "bolt.slash")
    }
}
