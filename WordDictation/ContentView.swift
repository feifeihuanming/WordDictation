//
//  ContentView.swift
//  WordDictation
//
//  主界面：课程网格 + 添加按钮（与设计图一致）
//

import SwiftUI

// 设计图配色（供主界面与课程详情等共用）
enum Design {
    static let buttonBackground = Color(red: 0.56, green: 0.93, blue: 0.56)  // 浅绿 #90EE90
    static let buttonBorder = Color(red: 0.25, green: 0.41, blue: 0.88)       // 蓝 #4169E1
    static let buttonText = Color.black
    static let screenBackground = Color.white
    static let cornerRadius: CGFloat = 12
    static let borderWidth: CGFloat = 2
}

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

/// 入口页：左右滑动选择年级；用 path 控制「年级→课程→词语」同一栈，返回时先回课程再回年级
struct GradeSelectionView: View {
    private let gradeTitles: [String] = [
        "一年级上", "一年级下",
        "二年级上", "二年级下",
        "三年级上", "三年级下",
        "四年级上", "四年级下",
        "五年级上", "五年级下",
        "六年级上", "六年级下"
    ]
    @State private var selectedGradeIndex: Int = 0
    /// 导航路径：[] = 年级选择，[.grade] = 课程页，[.grade, .lesson] = 词语页，返回时逐层 pop
    @State private var navPath: [NavRoute] = []
    @State private var gradeData: [String: GradeData] = [:]

    var body: some View {
        NavigationStack(path: $navPath) {
            ZStack {
                Design.screenBackground
                    .ignoresSafeArea()

                VStack(spacing: 32) {
                    Spacer()
                        .frame(height: 80)

                    Text("请选择年级")
                        .font(.title2)
                        .fontWeight(.medium)
                        .foregroundColor(.primary)

                    TabView(selection: $selectedGradeIndex) {
                        ForEach(gradeTitles.indices, id: \.self) { index in
                            GradeCardView(title: gradeTitles[index])
                                .padding(.horizontal, 56)
                                .tag(index)
                                .onTapGesture {
                                    navPath.append(.grade(gradeTitles[index]))
                                }
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))

                    Spacer()
                }
            }
            .navigationTitle("年级选择")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: NavRoute.self) { route in
                switch route {
                case .grade(let gradeTitle):
                    CoursePageWithData(
                        gradeTitle: gradeTitle,
                        gradeData: $gradeData,
                        onLessonTap: { lessonTitle in
                            navPath.append(.lesson(grade: gradeTitle, title: lessonTitle))
                        }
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
                }
            }
            .onAppear {
                let saved = UserDefaults.standard.integer(forKey: "lastSelectedGradeIndex")
                if gradeTitles.indices.contains(saved) {
                    selectedGradeIndex = saved
                }
            }
            .onChange(of: selectedGradeIndex) { _, newValue in
                UserDefaults.standard.set(newValue, forKey: "lastSelectedGradeIndex")
            }
        }
    }
}

/// 课程页包装：首次进入时从存储加载该年级数据，再交给 ContentView，保证与顶层单栈导航一致
private struct CoursePageWithData: View {
    let gradeTitle: String
    @Binding var gradeData: [String: GradeData]
    var onLessonTap: (String) -> Void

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
                    onLessonTap: onLessonTap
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

/// 课程网格主界面：由顶层传入课程名与词库的 Binding，点击课程通过 onLessonTap 由同一导航栈 push 词语页
struct ContentView: View {
    let gradeTitle: String
    @Binding var lessonTitles: [String]
    @Binding var lessonWords: [String: [String]]
    /// 点击某课程时由顶层压栈到词语页（同一 NavigationStack）
    var onLessonTap: (String) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 24), count: 3)
    @State private var showAddLessonSheet = false
    @State private var newLessonName = ""
    @State private var editingLessonItem: EditLessonItem?

    var body: some View {
        ZStack {
            Design.screenBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    Spacer()
                        .frame(height: 24)

                    ForEach(Array(chunkedLessonRows().enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 24) {
                            ForEach(row, id: \.offset) { index, title in
                                LessonButtonLabel(title: title)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        onLessonTap(title)
                                    }
                                    .onLongPressGesture(minimumDuration: 0.5) {
                                        editingLessonItem = EditLessonItem(index: index, currentName: title)
                                    }
                            }
                            ForEach(0..<(3 - row.count), id: \.self) { _ in
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 72)
                            }
                        }
                        .padding(.horizontal, 40)
                    }

                    Spacer()
                        .frame(height: 32)

                    Button(action: { showAddLessonSheet = true }) {
                        LessonButtonLabel(title: "添加")
                    }
                    .buttonStyle(LessonButtonStyle())
                    .frame(maxWidth: 200)

                    Spacer()
                        .frame(height: 48)
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
        }
        .navigationTitle(gradeTitle)
        .navigationBarTitleDisplayMode(.inline)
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

// 首页年级卡片：大圆角、浅绿底、蓝边框，排版更圆润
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
}

#Preview {
    GradeSelectionView()
}
