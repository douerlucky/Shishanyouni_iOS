//
//  ScheduleView.swift
//  shishanyouni
//
//  用户日程入口：在个人日程和学校校历之间切换。
//

import SwiftUI

struct ScheduleView: View
{
    @State private var selectedMode: ScheduleMode = .personal
    @State private var backgroundImage: UIImage?

    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundImageFilename = ""
    @AppStorage(PreferenceKey.backgroundImageOpacity) private var backgroundOpacity: Double = PaletteTheme.defaultBackgroundOpacity
    @AppStorage(PreferenceKey.scheduleBackgroundEnabled) private var scheduleBackgroundEnabled: Bool = false
    @AppStorage(PreferenceKey.showPersonalSchedule) private var showPersonalSchedule = true

    private enum ScheduleMode: String, CaseIterable
    {
        case personal = "日程"
        case schoolCalendar = "校历"
    }

    var body: some View
    {
        Group {
            if !showPersonalSchedule {
                SchoolCalendarView()
            } else if #available(iOS 26.0, *) {
                content.safeAreaBar(edge: .top, spacing: 0) { modePicker }
            } else {
                content.safeAreaInset(edge: .top, spacing: 0) {
                    modePicker.background(.bar, ignoresSafeAreaEdges: [])
                }
            }
        }
        .background {
            PageBackgroundView(
                image: backgroundImage,
                isEnabled: scheduleBackgroundEnabled,
                opacity: backgroundOpacity
            )
        }
        .navigationTitle(showPersonalSchedule ? "日程" : "校历")
        .navigationBarTitleDisplayMode(.large)
        .onAppear(perform: loadScheduleBackgroundImage)
        .onChange(of: backgroundImageFilename) { loadScheduleBackgroundImage() }
    }

    @ViewBuilder
    private var content: some View
    {
        switch selectedMode {
        case .personal: PersonalScheduleView()
        case .schoolCalendar: SchoolCalendarView()
        }
    }

    private var modePicker: some View
    {
        Picker("日程模式", selection: $selectedMode) {
            ForEach(ScheduleMode.allCases, id: \.self) { mode in
                Text(mode.rawValue).appTextOpacity()
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    private func loadScheduleBackgroundImage()
    {
        backgroundImage = BackgroundImageStore.loadImage(named: backgroundImageFilename)
    }
}

#if DEBUG
#Preview("日程入口")
{
    NavigationStack
    {
        ScheduleView()
            .environmentObject(User())
            .environmentObject(IAPStore.preview(hasActiveSubscription: false))
    }
}
#endif
