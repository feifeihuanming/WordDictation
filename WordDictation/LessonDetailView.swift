//
//  LessonDetailView.swift
//  WordDictation
//
//  课程详情：词语列表，底部有「播放」「手动添加」「图片添加」等
//

import SwiftUI
import AVFoundation
import PhotosUI
import Vision
import UniformTypeIdentifiers
import UIKit

/// 词语间隔（秒）持久化，退出或返回后再进入词语列表仍保留
private let kPlayIntervalSecondsKey = "wordDictationPlayIntervalSeconds"

struct LessonDetailView: View {
    let lessonTitle: String
    @Binding var words: [String]
    @Environment(\.dismiss) private var dismiss
    /// iOS 26 模拟器下，sheet/alert 场景可能导致 Binding 更新不刷新；用本地副本做 UI 数据源，再自动回写
    @State private var localWords: [String] = []
    /// 用手动添加 sheet 的 item 驱动，避免 iPad 上点输入框时 sheet 被误关
    @State private var addWordSheetItem: AddWordSheetItem?
    @State private var speechSynthesizer = AVSpeechSynthesizer()
    /// 词语之间的播放间隔（秒），范围 1～30；从 UserDefaults 恢复
    @State private var playIntervalSeconds: Double = 15
    /// 每行内每个片段（按「、」分）的字体颜色状态：0 黑 1 绿 2 红，点击该片段循环
    @State private var wordTextColorStates: [[Int]] = []
    /// 图片添加：选图与 OCR 结果
    @State private var showImageAddSheet = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var imageForOCR: UIImage?
    @State private var extractedSegments: [String] = []
    @State private var selectedSegmentIndices: Set<Int> = []
    @State private var isExtractingText = false
    @State private var showFileImporter = false
    /// 长按某行词语时弹出编辑，非 nil 时显示编辑 sheet
    @State private var editingWordRowItem: EditWordRowItem?
    /// 当前是否在播放（用于播放/暂停合一按钮：播放时显示竖线，否则显示三角形）
    @State private var isPlaying = false
    /// 用于在全部朗读结束时把 isPlaying 置为 false
    @State private var speechFinishDelegate = SpeechFinishDelegate()
    /// 每次开始播放时 +1，暂停时再 +1，使未执行的 asyncAfter 不再 speak
    @State private var playbackSession = PlaybackSession()
    /// 「播放错字」是否正在播放（用于该按钮的三角形/双竖线图标）
    @State private var isPlayingWrongWords = false
    /// 播放全部：总段数（用于判断能否从暂停处继续）
    @State private var playAllTotalSegments = 0
    /// 播放全部：暂停时已播完的段数，恢复时从该下标继续
    @State private var playAllFinishedCount = 0
    /// 播放错字：当前列表（用于恢复时从中间继续）
    @State private var wrongWordsSegments: [String] = []
    /// 播放错字：暂停时已播完的段数，恢复时从该下标继续
    @State private var wrongWordsFinishedCount = 0

    /// 「播放全部」或「播放错字」进行中时隐藏词语，暂停或播放结束后恢复
    private var isHidingWordsForPlayback: Bool {
        isPlaying || isPlayingWrongWords
    }

