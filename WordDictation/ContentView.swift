//
//  ContentView.swift
//  WordDictation
//
//  主界面：课程网格 + 添加按钮（与设计图一致）
//

import SwiftUI
import UIKit

// 设计图配色（供主界面与课程详情等共用）
enum Design {
    static let buttonBackground = Color(red: 0.56, green: 0.93, blue: 0.56)  // 浅绿 #90EE90
    static let buttonBorder = Color(red: 0.25, green: 0.41, blue: 0.88)       // 蓝 #4169E1
    static let buttonText = Color.black
    static let screenBackground = Color.white
    static let cornerRadius: CGFloat = 12
    static let borderWidth: CGFloat = 2
    /// 首页：浅绿渐变、主绿、卡片浅柠绿、底部渐变按钮（与课程/词语页绿+蓝边框体系协调）
    static let homeGradientTop = Color(red: 0.93, green: 0.98, blue: 0.90)
    static let homeGradientBottom = Color(red: 0.84, green: 0.94, blue: 0.82)
    static let homeAccentGreen = Color(red: 0.28, green: 0.58, blue: 0.34)
    static let homeCardTop = Color(red: 0.78, green: 0.96, blue: 0.68)
    static let homeCardBottom = Color(red: 0.88, green: 0.98, blue: 0.78)
    static let homeReportCapsuleFill = Color(red: 0.90, green: 0.97, blue: 0.86)
    static let homeContinueGradientStart = Color(red: 0.55, green: 0.88, blue: 0.45)
    static let homeContinueGradientEnd = Color(red: 0.82, green: 0.94, blue: 0.42)
    /// 课程页：顶栏深绿、胶囊按钮浅绿、每周报告按钮绿
    static let courseNavBarGreen = Color(red: 0.22, green: 0.58, blue: 0.35)
    static let courseButtonGreen = Color(red: 0.88, green: 0.96, blue: 0.86)
    static let courseWeeklyReportGreen = Color(red: 0.35, green: 0.72, blue: 0.42)
    /// 词语页：顶栏与内容区浅绿渐变、白底输入框
    static let wordListGradientTop = Color(red: 0.90, green: 0.97, blue: 0.88)
    static let wordListGradientBottom = Color(red: 0.82, green: 0.94, blue: 0.80)
    static let wordListButtonGreen = Color(red: 0.78, green: 0.94, blue: 0.72)
}

private let kLastDictationGradeKey = "lastDictationGrade"
private let kLastDictationLessonKey = "lastDictationLesson"

private let kSavedLessonTitlesLegacy = "lessonTitles"
private let kSavedLessonWordsLegacy = "lessonWords"

private func keyLessonTitles(grade: String) -> String { "lessonTitles_\(grade)" }
private func keyLessonWords(grade: String) -> String { "lessonWords_\(grade)" }

/// 从 UserDefaults + 默认配置加载某一年级的数据（供顶层单栈导航使用）
private func loadGradeDataFromStorage(grade: String) -> GradeData {
    let titlesKey = keyLessonTitles(grade: grade)
    let wordsKey = keyLessonWords(grade: grade)
    var titles = (1...9).map { "第\(numberToChineseStatic($0))课" }
    var words: [String: [String]] = [:]
    let hadStoredTitlesKey = UserDefaults.standard.object(forKey: titlesKey) != nil
    let hadStoredWordsKey = UserDefaults.standard.object(forKey: wordsKey) != nil

    if let saved = UserDefaults.standard.stringArray(forKey: titlesKey), !saved.isEmpty {
        titles = saved
    } else if grade == "二年级下", let legacy = UserDefaults.standard.stringArray(forKey: kSavedLessonTitlesLegacy), !legacy.isEmpty {
        titles = legacy
        UserDefaults.standard.set(titles, forKey: titlesKey)
    }
    if let data = UserDefaults.standard.data(forKey: wordsKey),
       let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) {
        words = decoded
    } else if grade == "二年级下", let data = UserDefaults.standard.data(forKey: kSavedLessonWordsLegacy),
              let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) {
        words = decoded
        if let d = try? JSONEncoder().encode(words) { UserDefaults.standard.set(d, forKey: wordsKey) }
    }
    if !hadStoredTitlesKey {
        let courseNames = DefaultCourseNamesLoader.load()
        titles = courseNames[grade] ?? titles
    }
    applyDefaultSeedToGradeData(gradeTitle: grade, hadStoredTitlesKey: hadStoredTitlesKey, hadStoredWordsKey: hadStoredWordsKey, titles: &titles, words: &words)
    let data = GradeData(titles: titles, words: words)
    saveGradeDataToStorage(grade: grade, data: data)
    return data
}

