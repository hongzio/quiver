#!/bin/bash
# CI 전용: Casks/quiver.rb 생성. 사용: write-cask.sh <owner/repo> <version> <sha256>
set -euo pipefail
cd "$(dirname "$0")/.."
repo="$1" version="$2" sha="$3"
mkdir -p Casks
cat > Casks/quiver.rb <<CASK
cask "quiver" do
  version "$version"
  sha256 "$sha"

  url "https://github.com/$repo/releases/download/v#{version}/Quiver.zip"
  name "Quiver"
  desc "Personal menu bar utility"
  homepage "https://github.com/$repo"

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
CASK
