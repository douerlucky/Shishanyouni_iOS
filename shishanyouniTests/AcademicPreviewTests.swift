import Foundation
import SwiftUI
import Testing
@testable import shishanyouni

struct AcademicPreviewTests
{
    @Test("成绩长按预览无需注入账号或通行证，可独立渲染缺失、已导入和锁定状态")
    @MainActor func standaloneGradePreview() throws
    {
        let json = #"{"kcmc":"高等数学","cj":"87","xf":"3.0","jd":"3.70"}"#
        var grade = try JSONDecoder().decode(Grade.self, from: Data(json.utf8))
        let part = GradeComponent(name: "平时", percentageText: "20%", scoreText: "88")
        let overall = GradeComponent(name: "总评", percentageText: "100%", scoreText: "87")
        for components: [GradeComponent]? in [nil, [], [overall], [part, part, overall]] {
            grade.components = components
            for locked in [false, true] {
                let content = GradeContextPreview(grade: grade, locked: locked)
                    .frame(width: 320)
                    .fixedSize(horizontal: false, vertical: true)
                let image = try #require(ImageRenderer(content: content).cgImage)
                #expect(image.width > 0 && image.height > 0)
            }
        }
    }
}
