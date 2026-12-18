//
//  PhotoCardView.swift
//  整理照片
//
//  照片按比例放进固定区域，不裁切。方向在前 12pt 内锁定。
//  上滑删除、下滑留下、左右换张。按钮通过 command 走同一套飞出。
//

import Photos
import PhotosUI
import SwiftUI
import UIKit

struct PhotoCardView: View {
    enum Direction {
        case pendingDelete
        case keep
        case next
        case previous
    }

    enum Command: Equatable {
        case none
        case delete
        case keep
    }

    let photoID: String?
    let image: UIImage?
    let nextImage: UIImage?
    let previousImage: UIImage?
    let nextIsPending: Bool
    let previousIsPending: Bool
    let hasNext: Bool
    let canGoBack: Bool
    let iCloudPending: Bool
    let isPendingDelete: Bool
    let isLivePhoto: Bool
    let canAutoPlayLivePhoto: Bool
    let dateLabel: String
    let area: CGSize
    /// 保留失败时加一，把飞走的卡片拉回来。
    let resetToken: Int
    @Binding var command: Command
    var onTap: () -> Void = {}
    var onPreview: (Direction) -> Void
    var onCommit: (Direction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    @State private var drag: CGSize = .zero
    @State private var axis: Axis?
    /// 飞出不再存「当前姿势」，改成起点 + 终点 + 一个进度标量。
    /// 进度从 0 一次弹簧到 1，开头不用先提交起点、下一帧再起动画，少掉一帧停顿。
    @State private var flying = false
    @State private var flightFrom = Flight()
    @State private var flightTo = Flight()
    @State private var flightProgress: CGFloat = 0
    @State private var entrance: CGFloat = 1
    @State private var thresholdFired = false
    @State private var flightToken = 0
    @State private var skipNextEntrance = false
    @State private var livePhoto: PHLivePhoto?
    @State private var livePhotoRequestID: PHImageRequestID?
    @State private var livePhotoFinishedID: String?
    @State private var isPlayingLivePhoto = false

    private let lockDistance: CGFloat = 12
    private let verticalThreshold: CGFloat = 120
    private let horizontalThreshold: CGFloat = 90
    private let verticalSpeed: CGFloat = 800
    private static let selectionFeedback = UISelectionFeedbackGenerator()

    var body: some View {
        ZStack {
            if showNextBehind {
                face(image: nextImage, pending: nextIsPending, badge: nextIsPending, showsLoader: false)
                    .scaleEffect(0.94 + 0.06 * verticalProgress)
            }
            if showNextFromSide {
                face(image: nextImage, pending: nextIsPending, badge: nextIsPending, showsLoader: false)
                    .offset(x: area.width + renderedOffset.width)
            }
            if showPreviousFromSide {
                face(image: previousImage, pending: previousIsPending, badge: previousIsPending, showsLoader: false)
                    .offset(x: -area.width + renderedOffset.width)
            }
            face(
                image: image,
                pending: isPendingDelete,
                badge: isPendingDelete && !flying,
                showsLoader: iCloudPending,
                isCurrent: true
            )
                .scaleEffect(renderedScale)
                .rotationEffect(.degrees(renderedRotation))
                .opacity(renderedOpacity)
                .offset(renderedOffset)
        }
        .frame(width: max(area.width, 0), height: max(area.height, 0))
        .contentShape(Rectangle())
        .onTapGesture {
            guard !flying, drag == .zero, photoID != nil else { return }
            onTap()
        }
        .gesture(dragGesture)
        .onChange(of: command) { _, command in
            switch command {
            case .delete: play(.pendingDelete, fromButton: true)
            case .keep: play(.keep, fromButton: true)
            case .none: break
            }
        }
        .onChange(of: photoID) { _, _ in
            let animate = !skipNextEntrance
            skipNextEntrance = false
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                flightToken += 1
                drag = .zero
                axis = nil
                flying = false
                flightFrom = Flight()
                flightTo = Flight()
                flightProgress = 0
                thresholdFired = false
                command = .none
                entrance = animate && !reduceMotion ? 0.94 : 1
            }
            resetLivePhotoPlayback(markFinished: false)
            scheduleLivePhotoIfNeeded()
            guard animate, !reduceMotion else { return }
            Task { @MainActor in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { entrance = 1 }
            }
        }
        .onChange(of: canAutoPlayLivePhoto) { _, allowed in
            if allowed {
                scheduleLivePhotoIfNeeded()
            } else {
                resetLivePhotoPlayback(markFinished: isPlayingLivePhoto)
            }
        }
        .onChange(of: isLivePhoto) { _, isLive in
            if isLive {
                scheduleLivePhotoIfNeeded()
            } else {
                resetLivePhotoPlayback(markFinished: false)
            }
        }
        .onDisappear {
            resetLivePhotoPlayback(markFinished: false)
        }
        .onChange(of: resetToken) { _, _ in
            flightToken += 1
            skipNextEntrance = false
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                flying = false
                flightFrom = Flight()
                flightTo = Flight()
                flightProgress = 0
                drag = .zero
                axis = nil
                entrance = 1
                command = .none
            }
        }
        .onAppear {
            scheduleLivePhotoIfNeeded()
            guard !reduceMotion, photoID != nil else { return }
            entrance = 0.94
            Task { @MainActor in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { entrance = 1 }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dateLabel.isEmpty ? "当前照片" : "照片，\(dateLabel)")
        .accessibilityHint("轻点全屏查看，上滑标记删除，下滑留下，左滑下一张，右滑上一张")
        .accessibilityActions {
            Button("全屏查看") {
                guard !flying, drag == .zero, photoID != nil else { return }
                onTap()
            }
            Button("标记删除") { play(.pendingDelete, fromButton: true) }
            Button("留下") { play(.keep, fromButton: true) }
            Button("下一张") { play(.next, fromButton: true) }
            Button("上一张") { play(.previous, fromButton: true) }
        }
    }

