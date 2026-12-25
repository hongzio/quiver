import XCTest
@testable import QuiverCore

final class ClipboardTests: XCTestCase {
    private func text(_ value: String, at seconds: TimeInterval = 0) -> ClipItem {
        ClipItem(content: .text(value), date: Date(timeIntervalSince1970: seconds))
    }

    func testNewestFirst() {
        var history = ClipHistory()
        history.add(text("a"))
        history.add(text("b"))
        XCTAssertEqual(history.items.map(\.preview), ["b", "a"])
    }

    func testDuplicateMovesToTopKeepingID() {
        var history = ClipHistory()
        let first = text("a", at: 1)
        history.add(first)
        history.add(text("b", at: 2))
        history.add(text("a", at: 3))
        XCTAssertEqual(history.items.map(\.preview), ["a", "b"])
        XCTAssertEqual(history.items[0].id, first.id)
        XCTAssertEqual(history.items[0].date, Date(timeIntervalSince1970: 3))
    }

    func testDuplicateImageIsNotEvicted() {
        var history = ClipHistory(limit: 2)
        history.add(ClipItem(content: .image(file: "x.png", width: 1, height: 1)))
        history.add(text("b"))
        // 같은 이미지가 다시 들어와도 파일을 지우라고 돌려주지 않는다
        XCTAssertEqual(history.add(ClipItem(content: .image(file: "x.png", width: 1, height: 1))), [])
        XCTAssertEqual(history.items.count, 2)
    }

    func testLimitEvictsOldest() {
        var history = ClipHistory(limit: 2)
        let oldest = text("a")
        history.add(oldest)
        history.add(text("b"))
        XCTAssertEqual(history.add(text("c")), [oldest])
        XCTAssertEqual(history.items.map(\.preview), ["c", "b"])
    }

    func testRemove() {
        var history = ClipHistory()
        let item = text("a")
        history.add(item)
        XCTAssertEqual(history.remove(id: item.id), item)
        XCTAssertNil(history.remove(id: item.id))
        XCTAssertTrue(history.items.isEmpty)
    }

    func testSearchIgnoresCaseAndImages() {
        var history = ClipHistory()
        history.add(text("Hello World"))
        history.add(ClipItem(content: .image(file: "x.png", width: 1, height: 1)))
        history.add(text("bye"))
        XCTAssertEqual(history.search("hello").map(\.preview), ["Hello World"])
        XCTAssertEqual(history.search("  ").count, 3)
    }

    func testPreviewIsOneLine() {
        XCTAssertEqual(text("  a\n\n b\tc  ").preview, "a b c")
        XCTAssertEqual(ClipItem(content: .image(file: "x", width: 640, height: 480)).preview, "이미지 640×480")
        XCTAssertTrue(text(String(repeating: "x", count: 300)).preview.hasSuffix("…"))
    }

    func testCodableRoundTrip() throws {
        var history = ClipHistory(limit: 5)
        history.add(text("a"))
        history.add(ClipItem(content: .image(file: "x.png", width: 2, height: 3)))
        let decoded = try JSONDecoder().decode(ClipHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(decoded, history)
    }

    func testCapture() {
        XCTAssertEqual(ClipCapture.decide(types: ["public.utf8-plain-text"], text: "hi"), .text)
        XCTAssertEqual(ClipCapture.decide(types: ["public.utf8-plain-text"], text: " \n"), .skip)
        // 문서 앱이 함께 넣는 미리보기 이미지보다 텍스트가 먼저
        XCTAssertEqual(ClipCapture.decide(types: ["public.utf8-plain-text", "public.tiff"], text: "hi"), .text)
        XCTAssertEqual(ClipCapture.decide(types: ["public.png"], text: nil), .image)
        XCTAssertEqual(ClipCapture.decide(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], text: "pw"), .skip)
        XCTAssertEqual(ClipCapture.decide(types: ["public.file-url", "public.utf8-plain-text", "public.tiff"], text: "a.txt"), .skip)
        XCTAssertEqual(ClipCapture.decide(types: ["public.html"], text: nil), .skip)
        // Snapzy 같은 캡처 앱: 저장한 파일 경로와 이미지만 넣는다
        XCTAssertEqual(ClipCapture.decide(types: ["public.file-url", "public.png", "public.tiff"], text: nil), .image)
        XCTAssertEqual(ClipCapture.decide(types: ["public.file-url"], text: nil), .skip)
    }
}
