cask "quiver" do
  version "0.1.7"
  sha256 "e290b903fab3f6450dad2494a37c764643d071d316f4917cdf099c132a105520"

  url "https://github.com/hongzio/quiver/releases/download/v#{version}/Quiver.zip"
  name "Quiver"
  desc "Personal menu bar utility"
  homepage "https://github.com/hongzio/quiver"

  depends_on macos: :sonoma
  depends_on arch: :arm64

  app "Quiver.app"

  # 공증받지 않은 개인 앱이라 격리 표시를 지워야 바로 실행된다
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/Quiver.app"]
  end

  uninstall quit: "local.quiver"

  zap delete: "/etc/sudoers.d/quiver",
      trash:  "~/Library/Preferences/local.quiver.plist"
end
