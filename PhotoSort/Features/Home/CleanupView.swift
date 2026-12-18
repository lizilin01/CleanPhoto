//
//  CleanupView.swift
//  整理照片
//
//  清理：按类别、按相册和按月份的入口。
//

import SwiftUI

struct CleanupView: View {
    @Bindable var model: ReviewModel

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 16) {
                header

                if let notice = model.notice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(PsColor.redText)
                }

                if let resume = model.resume {
                    PsResumeCard(resume: resume) {
                        model.openReview()
                    }
                }

                categorySection
                toolSection
                timelineSection
                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .background(PsColor.page)
        .onAppear {
            model.autoAnalyzeInsightsIfNeeded()
        }
        .sheet(isPresented: $model.showsSimilarGroups, onDismiss: { model.activatePendingCustomReview() }) {
            SimilarGroupsSheet(model: model, mode: .similar)
        }
        .sheet(isPresented: $model.showsDuplicateGroups, onDismiss: { model.activatePendingCustomReview() }) {
            SimilarGroupsSheet(model: model, mode: .duplicates)
        }
        .sheet(isPresented: $model.showsAlbums, onDismiss: { model.activatePendingCustomReview() }) {
            AlbumsSheet(model: model)
        }
        .sheet(isPresented: $model.showsTextSearch) {
            ScreenshotTextSearchSheet(model: model)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("照片 \(model.imageCount) 项 · 视频 \(model.videoCount) 个")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
                .monospacedDigit()
            Text("清理")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(PsColor.text)
        }
    }

    // MARK: - 按类别

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("按类别")
                    .font(PsFont.sheetTitle())
                    .foregroundStyle(PsColor.text)
                Spacer()
                if model.analyzableCount > 0 {
                    if model.isAnalyzingInsights {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("检测中 \(progressText)")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(PsColor.sub)
                        }
                    } else {
                        Button {
                            model.reanalyzeInsights()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(model.insightsReady ? "重新检测" : "开始检测")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(PsColor.text)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                        }
                        .psButton(.secondary)
                        .accessibilityLabel(model.insightsReady ? "重新检测相似与重复照片" : "开始检测相似与重复照片")
                    }
                }
            }

            LazyVGrid(columns: columns, spacing: 12) {
                categoryTile(
                    symbol: "camera.viewfinder",
                    title: "截图",
                    value: "\(model.screenshotCount)",
                    detail: "张 · 快速清理",
                    enabled: model.screenshotCount > 0,
                    badge: nil
                ) {
                    model.startScope(.screenshots)
                }

                categoryTile(
                    symbol: "video",
                    title: "视频",
                    value: "\(model.videoCount)",
                    detail: "个 · 逐个回顾",
                    enabled: model.videoCount > 0,
                    badge: nil
                ) {
                    model.startScope(.videos)
                }

                categoryTile(
                    symbol: "rectangle.on.rectangle",
                    title: "相似",
                    value: similarValue,
                    detail: similarDetail,
                    enabled: model.analyzableCount > 0,
                    badge: model.isAnalyzingInsights ? "检测中" : nil
                ) {
                    Task { await model.presentSimilarGroups() }
                }

                categoryTile(
                    symbol: "doc.on.doc",
                    title: "重复",
                    value: duplicateValue,
                    detail: duplicateDetail,
                    enabled: model.analyzableCount > 0,
                    badge: model.isAnalyzingInsights ? "检测中" : nil
                ) {
                    Task { await model.presentDuplicateGroups() }
                }
            }
        }
    }

    private var similarValue: String {
        if model.isAnalyzingInsights {
            return progressText
        }
        guard model.insightsReady else { return "—" }
        return "\(model.similarGroupCount)"
    }

    private var similarDetail: String {
        if model.isAnalyzingInsights { return "端侧比对中" }
        guard model.insightsReady else { return "点按端侧检测" }
        return model.similarGroupCount == 0 ? "组 · 没有明显相似" : "组 · 共 \(model.similarPhotoCount) 张"
    }

    private var duplicateValue: String {
        if model.isAnalyzingInsights {
            return progressText
        }
        guard model.insightsReady else { return "—" }
        return "\(model.duplicateGroupCount)"
    }

    private var duplicateDetail: String {
        if model.isAnalyzingInsights { return "端侧比对中" }
        guard model.insightsReady else { return "点按端侧检测" }
        return model.duplicateGroupCount == 0 ? "组 · 没有完全重复" : "组 · 共 \(model.duplicatePhotoCount) 张"
    }

    private var progressText: String {
        let value = Int(((model.insightProgress ?? 0) * 100).rounded())
        return "\(min(max(value, 0), 100))%"
    }

    // MARK: - 按相册 / 截图找字

    private var toolSection: some View {
        HStack(spacing: 12) {
            toolCard(
                symbol: "rectangle.stack",
                title: "按相册整理",
                detail: "只回顾相册里的照片",
                enabled: true
            ) {
                model.presentAlbums()
            }

            toolCard(
                symbol: "text.magnifyingglass",
                title: "截图找字",
                detail: model.screenshotCount > 0 ? "\(model.screenshotCount) 张 · 本机识别" : "还没有截图",
                enabled: model.screenshotCount > 0
            ) {
                model.presentTextSearch()
            }
        }
    }

    private func toolCard(
        symbol: String,
        title: String,
        detail: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(enabled ? PsColor.text : PsColor.sub)
                Spacer(minLength: 0)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(enabled ? PsColor.text : PsColor.sub)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(PsColor.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .frame(height: 102)
            .psGlassCard()
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : PsControl.disabledOpacity)
        .accessibilityLabel("\(title)，\(detail)")
    }

    private func categoryTile(
        symbol: String,
        title: String,
        value: String,
        detail: String,
        enabled: Bool,
        badge: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(enabled ? PsColor.text : PsColor.sub)
                    Spacer()
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(PsColor.sub)
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(PsColor.fill, in: .capsule)
                    }
                }

                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(enabled ? PsColor.text : PsColor.sub)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: 27, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(enabled ? PsColor.text : PsColor.sub)
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(PsColor.sub)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .frame(height: 118)
            .psGlassCard()
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : PsControl.disabledOpacity)
        .accessibilityLabel("\(title)，\(value) \(detail)")
    }

    // MARK: - 按时间

    private var timelineSection: some View {
        let months = model.timelineMonths
        let unknown = model.unknownDateTimeline

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader("按时间", detail: "\(model.imageCount) 张")

            if months.isEmpty {
                Text("还没有带拍摄日期的照片")
                    .font(.system(size: 16))
                    .foregroundStyle(PsColor.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .psGlassCard()
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(months) { month in
                        monthRow(month)
                    }
                }
            }

            if let unknown, !unknown.ids.isEmpty {
                Text("另有 \(unknown.ids.count) 张没有拍摄日期，暂不参与按时间回顾。")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func monthRow(_ month: TimelineMonth) -> some View {
        let reviewed = model.reviewedCount(for: month)
        let fraction = month.ids.isEmpty ? 0 : Double(reviewed) / Double(month.ids.count)

        return Button {
            model.startScope(.month(year: month.year, month: month.month))
        } label: {
            HStack(spacing: 12) {
                if let cover = month.ids.first {
                    PhotoThumbnail(localIdentifier: cover, side: 52, cornerRadius: PsRadius.gridThumb)
                } else {
                    PsIconTile(symbol: "calendar", side: 52)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(month.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PsColor.text)
                        Spacer(minLength: 8)
                        Text("\(month.ids.count) 张")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(PsColor.sub)
                    }

                    progressBar(fraction)

                    HStack {
                        Text(reviewed == 0 ? "还没开始" : "已整理 \(reviewed) 张")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(PsColor.sub)
                        Spacer()
                        Text("回顾")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(PsColor.text)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(PsColor.sub)
                    }
                }
            }
            .padding(12)
            .psGlassCard(18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(month.title)，\(month.ids.count) 张，已整理 \(reviewed) 张")
    }

    private func progressBar(_ fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(PsColor.fill)
                Capsule()
                    .fill(PsColor.accent)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    // MARK: - 碎片

    private func sectionHeader(_ title: String, detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(PsFont.sheetTitle())
                .foregroundStyle(PsColor.text)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(PsColor.sub)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock")
                .font(.system(size: 12, weight: .semibold))
            Text("已放手 \(model.releasedCount) 项 · 照片只在本机处理，删除前还会再确认一次")
                .font(.footnote)
        }
        .foregroundStyle(PsColor.sub)
        .padding(.top, 4)
    }
}
