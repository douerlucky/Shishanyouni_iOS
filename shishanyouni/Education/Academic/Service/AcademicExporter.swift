import SwiftUI
import Photos

/// 只申请写入照片的权限。根据长图实际尺寸限制像素数，避免多学期按屏幕倍率生成超大位图。
@MainActor
func exportAcademicImage(kind: AcademicQueryKind, sections: [AcademicSection],
                         scope: AcademicScope = AcademicScope(), totalCourseCount: Int? = nil,
                         exportedAt: Date = Date()) async throws
{
    guard !sections.isEmpty else { throw AcademicExportError.noGrades }
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else { throw AcademicExportError.photoAccessDenied }

    let renderer = ImageRenderer(content: AcademicExportView(
        kind: kind, sections: sections, scope: scope, totalCourseCount: totalCourseCount,
        exportedAt: exportedAt
    ))
    renderer.isOpaque = true
    var height: CGFloat = 0
    renderer.render { size, _ in height = size.height }
    guard height > 0 else { throw AcademicExportError.renderFailed }
    renderer.scale = min(3, 16_000 / height)
    guard let image = renderer.uiImage else { throw AcademicExportError.renderFailed }
    try await PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.creationRequestForAsset(from: image)
    }
}

private enum AcademicExportError: LocalizedError
{
    case noGrades, renderFailed, photoAccessDenied

    var errorDescription: String? {
        switch self {
        case .noGrades: return "请至少勾选一门成绩后再导出。"
        case .renderFailed: return "长图生成失败，请缩小学期范围后重试。"
        case .photoAccessDenied: return "没有相册写入权限，请在系统设置中允许添加照片。"
        }
    }
}
