//
//  ReviewView.swift
//  整理照片
//
//  主界面：日期胶囊、记录入口、一张照片、底部三粒玻璃。不显示剩余张数。
//

import SwiftUI

struct ReviewView: View {
    @Bindable var model: ReviewModel
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Environment(\.dismiss) private var dismiss
    @AppStorage("photosort.gestureGuide.seen") private var didSeeGuide = false
    @State private var showsGuide = false
    @State private var command: PhotoCardView.Command = .none
    @State private var banner: Banner?
    @State private var bannerToken = 0
    @State private var cardReset = 0
    @State private var fullScreenPhoto: FullScreenPhoto?

    private var iconOnly: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                VStack(spacing: 0) {
                    topBar
                        .padding(.top, 6)
                        .padding(.horizontal, 16)

                    if model.access == .limited {
                        PsPartialAccessBanner {
                            model.openMorePhotos()
                        }
                        .padding(.top, 8)
                        .padding(.horizontal, 16)
                    }

                    if let notice = model.notice {
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(PsColor.redText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.top, 8)
                    }

                    GeometryReader { photoProxy in
                        PhotoCardView(
                            photoID: model.currentID,
                            image: model.currentImage,
                            nextImage: model.nextPhotoID.flatMap { model.image(for: $0) },
                            previousImage: model.previousPhotoID.flatMap { model.image(for: $0) },
                            nextIsPending: model.nextPhotoID.map { model.isPendingDelete(id: $0) } ?? false,
                            previousIsPending: model.previousPhotoID.map { model.isPendingDelete(id: $0) } ?? false,
                            hasNext: model.nextPhotoID != nil,
                            canGoBack: model.previousPhotoID != nil,
                            iCloudPending: model.cloudProgress != nil,
                            isPendingDelete: model.isCurrentPending,
                            isLivePhoto: model.currentIsLivePhoto,
                            canAutoPlayLivePhoto: !showsGuide && fullScreenPhoto == nil && !model.showsDeleteConfirm && !model.showsAlbumSheet,
                            dateLabel: dateText,
                            area: photoProxy.size,
                            resetToken: cardReset,
                            command: $command,
                            onTap: openFullScreen,
                            onPreview: preview,
                            onCommit: commit
                        )
                        .overlay {
                            if model.currentIsVideo {
                                videoBadge
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                    bottomBar
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                }

                if let banner {
                    bannerLayer(banner)
                }

                if showsGuide {
                    GestureGuideOverlay {
                        didSeeGuide = true
                        withAnimation(.easeOut(duration: 0.2)) { showsGuide = false }
                    }
                    .transition(.opacity)
                }

                if let item = fullScreenPhoto {
                    PhotoFullScreenView(
                        localIdentifier: item.id,
                        initialImage: item.initialImage,
                        date: item.date,
                        onClose: closeFullScreen
                    )
                    .transition(.opacity)
                    .zIndex(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                AtmosphereBackground(image: model.currentImage)
            }
            .onAppear {
                if !didSeeGuide { showsGuide = true }
            }
            .onDisappear {
                model.saveSessionOnBackground()
            }
            .onChange(of: model.showsDeleteConfirm) { _, show in
                if show { hideBanner() }
            }
            .onChange(of: proxy.size) { _, next in
                model.updateAreaSize(next, scale: displayScale)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $model.showsDeleteConfirm) {
            DeleteConfirmSheet(
                ids: model.pendingIDs,
                onConfirm: { selectedIDs in
                    Task { await model.confirmDelete(selectedIDs: selectedIDs) }
                },
                onCancel: { model.cancelDeleteGroup() }
            )
        }
        .sheet(isPresented: $model.showsAlbumSheet) {
            AddToAlbumSheet(model: model)
        }
        .fullScreenCover(isPresented: $model.showsVideoPlayer, onDismiss: { model.closeVideoPlayer() }) {
            if let id = model.videoPlayerID {
                VideoPlayerSheet(model: model, localIdentifier: id)
            }
        }
    }

    private var videoBadge: some View {
        Button {
            model.openVideoPlayer()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "play.fill")
                    .font(.system(size: 22, weight: .semibold))
                if let duration = model.currentVideoDuration, duration > 0 {
                    Text(PsDate.duration(duration))
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(height: 62)
            .glassEffect(.regular.tint(.black.opacity(0.32)), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("播放视频")
    }

    private var dateText: String {
        model.currentDate.map(PsDate.day) ?? ""
    }

    // MARK: - 顶部

    private var topBar: some View {
        HStack(spacing: 10) {
            PsGlassIconButton(systemName: "chevron.left", iconSize: 17, label: "返回") {
                dismiss()
            }

            VStack(spacing: 1) {
                Text(dateText.isEmpty ? " " : dateText)
                    .font(PsFont.date())
                    .foregroundStyle(PsColor.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(model.activeScope.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(PsColor.sub)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                dateText.isEmpty
                    ? "没有拍摄日期，\(model.activeScope.title)"
                    : "\(dateText)，\(model.activeScope.title)"
            )

            Spacer(minLength: 8)

            PsGlassIconButton(systemName: "chart.bar.fill", iconSize: 18, label: "记录") {
                model.selectedTab = .records
                dismiss()
            }
        }
    }

    // MARK: - 底部三粒

    private var bottomBar: some View {
        GlassEffectContainer(spacing: 16) {
            HStack(spacing: 16) {
                deleteButton
                albumButton
                keepButton
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.9), value: model.isCurrentPending)
        }
    }

    @ViewBuilder
    private var deleteButton: some View {
        if model.isCurrentPending {
            Button {
                model.cancelPendingDelete()
            } label: {
                if iconOnly {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 22, weight: .semibold))
                        .frame(width: 60, height: 60)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 17, weight: .semibold))
                        Text("取消删除")
                            .font(PsFont.button())
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 60)
                }
            }
            .psButton(.release)
            .accessibilityLabel("取消删除")
        } else {
            PsGlassIconButton(systemName: "trash", side: 60, iconSize: 25, label: "放手") {
                guard command == .none else { return }
                command = .delete
            }
        }
    }

    private var albumButton: some View {
        PsGlassIconButton(systemName: "photo.on.rectangle", side: 60, iconSize: 22, label: "加入相册") {
            model.openAlbumSheet()
        }
    }

    private var keepButton: some View {
        Button {
            guard command == .none else { return }
            command = .keep
        } label: {
            if iconOnly {
                Image(systemName: "checkmark")
                    .font(.system(size: 22, weight: .bold))
                    .frame(width: 60, height: 60)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                    Text("留下")
                        .font(PsFont.button())
                }
                .padding(.leading, 18)
                .padding(.trailing, 22)
                .frame(height: 60)
            }
        }
        .psButton(.keep)
        .accessibilityLabel("留下")
    }

