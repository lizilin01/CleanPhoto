//
//  DeleteConfirmSheet.swift
//  整理照片
//
//  一组看完后的浮动确认单。待删只停在内存里，点「删除这 n 张」后系统还会再问一次。
//

import SwiftUI

struct DeleteConfirmSheet: View {
    let ids: [String]
    let onConfirm: ([String]) -> Void
    let onCancel: () -> Void

    /// 用户在确认单里主动点掉「不删除」的照片 id。
    @State private var excludedIDs: Set<String> = []

    private var selectedIDs: [String] {
        ids.filter { !excludedIDs.contains($0) }
    }

    private var rows: Int { max(1, Int(ceil(Double(ids.count) / 3.0))) }

    var body: some View {
        VStack(spacing: 0) {
            Text("这一组看完了")
                .font(PsFont.sheetTitle())
                .foregroundStyle(PsColor.text)
                .padding(.top, 8)

            Text(subtitleText)
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
                .padding(.top, 6)

            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(ids, id: \.self) { id in
                        photoCell(id)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: gridMaxHeight)
            .padding(.top, 16)

            Text("内容会进入「最近删除」，\n约 30 天内可在「照片」App 找回")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 14)

            VStack(spacing: 10) {
                if selectedIDs.isEmpty {
                    Button(action: onCancel) {
                        Text("都不删除，继续")
                            .font(PsFont.button())
                            .frame(maxWidth: .infinity)
                            .frame(height: PsControl.pageAction)
                    }
                    .psButton(.primary)
                    .accessibilityLabel("都不删除，继续下一组")
                } else {
                    Button {
                        onConfirm(selectedIDs)
                    } label: {
                        Text("删除这 \(selectedIDs.count) 项")
                            .font(PsFont.button())
                            .frame(maxWidth: .infinity)
                            .frame(height: PsControl.pageAction)
                    }
                    .psButton(.release)
                    .accessibilityLabel("删除这 \(selectedIDs.count) 项")
                }

                Button(action: onCancel) {
                    Text(excludedIDs.isEmpty ? "取消" : "全部取消")
                        .font(PsFont.button())
                        .frame(maxWidth: .infinity)
                        .frame(height: PsControl.pageAction)
                }
                .psButton(.secondary)
                .accessibilityLabel("整组取消删除")
            }
            .padding(.top, 16)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .psFloatingSheet(detents)
        .onChange(of: ids) { _, newIDs in
            excludedIDs.formIntersection(newIDs)
        }
    }

    private func photoCell(_ id: String) -> some View {
        let isExcluded = excludedIDs.contains(id)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                if isExcluded {
                    excludedIDs.remove(id)
                } else {
                    excludedIDs.insert(id)
                }
            }
        } label: {
            ZStack {
                PhotoThumbnail(localIdentifier: id, cornerRadius: PsRadius.deleteThumb)
                    .opacity(isExcluded ? 0.38 : 1)
                    .saturation(isExcluded ? 0.25 : 1)

                if isExcluded {
                    Text("不删")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(.black.opacity(0.6), in: Capsule())
                }
            }
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Circle()
                        .fill(isExcluded ? Color.black.opacity(0.32) : PsColor.red)
                    Circle()
                        .strokeBorder(.white, lineWidth: 1.5)
                    if !isExcluded {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 24, height: 24)
                .padding(6)
            }
            .contentShape(RoundedRectangle(cornerRadius: PsRadius.deleteThumb, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExcluded ? "已取消删除，点按恢复删除" : "待删除，点按取消删除")
    }

    private var subtitleText: String {
        if excludedIDs.isEmpty {
            return "有 \(ids.count) 项标记为待删除 · 点按照片可取消删除"
        }
        if selectedIDs.isEmpty {
            return "已全部取消删除，不会删除任何照片"
        }
        return "将删除 \(selectedIDs.count) 项 · 已取消 \(excludedIDs.count) 项"
    }

    private var gridMaxHeight: CGFloat {
        switch rows {
        case 1: return 130
        case 2: return 260
        default: return 360
        }
    }

    private var detents: Set<PresentationDetent> {
        switch rows {
        case 1: return [.height(530), .large]
        case 2: return [.height(660), .large]
        default: return [.large]
        }
    }
}
