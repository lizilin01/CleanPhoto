//
//  AddToAlbumSheet.swift
//  整理照片
//
//  相册抽屉。加入相册不改变去留，也不翻页。已加入的留在列表里打勾。
//

import SwiftUI

struct AddToAlbumSheet: View {
    @Bindable var model: ReviewModel

    @Environment(\.dismiss) private var dismiss
    @State private var newTitle = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("加入相册")
                        .font(PsFont.sheetTitle())
                        .foregroundStyle(PsColor.text)
                    Text("把当前照片放进相册，不改变去留")
                        .font(.footnote)
                        .foregroundStyle(PsColor.sub)
                }
                Spacer()
                PsGlassIconButton(systemName: "xmark", iconSize: 14, label: "关闭") {
                    dismiss()
                }
            }
            .padding(.top, 8)

            createField
                .padding(.top, 16)

            Text("我的相册")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PsColor.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 18)
                .padding(.bottom, 4)

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    if model.albumRows.isEmpty {
                        Text("还没有普通相册")
                            .font(.body)
                            .foregroundStyle(PsColor.sub)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(model.albumRows) { album in
                            albumRow(album)
                        }
                    }

                    if let notice = model.notice {
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(PsColor.redText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PsColor.page)
        .psFloatingSheet([.fraction(0.72), .large])
    }

    private var trimmedTitle: String {
        newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var createField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(PsColor.sub)
            TextField("新建相册", text: $newTitle)
                .font(.system(size: 17))
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .onSubmit(createAlbum)
            if !trimmedTitle.isEmpty {
                Button(action: createAlbum) {
                    Text("创建")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                }
                .psButton(.primary)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .psFieldBackground()
    }

    private func albumRow(_ album: AlbumSummary) -> some View {
        let added = model.albumsHoldingCurrent.contains(album.localIdentifier)
        return Button {
            add(album)
        } label: {
            HStack(spacing: 12) {
                if let cover = album.coverAssetID {
                    PhotoThumbnail(localIdentifier: cover, side: 50, cornerRadius: PsRadius.gridThumb)
                } else {
                    PsIconTile(symbol: "photo", side: 50)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(album.title.isEmpty ? "未命名相册" : album.title)
                        .font(.system(size: 17))
                        .foregroundStyle(PsColor.text)
                        .lineLimit(2)
                    Text("\(album.assetCount) 张")
                        .font(.footnote)
                        .foregroundStyle(PsColor.sub)
                }

                Spacer(minLength: 8)

                if added {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                        Text("已加入")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(PsColor.greenText)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(PsColor.sub)
                        .frame(width: 32, height: 32)
                }
            }
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(PsColor.line)
                    .frame(height: 0.5)
                    .padding(.leading, 62)
            }
        }
        .buttonStyle(.plain)
        .disabled(added)
        .accessibilityLabel(added ? "相册 \(album.title)，已加入" : "相册 \(album.title)，\(album.assetCount) 张，加入")
    }

    private func add(_ album: AlbumSummary) {
        Task { await model.addToAlbum(album) }
    }

    private func createAlbum() {
        let title = trimmedTitle
        guard !title.isEmpty else { return }
        Task {
            await model.createAlbum(named: title)
            if model.notice == nil { newTitle = "" }
        }
    }
}
