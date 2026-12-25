import SwiftUI
import QuiverCore

/// 메뉴바 창의 클립보드 탭. 여기서 고르면 복사만 한다 (붙여넣을 앱이 앞에 없으므로)
struct ClipboardMenuView: View {
    @ObservedObject var controller: ClipboardController
    @StateObject private var state = ClipboardListState()
    @StateObject private var status = MenuStatus()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ClipboardListView(controller: controller, state: state) { item in
                controller.copy(item)
                status.copied = true
            }
            .frame(height: 320)

            Text(!status.copied ? "⌘⇧V 로 어디서든 열고 바로 붙여넣기" : "복사했어요")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !status.canPaste {
                Text("바로 붙여넣으려면 손쉬운 사용 권한이 필요해요.")
                    .font(.caption)
                    .foregroundStyle(.red)
                Button("권한 열기") {
                    status.canPaste = ClipboardController.canPaste(prompt: true)
                }
            }

            Divider()
            HStack {
                Button("기록 지우기") { controller.clear() }
                    .disabled(controller.history.items.isEmpty)
                Spacer()
                Button("Quiver 종료") { NSApplication.shared.terminate(nil) }
            }
        }
        .onAppear {
            status.copied = false
            status.canPaste = ClipboardController.canPaste(prompt: false)
        }
    }
}

@MainActor
private final class MenuStatus: ObservableObject {
    @Published var copied = false
    @Published var canPaste = ClipboardController.canPaste(prompt: false)
}
