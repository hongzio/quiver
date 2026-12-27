import Foundation

/// 런처의 네이버 영어사전. "dic" 을 쳐서 들어가면 글자마다 자동완성을 받아 보여 주고, 고르면 브라우저로 사전을 연다
public enum NaverDictionary {
    /// 런처 검색에 섞이는 사전 명령. 이 경로로 앱과 구분한다
    public static let command = AppEntry(name: "네이버 사전",
                                         keywords: ["dic", "dictionary", "naver dictionary", "사전", "영어사전"],
                                         path: "quiver:naver-dictionary")

    /// 검색어 앞에 붙여 바로 사전으로 들어가는 말. "dic apple"
    public static let keyword = "dic"

    public struct Suggestion: Equatable {
        public var word: String
        public var meaning: String

        public init(word: String, meaning: String) {
            self.word = word
            self.meaning = meaning
        }
    }

    /// 사전 검색 결과 페이지
    public static func searchURL(_ word: String) -> URL {
        URL(string: "https://en.dict.naver.com/#/search?query=\(encode(word))&range=all")!
    }

    /// 자동완성 요청 주소
    public static func suggestionsURL(_ query: String) -> URL {
        URL(string: "https://ac-dict.naver.com/enko/ac?st=11&r_lt=11&q=\(encode(query))")!
    }

    /// 자동완성 응답에서 낱말과 뜻을 꺼낸다. items 의 첫 묶음은 앞에서부터 맞는 말, 둘째 묶음은 중간에 든 말이다.
    /// 한 줄은 [[낱말], [""], [뜻]] 꼴
    public static func parse(_ data: Data) -> [Suggestion] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let groups = json["items"] as? [[Any]] else { return [] }
        var seen = Set<String>()
        var suggestions: [Suggestion] = []
        for group in groups {
            for item in group {
                guard let fields = item as? [[String]], fields.count >= 3,
                      let word = fields[0].first, !word.isEmpty, seen.insert(word).inserted else { continue }
                suggestions.append(Suggestion(word: word, meaning: fields[2].first ?? ""))
            }
        }
        return suggestions
    }

    /// "dic apple" 처럼 사전 말로 시작하면 뒤의 검색어를, 아니면 nil
    public static func inlineQuery(_ query: String) -> String? {
        let prefix = keyword + " "
        guard query.lowercased().hasPrefix(prefix) else { return nil }
        return String(query.dropFirst(prefix.count))
    }

    /// 주소의 쿼리 값으로 넣을 수 있게 영문·숫자 말고는 모두 바꾼다
    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? text
    }
}
