import AppKit

/// 메뉴바에 놓는 활과 화살 아이콘.
/// Lucide "bow-arrow" (ISC License, Copyright (c) Lucide Contributors) — https://lucide.dev/icons/bow-arrow
enum QuiverIcon {
    private static let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24"><path fill="none" stroke="black" stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M17 3h4v4m-2.425 4.082a13 13 0 0 1 1.048 9.027a1.17 1.17 0 0 1-1.914.597L14 17m-7-7L3.29 6.29a1.17 1.17 0 0 1 .6-1.91a13 13 0 0 1 9.03 1.05M7 14a1.7 1.7 0 0 0-1.207.5l-2.646 2.646A.5.5 0 0 0 3.5 18H5a1 1 0 0 1 1 1v1.5a.5.5 0 0 0 .854.354L9.5 18.207A1.7 1.7 0 0 0 10 17v-2a1 1 0 0 0-1-1zm2.707.293L21 3"/></svg>
    """

    static let image: NSImage = {
        // SVG 를 못 읽는 일은 없겠지만, 그래도 빈 아이콘이 되지 않게 시스템 심볼로 대신한다
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage(systemSymbolName: "scope", accessibilityDescription: nil) ?? NSImage()
        image.size = NSSize(width: 18, height: 18)
        // 템플릿이어야 메뉴바 밝기·강조색에 맞춰 칠해진다
        image.isTemplate = true
        image.accessibilityDescription = "Quiver"
        return image
    }()
}