    // MARK: - 卡片

    private func face(
        image: UIImage?,
        pending: Bool,
        badge: Bool,
        showsLoader: Bool,
        isCurrent: Bool = false
    ) -> some View {
        let size = cardSize(for: image)
        return ZStack(alignment: .topLeading) {
            cardArt(image: image, pending: pending, showsLoader: showsLoader, size: size)

            if isCurrent, let livePhoto, isPlayingLivePhoto, !flying {
                LivePhotoAutoPlayerView(livePhoto: livePhoto) {
                    livePhotoFinishedID = photoID
                    isPlayingLivePhoto = false
                    self.livePhoto = nil
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))
                .saturation(pending ? 0.2 : 1)
                .allowsHitTesting(false)
            }

            if badge {
                PsDecisionCapsule(text: "将删除", systemImage: "trash", tint: PsColor.red, height: 36)
                    .padding(12)
            }

            if isCurrent, isLivePhoto, !flying {
                VStack {
                    HStack {
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: "livephoto")
                                .font(.system(size: 12, weight: .semibold))
                                .symbolEffect(.pulse, isActive: isPlayingLivePhoto)
                            Text("实况")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .glassEffect(.regular.tint(.black.opacity(0.32)), in: .capsule)
                        .padding(12)
                    }
                    Spacer()
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// 圆角、去色先烤成一张位图，滑动和飞出时只对这张位图做变换，
    /// 不用每一帧重跑裁剪和滤镜。加载占位（转圈）不烤，免得动画被冻住。
    @ViewBuilder
    private func cardArt(image: UIImage?, pending: Bool, showsLoader: Bool, size: CGSize) -> some View {
        let art = ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                PsColor.fill
                if showsLoader {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))
        .saturation(pending ? 0.2 : 1)

        if image == nil {
            art
        } else {
            art.drawingGroup()
        }
    }

    /// 区域里 aspectFit 的结果就是卡片尺寸，留白留给页面，不裁照片。
    private func cardSize(for image: UIImage?) -> CGSize {
        let maxW = max(area.width, 1)
        let maxH = max(area.height, 1)
        guard let image, image.size.width > 0, image.size.height > 0 else {
            let width = min(maxW, maxH * 0.72)
            return CGSize(width: width, height: min(maxH, width * 1.25))
        }
        let scale = min(maxW / image.size.width, maxH / image.size.height)
        return CGSize(width: image.size.width * scale, height: image.size.height * scale)
    }

    // MARK: - 跟手

    private var renderedOffset: CGSize { rendered.offset }

    /// 当前这一帧真正画出来的姿势：跟手时看 drag，飞出时按进度在起点终点之间插值。
    private var rendered: Flight {
        guard flying else {
            var live = Flight(offset: drag, scale: liveScale, opacity: liveOpacity, rotation: liveRotation)
            if drag == .zero { live.scale = liveScale * entrance }
            return live
        }
        return flightFrom.interpolated(to: flightTo, t: flightProgress)
    }

    private var renderedScale: CGFloat { rendered.scale }
    private var renderedOpacity: Double { rendered.opacity }
    private var renderedRotation: Double { rendered.rotation }

    private var liveScale: CGFloat {
        guard axis == .vertical else { return 1 }
        if drag.height < 0 { return 1 - 0.2 * min(1, -drag.height / verticalThreshold) }
        return 1 - 0.34 * min(1, drag.height / verticalThreshold)
    }

    private var liveOpacity: Double {
        guard axis == .vertical, drag.height > 0 else { return 1 }
        return Double(1 - 0.85 * min(1, drag.height / verticalThreshold))
    }

    private var liveRotation: Double {
        guard !reduceMotion, axis == .vertical, drag.height < 0 else { return 0 }
        return -5 * min(1, -drag.height / verticalThreshold)
    }

    private var verticalProgress: CGFloat {
        if flying { return min(1, abs(renderedOffset.height) / verticalThreshold) }
        guard axis == .vertical else { return 0 }
        return min(1, abs(drag.height) / verticalThreshold)
    }

    private var showNextBehind: Bool {
        guard hasNext else { return false }
        if axis == .vertical { return true }
        if flying, abs(renderedOffset.height) > 1, abs(renderedOffset.width) < 1 { return true }
        return false
    }

    private var showNextFromSide: Bool {
        guard hasNext else { return false }
        if axis == .horizontal, drag.width < 0 { return true }
        if flying, renderedOffset.width < -1 { return true }
        return false
    }

    private var showPreviousFromSide: Bool {
        guard canGoBack else { return false }
        if axis == .horizontal, drag.width > 0 { return true }
        if flying, renderedOffset.width > 1 { return true }
        return false
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !flying else { return }
                if isPlayingLivePhoto || livePhotoRequestID != nil {
                    resetLivePhotoPlayback(markFinished: isPlayingLivePhoto)
                }
                let translation = value.translation
                if axis == nil {
                    if hypot(translation.width, translation.height) < lockDistance {
                        drag = translation
                        return
                    }
                    axis = abs(translation.width) > abs(translation.height) ? .horizontal : .vertical
                }
                switch axis {
                case .horizontal:
                    drag = CGSize(width: translation.width, height: 0)
                case .vertical:
                    drag = CGSize(width: 0, height: translation.height)
                case nil:
                    drag = translation
                }
                noteThreshold()
            }
            .onEnded { value in
                guard !flying else { return }
                if let direction = committed(value) {
                    if !thresholdFired {
                        Self.selectionFeedback.selectionChanged()
                    }
                    play(direction, fromButton: false)
                } else {
                    snapBack()
                }
            }
    }

