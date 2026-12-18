//
//  HomeView.swift
//  整理照片
//
//  回顾：随机照片、断点、快捷范围、本周数字和往年今日。
//

import SwiftUI

struct HomeView: View {
    @Bindable var model: ReviewModel

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                hero
                quickChips
                resumeCard
                weeklyCard
                memoriesSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .background(PsColor.page)
        .sheet(isPresented: $model.showsSettings) {
            ReviewSettingsSheet(model: model)
        }
        .sheet(isPresented: $model.showsBlindBox) {
            BlindBoxView(model: model)
        }
        .fullScreenCover(isPresented: $model.showsDayMemory, onDismiss: { model.closeDayMemory() }) {
            DayMemoryView(model: model)
        }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow)
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                Text("回顾")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(PsColor.text)
            }
            Spacer()
            PsGlassIconButton(systemName: "slider.horizontal.3", iconSize: 18, label: "回顾设置") {
                model.showsSettings = true
            }
            .padding(.top, 4)
        }
    }

    private var eyebrow: String {
        PsDate.monthDayWeekday(.now)
    }

    // MARK: - 大图

    private var hero: some View {
        Button {
            model.startPhotosReview()
        } label: {
            ZStack(alignment: .bottomLeading) {
                if let heroID = model.homeHeroID {
                    PhotoThumbnail(
                        localIdentifier: heroID,
                        cornerRadius: PsRadius.photo,
                        aspectRatio: 1.35
                    )
                } else {
                    RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous)
                        .fill(PsColor.fill)
                        .aspectRatio(1.35, contentMode: .fit)
                        .overlay {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 34, weight: .regular))
                                .foregroundStyle(PsColor.sub)
                        }
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.18), .black.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text(model.photosResume == nil ? "随机回顾" : "继续回顾")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .glassEffect(.regular.tint(.black.opacity(0.3)), in: .capsule)
                    Spacer(minLength: 0)
                    Text("下一张，\n会是哪段回忆？")
                        .font(.system(size: 27, weight: .bold))
                        .foregroundStyle(.white)
                        .lineSpacing(2)
                        .shadow(color: .black.opacity(0.35), radius: 12, y: 2)
                    Text(heroCaption)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.82))
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .contentShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!model.hasPhotosInLibrary)
        .accessibilityLabel("随机回顾照片")
    }

    private var heroCaption: String {
        if let resume = model.photosResume {
            return "上次看到 \(resume.done) / \(resume.total) 张，接着来"
        }
        return "\(model.groupSize) 张一组 · 截图单独整理"
    }

    // MARK: - 快捷范围

    private var quickChips: some View {
        HStack(spacing: 8) {
            quickChip("只看截图", symbol: "camera.viewfinder", enabled: model.screenshotCount > 0) {
                model.startScope(.screenshots)
            }
            quickChip("照片盲盒", symbol: "shuffle", enabled: model.hasUnkeptPhotos) {
                model.showsBlindBox = true
            }
        }
    }

    private func quickChip(_ title: String, symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(enabled ? PsColor.text : PsColor.sub)
            .frame(maxWidth: .infinity)
            .frame(height: PsControl.chip)
        }
        .psButton(.secondary)
        .disabled(!enabled)
        .opacity(enabled ? 1 : PsControl.disabledOpacity)
    }

    // MARK: - 断点

    @ViewBuilder
    private var resumeCard: some View {
        if let resume = model.resume, resume.scope != .photos {
            PsResumeCard(resume: resume) {
                model.openReview()
            }
        }
    }

    // MARK: - 本周

    private var weeklyCard: some View {
        let summary = model.weeklySummary
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本周")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                Spacer()
                Text("近 7 天")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
            }

            if summary.isEmpty {
                Text("这周还没开始。抽一张，就是开头。")
                    .font(.system(size: 16))
                    .foregroundStyle(PsColor.sub)
            } else {
                HStack(spacing: 6) {
                    Text("已翻 \(summary.viewed) 张")
                        .foregroundStyle(PsColor.text)
                    Text("·")
                        .foregroundStyle(PsColor.sub)
                    Text("留下 \(summary.kept)")
                        .foregroundStyle(PsColor.greenText)
                    Text("·")
                        .foregroundStyle(PsColor.sub)
                    Text("放手 \(summary.released)")
                        .foregroundStyle(PsColor.redText)
                }
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
        .padding(16)
        .psGlassCard()
        .accessibilityElement(children: .combine)
    }

    // MARK: - 往年今日

    private var memoriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("往年今日")
                    .font(PsFont.sheetTitle())
                    .foregroundStyle(PsColor.text)
                Spacer()
                Text(PsDate.monthDay(.now))
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
            }

            if model.memories.isEmpty {
                Text("今天没有往年的照片")
                    .font(.system(size: 16))
                    .foregroundStyle(PsColor.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .psGlassCard()
            } else {
                ForEach(model.memories) { year in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(verbatim: "\(year.year)年")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(PsColor.sub)
                            Spacer()
                            Button {
                                if let id = year.ids.first {
                                    model.openDayMemory(for: id)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("回到那天")
                                        .font(.system(size: 13, weight: .semibold))
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(PsColor.text)
                                .padding(.horizontal, 14)
                                .frame(height: PsControl.chip)
                            }
                            .psButton(.secondary)
                            .accessibilityLabel("回到\(year.year)年的这一天")
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 4) {
                                ForEach(year.ids, id: \.self) { id in
                                    Button {
                                        model.lookPhotoID = id
                                    } label: {
                                        PhotoThumbnail(localIdentifier: id, side: 112, cornerRadius: PsRadius.gridThumb)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(year.year)年的照片")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