private func numberToChineseStatic(_ n: Int) -> String {
    let values = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
    return values.indices.contains(n - 1) ? values[n - 1] : "\(n)"
}

private func applyDefaultSeedToGradeData(gradeTitle: String, hadStoredTitlesKey: Bool, hadStoredWordsKey: Bool, titles: inout [String], words: inout [String: [String]]) {
    let seed = DefaultSeedLoader.load()
    guard let gradeSeed = seed[gradeTitle], !gradeSeed.isEmpty else { return }
    func lessonOrderKey(_ title: String) -> (Int, String) {
        let map: [String: Int] = [
            "第一课": 1, "第二课": 2, "第三课": 3, "第四课": 4, "第五课": 5,
            "第六课": 6, "第七课": 7, "第八课": 8, "第九课": 9
        ]
        if let n = map[title] { return (n, "") }
        return (999, title)
    }
    let orderedSeedLessonTitles = gradeSeed.keys.sorted { a, b in
        let ka = lessonOrderKey(a), kb = lessonOrderKey(b)
        if ka.0 != kb.0 { return ka.0 < kb.0 }
        return ka.1 < kb.1
    }
    for t in orderedSeedLessonTitles where !titles.contains(t) { titles.append(t) }
    if !hadStoredWordsKey, words.isEmpty {
        words = gradeSeed
    } else {
        for (lesson, defaultLines) in gradeSeed {
            if words[lesson] == nil || words[lesson]?.isEmpty == true {
                if !defaultLines.isEmpty { words[lesson] = defaultLines }
                else if words[lesson] == nil { words[lesson] = [] }
            }
        }
    }
}

private func saveGradeDataToStorage(grade: String, data: GradeData) {
    UserDefaults.standard.set(data.titles, forKey: keyLessonTitles(grade: grade))
    guard let encoded = try? JSONEncoder().encode(data.words) else { return }
    UserDefaults.standard.set(encoded, forKey: keyLessonWords(grade: grade))
}

/// 默认词库（随 App 打包）：年级 -> 课程名 -> 默认词语行数组
private typealias DefaultSeed = [String: [String: [String]]]

private enum DefaultSeedLoader {
    static var cached: DefaultSeed?

    static func load() -> DefaultSeed {
        if let cached { return cached }
        guard let url = Bundle.main.url(forResource: "defaults", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(DefaultSeed.self, from: data) else {
            cached = [:]
            return [:]
        }
        cached = decoded
        return decoded
    }
}

/// 课程页默认课程名配置（随 App 打包）：年级 -> 默认课程名数组，用于首次进入该年级时展示的课程列表
private typealias DefaultCourseNames = [String: [String]]

private enum DefaultCourseNamesLoader {
    static var cached: DefaultCourseNames?

    static func load() -> DefaultCourseNames {
        if let cached { return cached }
        guard let url = Bundle.main.url(forResource: "courseNames", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(DefaultCourseNames.self, from: data) else {
            cached = [:]
            return [:]
        }
        cached = decoded
        return decoded
    }
}

/// 入口页：浅绿渐变 + 4×4 年级网格 +「继续上次听写」；path 控制「年级→课程→词语」
struct GradeSelectionView: View {
    private let gradeTitles: [String] = [
        "一年级上", "一年级下",
        "二年级上", "二年级下",
        "三年级上", "三年级下",
        "四年级上", "四年级下",
        "五年级上", "五年级下",
        "六年级上", "六年级下"
    ]
    /// 4 行 × 4 列 = 16 格，前 12 个为年级，后 4 格占位保持版式
    private let homeGridColumns = 4
    private let homeGridRows = 4

    @State private var navPath: [NavRoute] = []
    @State private var gradeData: [String: GradeData] = [:]
    @State private var showWeeklyReportPlaceholder = false

    private var hasLastDictation: Bool {
        let g = UserDefaults.standard.string(forKey: kLastDictationGradeKey) ?? ""
        let l = UserDefaults.standard.string(forKey: kLastDictationLessonKey) ?? ""
        return !g.isEmpty && !l.isEmpty
    }

