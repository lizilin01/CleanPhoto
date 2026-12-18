//
//  BlindBoxView.swift
//  整理照片
//
//  照片盲盒：随机抽一张还没留下的照片，可以留下、放手或换一张。
//

import SwiftUI

struct BlindBoxView: View {
    @Bindable var model: ReviewModel
    @Environment(\.dismiss) private var dismiss

    @State private var blindID: String?
    @State private var saving = false
    @State private var confirmingDelete = false
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 8)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("随机抽出一张还没留下的照片。可以留下、放手，或换一张。")
                        .font(.system(size: 16))
                        .foregroundStyle(PsColor.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    if let blindID {
                        PhotoThumbnail(
                            localIdentifier: blindID,
                            cornerRadius: PsRadius.photo,
                            aspectRatio: 1.08
                        )

                        Text(model.createdAt(for: blindID).map(PsDate.day) ?? "日期不详")
                            .font(PsFont.date())
                            .foregroundStyle(PsColor.sub)

                        if let errorText {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundStyle(PsColor.redText)
                        }

                        actions(for: blindID)
                    } else {
                        empty
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PsColor.page)
        .psFloatingSheet([.height(700), .large])
        .onAppear {
            if blindID == nil { pick(excluding: nil) }
        }
        .confirmationDialog("删除这张照片？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let blindID { Task { await remove(blindID) } }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("照片会进入「最近删除」，约 30 天内可在「照片」App 找回")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("照片盲盒")
                    .font(PsFont.sheetTitle())
                    .foregroundStyle(PsColor.text)
                Text("一次只看一张")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
            }
            Spacer()
            PsGlassIconButton(systemName: "xmark", iconSize: 15, label: "关闭") {
                dismiss()
            }
        }
        .padding(.horizontal, 20)
    }

    private func actions(for id: String) -> some View {
        HStack(spacing: 10) {
            Button {
                confirmingDelete = true
            } label: {
                PsActionLabel(symbol: "trash", title: "放手")
            }
            .psButton(.release)
            .disabled(saving)

            Button {
                pick(excluding: id)
            } label: {
                PsActionLabel(symbol: "shuffle", title: "换一张")
            }
            .psButton(.secondary)
            .disabled(saving)

            Button {
                Task { await keep(id) }
            } label: {
                PsActionLabel(symbol: "checkmark", title: "留下")
            }
            .psButton(.keep)
            .disabled(saving)
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Circle()
                .fill(PsColor.fill)
                .frame(width: 80, height: 80)
                .overlay {
                    Image(systemName: model.hasPhotosInLibrary ? "checkmark" : "photo.on.rectangle")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(PsColor.sub)
                }
            Text(model.hasPhotosInLibrary ? "还没留下的都看完了" : "图库里还没有照片")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(PsColor.text)
            Text(model.hasPhotosInLibrary ? "去「记录」里可以取消保留，让照片重新回到盲盒。" : "拍几张再回来。")
                .font(.system(size: 15))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    private func pick(excluding id: String?) {
        errorText = nil
        let next = model.randomUnkeptID(excluding: id)
        blindID = next
        if let next { model.recordBlindBoxSeen(next) }
    }

    private func keep(_ id: String) async {
        saving = true
        defer { saving = false }
        if await model.keepBlindBox(id) {
            pick(excluding: nil)
        } else {
            errorText = "没保存上，这张还留着"
        }
    }

    private func remove(_ id: String) async {
        saving = true
        defer { saving = false }
        if await model.deleteLookPhoto(id, source: .blindBox) {
            pick(excluding: nil)
        } else if let notice = model.notice {
            errorText = notice
            model.notice = nil
        }
    }
}
