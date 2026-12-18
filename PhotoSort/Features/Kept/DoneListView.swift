//
//  DoneListView.swift
//  整理照片
//
//  记录：看过、留下、放手的数字和已保留网格。多选取消保留，照片不会被删除。
//

import SwiftUI

struct DoneListView: View {
    @Bindable var model: ReviewModel

    @State private var selecting = false
    @State private var selected: Set<String> = []

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    reportCard

                    HStack(spacing: 10) {
                        PsStatCard(title: "已看过", value: model.seenCount, tint: PsColor.text)
                        PsStatCard(title: "已留下", value: model.keptCount, tint: PsColor.greenText)
                        PsStatCard(title: "已放手", value: model.releasedCount, tint: PsColor.redText)
                    }

                    HStack(alignment: .firstTextBaseline) {
                        Text("已留下")
                            .font(PsFont.sheetTitle())
                            .foregroundStyle(PsColor.text)
                        Spacer()
                        Text("\(model.keptRecords.count) 张")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(PsColor.sub)
                    }
                    .padding(.top, 4)

                    if model.keptRecords.isEmpty {
                        empty
                    } else {
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(model.keptRecords, id: \.localIdentifier) { record in
                                cell(record)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
        }
        .background(PsColor.page)
        .overlay(alignment: .bottom) {
            if selecting {
                selectionBar
            } else if !model.keptRecords.isEmpty {
                Text("长按或点「选择」可取消保留，照片不会被删除")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $model.showsYearReport) {
            YearReportView(model: model)
        }
        .onChange(of: model.keptIDs) { _, _ in
            selected.formIntersection(model.keptIDs)
            if model.keptRecords.isEmpty { selecting = false }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(headerEyebrow)
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                Text("记录")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(PsColor.text)
            }

            Spacer()

            if !model.keptRecords.isEmpty || selecting {
                Button {
                    if selecting {
                        selecting = false
                        selected.removeAll()
                    } else {
                        selecting = true
                    }
                } label: {
                    Text(selecting ? "完成" : "选择")
                        .font(PsFont.button())
                        .padding(.horizontal, 16)
                        .frame(height: PsControl.cardAction)
                }
                .psButton(.secondary)
                .padding(.top, 4)
            }
        }
    }

    private var headerEyebrow: String {
        guard model.iCloudSyncEnabled else { return "本机记录" }
        switch model.iCloudSyncStatus {
        case .syncing:
            return "iCloud 同步中"
        case .synced:
            return "iCloud 已同步"
        case .idle:
            return "iCloud 同步"
        case .disabled, .unavailable, .failed:
            return "本机记录"
        }
    }

    @ViewBuilder
    private var reportCard: some View {
        if !model.reportYears.isEmpty {
            let report = model.yearReport(for: model.defaultReportYear)
            Button {
                model.showsYearReport = true
            } label: {
                HStack(spacing: 14) {
                    Circle()
                        .fill(PsColor.fill)
                        .frame(width: 46, height: 46)
                        .overlay {
                            Image(systemName: "chart.bar.xaxis")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(PsColor.text)
                        }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("年度报告")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(PsColor.text)
                        Text(reportTeaser(report))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(PsColor.sub)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PsColor.sub)
                }
                .padding(16)
                .psGlassCard()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("年度报告，\(reportTeaser(report))")
        }
    }

    private func reportTeaser(_ report: YearReport) -> String {
        if report.isEmpty {
            return "\(report.year) 年 · 还没有可回顾的内容"
        }
        return "\(report.year) 年 · 回顾 \(report.reviewedCount) 张 · 留下 \(report.keptCount) 张"
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Circle()
                .fill(PsColor.fill)
                .frame(width: 80, height: 80)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(PsColor.sub)
                }
            Text("还没有留下的照片")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(PsColor.text)
            Text("回顾时下滑，或点「留下」，照片会出现在这里。")
                .font(.system(size: 15))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
            Button {
                model.selectedTab = .review
            } label: {
                Text("去回顾")
                    .font(PsFont.button())
                    .frame(maxWidth: .infinity)
                    .frame(height: PsControl.pageAction)
            }
            .psButton(.primary)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 36)
    }

    private func cell(_ record: KeptRecord) -> some View {
        let id = record.localIdentifier
        let isSelected = selected.contains(id)
        return PhotoThumbnail(localIdentifier: id, cornerRadius: PsRadius.gridThumb)
            .overlay(alignment: .bottomTrailing) {
                if selecting {
                    ZStack {
                        Circle()
                            .fill(isSelected ? PsColor.green : Color.black.opacity(0.28))
                        Circle()
                            .strokeBorder(.white, lineWidth: 1.5)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 26, height: 26)
                    .padding(6)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard selecting else { return }
                if isSelected { selected.remove(id) } else { selected.insert(id) }
            }
            .onLongPressGesture(minimumDuration: 0.35) {
                selecting = true
                selected.insert(id)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isSelected ? "已选中的保留照片" : "已保留的照片")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAction(named: "取消保留") {
                model.undoKeeps([id])
            }
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            Text("已选 \(selected.count) 张")
                .font(.system(size: 17))
                .foregroundStyle(PsColor.text)
            Spacer(minLength: 8)
            Button {
                model.undoKeeps(selected)
                selected.removeAll()
                if model.keptRecords.isEmpty { selecting = false }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 14, weight: .semibold))
                    Text("取消保留")
                        .font(.system(size: 16, weight: .semibold))
                }
                .padding(.horizontal, 16)
                .frame(height: PsControl.cardAction)
                .foregroundStyle(PsColor.primaryLabel)
            }
            .psButton(.primary)
            .disabled(selected.isEmpty)
            .opacity(selected.isEmpty ? PsControl.disabledOpacity : 1)
            .accessibilityLabel("取消保留")
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

}
