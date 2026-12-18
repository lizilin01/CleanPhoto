//
//  PhotoFullScreenView.swift
//  整理照片
//
//  整理照片时轻点卡片全屏查看：原图缩放、轻点隐显控件、下滑关闭、查看照片详情。
//

import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PhotoFullScreenView: View {
    let localIdentifier: String
    let initialImage: UIImage?
    let date: Date?
    let onClose: () -> Void

    @State private var fullImage: UIImage?
    @State private var cloudProgress: Double?
    @State private var requestID: PHImageRequestID?
    @State private var metadata: PhotoDetailMetadata?
    @State private var showsChrome = true
    @State private var showsInfo = false
    @State private var isZoomed = false
    @State private var dismissOffset: CGFloat = 0

    private var displayImage: UIImage? {
        fullImage ?? initialImage
    }

    private var backgroundOpacity: Double {
        max(0.25, 1 - Double(dismissOffset) / 360)
    }

    private var dismissScale: CGFloat {
        1 - min(dismissOffset / 900, 0.14)
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(backgroundOpacity)
                .ignoresSafeArea()

            if let displayImage {
                ZoomablePhotoView(
                    image: displayImage,
                    isZoomed: $isZoomed,
                    onSingleTap: toggleChrome
                )
                .ignoresSafeArea()
                .scaleEffect(dismissScale)
                .offset(y: dismissOffset)
            } else {
                ProgressView()
                    .tint(.white)
            }

            if showsChrome, dismissOffset == 0 {
                chromeOverlay
                    .transition(.opacity)
            }
        }
        .gesture(dismissDragGesture)
        .task(id: localIdentifier) {
            loadFullResolution()
            metadata = await PhotoDetailMetadata.load(localIdentifier: localIdentifier, fallbackDate: date)
        }
        .onDisappear {
            ImageLoader.shared.cancel(requestID)
            requestID = nil
        }
    }

    // MARK: - 顶底控件

    private var chromeOverlay: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .psGlassEffect(in: Circle(), tint: .black.opacity(0.35))
                }
                .accessibilityLabel("关闭全屏")

                Spacer(minLength: 8)

                if let headerDate = metadata?.creationDate ?? date {
                    Text(PsDate.dayTime(headerDate))
                        .font(PsFont.date())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .psGlassEffect(in: Capsule(), tint: .black.opacity(0.35))
                }

                Spacer(minLength: 8)

                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                        showsInfo.toggle()
                    }
                } label: {
                    Image(systemName: showsInfo ? "info.circle.fill" : "info.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .psGlassEffect(in: Circle(), tint: .black.opacity(0.35))
                }
                .accessibilityLabel(showsInfo ? "收起照片详情" : "查看照片详情")
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            if let cloudProgress {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                    Text("正在加载原图 \(Int((cloudProgress * 100).rounded()))%")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 14)
                .frame(height: 36)
                .psGlassEffect(in: Capsule(), tint: .black.opacity(0.4))
            }

            Spacer()

            if let metadata {
                if showsInfo {
                    detailCard(metadata)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if !metadata.compactSummary.isEmpty {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                            showsInfo = true
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(metadata.compactSummary)
                                .font(.footnote.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                            Image(systemName: "chevron.up")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .psGlassEffect(in: Capsule(), tint: .black.opacity(0.38))
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 12)
                    .accessibilityLabel("展开照片详情")
                }
            }
        }
    }

    private func detailCard(_ info: PhotoDetailMetadata) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(info.filename ?? "照片详情")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                if !info.badges.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(info.badges, id: \.self) { badge in
                            Text(badge)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.white.opacity(0.16), in: Capsule())
                        }
                    }
                }
            }

            Divider()
                .overlay(.white.opacity(0.16))

            VStack(alignment: .leading, spacing: 6) {
                if let created = info.creationDate {
                    detailRow(label: "拍摄时间", value: PsDate.dayTime(created))
                }
                if let resolution = info.resolutionDetail {
                    detailRow(label: "分辨率", value: resolution)
                }
                if let fileSummary = info.fileSummary {
                    detailRow(label: "文件信息", value: fileSummary)
                }
            }
        }
        .padding(16)
        .psGlassEffect(
            in: RoundedRectangle(cornerRadius: 22, style: .continuous),
            tint: .black.opacity(0.48)
        )
    }

    private func detailRow(label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.65))
                .frame(width: 60, alignment: .leading)
            Text(value)
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
    }

    // MARK: - 手势与加载

    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard !isZoomed else { return }
                guard value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                dismissOffset = value.translation.height
            }
            .onEnded { value in
                guard !isZoomed, dismissOffset > 0 else { return }
                if dismissOffset > 110 || value.velocity.height > 700 {
                    close()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                        dismissOffset = 0
                    }
                }
            }
    }

    private func close() {
        ImageLoader.shared.cancel(requestID)
        requestID = nil
        onClose()
    }

    private func toggleChrome() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showsChrome.toggle()
        }
    }

    private func loadFullResolution() {
        ImageLoader.shared.cancel(requestID)
        requestID = ImageLoader.shared.requestFullResolution(localIdentifier: localIdentifier) { event in
            switch event {
            case .progress(let value):
                cloudProgress = value < 0.99 ? value : nil
            case .image(let image, let degraded):
                if !degraded || fullImage == nil {
                    fullImage = image
                }
                if !degraded {
                    cloudProgress = nil
                }
            case .failed, .missing:
                cloudProgress = nil
            }
        }
    }
}

