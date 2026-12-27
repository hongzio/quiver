import SwiftUI

struct PermissionsView: View {
    @ObservedObject var controller: PermissionsController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("권한").font(.headline)
            Text(controller.missingCount == 0 ? "모든 기능을 쓸 수 있어요." : "빠진 권한이 있으면 그 기능만 동작하지 않아요.")
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach(PermissionsController.Kind.allCases) { kind in
                Row(kind: kind, isGranted: controller.granted.contains(kind),
                    request: { controller.request(kind) },
                    remove: kind == .admin ? { controller.removeAdmin() } : nil)
            }

            Text("시스템 설정에서 켠 뒤에도 그대로면 Quiver 를 다시 실행해 주세요.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()
            Button("Quiver 종료") { NSApplication.shared.terminate(nil) }
        }
        .onAppear { controller.watch(true) }
        .onDisappear { controller.watch(false) }
    }
}

private struct Row: View {
    let kind: PermissionsController.Kind
    let isGranted: Bool
    let request: () -> Void
    let remove: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(isGranted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(purpose)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !isGranted {
                Button(kind == .admin ? "설치" : "열기", action: request)
            } else if let remove {
                Button("제거", action: remove)
            }
        }
    }

    private var title: String {
        switch kind {
        case .admin: "관리자 권한"
        case .accessibility: "손쉬운 사용"
        case .fullDiskAccess: "전체 디스크 접근"
        }
    }

    private var purpose: String {
        switch kind {
        case .admin: "잠자기 방지 · 덮개를 닫아도 깨어 있기"
        case .accessibility: "클립보드 바로 붙여넣기 · 창 관리 · 스크롤 뒤집기"
        case .fullDiskAccess: "메뉴바 · 앱 아이콘 보임/숨김/끔"
        }
    }
}