    /// 16 格：有年级的显示按钮，无年级则 nil（留白格）
    private var homeGridSlots: [(index: Int, title: String?)] {
        let total = homeGridColumns * homeGridRows
        return (0..<total).map { i in
            if i < gradeTitles.count {
                return (i, gradeTitles[i])
            }
            return (i, nil)
        }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            ZStack {
                LinearGradient(
                    colors: [Design.homeGradientTop, Design.homeGradientBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    homeTopBar
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 16)

                    ScrollView(showsIndicators: false) {
                        homeGradeGrid4x4
                            .padding(.horizontal, 14)
                    }
                    .frame(maxHeight: .infinity)

                    continueLastDictationButton
                        .padding(.horizontal, 22)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: NavRoute.self) { route in
                switch route {
                case .grade(let gradeTitle):
                    CoursePageWithData(
                        gradeTitle: gradeTitle,
                        gradeData: $gradeData,
                        onLessonTap: { lessonTitle in
                            navPath.append(.lesson(grade: gradeTitle, title: lessonTitle))
                        },
                        onBackToGrade: { navPath.removeAll() },
                        onWeeklyReport: { navPath.append(.weeklyReport(gradeTitle)) }
                    )
                case .lesson(let gradeTitle, let lessonTitle):
                    LessonDetailView(
                        lessonTitle: lessonTitle,
                        words: Binding(
                            get: { gradeData[gradeTitle]?.words[lessonTitle] ?? [] },
                            set: { newValue in
                                guard var d = gradeData[gradeTitle] else { return }
                                d.words[lessonTitle] = newValue
                                gradeData[gradeTitle] = d
                                saveGradeDataToStorage(grade: gradeTitle, data: d)
                            }
                        )
                    )
                case .weeklyReport(let gradeTitle):
                    WeeklyReportPlaceholderView(gradeTitle: gradeTitle)
                }
            }
            .onChange(of: navPath) { _, newPath in
                if let last = newPath.last, case .lesson(let g, let t) = last {
                    UserDefaults.standard.set(g, forKey: kLastDictationGradeKey)
                    UserDefaults.standard.set(t, forKey: kLastDictationLessonKey)
                }
            }
            .alert("本周报告", isPresented: $showWeeklyReportPlaceholder) {
                Button("好的", role: .cancel) {}
            } message: {
                Text("功能开发中，敬请期待。")
            }
        }
    }

    private var homeTopBar: some View {
        HStack {
            Image(systemName: "chevron.left")
                .font(.title2.weight(.medium))
                .foregroundStyle(Design.homeAccentGreen)
                .opacity(0.45)
            Spacer()
            Button {
                showWeeklyReportPlaceholder = true
            } label: {
                Text("本周报告")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Design.homeAccentGreen)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(Design.homeReportCapsuleFill)
                    )
                    .overlay(
                        Capsule()
                            .stroke(Design.homeAccentGreen.opacity(0.45), lineWidth: 1.5)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var homeGradeGrid4x4: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: homeGridColumns)
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(homeGridSlots, id: \.index) { slot in
                if let title = slot.title {
                    HomeGradeCard(title: title, avatarIndex: slot.index) {
                        navPath.append(.grade(title))
                    }
                } else {
                    Color.clear
                        .aspectRatio(0.82, contentMode: .fit)
                }
            }
        }
    }

    private var continueLastDictationButton: some View {
        Button {
            continueLastDictation()
        } label: {
            Text("继续上次听写")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Design.homeContinueGradientStart.opacity(hasLastDictation ? 1 : 0.5),
                                    Design.homeContinueGradientEnd.opacity(hasLastDictation ? 1 : 0.5)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
                .overlay(
                    Capsule()
                        .stroke(Design.buttonBorder.opacity(hasLastDictation ? 0.35 : 0.15), lineWidth: Design.borderWidth)
                )
                .shadow(color: Color.black.opacity(hasLastDictation ? 0.12 : 0.05), radius: 10, y: 5)
        }
        .buttonStyle(.plain)
        .disabled(!hasLastDictation)
    }

    private func continueLastDictation() {
        let g = UserDefaults.standard.string(forKey: kLastDictationGradeKey) ?? ""
        let l = UserDefaults.standard.string(forKey: kLastDictationLessonKey) ?? ""
        guard !g.isEmpty, !l.isEmpty else { return }
        if gradeData[g] == nil {
            gradeData[g] = loadGradeDataFromStorage(grade: g)
        }
        navPath = [.grade(g), .lesson(grade: g, title: l)]
    }
}

/// 课程页包装：首次进入时从存储加载该年级数据，再交给 ContentView，保证与顶层单栈导航一致
private struct CoursePageWithData: View {
    let gradeTitle: String
    @Binding var gradeData: [String: GradeData]
    var onLessonTap: (String) -> Void
    var onBackToGrade: () -> Void
    var onWeeklyReport: () -> Void