    // MARK: - 决定

    private func openFullScreen() {
        guard command == .none else { return }
        if model.currentIsVideo {
            model.openVideoPlayer()
            return
        }
        guard let id = model.currentID else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            fullScreenPhoto = FullScreenPhoto(
                id: id,
                initialImage: model.currentImage,
                date: model.currentDate
            )
        }
    }

    private func closeFullScreen() {
        withAnimation(.easeOut(duration: 0.18)) {
            fullScreenPhoto = nil
        }
    }

    private func preview(_ direction: PhotoCardView.Direction) {
        switch direction {
        case .pendingDelete: showBanner(.willDelete)
        case .keep: showBanner(.kept)
        case .next, .previous: break
        }
    }

    private func commit(_ direction: PhotoCardView.Direction) {
        command = .none
        switch direction {
        case .pendingDelete:
            let before = model.currentID
            model.swipeUp()
            if model.currentID == before { cardReset += 1 }
        case .keep:
            Task {
                let before = model.currentID
                await model.keepCurrent()
                if model.currentID == before {
                    hideBanner()
                    cardReset += 1
                }
            }
        case .next:
            let before = model.currentID
            model.swipeLeft()
            if model.currentID == before { cardReset += 1 }
        case .previous:
            let before = model.currentID
            model.swipeRight()
            if model.currentID == before { cardReset += 1 }
        }
    }

    private func showBanner(_ next: Banner) {
        bannerToken += 1
        let token = bannerToken
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { banner = next }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard token == bannerToken else { return }
            withAnimation(.easeOut(duration: 0.2)) { banner = nil }
        }
    }

    private func hideBanner() {
        bannerToken += 1
        withAnimation(.easeOut(duration: 0.2)) { banner = nil }
    }

    @ViewBuilder
    private func bannerLayer(_ banner: Banner) -> some View {
        switch banner {
        case .willDelete:
            PsDecisionCapsule(text: "将放手", systemImage: "trash", tint: PsColor.red)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .allowsHitTesting(false)
        case .kept:
            VStack {
                PsDecisionCapsule(text: "已留下", systemImage: "checkmark", tint: PsColor.green)
                    .padding(.top, model.access == .limited ? 118 : 62)
                Spacer()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
            .allowsHitTesting(false)
        }
    }

    private enum Banner: Equatable {
        case willDelete
        case kept
    }

    private struct FullScreenPhoto: Identifiable {
        let id: String
        let initialImage: UIImage?
        let date: Date?
    }
}