    var body: some View {
        VStack(spacing: 0) {
            wordListNavBar
            ZStack {
                if localWords.isEmpty {
                    emptyView
                } else if isHidingWordsForPlayback {
                    wordsHiddenDuringPlaybackPlaceholder
                } else {
                    wordListView
                }
            }
            bottomControls
        }
        .background(
            LinearGradient(
                colors: [Design.wordListGradientTop, Design.wordListGradientBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .navigationBarHidden(true)
        .fullScreenCover(item: $addWordSheetItem) { _ in
            AddWordFullScreenView(
                onConfirm: { toAdd in
                    var updated = localWords
                    updated.append(contentsOf: toAdd)
                    localWords = updated
                    DispatchQueue.main.async {
                        addWordSheetItem = nil
                    }
                },
                onDismiss: { addWordSheetItem = nil }
            )
        }
        .sheet(isPresented: $showImageAddSheet) {
            imageAddSheet
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            Task { await loadImageAndExtractText(newItem) }
        }
        .sheet(item: $editingWordRowItem) { item in
            EditWordRowSheet(
                item: item,
                words: $localWords,
                onSave: { index, newText in
                    applyWordRowEdit(index: index, newText: newText)
                    editingWordRowItem = nil
                },
                onDismiss: { editingWordRowItem = nil }
            )
        }
        .onAppear {
            if localWords != words {
                localWords = words
            }
            applySavedPlayIntervalIfNeeded()
            speechSynthesizer.delegate = speechFinishDelegate
            speechFinishDelegate.isPlayingBinding = $isPlaying
            speechFinishDelegate.isPlayingWrongWordsBinding = $isPlayingWrongWords
            speechFinishDelegate.playAllFinishedCountBinding = $playAllFinishedCount
            speechFinishDelegate.wrongWordsFinishedCountBinding = $wrongWordsFinishedCount
        }
        .onChange(of: playIntervalSeconds) { _, newValue in
            let clamped = min(30, max(1, newValue))
            UserDefaults.standard.set(clamped, forKey: kPlayIntervalSecondsKey)
        }
        .onChange(of: words) { _, newValue in
            if localWords != newValue {
                localWords = newValue
            }
        }
        .onChange(of: localWords) { _, newValue in
            if words != newValue {
                words = newValue
            }
        }
    }

    /// 顶部导航栏：浅绿渐变背景、白色返回箭头、居中黑色标题
    private var wordListNavBar: some View {
        ZStack {
            LinearGradient(
                colors: [Design.wordListGradientTop, Design.wordListGradientBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(lessonTitle)
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundStyle(.black)
                Spacer()
                Color.clear
                    .frame(width: 36, height: 36)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .padding(.top, 8)
        }
        .frame(height: 52)
    }

    /// 无词语时的空页面
    private var emptyView: some View {
        VStack(spacing: 16) {
            Image(systemName: "text.book.closed")
                .font(.system(size: 52))
                .foregroundStyle(Design.courseWeeklyReportGreen.opacity(0.5))
            Text("暂无词语")
                .font(.title3)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 听写进行中占位：不展示词语内容，暂停或结束后回到列表
    private var wordsHiddenDuringPlaybackPlaceholder: some View {
        VStack(spacing: 16) {
            Image(systemName: "ear.and.waveform")
                .font(.system(size: 44))
                .foregroundStyle(Design.courseWeeklyReportGreen.opacity(0.5))
            Text("听写中")
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
            Text("暂停或播放结束后将显示词语")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 词语列表：多行白色圆角框，每行「单字+组词」；点击片段循环 黑→绿→红；长按编辑/删除
    private var wordListView: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 12) {
                ForEach(Array(localWords.enumerated()), id: \.offset) { rowIndex, rowText in
                    WordRowView(
                        rowIndex: rowIndex,
                        rowText: rowText,
                        wordTextColorStates: $wordTextColorStates,
                        segmentsForRow: segmentsForRow,
                        segmentTextColor: segmentTextColor,
                        onSegmentTap: { segIndex in
                            if rowIndex < wordTextColorStates.count,
                               segIndex < wordTextColorStates[rowIndex].count {
                                var row = wordTextColorStates[rowIndex]
                                row[segIndex] = (row[segIndex] + 1) % 3
                                wordTextColorStates[rowIndex] = row
                            }
                        },
                        onEdit: { editingWordRowItem = EditWordRowItem(index: rowIndex, text: rowText) },
                        onDelete: { deleteWordRow(at: rowIndex) }
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: localWords.count) { _, newCount in
            while wordTextColorStates.count < newCount {
                let idx = wordTextColorStates.count
                let n = segmentsForRow(localWords[idx]).count
                wordTextColorStates.append(Array(repeating: 0, count: max(1, n)))
            }
            if wordTextColorStates.count > newCount {
                wordTextColorStates.removeLast(wordTextColorStates.count - newCount)
            }
        }
        .onAppear {
            if wordTextColorStates.count != localWords.count {
                wordTextColorStates = localWords.map { row in
                    let n = segmentsForRow(row).count
                    return Array(repeating: 0, count: max(1, n))
                }
            }
        }
    }

    /// 单行词语视图（含长按编辑/删除），独立成 View 以便 contextMenu 内可访问 rowIndex/rowText
    private struct WordRowView: View {
        let rowIndex: Int
        let rowText: String
        @Binding var wordTextColorStates: [[Int]]
        let segmentsForRow: (String) -> [String]
        let segmentTextColor: (Int, Int) -> Color
        let onSegmentTap: (Int) -> Void
        let onEdit: () -> Void
        let onDelete: () -> Void

        var body: some View {
            let segments = segmentsForRow(rowText)
            HStack(alignment: .center, spacing: 4) {
                ForEach(Array(segments.enumerated()), id: \.offset) { segIndex, segment in
                    Button {
                        onSegmentTap(segIndex)
                    } label: {
                        Text(segment)
                            .font(.body)
                            .fontWeight(.bold)
                            .foregroundColor(segmentTextColor(rowIndex, segIndex))
                    }
                    .buttonStyle(PlainButtonStyle())
                    if segIndex < segments.count - 1 {
                        Text("、")
                            .font(.body)
                            .foregroundColor(.black)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.04), radius: 4, y: 2)
            .contextMenu {
                Button {
                    onEdit()
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
    }

    /// 一行按「、」拆成多个片段，无顿号则整行为一格
    private func segmentsForRow(_ rowText: String) -> [String] {
        let parts = rowText.split(separator: "、").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        if parts.isEmpty || parts.allSatisfy({ $0.isEmpty }) {
            return [rowText]
        }
        return parts.filter { !$0.isEmpty }
    }

    /// 0 黑 1 绿 2 红
    private func segmentTextColor(rowIndex: Int, segIndex: Int) -> Color {
        guard rowIndex < wordTextColorStates.count, segIndex < wordTextColorStates[rowIndex].count else { return .black }
        let state = wordTextColorStates[rowIndex][segIndex]
        switch state {
        case 1: return Color(red: 0.2, green: 0.6, blue: 0.2)     // 绿色
        case 2: return Color(red: 0.8, green: 0.2, blue: 0.2)     // 红色
        default: return Color.black
        }
    }

    /// 从 UserDefaults 恢复上次保存的词语间隔（1～30 秒）
    private func applySavedPlayIntervalIfNeeded() {
        guard UserDefaults.standard.object(forKey: kPlayIntervalSecondsKey) != nil else { return }
        let v = UserDefaults.standard.double(forKey: kPlayIntervalSecondsKey)
        let clamped = min(30, max(1, v))
        playIntervalSeconds = clamped
    }

    /// 底部控制区：词语间隔滑块 + 四颗浅绿圆角按钮（播放全部、播放错字、手动添加、图片添加）
    private var bottomControls: some View {
        VStack(spacing: 14) {
            intervalControlBar
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    wordListButton(title: "播放全部", icon: isPlaying ? "pause.fill" : "play.fill", action: togglePlayPause, disabled: localWords.isEmpty)
                    wordListButton(title: "播放错字", icon: isPlayingWrongWords ? "pause.fill" : "play.fill", action: togglePlayWrongWords, disabled: localWords.isEmpty)
                }
                HStack(spacing: 10) {
                    wordListButton(title: "手动添加", icon: nil, action: { addWordSheetItem = AddWordSheetItem() }, disabled: false)
                    wordListButton(title: "图片添加", icon: nil, action: { showImageAddSheet = true }, disabled: false)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .padding(.bottom, 20)
    }

    private func wordListButton(title: String, icon: String?, action: @escaping () -> Void, disabled: Bool) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .bold))
                }
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Design.wordListButtonGreen)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Design.courseWeeklyReportGreen.opacity(0.4), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    /// 词语间隔滑块：1～30 秒，当前值显示在右侧
    private var intervalControlBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("词语间隔")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(.black)
                Spacer()
                Text("\(Int(playIntervalSeconds)) 秒")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Design.courseWeeklyReportGreen)
            }
            Slider(value: $playIntervalSeconds, in: 1...30, step: 1)
                .tint(Design.courseWeeklyReportGreen)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Design.wordListButtonGreen.opacity(0.7))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Design.courseWeeklyReportGreen.opacity(0.35), lineWidth: 1)
                )
        )
    }

    /// 按设定间隔依次朗读：每行按「、」拆成多个词语；startFrom > 0 时从该下标继续（暂停后恢复）
    private func playWords(startFrom: Int = 0) {
        guard !localWords.isEmpty else { return }
        speechSynthesizer.stopSpeaking(at: .immediate)
        let segmentsToSpeak = localWords.flatMap { segmentsForRow($0) }.filter { !$0.isEmpty }
        guard !segmentsToSpeak.isEmpty else { return }
        playbackSession.increment()
        let sessionId = playbackSession.currentId
        let session = playbackSession
        let total = segmentsToSpeak.count
        if startFrom == 0 {
            playAllTotalSegments = total
            playAllFinishedCount = 0
            speechFinishDelegate.totalExpected = total
            speechFinishDelegate.finishedCount = 0
            speechFinishDelegate.isPlayAllMode = true
        } else {
            speechFinishDelegate.isPlayAllMode = true
            speechFinishDelegate.totalExpected = playAllTotalSegments
            // finishedCount 保持为暂停时的值，不重置
        }
        let voice = AVSpeechSynthesisVoice(language: "zh-CN")
        let start = startFrom
        let end = startFrom == 0 ? total : playAllTotalSegments
        for (i, segment) in segmentsToSpeak.enumerated() {
            guard i >= start && i < end else { continue }
            let delay = Double(i - start) * playIntervalSeconds
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard session.currentId == sessionId else { return }
                let utterance = AVSpeechUtterance(string: segment)
                utterance.voice = voice
                utterance.rate = AVSpeechUtteranceDefaultSpeechRate
                speechSynthesizer.speak(utterance)
            }
        }
    }

    /// 只播放字体颜色为红色的词语；若没有则播放「哇 你太棒了 没有错词」。startFrom > 0 时从该下标继续（暂停后恢复）
    private func playWrongWords(startFrom: Int = 0) {
        speechSynthesizer.stopSpeaking(at: .immediate)
        playbackSession.increment()
        isPlaying = false

        var redSegments: [String] = []
        for rowIndex in 0..<localWords.count {
            guard rowIndex < wordTextColorStates.count else { continue }
            let segments = segmentsForRow(localWords[rowIndex])
            for segIndex in 0..<wordTextColorStates[rowIndex].count {
                guard segIndex < segments.count, wordTextColorStates[rowIndex][segIndex] == 2 else { continue }
                let text = segments[segIndex]
                if !text.isEmpty { redSegments.append(text) }
            }
        }

        if startFrom == 0 {
            wrongWordsSegments = redSegments.isEmpty ? ["哇 你太棒了 没有错词"] : redSegments
            wrongWordsFinishedCount = 0
        }

        let segmentsToSpeak = wrongWordsSegments
        guard !segmentsToSpeak.isEmpty else { return }

        let voice = AVSpeechSynthesisVoice(language: "zh-CN")
        let total = segmentsToSpeak.count
        if startFrom == 0 {
            speechFinishDelegate.totalExpected = total
            speechFinishDelegate.finishedCount = 0
            speechFinishDelegate.isPlayAllMode = false
        } else {
            speechFinishDelegate.totalExpected = total
            speechFinishDelegate.finishedCount = wrongWordsFinishedCount
            speechFinishDelegate.isPlayAllMode = false
        }

        if total == 1 && startFrom == 0 && segmentsToSpeak[0] == "哇 你太棒了 没有错词" {
            let utterance = AVSpeechUtterance(string: segmentsToSpeak[0])
            utterance.voice = voice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            speechSynthesizer.speak(utterance)
        } else {
            let sessionId = playbackSession.currentId
            let session = playbackSession
            for (i, segment) in segmentsToSpeak.enumerated() {
                guard i >= startFrom else { continue }
                let delay = Double(i - startFrom) * playIntervalSeconds
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard session.currentId == sessionId else { return }
                    let utterance = AVSpeechUtterance(string: segment)
                    utterance.voice = voice
                    utterance.rate = AVSpeechUtteranceDefaultSpeechRate
                    speechSynthesizer.speak(utterance)
                }
            }
        }
    }

    /// 「播放错字」播放/暂停合一：按一下播放（竖线），再按暂停（三角形）
    private func togglePlayWrongWords() {
        if isPlayingWrongWords {
            wrongWordsFinishedCount = speechFinishDelegate.finishedCount
            playbackSession.increment()
            speechSynthesizer.pauseSpeaking(at: .immediate)
            isPlayingWrongWords = false
        } else {
            if wrongWordsSegments.count > 0 && wrongWordsFinishedCount < wrongWordsSegments.count {
                playWrongWords(startFrom: wrongWordsFinishedCount)
            } else {
                playWrongWords(startFrom: 0)
            }
            isPlayingWrongWords = true
        }
    }

    /// 播放/暂停合一：按一下播放（显示竖线），再按暂停（显示三角形）
    private func togglePlayPause() {
        if isPlaying {
            playAllFinishedCount = speechFinishDelegate.finishedCount
            playbackSession.increment()
            speechSynthesizer.pauseSpeaking(at: .immediate)
            isPlaying = false
        } else {
            if playAllTotalSegments > 0 && playAllFinishedCount < playAllTotalSegments {
                playWords(startFrom: playAllFinishedCount)
            } else {
                playWords(startFrom: 0)
            }
            isPlaying = true
        }
    }

    /// 暂停当前播放（供内部或 delegate 将 isPlaying 置为 false 时使用）
    private func pauseWords() {
        speechSynthesizer.pauseSpeaking(at: .immediate)
        isPlaying = false
    }

    /// 应用某一行的编辑结果，并同步该行的颜色状态数量
    private func applyWordRowEdit(index: Int, newText: String) {
        guard index < localWords.count else { return }
        var w = localWords
        w[index] = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        localWords = w
        let n = max(1, segmentsForRow(w[index]).count)
        if index < wordTextColorStates.count {
            wordTextColorStates[index] = Array(repeating: 0, count: n)
        }
    }

    /// 删除某一行词语
    private func deleteWordRow(at index: Int) {
        guard index < localWords.count else { return }
        var w = localWords
        w.remove(at: index)
        localWords = w
        if index < wordTextColorStates.count {
            wordTextColorStates.remove(at: index)
        }
    }

    /// 「图片添加」弹窗：从相册或本地文件选图（支持 PNG/JPG）→ OCR → 勾选 → 添加
    private var imageAddSheet: some View {
        NavigationStack {
            List {
                Section {
                    PhotosPicker(
                        selection: $selectedPhotoItem,
                        matching: .images
                    ) {
                        HStack {
                            Image(systemName: "photo.on.rectangle.angled")
                                .foregroundColor(Design.buttonBorder)
                            Text("从相册选择图片")
                                .foregroundColor(Design.buttonText)
                        }
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        HStack {
                            Image(systemName: "folder")
                                .foregroundColor(Design.buttonBorder)
                            Text("从本地选择图片（PNG/JPG）")
                                .foregroundColor(Design.buttonText)
                        }
                    }
                } header: {
                    Text("选择图片")
                } footer: {
                    Text("支持 PNG、JPG 格式，可从相册或本地文件选择")
                }

                if isExtractingText {
                    Section {
                        HStack {
                            ProgressView()
                            Text("正在识别文字…")
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if !extractedSegments.isEmpty {
                    Section {
                        ForEach(Array(extractedSegments.enumerated()), id: \.offset) { index, segment in
                            let text = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                            if text.isEmpty { EmptyView() }
                            else {
                                Button {
                                    if selectedSegmentIndices.contains(index) {
                                        selectedSegmentIndices.remove(index)
                                    } else {
                                        selectedSegmentIndices.insert(index)
                                    }
                                } label: {
                                    HStack {
                                        Text(text)
                                            .foregroundColor(Design.buttonText)
                                        Spacer()
                                        if selectedSegmentIndices.contains(index) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(Design.buttonBorder)
                                        }
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("识别出的文字（点击勾选要添加的词语）")
                    }
                }
            }
            .navigationTitle("图片添加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        closeImageAddSheet()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加选中") {
                        addSelectedSegmentsToWords()
                        closeImageAddSheet()
                    }
                    .disabled(selectedSegmentIndices.isEmpty)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.png, .jpeg, .image],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    Task { await loadImageFromFileURL(url) }
                case .failure:
                    break
                }
            }
        }
        .onDisappear { closeImageAddSheet() }
    }

    private func closeImageAddSheet() {
        showImageAddSheet = false
        selectedPhotoItem = nil
        imageForOCR = nil
        extractedSegments = []
        selectedSegmentIndices = []
    }

    private func loadImageAndExtractText(_ item: PhotosPickerItem?) async {
        guard let item = item else { return }
        await MainActor.run { isExtractingText = true }
        defer { Task { @MainActor in isExtractingText = false } }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let uiImage = UIImage(data: data),
              let cgImage = uiImage.cgImage else {
            await MainActor.run { isExtractingText = false }
            return
        }
        let segments = extractTextFromImage(cgImage: cgImage)
        await MainActor.run {
            imageForOCR = uiImage
            extractedSegments = segments
            isExtractingText = false
        }
    }

    /// 从本地文件 URL 加载图片并做 OCR（支持 PNG/JPG，需配合 fileImporter 使用）
    private func loadImageFromFileURL(_ url: URL) async {
        await MainActor.run { isExtractingText = true }
        defer { Task { @MainActor in isExtractingText = false } }
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer { if didStartAccess { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let uiImage = UIImage(data: data),
              let cgImage = uiImage.cgImage else {
            await MainActor.run { isExtractingText = false }
            return
        }
        let segments = extractTextFromImage(cgImage: cgImage)
        await MainActor.run {
            imageForOCR = uiImage
            extractedSegments = segments
            isExtractingText = false
        }
    }

    /// 使用 Vision 从图片中识别文字，按行返回字符串数组
    private func extractTextFromImage(cgImage: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.recognitionLevel = .accurate
        var results: [String] = []
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        guard let observations = request.results else { return results }
        for obs in observations {
            guard let line = obs.topCandidates(1).first?.string else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            results.append(trimmed)
        }
        return results
    }

    private func addSelectedSegmentsToWords() {
        let toAdd = selectedSegmentIndices
            .sorted()
            .compactMap { index -> String? in
                guard index < extractedSegments.count else { return nil }
                let s = extractedSegments[index].trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            }
        var w = localWords
        w.append(contentsOf: toAdd)
        localWords = w
    }
}

/// 用于全屏添加词语的 identity
private struct AddWordSheetItem: Identifiable {
    let id = UUID()
}

/// 长按词语行时用于弹出编辑的 item
private struct EditWordRowItem: Identifiable {
    let id = UUID()
    let index: Int
    let text: String
}

/// 编辑某一行词语的弹窗
private struct EditWordRowSheet: View {
    let item: EditWordRowItem
    @Binding var words: [String]
    let onSave: (Int, String) -> Void
    let onDismiss: () -> Void
    @State private var text: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("本行词语，多个用「、」分隔", text: $text)
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("编辑词语")
                }
            }
            .navigationTitle("编辑")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { text = item.text }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onDismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        let newText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !newText.isEmpty {
                            onSave(item.index, newText)
                        } else {
                            onDismiss()
                        }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// 全屏「添加词语」界面：一行一个输入框，点「+」增加新行，确认后通过回调把每行内容交给父视图加入词语表
private struct AddWordFullScreenView: View {
    /// 确认时传入待添加的每行文案（非空），由父视图拼到 words 并关闭
    var onConfirm: ([String]) -> Void
    var onDismiss: () -> Void
    /// 每一行一个输入框，使用 Identifiable 模型保证动态增行时绑定稳定
    @State private var items: [WordLineItem] = [WordLineItem()]
    /// 当前正在编辑的输入框 id；确认前先失焦，确保最后一行内容写回
    @FocusState private var focusedLineId: UUID?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("词语")
                        .font(.headline)
                        .padding(.top, 12)

                    ForEach(items.indices, id: \.self) { index in
                        TextField("第 \(index + 1) 行", text: $items[index].text)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .textFieldStyle(.roundedBorder)
                            .focused($focusedLineId, equals: items[index].id)
                    }

                    Button(action: {
                        let newId = UUID()
                        items.append(WordLineItem(id: newId, text: ""))
                        DispatchQueue.main.async {
                            focusedLineId = newId
                        }
                    }) {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                            Text("添加一行")
                                .font(.body)
                                .fontWeight(.medium)
                        }
                        .foregroundColor(Design.buttonBorder)
                    }
                    .padding(.top, 6)

                    Text("点击「+」在下方增加新的输入框。确认后，每一行内容会单独显示在词语表的一行。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .padding(.top, 8)

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 16)
            }
            .navigationTitle("添加词语")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        onDismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") {
                        // 先让输入框失焦，并强制收起键盘，确保正在编辑的内容写回
                        focusedLineId = nil
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            let toAdd = items
                                .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                            if !toAdd.isEmpty {
                                onConfirm(toAdd)
                            } else {
                                onDismiss()
                            }
                        }
                    }
                    .disabled(items.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
            }
        }
    }
}

