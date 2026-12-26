import Darwin
import Foundation

/// 창을 닫은 뒤 malloc 이 들고 있는 빈 페이지를 운영체제에 돌려준다
enum MemoryRelief {
    @MainActor private static var pending = false

    /// 닫히는 애니메이션과 해제가 끝난 뒤 한 번만 한다
    @MainActor static func later() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated { pending = false }
            DispatchQueue.global(qos: .background).async { malloc_zone_pressure_relief(nil, 0) }
        }
    }
}
