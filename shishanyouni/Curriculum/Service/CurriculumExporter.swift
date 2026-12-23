//
//  CurriculumExporter.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/3/16.
//

import Photos
import SwiftUI

/// 课表导出相册可能出现的错误。成功与否以 PHPhotoLibrary 的写入结果为准。
enum CurriculumExportError: LocalizedError
{
    case renderFailed
    case photoAccessDenied

    var errorDescription: String?
    {
        switch self
        {
        case .renderFailed: return "课表图片生成失败，请重试。"
        case .photoAccessDenied: return "没有相册写入权限，请在系统设置中允许添加照片。"
        }
    }
}

/// 生成当前显示周的课表图片并写入相册。
/// 只有 PHPhotoLibrary 的写入成功后才返回，失败会抛出可显示的 localizedDescription。
@MainActor
func exportCurriculumAsImage(
    courses: [Course],
    week: Int,
    datesCurWeek: [Int],
    month: Int?
) async throws {
    let view = CurriculumExportView(
        courses: courses,
        week: week,
        datesCurWeek: datesCurWeek,
        month: month
    )

    let renderer = ImageRenderer(content: view)
    renderer.scale = 3.0

    guard let rendered = renderer.uiImage else {
        throw CurriculumExportError.renderFailed
    }

    // 去掉 alpha 通道
    let format = UIGraphicsImageRendererFormat()
    format.opaque = true
    let opaqueImage = UIGraphicsImageRenderer(
        size: rendered.size, format: format
    ).image { ctx in
        UIColor.white.setFill()
        ctx.fill(CGRect(origin: .zero, size: rendered.size))
        rendered.draw(at: .zero)
    }

    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else {
        throw CurriculumExportError.photoAccessDenied
    }
    try await PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.creationRequestForAsset(from: opaqueImage)
    }
}

// 专门用于导出的静态 View（不含底部按钮等 UI）
struct CurriculumExportView: View {
    let courses: [Course]
    let week: Int
    let datesCurWeek: [Int]
    let month: Int?


    var body: some View {
        VStack(spacing: 0) {
            // 标题栏
            HStack {
                Text(week < 1 ? "开学前 \(1 - week) 周课表" : "第 \(week) 周课表")
                    .font(.headline)
                Spacer()
                Text(month.map { "\($0)月" } ?? "—")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.systemBackground))

            // 日期头
            HStack(spacing: 0) {
                Color.clear.frame(width: 44)
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 2) {
                        Text(Weekday.short[i])
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(datesCurWeek.indices.contains(i) ? "\(datesCurWeek[i])" : "—")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
            }
            .background(Color(.secondarySystemBackground))

            // 课程网格（复用现有组件）
            HStack(alignment: .top, spacing: 0) {
                TimeCurriculumView().frame(width: 44)
                CourseGridView(courses: courses, nowdisplayWeek: week, isExporting: true)
            }
        }
        .background(Color(.systemGroupedBackground))
        .frame(width: 390)  // 固定宽度，适配 iPhone 主流尺寸
    }
}
