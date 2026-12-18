//
//  RandomMemoryWidget.swift
//  整理照片
//
//  随机回忆：每次刷新随机抽一张照片，随机放大一个部位。
//  点击进 App 看完整原片（photosort://look?id=）。
//

import Photos
import SwiftUI
import WidgetKit

// MARK: - 时间线条目

nonisolated struct RandomMemoryEntry: TimelineEntry {
    enum Kind {
        case photo
        case needPermission
        case unavailable
    }

    var date: Date
    var kind: Kind
    var image: UIImage?
    var localIdentifier: String?
    var createdAt: Date?

    /// 点击整块小组件进 App 的单张照片页。localIdentifier 带「/」，交给 URLComponents 编码。
    var deepLinkURL: URL? {
        guard let localIdentifier else { return nil }
        var components = URLComponents()
        components.scheme = "photosort"
        components.host = "look"
        components.queryItems = [URLQueryItem(name: "id", value: localIdentifier)]
        return components.url
    }

    var dateText: String? {
        guard let createdAt else { return nil }
        return PsDate.day(createdAt)
    }
}

// MARK: - 时间线提供

nonisolated final class RandomMemoryProvider: TimelineProvider {
    /// 一次排 6 个小时、每小时换一张，控制小组件扩展内存占用；之后向系统再要一次时间线。
    private static let entryCount = 6
    private static let entryInterval: TimeInterval = 3600
    /// 单张取图失败就换一张再试，最多三次；仍不行这一小时显示占位。
    private static let pickRetries = 3

    func placeholder(in context: Context) -> RandomMemoryEntry {
        RandomMemoryEntry(
            date: .now,
            kind: WidgetPhotoService.canReadLibrary ? .photo : .needPermission,
            image: nil,
            localIdentifier: nil,
            createdAt: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (RandomMemoryEntry) -> Void) {
        Task {
            var seen = Set<String>()
            completion(await Self.makeEntry(family: context.family, excluding: &seen))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RandomMemoryEntry>) -> Void) {
        Task {
            var seen = Set<String>()
            let start = Date()
            var entries: [RandomMemoryEntry] = []
            for index in 0..<Self.entryCount {
                var entry = await Self.makeEntry(family: context.family, excluding: &seen)
                entry.date = start.addingTimeInterval(Double(index) * Self.entryInterval)
                entries.append(entry)
            }
            let refresh = start.addingTimeInterval(Double(Self.entryCount) * Self.entryInterval + 35 * 60)
            completion(Timeline(entries: entries, policy: .after(refresh)))
        }
    }

    private static func makeEntry(family: WidgetFamily, excluding seen: inout Set<String>) async -> RandomMemoryEntry {
        guard WidgetPhotoService.canReadLibrary else {
            return RandomMemoryEntry(date: .now, kind: .needPermission, image: nil, localIdentifier: nil, createdAt: nil)
        }
        for _ in 0..<pickRetries {
            guard let asset = WidgetPhotoService.randomPhoto(excluding: seen) else { break }
            seen.insert(asset.localIdentifier)
            if let content = await WidgetPhotoService.randomCrop(
                asset: asset,
                containerAspect: containerAspect(for: family),
                zoom: .random(in: 1.6...2.8)
            ) {
                return RandomMemoryEntry(
                    date: .now,
                    kind: .photo,
                    image: content.image,
                    localIdentifier: content.localIdentifier,
                    createdAt: content.createdAt
                )
            }
        }
        return RandomMemoryEntry(date: .now, kind: .unavailable, image: nil, localIdentifier: nil, createdAt: nil)
    }

    /// 生成时间线时容器还没给出真实尺寸，按 family 取近似比例预裁；
    /// 视图层 scaledToFill 会吸收掉细微的出入。
    private static func containerAspect(for family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemMedium: return 2.1
        case .systemLarge: return 0.88
        default: return 1
        }
    }
}

// MARK: - 画面

struct RandomMemoryEntryView: View {
    let entry: RandomMemoryEntry

    var body: some View {
        ZStack {
            switch entry.kind {
            case .photo:
                photoLayer
            case .needPermission:
                messageLayer("打开 App 允许访问照片后\n这里随机给你看一张")
            case .unavailable:
                messageLayer("图库里还没有照片")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) { PsColor.page }
        .widgetURL(entry.deepLinkURL)
    }

    @ViewBuilder
    private var photoLayer: some View {
        if let image = entry.image {
            ZStack(alignment: .bottomLeading) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                LinearGradient(
                    colors: [.clear, .black.opacity(0.42)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
                if let dateText = entry.dateText {
                    Text(dateText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(12)
                }
            }
            .clipped()
        } else {
            messageLayer("正在抽一张照片…")
        }
    }

    private func messageLayer(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(PsColor.sub)
            .multilineTextAlignment(.center)
            .padding(16)
    }
}

// MARK: - 小组件

struct RandomMemoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RandomMemory", provider: RandomMemoryProvider()) { entry in
            RandomMemoryEntryView(entry: entry)
        }
        .configurationDisplayName("随机回忆")
        .description("随机一张照片，随机一个部位。点开看完整原片。")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