    var body: some View {
        Group {
            if let data = gradeData[gradeTitle] {
                ContentView(
                    gradeTitle: gradeTitle,
                    lessonTitles: Binding(
                        get: { gradeData[gradeTitle]?.titles ?? [] },
                        set: { newVal in
                            var d = gradeData[gradeTitle] ?? GradeData(titles: [], words: [:])
                            d.titles = newVal
                            gradeData[gradeTitle] = d
                            saveGradeDataToStorage(grade: gradeTitle, data: d)
                        }
                    ),
                    lessonWords: Binding(
                        get: { gradeData[gradeTitle]?.words ?? [:] },
                        set: { newVal in
                            var d = gradeData[gradeTitle] ?? GradeData(titles: [], words: [:])
                            d.words = newVal
                            gradeData[gradeTitle] = d
                            saveGradeDataToStorage(grade: gradeTitle, data: d)
                        }
                    ),
                    onLessonTap: onLessonTap,
                    onBackToGrade: onBackToGrade,
                    onWeeklyReport: onWeeklyReport
                )
            } else {
                ProgressView("加载中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onAppear {
                        gradeData[gradeTitle] = loadGradeDataFromStorage(grade: gradeTitle)
                    }
            }
        }
    }
}

/// 课程网格主界面：深绿顶栏 + 3 列浅绿胶囊按钮，按设计图样式
struct ContentView: View {
    let gradeTitle: String
    @Binding var lessonTitles: [String]
    @Binding var lessonWords: [String: [String]]
    var onLessonTap: (String) -> Void
    var onBackToGrade: () -> Void
    var onWeeklyReport: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 3)
    @State private var showAddLessonSheet = false
    @State private var newLessonName = ""
    @State private var editingLessonItem: EditLessonItem?

    /// 「二年级下」→「二年级下册」
    private var displayGradeTitle: String {
        if gradeTitle.hasSuffix("上") { return gradeTitle + "册" }
        if gradeTitle.hasSuffix("下") { return gradeTitle + "册" }
        return gradeTitle
    }

    var body: some View {
        VStack(spacing: 0) {
            courseNavBar
            ScrollView(showsIndicators: false) {
                courseButtonGrid
                    .padding(.horizontal, 20)
                    .padding(.top, 28)
                    .padding(.bottom, 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
        }
        .background(Color.white)
        .navigationBarHidden(true)
        .sheet(isPresented: $showAddLessonSheet) {
            addLessonSheet
        }
        .sheet(item: $editingLessonItem) { item in
            EditLessonSheet(
                item: item,
                lessonTitles: $lessonTitles,
                lessonWords: $lessonWords,
                onSave: { },
                onDismiss: { editingLessonItem = nil }
            )
        }
    }

    /// 深绿顶栏：白色返回箭头、返回年级、居中标题、每周报告
    private var courseNavBar: some View {
        ZStack {
            Design.courseNavBarGreen
                .ignoresSafeArea(edges: .top)
            HStack(spacing: 12) {
                Button(action: { onBackToGrade() }) {
                    Image(systemName: "chevron.left")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                Button(action: { onBackToGrade() }) {
                    Text("返回年级")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(Color.white)
                                .overlay(Capsule().stroke(Color.black.opacity(0.35), lineWidth: 1.5))
                        )
                }
                .buttonStyle(.plain)
                Spacer()
                Text(displayGradeTitle)
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                Spacer()
                Button(action: { onWeeklyReport() }) {
                    Text("每周报告")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Design.courseWeeklyReportGreen))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .padding(.top, 8)
        }
        .frame(height: 56)
    }

    /// 3 列浅绿胶囊课程按钮网格
    private var courseButtonGrid: some View {
        VStack(spacing: 16) {
            let rows = chunkedLessonRows()
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 16) {
                    ForEach(row, id: \.offset) { index, title in
                        CourseCapsuleButton(title: title) {
                            onLessonTap(title)
                        }
                        .onLongPressGesture(minimumDuration: 0.5) {
                            editingLessonItem = EditLessonItem(index: index, currentName: title)
                        }
                    }
                    ForEach(0..<(3 - row.count), id: \.self) { _ in
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                    }
                }
            }
            Button(action: { showAddLessonSheet = true }) {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                    Text("添加课程")
                        .font(.subheadline)
                        .fontWeight(.medium)
                }
                .foregroundStyle(Design.courseWeeklyReportGreen)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    Capsule()
                        .fill(Design.courseButtonGreen)
                        .overlay(Capsule().stroke(Design.courseWeeklyReportGreen.opacity(0.5), lineWidth: 1))
                )
            }
            .buttonStyle(.plain)
        }
    }

    /// 将课程列表按每行 3 个分块，用于可滑动网格与松手对齐
    private func chunkedLessonRows() -> [[(offset: Int, element: String)]] {
        let enumerated = Array(lessonTitles.enumerated())
        return stride(from: 0, to: enumerated.count, by: 3).map {
            Array(enumerated[$0 ..< min($0 + 3, enumerated.count)])
        }
    }

    /// 「添加课程」弹窗：输入课程名（如「第十课」）后确定即可加入列表
    private var addLessonSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("例如：第十课", text: $newLessonName)
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("课程名称")
                }
            }
            .navigationTitle("添加课程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        newLessonName = ""
                        showAddLessonSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        let name = newLessonName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty {
                            var updated = lessonTitles
                            updated.append(name)
                            lessonTitles = updated
                        }
                        newLessonName = ""
                        showAddLessonSheet = false
                    }
                    .disabled(newLessonName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onDisappear { newLessonName = "" }
    }
}

