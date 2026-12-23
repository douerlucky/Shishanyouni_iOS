import SwiftUI

// MARK: - 主视图

struct PhysicalTestCalculatorView: View
{
    // 基础信息
    @State private var gender: String = "未选择"
    @State private var gradeLevel: String = "大一"
    @State private var height: String = ""
    @State private var weight: String = ""

    // 各项成绩状态
    @State private var details: [CalcPhysicalDetail] = [
        CalcPhysicalDetail(project: "BMI", isBMI: true),
        CalcPhysicalDetail(project: "肺活量"),
        CalcPhysicalDetail(project: "50米跑"),
        CalcPhysicalDetail(project: "1000米跑"),
        CalcPhysicalDetail(project: "800米跑"),
        CalcPhysicalDetail(project: "坐位体前屈"),
        CalcPhysicalDetail(project: "立定跳远"),
        CalcPhysicalDetail(project: "引体向上"),
        CalcPhysicalDetail(project: "仰卧起坐"),
    ]

    // 总分显示
    @State private var totalScore: Double = 0
    @State private var totalGrade: String = "待选择"
    @State private var isScoreComplete = false

    // 交互状态
    @State private var selectedYear = PhysicalTestYear.recent()[0]
    @State private var years = PhysicalTestYear.recent()
    @State private var showPicker = false
    @State private var showSaveFeedback = false

    // 切换性别前确认，避免误触清空已输入的成绩
    @State private var showGenderChangeAlert = false
    @State private var pendingGender = ""

    // BMI：先按显示精度（一位小数）取整再评级，等级与得分同源
    private var bmi: BMIResult?
    {
        PhysicalTestBMI.evaluate(height: height, weight: weight, gender: gender)
    }

    private var bmiResult: String
    {
        guard let bmi else { return "" }
        return String(format: "%.1f", bmi.roundedValue)
    }

