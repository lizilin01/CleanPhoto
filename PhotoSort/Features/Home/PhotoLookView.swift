//
//  PhotoLookView.swift
//  整理照片
//
//  时间轴和往年今日点开一张。可以留下，或删除（系统还会再确认一次）。
//

import SwiftUI

struct PhotoLookView: View {
    @Bindable var model: ReviewModel
    let id: String
    let date: Date?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var kept = false
    @State private var confirmingDelete = false
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                PsGlassIconButton(systemName: "chevron.left", iconSize: 17, label: "返回") {
                    dismiss()
                }
                Spacer(minLength: 8)
                Text(date.map(PsDate.day) ?? "日期不详")
                    .font(PsFont.date())
                    .foregroundStyle(PsColor.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .glassEffect(.regular, in: .capsule)
                Spacer(minLength: 8)
                Color.clear
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            }
            .padding(.top, 6)
            .padding(.horizontal, 16)

            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(PsColor.redText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
            }

            bottomBar
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
        .background {
            AtmosphereBackground(image: image)
        }
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("删除这张照片？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                Task { await delete() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("照片会进入「最近删除」，约 30 天内可在「照片」App 找回")
        }
        .onAppear { kept = model.isKept(id) }
        .task(id: id) {
            let pixels = 900 * max(displayScale, 1)
            image = await ImageLoader.shared.image(
                localIdentifier: id,
                targetSize: CGSize(width: pixels, height: pixels)
            )
        }
    }

    private var bottomBar: some View {
        GlassEffectContainer(spacing: 16) {
            HStack(spacing: 16) {
                Button {
                    confirmingDelete = true
                } label: {
                    PsActionLabel(symbol: "trash", title: "删除")
                }
                .psButton(.release)
                .disabled(busy)
                .accessibilityLabel("删除")

                if kept {
                    PsActionLabel(symbol: "checkmark", title: "已留下")
                        .foregroundStyle(PsColor.greenText)
                        .glassEffect(.regular, in: .capsule)
                        .accessibilityLabel("已留下")
                } else {
                    Button {
                        Task { await keep() }
                    } label: {
                        PsActionLabel(symbol: "checkmark", title: "留下")
                    }
                    .psButton(.keep)
                    .disabled(busy)
                    .accessibilityLabel("留下")
                }
            }
        }
        .padding(.horizontal, 24)
    }

    private func keep() async {
        busy = true
        defer { busy = false }
        if await model.keepLookPhoto(id) {
            errorText = nil
            kept = true
        } else {
            errorText = "没保存上，这张还留着"
        }
    }

    private func delete() async {
        busy = true
        defer { busy = false }
        if await model.deleteLookPhoto(id) {
            dismiss()
        } else if let notice = model.notice {
            errorText = notice
            model.notice = nil
        }
    }
}