    private func noteThreshold() {
        let crossed: Bool
        switch axis {
        case .vertical: crossed = abs(drag.height) >= verticalThreshold
        case .horizontal: crossed = abs(drag.width) >= horizontalThreshold
        case nil: crossed = false
        }
        if crossed, !thresholdFired {
            thresholdFired = true
            Self.selectionFeedback.selectionChanged()
        } else if !crossed {
            thresholdFired = false
        }
    }

    private func committed(_ value: DragGesture.Value) -> Direction? {
        switch axis {
        case .vertical:
            if value.translation.height < -verticalThreshold || value.velocity.height < -verticalSpeed {
                return .pendingDelete
            }
            if value.translation.height > verticalThreshold || value.velocity.height > verticalSpeed {
                return .keep
            }
        case .horizontal:
            if value.translation.width < -horizontalThreshold { return .next }
            if value.translation.width > horizontalThreshold, canGoBack { return .previous }
        case nil:
            break
        }
        return nil
    }

    private func snapBack() {
        thresholdFired = false
        withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.85)) {
            drag = .zero
            axis = nil
        }
    }

    // MARK: - 飞出

    private func play(_ direction: Direction, fromButton: Bool) {
        guard !flying else { return }
        resetLivePhotoPlayback(markFinished: true)
        if direction == .previous, !canGoBack {
            snapBack()
            command = .none
            return
        }
        if fromButton, direction == .pendingDelete {
            Self.selectionFeedback.selectionChanged()
        }
        onPreview(direction)
        flightToken += 1
        let token = flightToken

        flightFrom = rendered

        if reduceMotion {
            flightTo = Flight(offset: .zero, scale: 1, opacity: 0, rotation: 0)
            withAnimation(.easeInOut(duration: 0.2)) {
                axis = nil
                flying = true
                flightProgress = 1
            }
            finish(direction, token: token, after: 200)
            return
        }

        flightTo = flightTarget(direction)
        // 进度从 0 一次弹簧到 1：起点就是当前跟手的位置，不用分两帧提交。
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
            axis = nil
            flying = true
            flightProgress = 1
        }
        finish(direction, token: token, after: 360)
    }

    private func flightTarget(_ direction: Direction) -> Flight {
        switch direction {
        case .pendingDelete:
            return Flight(offset: CGSize(width: 0, height: -max(area.height, 1)), scale: 0.8, opacity: 1, rotation: reduceMotion ? 0 : -5)
        case .keep:
            return Flight(offset: CGSize(width: 0, height: max(area.height, 1) * 0.42), scale: 0.66, opacity: 0, rotation: 0)
        case .next:
            return Flight(offset: CGSize(width: -max(area.width, 1), height: 0), scale: 1, opacity: 1, rotation: 0)
        case .previous:
            return Flight(offset: CGSize(width: max(area.width, 1), height: 0), scale: 1, opacity: 1, rotation: 0)
        }
    }

    private func finish(_ direction: Direction, token: Int, after milliseconds: Int) {
        Task {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard token == flightToken else { return }
            skipNextEntrance = true
            onCommit(direction)
        }
    }

    // MARK: - 实况照片自动播放

    private func scheduleLivePhotoIfNeeded() {
        guard isLivePhoto,
              canAutoPlayLivePhoto,
              !flying,
              drag == .zero,
              let id = photoID,
              livePhotoFinishedID != id,
              livePhoto == nil,
              livePhotoRequestID == nil
        else { return }

        let size = cardSize(for: image)
        let scale = max(displayScale, 1)
        let target = CGSize(
            width: max(size.width * scale, 400),
            height: max(size.height * scale, 400)
        )
        livePhotoRequestID = ImageLoader.shared.requestLivePhoto(
            localIdentifier: id,
            targetSize: target
        ) { loaded in
            livePhotoRequestID = nil
            guard let loaded,
                  photoID == id,
                  isLivePhoto,
                  canAutoPlayLivePhoto,
                  !flying,
                  drag == .zero,
                  livePhotoFinishedID != id
            else { return }
            livePhoto = loaded
            isPlayingLivePhoto = true
        }
    }

    private func resetLivePhotoPlayback(markFinished: Bool) {
        if let id = livePhotoRequestID {
            ImageLoader.shared.cancel(id)
            livePhotoRequestID = nil
        }
        if markFinished, let id = photoID {
            livePhotoFinishedID = id
        }
        isPlayingLivePhoto = false
        livePhoto = nil
    }
}

