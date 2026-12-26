import XCTest
@testable import QuiverCore

final class SearchTests: XCTestCase {
    private let apps = [
        AppEntry(name: "Visual Studio Code", path: "/A/Visual Studio Code.app"),
        AppEntry(name: "Safari", path: "/A/Safari.app"),
        AppEntry(name: "Slack", path: "/A/Slack.app"),
        AppEntry(name: "Google Chrome", path: "/A/Google Chrome.app"),
        AppEntry(name: "계산기", keywords: ["Calculator"], path: "/S/Calculator.app"),
        AppEntry(name: "GarageBand", path: "/A/GarageBand.app"),
    ]

    private func names(_ query: String, launches: [String: Int] = [:]) -> [String] {
        AppSearch.rank(apps, query: query, launches: launches).map(\.name)
    }

    func testPrefixBeatsWordBeatsInitialsBeatsSubstringBeatsScattered() {
        XCTAssertEqual(AppSearch.score("saf", in: "Safari"), 900)
        XCTAssertEqual(AppSearch.score("chr", in: "Google Chrome"), 800)
        XCTAssertEqual(AppSearch.score("band", in: "GarageBand"), 800)
        XCTAssertEqual(AppSearch.score("vsc", in: "Visual Studio Code"), 700)
        XCTAssertEqual(AppSearch.score("fari", in: "Safari"), 600)
        XCTAssertEqual(AppSearch.score("sfr", in: "Safari"), 300)
        XCTAssertNil(AppSearch.score("xyz", in: "Safari"))
        XCTAssertEqual(AppSearch.score("SAFARI", in: "safari"), 1000)
    }

    func testRankOrdersByScoreThenShorterName() {
        XCTAssertEqual(names("s"), ["Slack", "Safari", "Visual Studio Code"])
        XCTAssertEqual(names("chrome"), ["Google Chrome"])
        XCTAssertEqual(names(" vsc "), ["Visual Studio Code"])
    }

    func testKeywordsAndKoreanNames() {
        XCTAssertEqual(names("calc"), ["계산기"])
        XCTAssertEqual(names("계산"), ["계산기"])
    }

    func testFrequentlyLaunchedAppsComeFirstWithinATier() {
        XCTAssertEqual(names("s", launches: ["/A/Safari.app": 3]), ["Safari", "Slack", "Visual Studio Code"])
        // 등급을 넘지는 않는다
        XCTAssertEqual(names("sl", launches: ["/A/Visual Studio Code.app": 100]).first, "Slack")
    }

    func testEmptyQueryShowsNothing() {
        XCTAssertEqual(names(""), [])
        XCTAssertEqual(names("  ", launches: ["/A/Slack.app": 2, "/A/Safari.app": 5]), [])
    }

    func testKoreanKeyboardFallback() {
        XCTAssertEqual(KoreanKeyboard.latin("초개ㅡㄷ"), "chrome")
        XCTAssertEqual(KoreanKeyboard.latin("ㄴㅣㅁ차"), "slack")
        XCTAssertEqual(KoreanKeyboard.latin("ㄴ"), "s")
        XCTAssertNil(KoreanKeyboard.latin("chrome"))
        XCTAssertEqual(names("초개ㅡㄷ"), ["Google Chrome"])
    }

    func testWords() {
        XCTAssertEqual(AppSearch.words(of: "GarageBand"), ["garage", "band"])
        XCTAssertEqual(AppSearch.words(of: "Visual Studio Code"), ["visual", "studio", "code"])
        XCTAssertEqual(AppSearch.words(of: "1Password 7"), ["1password", "7"])
        XCTAssertEqual(AppSearch.words(of: "iTerm"), ["i", "term"])
    }
}
