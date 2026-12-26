import ApplicationServices
import SwiftUI
import QuiverCore

struct LauncherView: View {
    enum Section: String { case search, apps, windows }

    @ObservedObject var controller: LauncherController
    @AppStorage("shortcutSection") private var section = Section.apps

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $section) {
                Text("런처").tag(Section.search)
                Text("앱 실행").tag(Section.apps)
                Text("창 관리").tag(Section.windows)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: section) { controller.stopRecording() }

            switch section {
            case .search: search
            case .apps: apps
            case .windows: windows
            }

            if let message = controller.message {
                Text(message).font(.caption).foregroundStyle(.red)
            } else if controller.recording != nil {
                Text("단축키를 누르세요. ⎋ 취소, ⌫ 지우기").font(.caption).foregroundStyle(.secondary)
            }

            switch section {
            case .search: Button("기본값으로") { controller.resetSearchShortcut() }
            case .apps: Button("앱 추가…") { controller.addApp() }
            case .windows: Button("기본값으로") { controller.resetWindowShortcuts() }
            }

            Divider()
            Button("Quiver 종료") { NSApplication.shared.terminate(nil) }
        }
        .onDisappear { controller.stopRecording() }
    }

    @ViewBuilder private var search: some View {
        Text("단축키를 누르면 화면 가운데에 검색창이 떠요. 앱 이름을 치고 ↩ 로 열어요. 한글 자판으로 친 영어 이름도 찾아요.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 6) {
            Text("앱 검색").frame(maxWidth: .infinity, alignment: .leading)
            ShortcutButton(target: .search, combo: controller.searchShortcut, controller: controller)
        }
    }

    @ViewBuilder private var windows: some View {
        Text("맨 앞 창을 화면 절반이나 전체로 맞추거나 다른 디스플레이로 옮겨요. 손쉬운 사용 권한이 필요해요.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if !AXIsProcessTrusted() {
            Text("권한 탭에서 손쉬운 사용을 켜 주세요").font(.caption).foregroundStyle(.orange)
        }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(controller.windowShortcuts.items) { item in
                HStack(spacing: 6) {
                    Text(item.action.title).frame(maxWidth: .infinity, alignment: .leading)
                    ShortcutButton(target: .window(item.action), combo: item.combo, controller: controller)
                }
            }
        }
    }

    @ViewBuilder private var apps: some View {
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
    }
}

/// 단축키를 보여 주고, 누르면 새 단축키를 입력받는다
private struct ShortcutButton: View {
    let target: LauncherController.Target
    let combo: KeyCombo?
    @ObservedObject var controller: LauncherController

    private var isRecording: Bool { controller.recording == target }

    var body: some View {
        HStack(spacing: 4) {
            if controller.failed.contains(target) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("다른 앱이 이미 쓰고 있어 등록하지 못했어요")
            }
            Button {
                isRecording ? controller.stopRecording() : controller.startRecording(target)
            } label: {
                Text(isRecording ? "입력…" : combo?.display ?? "단축키 설정")
                    .monospacedDigit()
                    .frame(minWidth: 56)
            }
            .tint(isRecording ? .accentColor : nil)
        }
    }
}

private struct ShortcutRow: View {
    let item: AppShortcut
    @ObservedObject var controller: LauncherController

    var body: some View {
        HStack(spacing: 6) {
            if let icon = MenuBarController.icon(of: item.bundleID) {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            }
            Text(MenuBarController.name(of: item.bundleID))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            ShortcutButton(target: .app(item.bundleID), combo: item.combo, controller: controller)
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