/// 长按课程按钮时用于弹出编辑名称的 item
private struct EditLessonItem: Identifiable {
    let id = UUID()
    let index: Int
    let currentName: String
}

/// 修改课程名称的弹窗
private struct EditLessonSheet: View {
    let item: EditLessonItem
    @Binding var lessonTitles: [String]
    @Binding var lessonWords: [String: [String]]
    var onSave: (() -> Void)?
    let onDismiss: () -> Void
    @State private var name: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("课程名称", text: $name)
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("修改名称")
                }
            }
            .navigationTitle("修改课程名")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { name = item.currentName }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onDismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        let newName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !newName.isEmpty else { return }
                        let oldName = item.currentName
                        if oldName != newName {
                            var words = lessonWords
                            words[newName] = words[oldName] ?? []
                            words.removeValue(forKey: oldName)
                            lessonWords = words
                        }
                        var titles = lessonTitles
                        titles[item.index] = newName
                        lessonTitles = titles
                        onSave?()
                        onDismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// 从上传的设计图整屏截图中，按 4×4 网格裁出对应格子的头像（归一化区域可按真机效果微调）
private enum GradeMockupAvatarCrop {
    /// 整张图中「4×4 年级按钮」外接矩形（相对宽高的 0…1）
    static let gridRect = CGRect(x: 0.055, y: 0.118, width: 0.89, height: 0.505)

    static func cellUIImage(avatarIndex: Int) -> UIImage? {
        guard let image = UIImage(named: "GradeHomeAvatars"),
              let cg = image.cgImage else { return nil }
        let row = avatarIndex / 4
        let col = avatarIndex % 4
        let pxW = CGFloat(cg.width)
        let pxH = CGFloat(cg.height)
        let g = gridRect
        let gx = g.origin.x * pxW
        let gy = g.origin.y * pxH
        let cellW = g.size.width * pxW / 4
        let cellH = g.size.height * pxH / 4
        let x = gx + CGFloat(col) * cellW
        let y = gy + CGFloat(row) * cellH
        /// 每格内偏上裁剪，尽量以圆形圈住卡通头像、少带底部文字
        let avatarH = cellH * 0.62
        let yInset = cellH * 0.06
        var rect = CGRect(x: x, y: y + yInset, width: cellW, height: avatarH).integral
        let bounds = CGRect(x: 0, y: 0, width: pxW, height: pxH)
        rect = rect.intersection(bounds)
        guard rect.width >= 2, rect.height >= 2, let cropped = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}

/// 设计图头像：圆形显示；资源缺失时回退 SF Symbol
private struct GradeMockupAvatarView: View {
    let avatarIndex: Int
    private let size: CGFloat = 50