// MARK: - 可缩放画布

private struct ZoomablePhotoView: UIViewRepresentable {
    let image: UIImage
    @Binding var isZoomed: Bool
    let onSingleTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> ZoomScrollView {
        let scrollView = ZoomScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 6.0
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .clear
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.imageView.image = image

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2

        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap(_:))
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)

        scrollView.addGestureRecognizer(doubleTap)
        scrollView.addGestureRecognizer(singleTap)
        return scrollView
    }

    func updateUIView(_ scrollView: ZoomScrollView, context: Context) {
        context.coordinator.parent = self
        if scrollView.imageView.image !== image {
            scrollView.imageView.image = image
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomablePhotoView

        init(parent: ZoomablePhotoView) {
            self.parent = parent
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? ZoomScrollView)?.imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            guard let zoomView = scrollView as? ZoomScrollView else { return }
            zoomView.centerImageIfNeeded()
            let zoomed = scrollView.zoomScale > 1.01
            scrollView.panGestureRecognizer.isEnabled = zoomed
            if parent.isZoomed != zoomed {
                parent.isZoomed = zoomed
            }
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            parent.onSingleTap()
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView = recognizer.view as? ZoomScrollView else { return }
            if scrollView.zoomScale > 1.01 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let targetScale: CGFloat = 2.5
                let point = recognizer.location(in: scrollView.imageView)
                let width = scrollView.bounds.width / targetScale
                let height = scrollView.bounds.height / targetScale
                let rect = CGRect(
                    x: point.x - width / 2,
                    y: point.y - height / 2,
                    width: width,
                    height: height
                )
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}

private final class ZoomScrollView: UIScrollView {
    let imageView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        return view
    }()

    private var lastBoundsSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastBoundsSize, bounds.width > 0, bounds.height > 0 {
            lastBoundsSize = bounds.size
            zoomScale = 1.0
            imageView.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
            panGestureRecognizer.isEnabled = false
        }
        centerImageIfNeeded()
    }

    func centerImageIfNeeded() {
        let offsetX = max((bounds.width - contentSize.width) * 0.5, 0)
        let offsetY = max((bounds.height - contentSize.height) * 0.5, 0)
        imageView.center = CGPoint(
            x: contentSize.width * 0.5 + offsetX,
            y: contentSize.height * 0.5 + offsetY
        )
    }
}

// MARK: - 照片元数据

private nonisolated struct PhotoDetailMetadata: Sendable, Equatable {
    let creationDate: Date?
    let pixelWidth: Int
    let pixelHeight: Int
    let filename: String?
    let format: String?
    let fileSizeText: String?
    let badges: [String]

    var resolutionText: String? {
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    var resolutionDetail: String? {
        guard let resolutionText else { return nil }
        let mp = Double(pixelWidth * pixelHeight) / 1_000_000
        if mp >= 1 {
            return "\(resolutionText)（\(String(format: "%.1f", mp)) MP）"
        }
        return resolutionText
    }

    var fileSummary: String? {
        let parts = [format, fileSizeText].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var compactSummary: String {
        [resolutionText, format, fileSizeText]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    static func load(localIdentifier: String, fallbackDate: Date?) async -> PhotoDetailMetadata? {
        await Task.detached(priority: .userInitiated) {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
                return nil
            }
            let resources = PHAssetResource.assetResources(for: asset)
            let primary = resources.first(where: { $0.type == .photo || $0.type == .fullSizePhoto }) ?? resources.first

            let filename: String?
            if #available(iOS 27.0, *) {
                filename = primary?.filename
            } else {
                filename = primary?.originalFilename
            }
            let format = primary.flatMap(Self.formatName(for:))
            let fileSizeText: String? = primary.flatMap { resource in
                guard let size = resource.value(forKey: "fileSize") as? Int64, size > 0 else { return nil }
                return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            }

            var badges: [String] = []
            if asset.mediaSubtypes.contains(.photoLive) { badges.append("实况") }
            if asset.mediaSubtypes.contains(.photoHDR) { badges.append("HDR") }
            if asset.mediaSubtypes.contains(.photoDepthEffect) { badges.append("人像") }
            if asset.mediaSubtypes.contains(.photoPanorama) { badges.append("全景") }
            if asset.mediaSubtypes.contains(.photoScreenshot) { badges.append("截图") }

            return PhotoDetailMetadata(
                creationDate: asset.creationDate ?? fallbackDate,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                filename: filename,
                format: format,
                fileSizeText: fileSizeText,
                badges: badges
            )
        }.value
    }

    private static func formatName(for resource: PHAssetResource) -> String? {
        let uti = resource.uniformTypeIdentifier
        if let type = UTType(uti) {
            if type.conforms(to: .heic) || type.conforms(to: .heif) { return "HEIC" }
            if type.conforms(to: .jpeg) { return "JPEG" }
            if type.conforms(to: .png) { return "PNG" }
            if type.conforms(to: .gif) { return "GIF" }
            if type.conforms(to: .webP) { return "WEBP" }
            if type.conforms(to: .rawImage) { return "RAW" }
        }
        let name: String?
        if #available(iOS 27.0, *) {
            name = resource.filename
        } else {
            name = resource.originalFilename
        }
        guard let name else { return nil }
        let ext = (name as NSString).pathExtension
        return ext.isEmpty ? nil : ext.uppercased()
    }
}
