//
//  AlbumsSheet.swift
//  整理照片
//
//  按相册整理：点相册只回顾里面的照片，空相册可以顺手删掉。
//

import SwiftUI

struct AlbumsSheet: View {
    @Bindable var model: ReviewModel

    @State private var pendingDelete: AlbumSummary?

    private var emptyAlbums: [AlbumSummary] {
        model.albumSummaries.filter { $0.assetCount == 0 }
    }

    private var filledAlbums: [AlbumSummary] {
        model.albumSummaries.filter { $0.assetCount > 0 }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 16) {
                header

                if let error = model.albumError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(PsColor.redText)
                }

                if model.isLoadingAlbums && model.albumSummaries.isEmpty {
                    loading
                } else if model.albumSummaries.isEmpty {
                    empty
                } else {
                    if !emptyAlbums.isEmpty {
                        sectionHeader("空相册", detail: "\(emptyAlbums.count) 个")
                        ForEach(emptyAlbums) { album in
                            emptyRow(album)
                        }
                    }

                    if !filledAlbums.isEmpty {
                        sectionHeader("我的相册", detail: "\(filledAlbums.count) 个")
                            .padding(.top, emptyAlbums.isEmpty ? 0 : 4)
                        ForEach(filledAlbums) { album in
                            albumRow(album)
                        }
                    }
                }

                Text("空相册直接删除，照片不受影响 · 回顾只在本机进行")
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
        .refreshable { await model.reloadAlbums() }
        .alert("删除空相册？", isPresented: deleteAlert) {
            Button("删除", role: .destructive) {
                guard let album = pendingDelete else { return }
                pendingDelete = nil
                Task { await model.deleteEmptyAlbum(album) }
            }
            Button("取消", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text(pendingDelete.map {
                "「\($0.title)」会从「照片」App 移除。相册里没有照片，照片本身不受影响。"
            } ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("按相册整理")
                .font(PsFont.sheetTitle())
                .foregroundStyle(PsColor.text)
            Text("点一个相册，只会回顾里面的照片。空相册可以顺手清掉，照片不受影响。")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private var loading: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在读取相册…")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .psGlassCard()
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Circle()
                .fill(PsColor.fill)
                .frame(width: 72, height: 72)
                .overlay {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(PsColor.sub)
                }
            Text("还没有普通相册")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(PsColor.text)
            Text("在「照片」App 里建一个相册，这里就能按相册回顾。")
                .font(.system(size: 15))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .psGlassCard()
    }

    private func sectionHeader(_ title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PsColor.text)
            Spacer()
            Text(detail)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(PsColor.sub)
        }
        .padding(.horizontal, 4)
    }

    private func albumRow(_ album: AlbumSummary) -> some View {
        Button {
            Task { await model.startAlbumReview(album) }
        } label: {
            HStack(spacing: 12) {
                if let cover = album.coverAssetID {
                    PhotoThumbnail(localIdentifier: cover, side: 52, cornerRadius: PsRadius.gridThumb)
                } else {
                    PsIconTile(symbol: "rectangle.stack", side: 52)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(album.title.isEmpty ? "未命名相册" : album.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PsColor.text)
                        .lineLimit(1)
                    Text("\(album.assetCount) 张")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(PsColor.sub)
                }

                Spacer(minLength: 8)

                Text("回顾")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PsColor.sub)
            }
            .padding(12)
            .psGlassCard(18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(album.title)，\(album.assetCount) 张，开始回顾")
    }

    private func emptyRow(_ album: AlbumSummary) -> some View {
        HStack(spacing: 12) {
            PsIconTile(symbol: "rectangle.stack", side: 52)

            VStack(alignment: .leading, spacing: 4) {
                Text(album.title.isEmpty ? "未命名相册" : album.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                    .lineLimit(1)
                Text("空相册")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
            }

            Spacer(minLength: 8)

            Button {
                pendingDelete = album
            } label: {
                Text(model.deletingAlbumID == album.localIdentifier ? "删除中…" : "删除")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PsColor.redText)
                    .padding(.horizontal, 14)
                    .frame(height: PsControl.chip)
                    .contentShape(Capsule())
            }
            .psButton(.inlineDelete)
            .disabled(model.deletingAlbumID != nil)
        }
        .padding(12)
        .psGlassCard(18)
        .accessibilityElement(children: .combine)
    }

    private var deleteAlert: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }
}