private struct WordLineItem: Identifiable {
    let id: UUID
    var text: String

    init(id: UUID = UUID(), text: String = "") {
        self.id = id
        self.text = text
    }
}

// MARK: - 播放会话：暂停时递增，使未执行的 asyncAfter 不再执行 speak
private final class PlaybackSession {
    var currentId = 0
    func increment() { currentId += 1 }
}

// MARK: - 播放结束回调（全部读完时把播放按钮恢复为三角形，并更新对应已播完数量以免下次误判为可恢复）
private final class SpeechFinishDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var isPlayingBinding: Binding<Bool>?
    var isPlayingWrongWordsBinding: Binding<Bool>?
    var playAllFinishedCountBinding: Binding<Int>?
    var wrongWordsFinishedCountBinding: Binding<Int>?
    var totalExpected = 0
    var finishedCount = 0
    /// true 表示当前是「播放全部」，false 表示「播放错字」；用于结束时只更新对应的 finishedCount
    var isPlayAllMode = true

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finishedCount += 1
        if finishedCount >= totalExpected {
            let total = totalExpected
            let playAll = isPlayAllMode
            DispatchQueue.main.async { [weak self] in
                self?.isPlayingBinding?.wrappedValue = false
                self?.isPlayingWrongWordsBinding?.wrappedValue = false
                if playAll {
                    self?.playAllFinishedCountBinding?.wrappedValue = total
                } else {
                    self?.wrongWordsFinishedCountBinding?.wrappedValue = total
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        LessonDetailView(lessonTitle: "第一课", words: .constant(["天空", "丢三落四"]))
    }
}
