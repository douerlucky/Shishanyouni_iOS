#!/bin/zsh
# 在 macOS 上验证授权持久化，不启动模拟器或访问真实账号。
set -eu
cd "${0:A:h:h}"
binary="$(mktemp -t shishanyouni-authorization)"
trap 'rm -f "$binary"' EXIT
xcrun swiftc -parse-as-library -swift-version 5 -D AUTHORIZATION_STORE_OFFLINE_TESTS \
  shishanyouni/Core/Configuration/SchoolServiceName.swift \
  shishanyouni/User/Authorization/Models/AuthorizationModels.swift \
  shishanyouni/User/Authorization/Service/AuthorizationStore.swift \
  shishanyouniTests/FeatureAuthorizationStoreTests.swift -o "$binary"
"$binary"
