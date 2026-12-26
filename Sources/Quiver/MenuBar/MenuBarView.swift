import SwiftUI
import QuiverCore

struct MenuBarView: View {
    @ObservedObject var controller: MenuBarController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("메뉴 막대 아이콘").font(.headline)
            Text("숨김으로 둔 앱은 메뉴바의 ‹ 아이콘을 누를 때만 보여요. 시스템 설정 > 메뉴 막대와 같은 설정이라 앱 단위로 바뀌어요.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(controller.apps) { app in
                        AppRow(app: app, mode: controller.mode(of: app)) { controller.setMode($0, for: app) }
                    }
                }
            }
            .frame(maxHeight: 300)

            Toggle("펼친 뒤 10초 후 자동으로 숨기기", isOn: $controller.autoCollapse)

            Divider()
            Button("Quiver 종료") { NSApplication.shared.terminate(nil) }
        }
        .onAppear { controller.loadApps() }
    }
}

private struct AppRow: View {
    let app: MenuBarApp
    let mode: MenuBarMode
    let setMode: (MenuBarMode) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let icon = MenuBarController.icon(of: app.bundleID) {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            }
            Text(MenuBarController.name(of: app.bundleID))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Picker("", selection: Binding(get: { mode }, set: setMode)) {
                Text("보임").tag(MenuBarMode.visible)
                Text("숨김").tag(MenuBarMode.hidden)
                Text("끔").tag(MenuBarMode.off)
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}
