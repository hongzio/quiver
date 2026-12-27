import XCTest
@testable import QuiverCore

final class DictionaryTests: XCTestCase {
    func testParseKeepsOrderAndDropsDuplicates() {
        let json = """
        {"query":["appl"],"items":[
        [[["apple"],[""],["사과"]],[["apply"],[""],["신청하다, 지원하다"]]],
        [[["apple"],[""],["사과"]],[["topology appl"],[""],["위상기하학 응용"]]]
        ]}
        """
        XCTAssertEqual(NaverDictionary.parse(Data(json.utf8)), [
            .init(word: "apple", meaning: "사과"),
            .init(word: "apply", meaning: "신청하다, 지원하다"),
            .init(word: "topology appl", meaning: "위상기하학 응용"),
        ])
    }

    func testParseIgnoresBrokenResponses() {
        XCTAssertEqual(NaverDictionary.parse(Data("not json".utf8)), [])
        XCTAssertEqual(NaverDictionary.parse(Data(#"{"items":[[["x"]]]}"#.utf8)), [])
    }

    func testURLsEncodeTheQuery() {
        XCTAssertEqual(NaverDictionary.searchURL("apple pie").absoluteString,
                       "https://en.dict.naver.com/#/search?query=apple%20pie&range=all")
        XCTAssertEqual(NaverDictionary.suggestionsURL("사과&").absoluteString,
                       "https://ac-dict.naver.com/enko/ac?st=11&r_lt=11&q=%EC%82%AC%EA%B3%BC%26")
    }

    func testInlineQuery() {
        XCTAssertEqual(NaverDictionary.inlineQuery("dic apple"), "apple")
        XCTAssertEqual(NaverDictionary.inlineQuery("DIC "), "")
        XCTAssertNil(NaverDictionary.inlineQuery("dic"))
        XCTAssertNil(NaverDictionary.inlineQuery("discord"))
    }

    func testCommandIsFoundByKeyword() {
        let index = SearchIndex([AppEntry(name: "Discord", path: "/A/Discord.app"), NaverDictionary.command])
        XCTAssertEqual(index.rank("dic").first, NaverDictionary.command)
        XCTAssertEqual(index.rank("사전").first, NaverDictionary.command)
    }
}
