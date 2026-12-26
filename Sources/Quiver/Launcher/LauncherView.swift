import SwiftUI
import QuiverCore

struct LauncherView: View {
    @ObservedObject var controller: LauncherController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("앱 단축키").font(.headline)
            Text("단축키를 누르면 앱을 열거나 앞으로 가져와요. 이미 맨 앞에 있으면 숨겨요.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if controller.shortcuts.items.isEmpty {
                Text("아직 추가한 앱이 없어요")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(controller.shortcuts.items) { item in
                            ShortcutRow(item: item, controller: controller)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }

            if let message = controller.message {
                Text(message).font(.caption).foregroundStyle(.red)
            } else if controller.recording != nil {
                Text("단축키를 누르세요. ⎋ 취소, ⌫ 지우기").font(.caption).foregroundStyle(.secondary)
            }

            Button("앱 추가…") { controller.addApp() }

            Divider()
            Button("Quiver 종료") { NSApplication.shared.terminate(nil) }
        }
        .onDisappear { controller.stopRecording() }
    }
}

private struct ShortcutRow: View {
    let item: AppShortcut
    @ObservedObject var controller: LauncherController

    private var isRecording: Bool { controller.recording == item.bundleID }

    var body: some View {
        HStack(spacing: 6) {
            if let icon = MenuBarController.icon(of: item.bundleID) {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            }
            Text(MenuBarController.name(of: item.bundleID))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if controller.failed.contains(item.bundleID) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("다른 앱이 이미 쓰고 있어 등록하지 못했어요")
            }
            Button {
                isRecording ? controller.stopRecording() : controller.startRecording(item.bundleID)
            } label: {
                Text(isRecording ? "입력…" : item.combo?.display ?? "단축키 설정")
                    .monospacedDigit()
                    .frame(minWidth: 56)
            }
            .tint(isRecording ? .accentColor : nil)
            Button {
                controller.remove(item.bundleID)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("목록에서 빼기")
        }
    }
}