private struct LivePhotoAutoPlayerView: UIViewRepresentable {
    let livePhoto: PHLivePhoto
    let onFinished: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinished: onFinished)
    }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.isMuted = true
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        view.livePhoto = livePhoto
        context.coordinator.startOnce(in: view, livePhoto: livePhoto)
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        context.coordinator.onFinished = onFinished
        if view.livePhoto !== livePhoto {
            view.livePhoto = livePhoto
        }
        context.coordinator.startOnce(in: view, livePhoto: livePhoto)
    }

    static func dismantleUIView(_ view: PHLivePhotoView, coordinator: Coordinator) {
        view.stopPlayback()
        view.delegate = nil
    }

    final class Coordinator: NSObject, PHLivePhotoViewDelegate {
        var onFinished: () -> Void
        private weak var startedPhoto: PHLivePhoto?
        private var finished = false

        init(onFinished: @escaping () -> Void) {
            self.onFinished = onFinished
        }

        @MainActor
        func startOnce(in view: PHLivePhotoView, livePhoto: PHLivePhoto) {
            guard startedPhoto !== livePhoto else { return }
            startedPhoto = livePhoto
            finished = false
            view.startPlayback(with: .full)
        }

        func livePhotoView(
            _ livePhotoView: PHLivePhotoView,
            didEndPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle
        ) {
            guard !finished else { return }
            finished = true
            DispatchQueue.main.async { [weak self] in
                self?.onFinished()
            }
        }
    }
}

private enum Axis {
    case vertical
    case horizontal
}

private struct Flight {
    var offset: CGSize = .zero
    var scale: CGFloat = 1
    var opacity: Double = 1
    var rotation: Double = 0

    /// 按进度在起点终点之间插值，飞出动画只驱动 t 一个标量。
    func interpolated(to other: Flight, t: CGFloat) -> Flight {
        let t = min(max(t, 0), 1)
        return Flight(
            offset: CGSize(
                width: offset.width + (other.offset.width - offset.width) * t,
                height: offset.height + (other.offset.height - offset.height) * t
            ),
            scale: scale + (other.scale - scale) * t,
            opacity: opacity + (other.opacity - opacity) * Double(t),
            rotation: rotation + (other.rotation - rotation) * t
        )
    }
}
