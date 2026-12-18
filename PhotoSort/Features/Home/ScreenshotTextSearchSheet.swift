//
//  ScreenshotTextSearchSheet.swift
//  整理照片
//
//  截图找字：端侧识别截图里的文字，按关键词搜索。
//

import SwiftUI

struct ScreenshotTextSearchSheet: View {
    @Bindable var model: ReviewModel

    @State private var query = ""
    @State private var lookHit: ScreenshotTextHit?
    @State private var hits: [ScreenshotTextHit] = []
    @State private var isSearching = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchKey: String {
        "\(model.indexedScreenshotCount)\u{1F}\(trimmedQuery)"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                searchField

                if model.screenshotCount == 0 {
                    emptyLibrary
                } else {
                    indexStatus
                    resultsSection
                }

                Text("识别结果只存在本机，不会上传。删除截图后，对应的文字也不再出现。")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                    .padding(.top, 2)
                    .padding(.bottom, 20)
            }
            .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
        .background(PsColor.page)
        .psFloatingSheet([.large])
        .task(id: searchKey) {
            let needle = trimmedQuery
            guard !needle.isEmpty else {
                hits = []
                isSearching = false
                return
            }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let found = await model.screenshotTextHits(for: needle)
            guard !Task.isCancelled else { return }
            hits = found
            isSearching = false
        }
        .fullScreenCover(item: $lookHit) { hit in
            NavigationStack {
                PhotoLookView(model: model, id: hit.assetID, date: hit.date)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("截图找字")
                .font(PsFont.sheetTitle())
                .foregroundStyle(PsColor.text)
            Text("在截图里搜文字。识别只在本机进行，不会上传。")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
        }
        .padding(.top, 8)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(PsColor.sub)

            TextField("搜截图里的文字", text: $query)
                .font(.system(size: 16))
                .foregroundStyle(PsColor.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .disabled(model.screenshotCount == 0)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(PsColor.sub)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .psFieldBackground()
    }

    @ViewBuilder
    private var indexStatus: some View {
        if model.pendingScreenshotTextCount > 0 {
            if model.isIndexingScreenshotText {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("正在识别截图文字")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PsColor.text)
                        Spacer()
                        Text("\(progressPercent)%")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(PsColor.sub)
                    }
                    ProgressView(value: model.screenshotTextProgress ?? 0)
                        .tint(PsColor.accent)
                    Text("已识别 \(model.indexedScreenshotCount) / \(model.screenshotCount) 张 · 只在本机处理")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(PsColor.sub)
                }
                .padding(14)
                .psGlassCard(18)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.indexedScreenshotCount == 0 ? "识别截图里的文字" : "还有截图没识别")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PsColor.text)
                    Text("已识别 \(model.indexedScreenshotCount) / \(model.screenshotCount) 张。首次识别会慢一点，结果下次直接可用。")
                        .font(.footnote)
                        .foregroundStyle(PsColor.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        model.indexScreenshotText()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "text.viewfinder")
                                .font(.system(size: 15, weight: .semibold))
                            Text(model.indexedScreenshotCount == 0 ? "开始识别" : "继续识别")
                                .font(PsFont.button())
                        }
                        .padding(.horizontal, 18)
                        .frame(height: PsControl.cardAction)
                    }
                    .psButton(.primary)
                }
                .padding(14)
                .psGlassCard(18)
            }

            if let error = model.screenshotTextError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(PsColor.redText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if model.hasScreenshotTextIndex {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(PsColor.greenText)
                Text("已识别 \(model.indexedScreenshotCount) 张截图")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(PsColor.sub)
            }
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        if trimmedQuery.isEmpty {
            if model.hasScreenshotTextIndex {
                VStack(alignment: .leading, spacing: 6) {
                    Text("输入关键词")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PsColor.text)
                    Text("试试「订单」「地址」「验证码」，或任何截图里出现过的字。")
                        .font(.footnote)
                        .foregroundStyle(PsColor.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .psGlassCard(18)
            }
        } else if isSearching && hits.isEmpty {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在搜索…")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else if hits.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(PsColor.sub)
                Text("没有找到「\(trimmedQuery)」")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                Text(model.pendingScreenshotTextCount > 0 ? "还有截图没识别，识别完再搜一次。" : "换一个词试试，或到截图回顾里直接翻。")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .psGlassCard()
        } else {
            LazyVStack(alignment: .leading, spacing: 8) {
                Text("\(hits.count) 张截图")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                    .padding(.horizontal, 4)

                ForEach(hits) { hit in
                    hitRow(hit)
                }
            }
        }
    }

    private func hitRow(_ hit: ScreenshotTextHit) -> some View {
        Button {
            lookHit = hit
        } label: {
            HStack(spacing: 12) {
                PhotoThumbnail(localIdentifier: hit.assetID, side: 64, cornerRadius: PsRadius.gridThumb)

                VStack(alignment: .leading, spacing: 4) {
                    Text(hit.snippet)
                        .font(.system(size: 15))
                        .foregroundStyle(PsColor.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(hit.date.map(PsDate.day) ?? "日期不详")
                        .font(.footnote)
                        .foregroundStyle(PsColor.sub)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PsColor.sub)
            }
            .padding(10)
            .psGlassCard(16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("截图，\(hit.snippet)，打开查看")
    }

    private var emptyLibrary: some View {
        VStack(spacing: 10) {
            Circle()
                .fill(PsColor.fill)
                .frame(width: 72, height: 72)
                .overlay {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(PsColor.sub)
                }
            Text("还没有截图可搜")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(PsColor.text)
            Text("截屏之后，回到这里识别一次，就能按文字找截图。")
                .font(.system(size: 15))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .psGlassCard()
    }

    private var progressPercent: Int {
        let value = Int(((model.screenshotTextProgress ?? 0) * 100).rounded())
        return min(max(value, 0), 100)
    }
}