    var body: some View {
        Group {
            if let ui = GradeMockupAvatarCrop.cellUIImage(avatarIndex: avatarIndex) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.65), lineWidth: 1.5)
                    )
            } else {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.9))
                        .frame(width: size, height: size)
                    Image(systemName: "figure.child")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Design.homeAccentGreen)
                }
            }
        }
        .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
    }
}

/// 首页年级格：圆角矩形 + 柠绿渐变底 + 外阴影 + 顶缘微高光；头像来自设计图裁剪（与课程按钮同系蓝描边）
private struct HomeGradeCard: View {
    let title: String
    var avatarIndex: Int = 0
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                GradeMockupAvatarView(avatarIndex: avatarIndex)
                Text(title)
                    .font(.system(.caption, design: .rounded))
                    .fontWeight(.bold)
                    .foregroundStyle(Color.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Design.homeCardTop, Design.homeCardBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.55), Color.white.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: Color.black.opacity(0.10), radius: 8, y: 4)
                .shadow(color: Design.homeAccentGreen.opacity(0.12), radius: 2, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Design.buttonBorder.opacity(0.55), lineWidth: 1.5)
            )
        }
        .buttonStyle(HomeGradeCardButtonStyle())
        .aspectRatio(0.82, contentMode: .fit)
    }
}

private struct HomeGradeCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}

// 首页年级卡片：大圆角、浅绿底、蓝边框，排版更圆润（旧版单卡样式，保留备用）
private struct GradeCardView: View {
    let title: String
    private let cornerRadius: CGFloat = 28
    private let cardHeight: CGFloat = 220

    var body: some View {
        Text(title)
            .font(.title)
            .fontWeight(.semibold)
            .foregroundColor(Design.buttonText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: cardHeight)
            .padding(.horizontal, 24)
            .background(Design.buttonBackground)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Design.buttonBorder, lineWidth: Design.borderWidth)
            )
    }
}

/// 课程页胶囊按钮：浅绿背景、圆角胶囊、黑色文字
private struct CourseCapsuleButton: View {
    let title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    Capsule()
                        .fill(Design.courseButtonGreen)
                        .overlay(Capsule().stroke(Design.courseWeeklyReportGreen.opacity(0.35), lineWidth: 1))
                )
        }
        .buttonStyle(.plain)
    }
}

/// 每周报告占位页
private struct WeeklyReportPlaceholderView: View {
    let gradeTitle: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "chart.bar.doc.horizontal")
                .font(.system(size: 56))
                .foregroundStyle(Design.courseNavBarGreen.opacity(0.6))
            Text("每周报告")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(.black)
            Text("\(gradeTitle) 的每周报告功能开发中")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("返回") { dismiss() }
            }
        }
    }
}

// 课程按钮的纯外观（用于 NavigationLink 等，不拦截点击）
struct LessonButtonLabel: View {
    let title: String
    var height: CGFloat = 72

    var body: some View {
        Text(title)
            .font(.title2)
            .fontWeight(.medium)
            .foregroundColor(Design.buttonText)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(Design.buttonBackground)
            .overlay(
                RoundedRectangle(cornerRadius: Design.cornerRadius)
                    .stroke(Design.buttonBorder, lineWidth: Design.borderWidth)
            )
            .cornerRadius(Design.cornerRadius)
    }
}

// 课程/添加按钮：圆角矩形、浅绿底、蓝边框、黑色文字
struct LessonButton: View {
    let title: String

    var body: some View {
        Button(action: { /* 点击导航或添加逻辑 */ }) {
            LessonButtonLabel(title: title)
        }
        .buttonStyle(LessonButtonStyle())
    }
}

struct LessonButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// 年级导航用的 item，需要同时是 Identifiable + Hashable 才能用于 navigationDestination(item:)
private struct GradeItem: Identifiable, Hashable {
    let id = UUID()
    let title: String
}

/// 单个年级的课程名与词库，用于在顶层统一管理导航栈
private struct GradeData: Equatable {
    var titles: [String]
    var words: [String: [String]]
}

/// 用于顶层「进入某课」导航：年级 + 课程名
private struct LessonDestinationItem: Hashable {
    let gradeTitle: String
    let lessonTitle: String
}

/// 导航路径：用 path 控制栈，保证「年级 → 课程 → 词语」逐层返回
private enum NavRoute: Hashable {
    case grade(String)           // 进入某年级课程页
    case lesson(grade: String, title: String)  // 进入某课词语页
    case weeklyReport(String)    // 每周报告（年级）
}

#Preview {
    GradeSelectionView()
}
