import SwiftUI
import QuiverCore

struct AwakeView: View {
    @ObservedObject var controller: AwakeController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("잠자기 방지", isOn: $controller.settings.isEnabled)
                .font(.headline)
            Text(status).font(.caption).foregroundStyle(.secondary)

            ProfileSection(title: "충전 중", profile: $controller.settings.onAC)
            ProfileSection(title: "배터리 사용 중", profile: $controller.settings.onBattery)

            Stepper("배터리 \(controller.settings.batteryMinimum)% 이하면 해제",
                    value: $controller.settings.batteryMinimum, in: 5...80, step: 5)

            if controller.needsPermission {
                Text("덮개 닫힘 방지에는 관리자 권한이 한 번 필요해요.")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("권한 설치") { controller.installRule() }
            }

            Divider()
            Toggle("로그인 시 실행", isOn: Binding(get: { controller.launchAtLogin }, set: controller.setLaunchAtLogin))
            if controller.isRuleInstalled {
                Button("권한 제거") { controller.removeRule() }
            }
            Button("Quiver 종료") { NSApplication.shared.terminate(nil) }
        }
        .padding()
        .frame(width: 280)
        .onAppear { controller.refresh() }
    }

    private var status: String {
        let source = controller.state.isOnAC ? "충전기 연결" : "배터리"
        let battery = controller.state.batteryPercent.map { " \($0)%" } ?? ""
        let result: String
        switch controller.plan.limit {
        case .lowBattery: result = "배터리 부족으로 해제됨"
        case .overheating: result = "발열로 덮개 닫힘 방지 해제됨"
        case nil: result = controller.isActive ? "잠자기 방지 중" : "평소대로 잠자기"
        }
        return "\(source)\(battery) · \(result)"
    }
}

private struct ProfileSection: View {
    let title: String
    @Binding var profile: PowerProfile

    var body: some View {
        GroupBox(title) {
            VStack(alignment: .leading) {
                Toggle("잠자기 방지 (화면 잠금 중에도)", isOn: $profile.preventSleep)
                Group {
                    Toggle("덮개를 닫아도 방지", isOn: $profile.preventLidSleep)
                    Toggle("화면 켜 두기", isOn: $profile.keepDisplayOn)
                }
                .disabled(!profile.preventSleep)
                .padding(.leading, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
