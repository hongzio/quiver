import XCTest
@testable import QuiverCore

final class CalculatorTests: XCTestCase {
    private func check(_ text: String, _ expected: String?, line: UInt = #line) {
        XCTAssertEqual(Calculator.answer(text)?.plain, expected, text, line: line)
    }

    func testArithmetic() {
        check("1+2*3", "7")
        check("(1+2)*3", "9")
        check("10-4-3", "3")
        check("5/2", "2.5")
        check(".5*4", "2")
        check("0.1+0.2", "0.3")
        check("1/3*3", "1")
        check("2/3", "0.666666666666667")
        check("2^64", "18446744073709551616")
    }

    func testSignsAndPowers() {
        check("-5+3", "-2")
        check("2*-3", "-6")
        check("-2^2", "-4")
        check("2^3^2", "512")
        check("2^-1", "0.5")
        check("2^0.5", "1.4142135623731")
        check("0^0", "1")
    }

    func testModulo() {
        check("10%3", "1")
        check("-7%3", "-1")
        check("7%-3", "1")
        check("5.5%2", "1.5")
        check("2+10%4*3", "8")
        check("3%10", "3")
    }

    func testOtherWaysToWriteOperators() {
        check("3x4", "12")
        check("3ㅌ4", "12")
        check("3 × 4 ÷ 2", "6")
        check("1,234*2=", "2468")
    }

    func testUnfinishedInputKeepsTheAnswerSoFar() {
        check("12+3*", "15")
        check("12+3*(", "15")
        check("(1+2", "3")
        check("12+", nil)
    }

    func testNotAnExpression() {
        for text in ["", " ", "123", "-5", "(5)", "-", "()", "1password", "7-zip", "safari", "1 2+3", "1,5+2",
                     "1.2.3+4", "1+2)", "1=2", "2(3)", "1+*2"] {
            check(text, nil)
        }
    }

    func testImpossibleResultsAreHidden() {
        for text in ["1/0", "5%0", "0^-1", "(-1)^0.5", "10^1000", "3^100", "9^9^9", "10^38"] { check(text, nil) }
        check(String(repeating: "(", count: 100_000) + "1+1", nil)
    }

    func testDisplayGroupsThousands() {
        XCTAssertEqual(Calculator.answer("1234567.5*1"), .init(display: "1,234,567.5", plain: "1234567.5"))
        XCTAssertEqual(Calculator.answer("0-123")?.display, "-123")
        XCTAssertEqual(Calculator.answer("0-1000")?.display, "-1,000")
    }
}
