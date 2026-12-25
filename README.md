# Quiver

내가 쓰는 기능만 담은 macOS 메뉴바 유틸리티. 현재 기능: 잠자기 방지 (Awake), 클립보드 기록.

## 필요한 것
macOS 14 이상. Xcode는 필요 없음.

## 설치
저장소 이름은 `quiver`, 공개 저장소 기준.
```sh
brew tap hongzio/quiver https://github.com/hongzio/quiver
brew install --cask hongzio/quiver/quiver
```
업데이트: `brew upgrade --cask quiver` / 완전 삭제: `brew uninstall --zap --cask quiver`

앱은 공증받지 않아서, cask 가 설치 후 격리 표시를 지운다 (Gatekeeper 검사를 건너뜀).

## 서명 (처음 한 번)
자체 서명 인증서 `Quiver Dev` 를 GitHub 저장소의 Settings > Secrets and variables > Actions 에 등록한다.
- `SIGNING_P12`: .p12 파일을 base64 로 바꾼 값
- `SIGNING_P12_PASSWORD`: .p12 암호

같은 인증서를 계속 써야 업데이트 후에도 macOS 권한이 유지된다. 커밋하지 말고 따로 보관.

## 릴리스
`v0.1.0` 형식의 태그를 push 하면 GitHub Actions 가 빌드, 릴리스, `Casks/quiver.rb` 갱신을 한다.

## 사용
메뉴바의 번개 아이콘에서 설정. 처음 설치 후에는 Spotlight 에서 Quiver 실행.

처음 실행하면 덮개 닫힘 방지에 쓸 관리자 암호를 묻는다. 입력하면
`/etc/sudoers.d/quiver` 에 `pmset -a disablesleep 0|1` 두 명령만 허용하는 규칙이 생긴다.
취소했다면 덮개 닫힘 방지를 켤 때 나오는 "권한 설치" 버튼으로 다시 할 수 있다.
지울 때는 메뉴의 "권한 제거".

### 클립보드 기록
복사한 텍스트와 이미지를 최근 100개까지 기록한다. 앱을 다시 켜도 남는다
(`~/Library/Application Support/Quiver/Clipboard`).

- `⌘⇧V`: 마우스 근처에 기록 창을 연다. 검색어 입력, `↑` `↓` 로 고르고 `Enter` 또는 `⌘1`~`⌘9` 로 바로 붙여넣기,
  `⌘⌫` 삭제, `Esc` 닫기. 앱의 "스타일 일치하여 붙여넣기"(`⌘⇧V`) 단축키는 가려진다
- 메뉴바 창의 "클립보드" 탭에서도 볼 수 있다. 여기서 고르면 복사만 한다
- 바로 붙여넣기에는 손쉬운 사용 권한이 필요하다. 처음 실행할 때 관리자 암호에 이어 묻고,
  권한이 없으면 복사만 된다. 메뉴바 "클립보드" 탭의 "권한 열기"로 다시 요청할 수 있다
- 암호 관리자가 숨김 표시한 내용, Finder 에서 복사한 파일, 20MB 넘는 이미지는 기록하지 않는다

## 주의
- 덮개를 닫은 채 가방에 넣으면 발열과 배터리 소모가 생길 수 있음
- 잠자기 설정이 남았는지 확인: `pmset -g | grep SleepDisabled`
- 수동 복구: `sudo pmset -a disablesleep 0`
- `swift test` 는 Xcode가 있어야 할 수 있음

## 실기기 확인 목록
- [ ] 처음 실행할 때 암호 창이 뜨고, 입력 후 덮개 닫힘 방지가 켜지는지
- [ ] 충전 중 + 덮개 닫기: 작업이 계속되는지 (`while true; do date; sleep 5; done >> ~/awake.log`)
- [ ] 화면 잠금 상태에서 유지되는지
- [ ] "화면 켜 두기"를 끄고 덮개를 닫으면 화면이 잠기고 꺼지는지 (`pmset -g log | grep "Display is turned"`)
- [ ] 충전기를 뽑고 꽂을 때 설정이 바뀌는지
- [ ] 앱 종료 / 강제 종료 후 SleepDisabled 가 0 으로 돌아오는지
- [ ] `⌘⇧V` 로 연 창에서 고르면 원래 앱에 붙여넣어지는지 (텍스트, 이미지 모두)
- [ ] 1Password 등에서 복사한 암호가 기록에 남지 않는지
