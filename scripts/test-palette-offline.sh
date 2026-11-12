#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
binary="${TMPDIR:-/tmp}/shishanyouni-palette-offline-tests"
xcrun swiftc -parse-as-library -swift-version 5 -D PALETTE_OFFLINE_TESTS \
  SharedWidget/PaletteTheme.swift \
  shishanyouni/Setting/Models/PaletteList.swift \
  shishanyouniTests/PaletteThemeOfflineTests.swift \
  -o "$binary"
"$binary"