    private var hasAnyInput: Bool
    {
        !height.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !weight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || details.contains { !$0.result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// 性别 Picker 的自定义绑定：已有输入时先确认再切换。
    private var genderSelection: Binding<String>
    {
        Binding(
            get: { gender },
            set: { newValue in
                guard newValue != gender else { return }
                if newValue == "未选择" || gender == "未选择" || !hasAnyInput
                {
                    gender = newValue
                    resetAndCalculate()
                    return
                }
                pendingGender = newValue
                showGenderChangeAlert = true
            }
        )
    }

    var body: some View
    {
        ZStack(alignment: .bottom)
        {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()

            ScrollView
            {
                VStack(alignment: .leading, spacing: PhysicalTestLayout.sectionSpacing)
                {
                    // MARK: 1. 顶部总分环 (Reactive!)

                    HStack(spacing: 30)
                    {
                        MainScoreRing(score: totalScore, totalGrade: totalGrade, isScoreAvailable: isScoreComplete)
                            .frame(width: 128, height: 128)

                        VStack(alignment: .leading, spacing: 8)
                        {
                            Text("预测年度: \(selectedYear)")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(.secondary)
                            Text("填完 7 项后自动计算总分")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary.opacity(0.7))
                        }
                    }
                    .padding(PhysicalTestLayout.cardInnerPadding)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
                    )
                    .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                    VStack(alignment: .leading, spacing: 6)
                    {
                        Text("本功能仅用于参考，不构成任何医疗或健康建议")
                            .font(.system(size: 14))
                        Text("数据来源：\(PhysicalTestLayout.referenceTitle)")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary.opacity(0.8))
                        Text("其中 BMI 分类与分值计算同样依据该标准执行。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary.opacity(0.8))
                        Link("查看官方标准说明", destination: SchoolDirectAPI.physicalTestStandard)
                            .font(.system(size: 12))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(PhysicalTestLayout.cardInnerPadding)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
                    )
                    .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                    // MARK: 2. 基础信息区 (身高体重放一排)

                    VStack(alignment: .leading, spacing: 16)
                    {
                        // 性别选择
                        HStack
                        {
                            Text("性别").font(.system(size: 16, weight: .medium)).foregroundColor(.secondary)
                            Spacer()
                            Picker("性别", selection: genderSelection)
                            {
                                Text("未选择").tag("未选择")
                                Text("男").tag("男")
                                Text("女").tag("女")
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 200)
                        }

                        Divider()

                        // 年级选择 (大一 - 大五)
                        HStack
                        {
                            Text("年级").font(.system(size: 16, weight: .medium)).foregroundColor(.secondary)
                            Spacer()
                            Picker("年级", selection: $gradeLevel)
                            {
                                ForEach(AccountGrade.titles, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.menu)
                            .onChange(of: gradeLevel) { calculateScore() }
                        }

                        Divider()

                        // 身高体重
                        HStack(spacing: 15)
                        {
                            // 身高输入
                            InputBox(label: "身高", unit: "cm", value: $height)
                            {
                                calculateScore()
                            }
                            .disabled(gender == "未选择")
                            .opacity(gender == "未选择" ? 0.35 : 1.0)

                            // 体重输入
                            InputBox(label: "体重", unit: "kg", value: $weight)
                            {
                                calculateScore()
                            }
                            .disabled(gender == "未选择")
                            .opacity(gender == "未选择" ? 0.35 : 1.0)
                        }
                    }
                    .padding(PhysicalTestLayout.cardInnerPadding)
                    .background(RoundedRectangle(cornerRadius: 15).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                    // MARK: 3. 单项成绩网格

                    VStack(alignment: .leading, spacing: 16)
                    {
                        Text("单项成绩").font(.title2.bold()).padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                        if gender == "未选择"
                        {
                            VStack(spacing: 20)
                            {
                                Image(systemName: "figure.cross.training")
                                    .font(.system(size: 60)).foregroundColor(.gray.opacity(0.3))
                                Text("请先选择性别").font(.title3).foregroundColor(.gray)
                                Text("男女标准不同，请选择后开始计算").font(.caption).foregroundColor(.gray.opacity(0.6))
                            }
                            .frame(maxWidth: .infinity).padding(.top, 40)
                        }
                        else
                        {
                            CalcBMICard(bmi: bmi, bmiResult: bmiResult)
                                .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)

                            let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible())]
                            LazyVGrid(columns: columns, spacing: 16)
                            {
                                ForEach($details)
                                { $detail in
                                    let proj = detail.project
                                    // 逻辑过滤：男生不要 800/仰卧起坐，女生不要 1000/引体向上
                                    let isMaleValid = proj != "800米跑" && proj != "仰卧起坐"
                                    let isFemaleValid = proj != "1000米跑" && proj != "引体向上"

                                    if (gender == "男" && isMaleValid) || (gender == "女" && isFemaleValid)
                                    {
                                        if detail.isBMI
                                        {
                                            EmptyView()
                                        }
                                        else
                                        {
                                            CalcDetailCard(detail: $detail) { calculateScore() }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, PhysicalTestLayout.cardHorizontalPadding)
                        }
                    }
                }
                .padding(.bottom, 120)
            }

            // 底部保存按钮
            SaveScoreButton(showFeedback: $showSaveFeedback, showPicker: $showPicker, selectedYear: selectedYear)
            {
                saveToDefaults()
            }
        }
        .navigationTitle("体测计算器")
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showPicker) { termPickerView }
        .onAppear { loadFromDefaults() }
        .alert("切换性别？", isPresented: $showGenderChangeAlert)
        {
            Button("取消", role: .cancel) { pendingGender = "" }
            Button("清空并切换", role: .destructive)
            {
                gender = pendingGender
                pendingGender = ""
                resetAndCalculate()
            }
        } message:
        {
            Text("切换性别会清空已填写的身高、体重和单项成绩。")
        }
    }

    private var termPickerView: some View
    {
        VStack
        {
            Text("切换预测学年").font(.headline).padding()
            Picker("年份", selection: $selectedYear)
            {
                ForEach(years, id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.wheel)
            AcceptButton("确定") { showPicker = false }.padding()
        }.presentationDetents([.height(300)])
    }

    // MARK: - UserDefaults Keys
    private enum UDKey
    {
        static let selectedYear = "calc_selectedYear"
        static let gender       = "calc_gender"
        static let gradeLevel   = "calc_gradeLevel"
        static let height       = "calc_height"
        static let weight       = "calc_weight"
        static func detail(_ project: String) -> String { "calc_detail_\(project)" }
    }

    private func saveToDefaults()
    {
        let ud = UserDefaults.standard
        ud.set(selectedYear, forKey: UDKey.selectedYear)
        ud.set(gender,       forKey: UDKey.gender)
        ud.set(gradeLevel,   forKey: UDKey.gradeLevel)
        ud.set(height,       forKey: UDKey.height)
        ud.set(weight,       forKey: UDKey.weight)
        for detail in details where !detail.isBMI
        {
            ud.set(detail.result, forKey: UDKey.detail(detail.project))
        }

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { showSaveFeedback = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0)
        {
            withAnimation { self.showSaveFeedback = false }
        }
    }

    private func loadFromDefaults()
    {
        let ud = UserDefaults.standard
        guard ud.object(forKey: UDKey.gender) != nil else { return }

        if let saved = ud.string(forKey: UDKey.selectedYear), !saved.isEmpty
        {
            years = PhysicalTestYear.recent(including: saved)
            selectedYear = saved
        }
        gender       = ud.string(forKey: UDKey.gender)       ?? gender
        gradeLevel   = ud.string(forKey: UDKey.gradeLevel)   ?? gradeLevel
        height       = ud.string(forKey: UDKey.height)       ?? ""
        weight       = ud.string(forKey: UDKey.weight)       ?? ""

        for i in 0 ..< details.count where !details[i].isBMI
        {
            details[i].result = ud.string(forKey: UDKey.detail(details[i].project)) ?? ""
        }

        DispatchQueue.main.async
        {
            self.calculateScore()
        }
    }

    private func resetAndCalculate()
    {
        for i in 0 ..< details.count
        {
            details[i].result = ""
            details[i].score = "-"
            details[i].grade = "待输入"
        }
        calculateScore()
    }

    private func calculateScore()
    {
        guard gender == "男" || gender == "女" else
        {
            totalScore = 0
            totalGrade = "待选择"
            isScoreComplete = false
            return
        }

        var currentTotal: Double = 0

        // 1. BMI 计分 (权重 15%)
        if let bmi
        {
            currentTotal += bmi.score * 0.15
        }

        // 2. 单项循环计分
        for i in details.indices
        {
            if details[i].isBMI { continue }

            let text = details[i].result.trimmingCharacters(in: .whitespacesAndNewlines)
            if let val = Double(text), val.isFinite
            {
                // 根据图片标准映射分数和等级
                let (score, grade) = ProjectStandard.score(for: details[i].project, value: val, gender: gender, gradeLevel: gradeLevel)
                details[i].score = String(format: "%.0f", score)
                details[i].grade = grade

                // 3. 权重加权 (根据图片3: BMI15%, 肺活量15%, 50m20%, 坐前屈10%, 跳远10%, 引体10%, 1000m20%)
                currentTotal += score * (PhysicalTestCalculatorRules.weight(for: details[i].project) ?? 0)
            }
            else
            {
                details[i].score = "-"
                details[i].grade = "待输入"
            }
        }

        // 4. 必填项齐全才结算；未填完不显示分数/等级，切回未选择时也会走到上面的清零分支。
        let missing = PhysicalTestCalculatorRules.missingProjects(gender: gender, height: height, weight: weight, details: details)
        guard missing.isEmpty else
        {
            totalScore = 0
            totalGrade = "还差 \(missing.count) 项"
            isScoreComplete = false
            return
        }

        totalScore = currentTotal
        totalGrade = ProjectStandard.totalGrade(score: currentTotal)
        isScoreComplete = true
    }
}
