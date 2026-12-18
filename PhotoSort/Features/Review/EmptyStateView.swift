//
//  EmptyStateView.swift
//  整理照片
//
//  这一轮看完，或图库里没有可整理的照片。
//

import SwiftUI

struct EmptyStateView: View {
    @Bindable var model: ReviewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                PsGlassIconButton(systemName: "chevron.left", iconSize: 17, label: "返回") {
                    dismiss()
                }
                Spacer()
                PsGlassIconButton(systemName: "chart.bar.fill", iconSize: 18, label: "记录") {
                    model.selectedTab = .records
                    dismiss()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            if model.activeScopeTotal > 0 {
                roundDone
            } else {
                emptyScope
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PsColor.page)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var roundDone: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            Circle()
                .fill(PsColor.green.opacity(0.16))
                .frame(width: 96, height: 96)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(PsColor.greenText)
                }

            Text(model.canReplayActiveScope ? "这一轮都看完了" : "都整理完了")
                .font(PsFont.emptyTitle())
                .foregroundStyle(PsColor.text)
                .multilineTextAlignment(.center)
                .padding(.top, 22)

            Text(roundDoneDetail)
                .font(.system(size: 17))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.top, 10)
                .padding(.horizontal, 8)

            Spacer(minLength: 24)

            VStack(spacing: 12) {
                if model.canReplayActiveScope {
                    Button {
                        model.replayRound()
                    } label: {
                        Text("再看一轮")
                            .font(PsFont.button())
                            .frame(maxWidth: .infinity)
                            .frame(height: PsControl.pageAction)
                    }
                    .psButton(.primary)
                } else {
                    Button {
                        dismiss()
                    } label: {
                        Text("返回")
                            .font(PsFont.button())
                            .frame(maxWidth: .infinity)
                            .frame(height: PsControl.pageAction)
                    }
                    .psButton(.primary)
                }

                Button {
                    model.selectedTab = .records
                    dismiss()
                } label: {
                    Text("查看记录")
                        .font(PsFont.button())
                        .frame(maxWidth: .infinity)
                        .frame(height: PsControl.pageAction)
                }
                .psButton(.secondary)
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
    }

    private var emptyScope: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            Circle()
                .fill(PsColor.fill)
                .frame(width: 96, height: 96)
                .overlay {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 34, weight: .regular))
                        .foregroundStyle(PsColor.sub)
                }

            Text(emptyTitle)
                .font(PsFont.emptyTitle())
                .foregroundStyle(PsColor.text)
                .multilineTextAlignment(.center)
                .padding(.top, 22)

            Text(emptyDetail)
                .font(.system(size: 17))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.top, 10)

            Spacer(minLength: 24)

            if model.access == .limited {
                Button {
                    model.openMorePhotos()
                } label: {
                    Text("选择更多照片")
                        .font(PsFont.button())
                        .frame(maxWidth: .infinity)
                        .frame(height: PsControl.pageAction)
                }
                .psButton(.primary)
                .padding(.bottom, 24)
            } else {
                Button {
                    dismiss()
                } label: {
                    Text("回到回顾")
                        .font(PsFont.button())
                        .frame(maxWidth: .infinity)
                        .frame(height: PsControl.pageAction)
                }
                .psButton(.primary)
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 24)
    }

    private var unit: String {
        model.activeScope == .videos ? "个" : "张"
    }

    private var roundDoneDetail: String {
        let stats = "到目前为止，看过 \(model.seenCount) \(unit)，留下 \(model.keptCount) \(unit)，放手 \(model.releasedCount) \(unit)。"
        if model.canReplayActiveScope {
            return "「\(model.activeScope.resumeTitle)」这一轮看完了。\(stats)\n还有 \(model.activeScopeReplayableCount) \(unit)未做决定，可以再看一轮。"
        }
        return "「\(model.activeScope.resumeTitle)」里剩下的都已经整理好了。\(stats)\n之后新拍的内容会出现在下一轮，也可以去记录里取消保留。"
    }

    private var emptyTitle: String {
        if model.activeScope == .videos { return "还没有可回顾的视频" }
        return model.hasMediaInLibrary ? "这个范围里没有照片" : "还没有可以整理的照片"
    }

    private var emptyDetail: String {
        guard model.hasMediaInLibrary else {
            return "图库是空的，或当前没有可访问的照片。\n拍几张，或允许访问更多照片后再来。"
        }
        switch model.activeScope {
        case .photos:
            return "照片范围里是空的，可以到「清理」里看看截图。"
        case .screenshots:
            return "还没有截图。拍下屏幕内容后，会出现在这里。"
        case .videos:
            return "图库里还没有视频。\n拍一段，或在「照片」App 里导入后再来。"
        case .similar:
            return "没有找到明显相似的照片。\n可以去「清理」里看看重复照片。"
        case .duplicates:
            return "没有找到完全重复的照片。\n可以去「清理」里看看相似照片。"
        case .blurry:
            return "没有找到明显模糊的照片。\n照片本身很清晰，或者分析还没跑完。"
        case .album(let title):
            return "「\(title)」里没有可回顾的照片。\n照片可能都已经留下，或已被移走。"
        case .month(let year, let month):
            return "\(year)年\(month)月没有照片。换个月份，或从「回顾」随机开始。"
        }
    }
}
