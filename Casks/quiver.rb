cask "quiver" do
  version "0.1.1"
  sha256 "33977dac039ceddc2dd29eed34553aafbf9e0e36df7fc3946df6df24152ea85b"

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
