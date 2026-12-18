import Foundation
import Photos
import SwiftData
import Testing
@testable import PhotoSort

/// 端到端集成测试：使用模拟器真实相册（测试前用 simctl addmedia 灌入照片、grant photos 授权）。
/// 没有照片或没有授权时自动跳过，不会让干净环境误报失败。
@Suite("ReviewModel 端到端（真实相册）", .serialized)
@MainActor
struct ReviewModelIntegrationTests {
    private func makeModel() throws -> (ReviewModel, SwiftDataKeptStore) {
        let schema = Schema([
            KeptAsset.self,
            DecisionRecord.self,
            ReviewSessionRecord.self,
            ScreenshotTextRecord.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let store = SwiftDataKeptStore(container: container)
        let syncURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("photosort-it-\(UUID().uuidString).json")
        let model = ReviewModel(
            store: store,
            library: PhotoLibraryClient(),
            albums: AlbumClient(),
            images: ImageLoader.shared,
            syncClient: ICloudProgressClient(),
            syncStateStore: LocalSyncStateStore(fileURL: syncURL)
        )
        return (model, store)
    }

    private func waitUntil(
        timeout: TimeInterval = 30,
        _ condition: @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    @Test("启动、索引、回顾翻页、留下、待删与断点")
    func coreReviewFlow() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard stamps.count >= 2 else { return }

        let (model, store) = try makeModel()
        await model.start()
        #expect(model.screen == .ready)
        #expect(model.imageCount == stamps.filter { !$0.isVideo }.count)
        #expect(model.videoCount == stamps.filter(\.isVideo).count)
        #expect(!model.timeline.isEmpty || model.unknownDateTimeline?.ids.isEmpty == false)
        #expect(model.defaultReportYear > 2000)

        model.setGroupSize(20)
        defer { model.setGroupSize(ReviewModel.defaultGroupSize) }
        #expect(model.groupSize == 20)

        model.openReview()
        #expect(model.screen == .reviewing)
        #expect(model.showsReview)
        let first = try #require(model.currentID)
        #expect(model.resume?.scope == .photos)
        #expect((model.resume?.total ?? 0) <= 20)
        #expect(model.currentDate != nil)

        // 左滑下一张，再右滑回来
        model.swipeLeft()
        let second = model.currentID
        #expect(second != first)
        model.swipeRight()
        #expect(model.currentID == first)

        // 上滑标待删，再取消
        model.swipeUp()
        #expect(model.isPendingDelete(id: first) || model.currentID != first)
        model.swipeRight()
        #expect(model.currentID == first)
        #expect(model.isPendingDelete(id: first))
        model.cancelPendingDelete()
        #expect(!model.isPendingDelete(id: first))

        // 留下：落库、进入 keptIDs、可撤销
        let keptBefore = model.keptCount
        await model.keepCurrent()
        #expect(model.keptIDs.contains(first))
        #expect(model.keptCount == keptBefore + 1)
        #expect(store.all().contains { $0.localIdentifier == first })
        let record = try #require(store.all().first { $0.localIdentifier == first })
        model.undoKeep(record)
        #expect(!model.keptIDs.contains(first))
        #expect(model.keptCount == keptBefore)

        // 断点已写盘，重新读出来能接上
        model.saveSessionOnBackground()
        let saved = try #require(store.loadSession())
        #expect(saved.group.count > 0)
        #expect(saved.scope == .photos)
    }

    @Test("盲盒、时间轴单张、回到那天和小组件深链")
    func secondaryEntries() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard stamps.count >= 2 else { return }
        let (model, _) = try makeModel()
        await model.start()
        let id = try #require(model.randomUnkeptID())
        #expect(!model.keptIDs.contains(id))

        model.recordBlindBoxSeen(id)
        #expect(model.weeklySummary.viewed >= 1)
        #expect(await model.keepBlindBox(id))
        #expect(model.keptIDs.contains(id))
        #expect(model.randomUnkeptID(excluding: id) != id)

        model.openFromWidget(id)
        #expect(model.lookPhotoID == id)

        model.openDayMemory(for: id)
        if model.showsDayMemory {
            #expect(model.dayFocusIDs.contains(id))
            model.closeDayMemory()
            #expect(!model.showsDayMemory)
        }

        let year = Calendar.current.component(.year, from: model.createdAt(for: id) ?? .now)
        let report = model.yearReport(for: year)
        #expect(report.year == year)
        #expect(report.photoCount >= 1)
        #expect(report.keptCount >= 1)
        #expect(report.keptMosaicIDs.contains(id))
    }

    @Test("截图找字：搜索与计数")
    func screenshotTextSearch() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let (model, store) = try makeModel()
        await model.start()
        let screenshots = await PhotoLibraryClient().mediaStamps().filter(\.isScreenshot)
        guard let shot = screenshots.first else {
            // 模拟器自带图库没有截图资源时，至少验证空索引状态一致
            #expect(model.screenshotCount == 0)
            #expect(model.pendingScreenshotTextCount == 0)
            #expect(!model.hasScreenshotTextIndex)
            #expect(await model.screenshotTextHits(for: "发票").isEmpty)
            return
        }

        store.saveScreenshotTexts([shot.id: "这是一张包含发票和订单号的截图"], at: .now)
        model.presentTextSearch()
        #expect(model.showsTextSearch)
        // 文本在首次打开时从本机库加载；等待一次主线程循环
        try? await Task.sleep(for: .milliseconds(100))
        #expect(model.indexedScreenshotCount >= 1)
        #expect(model.hasScreenshotTextIndex)

        let hits = await model.screenshotTextHits(for: "发票")
        #expect(hits.count == 1)
        #expect(hits[0].assetID == shot.id)
        #expect(hits[0].snippet.contains("发票"))
        #expect(await model.screenshotTextHits(for: "   ").isEmpty)
        #expect(await model.screenshotTextHits(for: "不存在的词").isEmpty)
    }

