#!/bin/zsh
# 在 macOS 上执行真实会话实现的脱敏 URLProtocol 测试，不启动模拟器、不访问服务端。
set -eu
cd "${0:A:h:h}"
binary="$(mktemp -t shishanyouni-v3-tests)"
trap 'rm -f "$binary"' EXIT
xcrun swiftc -parse-as-library -swift-version 5 -D V3_OFFLINE_TESTS \
  shishanyouni/User/Account/ShishanyouniBackend/Models/ShishanyouniV3Models.swift \
  shishanyouni/Core/Constants/SchoolCalendar.swift \
  shishanyouni/Core/Configuration/SchoolDirectAPI.swift \
  shishanyouni/Core/Configuration/ShishanyouniAPI.swift \
  shishanyouni/User/Account/ShishanyouniBackend/API/ShishanyouniV3API.swift \
  shishanyouni/User/Account/ShishanyouniBackend/Service/ShishanyouniV3CredentialStore.swift \
  shishanyouni/User/Account/ShishanyouniBackend/Service/ShishanyouniV3Session.swift \
  shishanyouni/Core/Networking/NetworkService.swift \
  shishanyouni/Core/Storage/KeychainHelper.swift \
  shishanyouni/Core/Theme/{AdaptiveColors,Color+Hex,PaletteTheme,CoursePalette}.swift \
  shishanyouni/User/Account/Models/StudyPeriod.swift \
  shishanyouni/Curriculum/Models/{TeachingWeek,CurriculumClassSchedule,CurriculumSemester}.swift \
  shishanyouni/Curriculum/Models/CurriculumAPIModels.swift \
  shishanyouni/Curriculum/Models/CurriculumModels.swift \
  shishanyouni/Curriculum/Service/CurriculumWeekParser.swift \
  shishanyouni/Curriculum/importCurriculum/API/ShishanyouniCurriculumAPI.swift \
  shishanyouni/Curriculum/importCurriculum/Service/ShishanyouniCurriculumImporter.swift \
  shishanyouniTests/ShishanyouniV3Tests.swift -o "$binary"
"$binary"
