#!/bin/zsh
# 只在 macOS 上验证首页叠层几何，不启动模拟器，不执行触摸手势。
set -eu
cd "${0:A:h:h}"
binary="$(mktemp -t shishanyouni-home-stack)"
trap 'rm -f "$binary"' EXIT
xcrun swiftc -parse-as-library -swift-version 5 -D HOME_STACK_OFFLINE_TESTS \
  shishanyouni/App/HomeView/Components/HomeStackGeometry.swift \
  shishanyouniTests/HomeStackGeometryTests.swift -o "$binary"
"$binary"