    @Test("相似与重复检测（Vision / 感知哈希）")
    func insightsAnalysis() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard stamps.filter({ !$0.isVideo }).count >= 4 else { return }

        let (model, _) = try makeModel()
        await model.start()
        #expect(model.analyzableCount >= 4)
        await model.prepareInsights(force: true)
        await waitUntil { !model.isAnalyzingInsights }
        #expect(!model.isAnalyzingInsights)
        #expect(model.insightError == nil)
        #expect(model.insightsReady)
        #expect(model.analyzedCount >= 4)
        // 灌入的 gradient-base 与 gradient-copy 是完全相同的画面
        #expect(!model.duplicateGroups.isEmpty)
        #expect(model.duplicatePhotoCount >= 2)
        for group in model.similarGroups + model.duplicateGroups {
            #expect(group.ids.count >= 2)
            #expect(Set(group.ids).count == group.ids.count)
        }
        // 重复组不应同时出现在相似组里
        let duplicateIDSet = Set(model.duplicateGroups.map { Set($0.ids) })
        for group in model.similarGroups {
            #expect(!duplicateIDSet.contains(Set(group.ids)))
        }
    }

    @Test("视频范围：播放器与本地播放项")
    func videoReview() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard !stamps.filter(\.isVideo).isEmpty else { return }
        let (model, _) = try makeModel()
        await model.start()
        #expect(model.videoCount >= 1)
        model.startScope(.videos)
        #expect(model.screen == .reviewing)
        #expect(model.currentIsVideo)
        #expect((model.currentVideoDuration ?? 0) > 0)
        let id = try #require(model.currentID)
        model.openVideoPlayer()
        #expect(model.showsVideoPlayer)
        #expect(model.videoPlayerID == id)
        model.closeVideoPlayer()
        #expect(!model.showsVideoPlayer)
        #expect(model.videoPlayerID == nil)
        let item = await model.playerItem(for: id)
        #expect(item != nil)
    }

    @Test("截图文字识别（Vision 端侧）")
    func ocrRecognition() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard let newest = stamps.first else { return }
        let batch = await ScreenshotOCR.recognize(ids: [newest.id]) { _ in }
        #expect(batch.errorMessage == nil)
        let text = batch.texts[newest.id] ?? ""
        // 灌入的最新一张是「发票号码 12345678」白底黑字
        #expect(text.contains("发票") || text.contains("12345678"))
    }

    @Test("整组走完：确认单取消后进入空状态，可再看一轮")
    func groupEndAndReplay() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard stamps.count >= 2 else { return }
        let (model, _) = try makeModel()
        await model.start()
        model.setGroupSize(10)
        defer { model.setGroupSize(ReviewModel.defaultGroupSize) }
        model.startScope(.photos)
        #expect(model.screen == .reviewing)
        let total = model.resume?.total ?? 0
        #expect(total > 0)

        // 全部标为待删
        for _ in 0..<total {
            model.markPendingFromButton()
        }
        #expect(model.showsDeleteConfirm)
        #expect(model.pendingIDs.count == total)
        // 本组都看过，但「再看一轮」清空本轮记忆后仍可重看
        #expect(model.activeScopeReplayableCount == model.imageCount - model.keptCount)

        model.cancelDeleteGroup()
        #expect(!model.showsDeleteConfirm)
        #expect(model.pendingIDs.isEmpty)
        if model.imageCount > total {
            // 图库里还有本组之外的照片，会直接抽下一组
            #expect(model.screen == .reviewing)
        } else {
            #expect(model.screen == .empty)
        }

        model.replayRound()
        #expect(model.screen == .reviewing)
        #expect(model.resume?.total == min(10, model.imageCount))
    }
}
