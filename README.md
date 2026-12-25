# Quiver

내가 쓰는 기능만 담은 macOS 메뉴바 유틸리티. 현재 기능: 잠자기 방지 (Awake).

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
