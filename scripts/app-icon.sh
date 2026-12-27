#!/bin/bash
# 앱 아이콘을 다시 그린다. 결과물 Resources/AppIcon.icns 는 커밋해 둔다
set -euo pipefail
cd "$(dirname "$0")/.."
set=$(mktemp -d)/AppIcon.iconset
mkdir -p "$set"
swift scripts/app-icon.swift "$set"
iconutil -c icns "$set" -o Resources/AppIcon.icns
