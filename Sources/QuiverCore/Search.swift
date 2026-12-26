import Foundation

/// 검색할 수 있는 앱 하나. name 은 보이는 이름(한국어 이름 등), keywords 는 영어 파일 이름처럼 같이 찾을 이름
public struct AppEntry: Equatable, Hashable, Identifiable {
    public var name: String
    public var keywords: [String]
    public var path: String
    public var id: String { path }

    public init(name: String, keywords: [String] = [], path: String) {
        self.name = name
        self.keywords = keywords
        self.path = path
    }
}

/// 런처의 앱 검색. 앞에서부터 맞는 이름, 낱말 앞부분, 머리글자, 중간에 든 글자, 띄엄띄엄 든 글자 순으로 앞에 둔다
public enum AppSearch {
    /// 런처를 여는 기본 단축키 ⌥Space
    public static let defaultCombo = KeyCombo(keyCode: 49, modifiers: KeyCombo.option)

    public static func rank(_ apps: [AppEntry], query: String, launches: [String: Int] = [:], limit: Int = 9) -> [AppEntry] {
        SearchIndex(apps).rank(query, launches: launches, limit: limit)
    }

    /// 맞지 않으면 nil. 등급 사이 간격(100)이 실행 횟수 가산점(최대 80)보다 크다
    public static func score(_ query: String, in text: String) -> Int? {
        SearchKey(text).score(query.lowercased())
    }

    /// 띄어쓰기·기호와 낱말 사이 대문자(GarageBand → garage, band)로 나눈 소문자 낱말
    static func words(of text: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previous: Character?
        for character in text {
            if !character.isLetter && !character.isNumber {
                if !current.isEmpty { words.append(current) }
                current = ""
            } else {
                if character.isUppercase, let previous, previous.isLowercase, !current.isEmpty {
                    words.append(current)
                    current = ""
                }
                current.append(character)
            }
            previous = character
        }
        if !current.isEmpty { words.append(current) }
        return words.map { $0.lowercased() }
    }

}

/// 이름 하나를 찾기 좋게 미리 바꿔 둔 것. 글자를 칠 때마다 소문자 변환과 낱말 나누기를 하지 않는다
struct SearchKey {
    let lower: String
    let words: [String]
    let initials: String

    init(_ text: String) {
        lower = text.lowercased()
        words = AppSearch.words(of: text)
        initials = String(words.compactMap(\.first))
    }

    /// query 는 소문자여야 한다
    func score(_ query: String) -> Int? {
        guard !query.isEmpty, !lower.isEmpty else { return nil }
        if lower == query { return 1000 }
        if lower.hasPrefix(query) { return 900 }
        if words.dropFirst().contains(where: { $0.hasPrefix(query) }) { return 800 }
        // "vsc" → Visual Studio Code
        if query.count > 1, initials.hasPrefix(query) { return 700 }
        if lower.contains(query) { return 600 }
        if isSubsequence(query) { return 300 }
        return nil
    }

    private func isSubsequence(_ query: String) -> Bool {
        var rest = Substring(lower)
        for character in query {
            guard let index = rest.firstIndex(of: character) else { return false }
            rest = rest[rest.index(after: index)...]
        }
        return true
    }
}

/// 앱 목록을 한 번 바꿔 두고 여러 번 찾는다. 목록을 새로 읽을 때만 만든다
public struct SearchIndex {
    public let apps: [AppEntry]
    private let keys: [[SearchKey]]

    public init(_ apps: [AppEntry] = []) {
        self.apps = apps
        keys = apps.map { ([$0.name] + $0.keywords).map(SearchKey.init) }
    }

    /// launches 는 앱 경로별 실행 횟수. 같은 등급 안에서 자주 연 앱을 앞에 둔다. 검색어가 비어 있으면 아무것도 없다
    public func rank(_ query: String, launches: [String: Int] = [:], limit: Int = 9) -> [AppEntry] {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return [] }
        // 한글 자판 상태로 영어 이름을 친 경우도 찾는다
        let queries = [query] + [KoreanKeyboard.latin(query)].compactMap { $0 }
        var scored: [(index: Int, score: Int)] = []
        for (index, keys) in keys.enumerated() {
            var best: Int?
            for key in keys {
                for query in queries {
                    if let score = key.score(query), score > (best ?? 0) { best = score }
                }
            }
            guard let best else { continue }
            scored.append((index, best + min(launches[apps[index].path, default: 0], 20) * 4))
        }
        scored.sort {
            let a = apps[$0.index].name, b = apps[$1.index].name
            return ($0.score, b.count, b) > ($1.score, a.count, a)
        }
        return scored.prefix(limit).map { apps[$0.index] }
    }
}

/// 두벌식 자판에서 친 한글을 같은 자리의 영어 글자로 바꾼다. "초개ㅡㄷ" → "chrome"
public enum KoreanKeyboard {
    /// 한글이 없으면 nil
    public static func latin(_ text: String) -> String? {
        var result = ""
        var changed = false
        for scalar in text.unicodeScalars {
            let value = Int(scalar.value)
            if (0xAC00...0xD7A3).contains(value) {
                let index = value - 0xAC00
                result += initials[index / 588] + medials[(index % 588) / 28] + finals[index % 28]
                changed = true
            } else if (0x3131...0x314E).contains(value) {
                result += consonants[value - 0x3131]
                changed = true
            } else if (0x314F...0x3163).contains(value) {
                result += medials[value - 0x314F]
                changed = true
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return changed ? result.lowercased() : nil
    }

    private static let initials = ["r", "R", "s", "e", "E", "f", "a", "q", "Q", "t", "T", "d", "w", "W", "c", "z", "x", "v", "g"]
    private static let medials = ["k", "o", "i", "O", "j", "p", "u", "P", "h", "hk", "ho", "hl", "y", "n", "nj", "np", "nl", "b", "m", "ml", "l"]
    private static let finals = ["", "r", "R", "rt", "s", "sw", "sg", "e", "f", "fr", "fa", "fq", "ft", "fx", "fv", "fg",
                                 "a", "q", "qt", "t", "T", "d", "w", "c", "z", "x", "v", "g"]
    /// ㄱ(U+3131) 부터 ㅎ(U+314E) 까지, 겹받침 포함
    private static let consonants = ["r", "R", "rt", "s", "sw", "sg", "e", "E", "f", "fr", "fa", "fq", "ft", "fx", "fv", "fg",
                                     "a", "q", "Q", "qt", "t", "T", "d", "w", "W", "c", "z", "x", "v", "g"]
}
