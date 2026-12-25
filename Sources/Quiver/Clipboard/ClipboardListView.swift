import SwiftUI
import QuiverCore

/// 검색어와 선택 항목. 팝업에서는 키보드 처리를 위해 바깥에서 들고 있는다
@MainActor
final class ClipboardListState: ObservableObject {
    @Published var query = ""
    @Published var selection: UUID?
}

struct ClipboardListView: View {
    @ObservedObject var controller: ClipboardController
    @ObservedObject var state: ClipboardListState
    let onPick: (ClipItem) -> Void
    @FocusState private var searchFocused: Bool

    private var items: [ClipItem] { controller.history.search(state.query) }

    var body: some View {
        VStack(spacing: 8) {
            TextField("검색", text: $state.query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)

            if items.isEmpty {
                Text(controller.history.items.isEmpty ? "복사한 내용이 여기에 쌓여요" : "찾는 내용이 없어요")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                ClipRow(item: item, index: index, thumbnail: controller.thumbnail(for: item),
                                        isSelected: item.id == state.selection)
                                    .id(item.id)
                                    .onTapGesture { onPick(item) }
                                    .contextMenu {
                                        Button("삭제") { controller.remove(item) }
                                    }
                            }
                        }
                    }
                    .onChange(of: state.selection) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }
        }
        .onChange(of: state.query) {
            state.selection = items.first?.id
        }
        .onAppear {
            // 창이 키 윈도가 된 뒤에 포커스를 줘야 입력이 들어간다
            DispatchQueue.main.async { searchFocused = true }
        }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let thumbnail: NSImage?
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.preview)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(item.date, format: .relative(presentation: .named))
                    .font(.caption2)
                    .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
            }
            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .foregroundStyle(isSelected ? .white : .primary)
        .background(isSelected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }
}
