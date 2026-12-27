cask "quiver" do
  version "0.1.6"
  sha256 "b54ed80dda8047c2480af4e22483e598c90e4f5ca52c138cd42f5df278e4706e"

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
