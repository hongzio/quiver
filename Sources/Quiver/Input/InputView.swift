import ApplicationServices
import SwiftUI
import QuiverCore

struct InputView: View {
    @ObservedObject var controller: InputController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("키 매핑").font(.headline)
            Text("키 하나를 다른 키로 바꿔요. 키보드별 설정이 모든 키보드 설정보다 앞서요. 권한은 필요 없어요.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if controller.isKarabinerRunning {
                Text("Karabiner-Elements 가 켜져 있으면 키 매핑이 먹지 않고 스크롤이 두 번 뒤집혀요. Karabiner 를 꺼 주세요.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MappingSection(title: "모든 키보드", subtitle: nil, keyboard: nil,
                                   mappings: controller.settings.common, controller: controller)
                    ForEach(keyboardIDs, id: \.self) { id in
                        MappingSection(title: controller.name(of: id),
                                       subtitle: controller.isConnected(id) ? nil : "연결 안 됨",
                                       keyboard: id,
                                       mappings: controller.settings.profile(for: id)?.mappings ?? [],
                                       controller: controller)
                    }
                }
            }
            .frame(maxHeight: 340)

            Divider()
            Toggle("마우스 휠 스크롤 방향 반대로", isOn: $controller.flipsWheel)
            Text("트랙패드와 Magic Mouse 는 그대로 두고 휠 마우스만 뒤집어요. 손쉬운 사용 권한이 필요해요.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if controller.flipsWheel && !AXIsProcessTrusted() {
                Text("권한 탭에서 손쉬운 사용을 켜 주세요").font(.caption).foregroundStyle(.orange)
            }

            if let message = controller.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            Button("Quiver 종료") { NSApplication.shared.terminate(nil) }
        }
        .onAppear { controller.refresh() }
    }

    /// 연결된 키보드와, 연결되지 않았어도 설정이 있는 키보드
    private var keyboardIDs: [KeyboardID] {
        let connected = controller.keyboards.map(\.id)
        return connected + controller.settings.keyboards.map(\.keyboard).filter { !connected.contains($0) }
    }
}

private struct MappingSection: View {
    let title: String
    let subtitle: String?
    let keyboard: KeyboardID?
    let mappings: [KeyMapping]
    @ObservedObject var controller: InputController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).fontWeight(.semibold).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let keyboard, subtitle != nil {
                    Button("지우기") { controller.removeKeyboard(keyboard) }
                        .controlSize(.small)
                }
                Button {
                    controller.addMapping(keyboard: keyboard)
                } label: {
                    Image(systemName: "plus")
                }
                .controlSize(.small)
                .disabled(mappings.count >= RemapKey.allCases.count)
                .help("매핑 추가")
            }
            if mappings.isEmpty {
                Text(keyboard == nil ? "없음" : "모든 키보드 설정을 따라요")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(mappings, id: \.from) { mapping in
                HStack(spacing: 4) {
                    KeyPicker(selection: mapping.from, choices: RemapKey.allCases.filter { key in
                        key == mapping.from || !mappings.contains { $0.from == key }
                    }) { from in
                        controller.set(nil, from: mapping.from, keyboard: keyboard)
                        controller.set(mapping.to, from: from, keyboard: keyboard)
                    }
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    KeyPicker(selection: mapping.to, choices: RemapKey.allCases) { to in
                        controller.set(to, from: mapping.from, keyboard: keyboard)
                    }
                    Button {
                        controller.set(nil, from: mapping.from, keyboard: keyboard)
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("매핑 지우기")
                }
            }
        }
    }
}

private struct KeyPicker: View {
    let selection: RemapKey
    let choices: [RemapKey]
    let onChange: (RemapKey) -> Void

    var body: some View {
        Picker("", selection: Binding(get: { selection }, set: onChange)) {
            ForEach(choices) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .frame(maxWidth: .infinity)
    }
}
