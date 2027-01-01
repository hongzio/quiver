import Foundation

/// 런처에 친 수식을 계산한다. 0.1+0.2 가 0.3 이 되도록 십진수로 계산한다.
/// 글자마다 부르므로 아직 덜 친 수식("12+3*", "(1+2")도 지금까지 친 만큼 계산한다
public enum Calculator {
    public struct Answer: Equatable {
        /// 천 단위 쉼표를 넣은 보이는 값
        public let display: String
        /// 복사할 값. 다른 곳에 붙여넣기 좋게 쉼표가 없다
        public let plain: String
    }

    /// 수식이 아니거나, 연산자 없이 숫자만 있거나, 계산할 수 없으면 nil
    public static func answer(_ text: String) -> Answer? {
        guard let value = evaluate(text) else { return nil }
        let plain = rounded(value).description
        return Answer(display: grouped(plain), plain: plain)
    }

    static func evaluate(_ text: String) -> Decimal? {
        // 길게 붙여넣은 괄호로 재귀가 깊어지지 않게 막는다
        guard text.count <= 200, var tokens = tokenize(text) else { return nil }
        if tokens.last == .equals { tokens.removeLast() }
        while let last = tokens.last, last.isUnfinished { tokens.removeLast() }
        var parser = Parser(tokens: tokens)
        // Decimal 이 정확히 담는 38자리를 넘으면 틀린 숫자를 보이느니 숨긴다
        guard let value = parser.sum(), parser.isAtEnd, parser.operations > 0,
              abs(value) < Decimal(sign: .plus, exponent: 38, significand: 1) else { return nil }
        return value
    }

    // MARK: 표시

    /// 1/3*3 이 0.999… 로 보이지 않게 유효숫자 15자리로 반올림한다. 정수는 그대로 둔다
    private static func rounded(_ value: Decimal) -> Decimal {
        let integerDigits = value.exponent + value.significand.description.count
        return round(value, scale: max(2, 15 - integerDigits), .plain)
    }

    private static func round(_ value: Decimal, scale: Int, _ mode: NSDecimalNumber.RoundingMode) -> Decimal {
        var value = value, result = Decimal()
        NSDecimalRound(&result, &value, scale, mode)
        return result
    }

