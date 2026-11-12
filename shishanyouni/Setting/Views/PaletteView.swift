import Foundation
import SwiftUI

struct PaletteView: View
{
    @EnvironmentObject private var iapStore: IAPStore
    @AppStorage(PaletteTheme.storageKey) private var selectedColors = ""
    @AppStorage(PaletteTheme.selectionKey) private var selectionID = ""
    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundFilename = ""
    @State private var imageDisplayColors: [String] = []
    @State private var imageCardColors: [String] = []
    @State private var isExtracting = false
    @State private var imageError = false
    @State private var showSubscription = false
    @State private var showImageNotice = false

    private var selected: String
    {
        PaletteTheme.selectedID(selectionID, value: selectedColors)
    }

    private var effectiveSelection: String
    {
        selected == PaletteTheme.imageID && !iapStore.hasActiveSubscription
            ? PaletteTheme.defaultID : selected
    }

    private var imageDescription: String
    {
        if #unavailable(iOS 17) { return "需要 iOS 17 或更高版本" }
        if !iapStore.hasActiveSubscription { return "校园通行证专享" }
        if backgroundFilename.isEmpty { return "请先选择背景图片" }
        if isExtracting { return "正在从背景图片提取颜色…" }
        if imageError { return "提取失败，请重新选择背景图片" }
        return "自动从当前背景图片提取"
    }

    var body: some View
    {
        List {
            Section {
                Button {
                    PaletteStore.save([], selectionID: PaletteTheme.defaultID)
                } label: {
                    PaletteRow(title: "默认配色", subtitle: "狮山有你iOS经典配色", colors: ["#007AFF", "#34C759", "#FF9500", "#AF52DE"], isSelected: effectiveSelection == PaletteTheme.defaultID)
                }
                .buttonStyle(.plain)
            }

            Section {
                Button(action: selectImagePalette) {
                    PaletteRow(
                        title: "使用图片配色",
                        subtitle: imageDescription,
                        colors: imageDisplayColors,
                        isSelected: selected == PaletteTheme.imageID && iapStore.hasActiveSubscription,
                        isLocked: !iapStore.hasActiveSubscription
                    )
                }
                .buttonStyle(.plain)
            } header: {
                Text("图片配色")
            }

            Section {
                ForEach(PaletteList.presets) { palette in
                    Button {
                        PaletteStore.save(palette.colors, selectionID: palette.id)
                    } label: {
                        PaletteRow(
                            title: palette.name,
                            avatar: palette.avatar,
                            colors: palette.displayColors,
                            isSelected: selected == palette.id
                        )
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("预设配色")
            } footer: {
                AICreditFooter()
            }
        }
        .listStyle(.insetGrouped)
        .task(id: "\(backgroundFilename)|\(iapStore.hasActiveSubscription)") {
            if #available(iOS 17.0, *) {
                await extractBackgroundColors()
            }
        }
        .sheet(isPresented: $showSubscription) {
            NavigationStack { SubscriptionView() }
        }
        .alert("请先设置背景图片", isPresented: $showImageNotice) {
            Button("好", role: .cancel) {}
        } message: {
            Text("在上方“背景”中选择图片后，即可自动生成配色。")
        }
    }

    private func selectImagePalette()
    {
        guard #available(iOS 17.0, *) else { return }
        guard iapStore.hasActiveSubscription else {
            showSubscription = true
            return
        }
        guard !backgroundFilename.isEmpty else {
            showImageNotice = true
            return
        }
        guard !imageCardColors.isEmpty, !isExtracting else { return }
        PaletteStore.save(imageCardColors, selectionID: PaletteTheme.imageID, imageSource: backgroundFilename)
    }

    @available(iOS 17.0, *)
    @MainActor
    private func extractBackgroundColors() async
    {
        imageDisplayColors = []
        imageCardColors = []
        imageError = false
        isExtracting = false
        guard iapStore.hasActiveSubscription, !backgroundFilename.isEmpty else { return }
        let filename = backgroundFilename
        isExtracting = true
        defer { if !Task.isCancelled { isExtracting = false } }

        do {
            let data = await Task.detached(priority: .userInitiated) {
                BackgroundImageStore.loadData(named: filename)
            }.value
            try Task.checkCancellation()
            guard let data else { imageError = true; return }
            let extracted = try await ImagePaletteExtractor.extract(from: data)
            imageDisplayColors = extracted.display
            imageCardColors = extracted.card
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            imageError = true
        }
    }
}

private struct PaletteRow: View
{
    let title: String
    var subtitle: String? = nil
    var avatar: String? = nil
    let colors: [String]
    let isSelected: Bool
    var isLocked = false

    var body: some View
    {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let avatar {
                    Image(avatar)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(title).foregroundStyle(.primary)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if isLocked {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                } else if isSelected {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }

            if let accent = colors.first {
                HStack {
                    Circle()
                        .fill(Color(hex: accent) ?? .clear)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.primary.opacity(0.18), lineWidth: 0.5))
                    Spacer(minLength: 12)
                    // 色块稍微放大，16 个颜色在同一行里更容易比较出差异。
                    HStack(spacing: 4) {
                        ForEach(Array(colors.dropFirst().prefix(15).enumerated()), id: \.offset) { _, hex in
                            Circle()
                                .fill(Color(hex: hex) ?? .clear)
                                .frame(width: 12, height: 12)
                                .overlay(Circle().stroke(Color.primary.opacity(0.18), lineWidth: 0.5))
                        }
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isSelected ? "已选中" : (isLocked ? "需要校园通行证" : "未选中"))
    }
}

/// AI-Chibi 头像的署名与授权说明，固定放在预设列表最下面。
private struct AICreditFooter: View
{
    private let sourceURL = URL(
        string: "https://github.com/Apprentice-Geo/AI-Fanworks/tree/main/ApprenTice/AI-Girls-and-Chibis"
    )!

    var body: some View
    {
        VStack(alignment: .leading, spacing: 6) {
            Text("色板预览使用头像主色；课程卡片会自动换成同色系深色，保证白字可读。")
            Text("AI-Chibi 头像：Apprentice-Geo（AI-Fanworks）")
            Text("原作参考：ZipZipPipe《大 AI 与小 AI 们》；DeepSeek 鲸鱼娘原案：上善无形。")
            Link("原作与授权（CC BY-NC-SA 4.0）", destination: sourceURL)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.vertical, 8)
    }
}
