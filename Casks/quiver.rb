cask "quiver" do
  version "0.1.0"
  sha256 "1f065cd5867ec0d17a7787200766d3f7f357d6d3460c627365a181b40d7993b8"

  url "https://github.com/hongzio/quiver/releases/download/v#{version}/Quiver.zip"
  name "Quiver"
  desc "Personal menu bar utility"
  homepage "https://github.com/hongzio/quiver"

  depends_on macos: :sonoma

  app "Quiver.app"

  # 공증받지 않은 개인 앱이라 격리 표시를 지워야 바로 실행된다
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/Quiver.app"]
  end

  uninstall quit: "local.quiver"

  zap delete: "/etc/sudoers.d/quiver",
      trash:  "~/Library/Preferences/local.quiver.plist"
end