    private static func grouped(_ plain: String) -> String {
        let parts = plain.split(separator: ".", maxSplits: 1)
        let negative = plain.hasPrefix("-")
        let digits = Array(negative ? parts[0].dropFirst() : parts[0])
        var result = negative ? "-" : ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { result += "," }
            result.append(digit)
        }
        return parts.count > 1 ? result + "." + parts[1] : result
    }

    // MARK: 낱말 나누기

    private enum Token: Equatable {
        case number(Decimal)
        case plus, minus, times, divide, modulo, power, open, close, equals

        /// 수식 끝에 오면 뒤를 더 칠 차례인 것
        var isUnfinished: Bool {
            switch self {
            case .number, .close, .equals: false
            default: true
            }
        }
    }

    private static func tokenize(_ text: String) -> [Token]? {
        var tokens: [Token] = []
        var rest = Substring(text)
        while let character = rest.first {
            if isDigit(character) || character == "." {
                let literal = rest.prefix { isDigit($0) || $0 == "." || $0 == "," }
                guard let value = number(literal) else { return nil }
                tokens.append(.number(value))
                rest = rest[literal.endIndex...]
                continue
            }
            switch character {
            case " ", "\t": break
            case "+": tokens.append(.plus)
            case "-", "−": tokens.append(.minus)
            // ㅌ 은 한글 자판 상태로 친 x
            case "*", "×", "x", "X", "ㅌ": tokens.append(.times)
            case "/", "÷": tokens.append(.divide)
            case "%": tokens.append(.modulo)
            case "^": tokens.append(.power)
            case "(": tokens.append(.open)
            case ")": tokens.append(.close)
            case "=": tokens.append(.equals)
            default: return nil
            }
            rest = rest.dropFirst()
        }
        return tokens
    }

    private static func isDigit(_ character: Character) -> Bool { ("0"..."9").contains(character) }

    /// 쉼표는 세 자리마다 찍은 것만 받는다. "1,5" 를 15 로 읽지 않는다
    private static func number(_ literal: Substring) -> Decimal? {
        let parts = literal.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, literal != "." else { return nil }
        let groups = parts[0].split(separator: ",", omittingEmptySubsequences: false)
        if groups.count > 1 {
            guard (1...3).contains(groups[0].count), groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        }
        let fraction = parts.count > 1 ? parts[1] : ""
        guard !fraction.contains(",") else { return nil }
        let integer = groups.joined()
        // Decimal 이 담지 못하는 긴 숫자는 받지 않는다
        guard integer.count + fraction.count <= 38 else { return nil }
        return Decimal(string: (integer.isEmpty ? "0" : integer) + "." + (fraction.isEmpty ? "0" : fraction),
                       locale: Locale(identifier: "en_US_POSIX"))
    }

    // MARK: 계산

    /// 우선순위는 낮은 것부터 + -, * / %, 부호, ^
    private struct Parser {
        let tokens: [Token]
        var position = 0
        var operations = 0

        init(tokens: [Token]) { self.tokens = tokens }

        var isAtEnd: Bool { position == tokens.count }
        private var next: Token? { isAtEnd ? nil : tokens[position] }

        mutating func sum() -> Decimal? {
            guard var left = product() else { return nil }
            while let token = next, token == .plus || token == .minus {
                advance()
                guard let right = product(),
                      let value = checked(token == .plus ? left + right : left - right) else { return nil }
                left = value
            }
            return left
        }

        private mutating func product() -> Decimal? {
            guard var left = signed() else { return nil }
            while let token = next, token == .times || token == .divide || token == .modulo {
                advance()
                guard let right = signed() else { return nil }
                let value: Decimal?
                switch token {
                case .times: value = checked(left * right)
                case .divide: value = Calculator.quotient(left, right)
                default: value = Calculator.remainder(left, right)
                }
                guard let value else { return nil }
                left = value
            }
            return left
        }

        private mutating func signed() -> Decimal? {
            switch next {
            case .minus:
                position += 1
                return signed().map { -$0 }
            case .plus:
                position += 1
                return signed()
            default:
                return power()
            }
        }

        /// 오른쪽부터 묶는다. 2^3^2 = 2^9, 2^-1 = 0.5
        private mutating func power() -> Decimal? {
            guard let base = primary() else { return nil }
            guard next == .power else { return base }
            advance()
            guard let exponent = signed() else { return nil }
            return Calculator.power(base, exponent)
        }

        private mutating func primary() -> Decimal? {
            switch next {
            case .number(let value):
                position += 1
                return value
            case .open:
                position += 1
                guard let value = sum() else { return nil }
                // 아직 닫지 않은 괄호는 끝에서 닫힌 것으로 본다
                if isAtEnd { return value }
                guard next == .close else { return nil }
                position += 1
                return value
            default:
                return nil
            }
        }

        private mutating func advance() {
            position += 1
            operations += 1
        }
    }

    /// 넘친 계산은 NaN 이 된다
    private static func checked(_ value: Decimal) -> Decimal? { value.isNaN ? nil : value }

    private static func quotient(_ left: Decimal, _ right: Decimal) -> Decimal? {
        right.isZero ? nil : checked(left / right)
    }

    /// Swift 와 C 처럼 나머지의 부호는 왼쪽 수를 따른다. -7%3 = -1
    private static func remainder(_ left: Decimal, _ right: Decimal) -> Decimal? {
        // 몫이 너무 크면 소수 부분이 잘려 나머지가 틀린다
        guard let quotient = quotient(left, right),
              abs(quotient) < Decimal(sign: .plus, exponent: 30, significand: 1) else { return nil }
        let whole = round(quotient, scale: 0, quotient < 0 ? .up : .down)
        return checked(left - whole * right)
    }

    private static func power(_ base: Decimal, _ exponent: Decimal) -> Decimal? {
        guard abs(exponent) <= 1_000_000 else { return nil }
        guard round(exponent, scale: 0, .plain) == exponent else {
            // 2^0.5 같은 소수 제곱은 Double 로 계산한다
            let value = pow(NSDecimalNumber(decimal: base).doubleValue, NSDecimalNumber(decimal: exponent).doubleValue)
            guard value.isFinite, value == 0 || (1e-100...1e38).contains(abs(value)) else { return nil }
            return Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX"))
        }
        var count = abs(NSDecimalNumber(decimal: exponent).intValue)
        var result = Decimal(1), square = base
        while count > 0 {
            if count & 1 == 1 {
                guard let value = checked(result * square) else { return nil }
                result = value
            }
            count >>= 1
            if count > 0 {
                guard let value = checked(square * square) else { return nil }
                square = value
            }
        }
        return exponent < 0 ? quotient(1, result) : result
    }
}
