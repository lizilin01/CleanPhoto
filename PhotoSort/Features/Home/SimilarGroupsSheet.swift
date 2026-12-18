//
//  SimilarGroupsSheet.swift
//  整理照片
//
//  相似照片按组列出。点一组进回顾，逐张对比后决定。
//

import SwiftUI

struct SimilarGroupsSheet: View {
    enum Mode {
        case similar
        case duplicates
    }

    @Bindable var model: ReviewModel
    var mode: Mode = .similar

    private var groups: [SimilarGroup] {
        mode == .duplicates ? model.duplicateGroups : model.similarGroups
    }

    private var titleText: String {
        mode == .duplicates ? "重复照片" : "相似照片"
    }

    private var subtitleText: String {
        mode == .duplicates
            ? "画面完全相同的重复照片，跨日期也会合并在一起。点开一组，逐张决定留哪张。"
            : "同一天里画面接近或同一组连拍的照片。点开一组，逐张对比后再决定。"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(titleText)
                            .font(PsFont.sheetTitle())
                            .foregroundStyle(PsColor.text)
                        Text(subtitleText)
                            .font(.footnote)
                            .foregroundStyle(PsColor.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Button {
                        model.reanalyzeInsights()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                            Text(model.isAnalyzingInsights ? "检测中" : "重新检测")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(PsColor.text)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                    }
                    .psButton(.secondary)
                    .disabled(model.isAnalyzingInsights)
                    .padding(.top, 2)
                }
                .padding(.top, 8)

                if groups.isEmpty {
                    empty
                } else {
                    ForEach(groups) { group in
                        row(group)
                    }
                }

                Text("端侧分析 \(model.analyzedCount) 张 · 只在本机处理，不会自动删")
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
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Circle()
                .fill(PsColor.fill)
                .frame(width: 72, height: 72)
                .overlay {
                    Image(systemName: mode == .duplicates ? "doc.on.doc" : "rectangle.on.rectangle")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(PsColor.sub)
                }
            Text(mode == .duplicates ? "没有找到完全重复的照片" : "没有找到明显相似的照片")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(PsColor.text)
            Text(
                mode == .duplicates
                    ? "图库里没有画面完全一样的重复项。\n可以到「相似」里看看连拍和接近的照片。"
                    : "照片之间的差异都比较明显。\n可以到「重复」里看看完全相同的照片。"
            )
                .font(.system(size: 15))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .psGlassCard()
    }

    private func row(_ group: SimilarGroup) -> some View {
        Button {
            if mode == .duplicates {
                model.startDuplicateGroup(group)
            } else {
                model.startSimilarGroup(group)
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(Array(group.ids.prefix(4)), id: \.self) { id in
                        PhotoThumbnail(localIdentifier: id, side: 66, cornerRadius: PsRadius.gridThumb)
                    }
                    if group.ids.count > 4 {
                        Text("+\(group.ids.count - 4)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PsColor.sub)
                            .frame(width: 44, height: 66)
                            .background(PsColor.fill, in: RoundedRectangle(cornerRadius: PsRadius.gridThumb, style: .continuous))
                    }
                    Spacer(minLength: 0)
                }

                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: 5) {
                        Text(group.isDuplicate ? "\(group.ids.count) 张重复" : "\(group.ids.count) 张相似")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PsColor.text)
                        if group.isDuplicate {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(PsColor.sub)
                        }
                    }
                    Spacer()
                    Text("对比")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PsColor.text)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(PsColor.sub)
                }
            }
            .padding(12)
            .psGlassCard(18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.isDuplicate ? "重复照片" : "相似照片")一组，\(group.ids.count) 张，开始对比")
    }
}
