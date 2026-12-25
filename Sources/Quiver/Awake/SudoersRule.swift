import Foundation

/// 'pmset -a disablesleep 0|1' 두 명령만 암호 없이 실행하게 하는 sudoers 규칙.
/// 설치와 삭제는 macOS 관리자 암호 창을 거친다.
enum SudoersRule {
    private static let path = "/etc/sudoers.d/quiver"

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: path) }

    static func install() -> Bool {
        let user = NSUserName()
        // root 셸에 그대로 들어가므로 안전한 문자만 허용
        guard user.range(of: "^[A-Za-z0-9_][A-Za-z0-9._-]*$", options: .regularExpression) != nil else {
            NSLog("Quiver: 지원하지 않는 사용자 이름")
            return false
        }
        let rule = "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
        // 임시 파일은 root 가 만들어야 중간에 바꿔치기할 수 없다
        return runAsAdmin(prompt: "Quiver가 덮개를 닫아도 잠들지 않게 하려면 관리자 권한이 한 번 필요합니다.", """
        t=$(/usr/bin/mktemp) && echo '\(rule)' > "$t" && /usr/sbin/visudo -cf "$t" \
        && /usr/bin/install -m 0440 -o root -g wheel "$t" \(path); r=$?; /bin/rm -f "$t"; exit $r
        """)
    }

    static func remove() -> Bool {
        runAsAdmin(prompt: "Quiver가 설치한 관리자 권한 규칙을 지웁니다.", "/bin/rm -f \(path)")
    }

    private static func runAsAdmin(prompt: String, _ command: String) -> Bool {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(escaped)\" with prompt \"\(prompt)\" with administrator privileges")?
            .executeAndReturnError(&error)
        if let error { NSLog("Quiver: 관리자 명령 실패: \(error)") }
        return error == nil
    }
}
