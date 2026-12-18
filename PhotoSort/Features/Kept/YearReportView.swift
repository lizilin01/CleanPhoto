//
//  YearReportView.swift
//  整理照片
//
//  年度报告：按拍摄年份回看这一年的照片和做过的决定。
//

import SwiftUI

struct YearReportView: View {
    @Bindable var model: ReviewModel

    @Environment(\.dismiss) private var dismiss
    @State private var selectedYear: Int?

    private var year: Int {
        if let selectedYear, model.reportYears.contains(selectedYear) {
            return selectedYear
        }
        return model.defaultReportYear
    }
    private var report: YearReport { model.yearReport(for: year) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                    .zIndex(2)

                if model.reportYears.isEmpty {
                    empty
                } else {
                    yearChips
                        .zIndex(1)

                    if report.isEmpty {
                        emptyYear
                    } else {
                        hero
                        stats
                        libraryCard
                        monthCard
                        if !report.keptMosaicIDs.isEmpty {
                            keptCard
                        }
                    }
                }

                Text("统计由整理记录计算 · 照片原图与截图文字都不会上传")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                    .padding(.top, 2)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(PsColor.page)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if selectedYear == nil { selectedYear = model.defaultReportYear }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(headerEyebrow)
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                Text("年度报告")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(PsColor.text)
            }

            Spacer()

            PsGlassIconButton(systemName: "xmark", iconSize: 16, label: "关闭") {
                model.showsYearReport = false
                dismiss()
            }
            .padding(.top, 4)
        }
    }

    private var headerEyebrow: String {
        guard model.iCloudSyncEnabled else { return "本机统计" }
        switch model.iCloudSyncStatus {
        case .synced:
            return "iCloud 同步统计"
        case .syncing:
            return "iCloud 同步中"
        default:
            return "本机统计"
        }
    }

    private var yearChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.reportYears, id: \.self) { item in
                    Button {
                        selectedYear = item
                    } label: {
                        Text(verbatim: "\(item)年")
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(item == year ? PsColor.primaryLabel : PsColor.text)
                            .padding(.horizontal, 15)
                            .frame(height: PsControl.chip)
                            .background(
                                Capsule().fill(item == year ? PsColor.primaryFill : PsColor.fill)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看 \(item) 年报告")
                    .accessibilityAddTraits(item == year ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            if let heroID = report.heroID {
                PhotoThumbnail(
                    localIdentifier: heroID,
                    cornerRadius: PsRadius.photo,
                    aspectRatio: 1.2
                )
            } else {
                RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous)
                    .fill(PsColor.fill)
                    .aspectRatio(1.2, contentMode: .fit)
            }

            LinearGradient(
                colors: [.clear, .black.opacity(0.2), .black.opacity(0.7)],
                startPoint: .top,
                endPoint: .bottom
            )
            .clipShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: "\(report.year)")
                    .font(.system(size: 58, weight: .bold))
                    .monospacedDigit()
                Text("年")
                    .font(.system(size: 19, weight: .semibold))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 2)
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(report.year) 年，照片 \(report.photoCount) 张")
    }

    private var stats: some View {
        HStack(spacing: 10) {
            PsStatCard(title: "回顾", value: report.reviewedCount, tint: PsColor.text)
            PsStatCard(title: "留下", value: report.keptCount, tint: PsColor.greenText)
            PsStatCard(title: "放手", value: report.releasedCount, tint: PsColor.redText)
        }
    }

    private var libraryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("这一年入库")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                Spacer()
                if report.activeDays > 0 {
                    Text("有记录 \(report.activeDays) 天")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(PsColor.sub)
                }
            }

            HStack(spacing: 8) {
                miniStat("照片", value: report.photoCount)
                miniStat("视频", value: report.videoCount)
                miniStat("截图", value: report.screenshotCount)
            }
        }
        .padding(16)
        .psGlassCard()
    }

    private func miniStat(_ title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 22, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(PsColor.text)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(title)
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var monthCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("按月看")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                Spacer()
                if let month = report.busiestMonth {
                    Text("拍得最多 \(month) 月 · \(report.busiestMonthCount) 张")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(PsColor.sub)
                }
            }

            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<12, id: \.self) { index in
                    monthBar(index: index)
                }
            }
        }
        .padding(16)
        .psGlassCard()
    }

    private func monthBar(index: Int) -> some View {
        let value = report.monthCounts.indices.contains(index) ? report.monthCounts[index] : 0
        let maximum = max(report.monthCounts.max() ?? 0, 1)
        let height = value == 0 ? 3.0 : max(7, 58 * Double(value) / Double(maximum))
        let isBusiest = value > 0 && index + 1 == report.busiestMonth

        return VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(isBusiest ? PsColor.text : PsColor.sub.opacity(value == 0 ? 0.22 : 0.55))
                .frame(width: 16, height: height)
            Text("\(index + 1)")
                .font(.system(size: 9, weight: isBusiest ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isBusiest ? PsColor.text : PsColor.sub)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 76, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(index + 1) 月，\(value) 张")
    }

    private var keptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("留下的照片")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                Spacer()
                Text("\(report.keptCount) 张")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(PsColor.sub)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(report.keptMosaicIDs, id: \.self) { id in
                    PhotoThumbnail(localIdentifier: id, cornerRadius: PsRadius.gridThumb)
                }
            }

            if report.keptCount > report.keptMosaicIDs.count {
                Text("还有 \(report.keptCount - report.keptMosaicIDs.count) 张在「记录」里")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
            }
        }
        .padding(16)
        .psGlassCard()
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Circle()
                .fill(PsColor.fill)
                .frame(width: 72, height: 72)
                .overlay {
                    Image(systemName: "chart.bar")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(PsColor.sub)
                }
            Text("还没有可统计的照片")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(PsColor.text)
            Text("回顾一些照片之后，这里会按年份汇总。")
                .font(.system(size: 15))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .psGlassCard()
    }

    private var emptyYear: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(year) 年还没有可统计的内容")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(PsColor.text)
            Text("换一个年份，或先去回顾照片。")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .psGlassCard()
    }
}
