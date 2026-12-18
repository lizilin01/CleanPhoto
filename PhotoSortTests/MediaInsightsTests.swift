import Foundation
import Testing
@testable import PhotoSort

@Suite("相似/重复结果裁剪与缓存")
struct MediaInsightsTests {
    @Test("剔除已删除照片，剩余不足 2 张的组移除")
    func pruned() {
        let insights = MediaInsights(
            similarGroups: [
                SimilarGroup(ids: ["a", "b", "c"]),
                SimilarGroup(ids: ["d", "e"]),
                SimilarGroup(ids: ["f", "g"])
            ],
            duplicateGroups: [
                SimilarGroup(ids: ["x", "y"], isDuplicate: true),
                SimilarGroup(ids: ["z", "w"], isDuplicate: true)
            ],
            analyzedCount: 42
        )
        let pruned = insights.pruned(visibleIDs: ["a", "b", "d", "f", "x", "z"])
        #expect(pruned.similarGroups.count == 1)
        #expect(pruned.similarGroups[0].ids == ["a", "b"])
        #expect(pruned.duplicateGroups.isEmpty)
        #expect(pruned.analyzedCount == 42)
        #expect(pruned != insights)
    }

    @Test("裁剪保留 isDuplicate 标记，顺序不变")
    func prunedPreservesFlagsAndOrder() {
        let insights = MediaInsights(
            similarGroups: [SimilarGroup(ids: ["a", "b"], isDuplicate: false)],
            duplicateGroups: [SimilarGroup(ids: ["c", "d"], isDuplicate: true)],
            analyzedCount: 4
        )
        let pruned = insights.pruned(visibleIDs: Set(["a", "b", "c", "d"]))
        #expect(pruned == insights)
        #expect(pruned.similarGroups[0].isDuplicate == false)
        #expect(pruned.duplicateGroups[0].isDuplicate)
    }

    @Test("全部删除后为空，空结果裁剪安全")
    func emptyAfterPrune() {
        let insights = MediaInsights(
            similarGroups: [SimilarGroup(ids: ["a", "b"])],
            duplicateGroups: [SimilarGroup(ids: ["a", "b"], isDuplicate: true)],
            analyzedCount: 2
        )
        let pruned = insights.pruned(visibleIDs: [])
        #expect(pruned.similarGroups.isEmpty)
        #expect(pruned.duplicateGroups.isEmpty)
        #expect(MediaInsights.empty.pruned(visibleIDs: ["a"]).analyzedCount == 0)
    }

    @Test("结果文件可落盘读回，损坏时返回 nil")
    func storeRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("photosort-insights-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = MediaInsightsStore(fileURL: url)
        #expect(store.load() == nil)
        let insights = MediaInsights(
            similarGroups: [SimilarGroup(ids: ["a", "b", "c"])],
            duplicateGroups: [SimilarGroup(ids: ["a", "b"], isDuplicate: true)],
            analyzedCount: 3
        )
        store.save(insights)
        #expect(store.load() == insights)

        try Data("broken".utf8).write(to: url)
        #expect(store.load() == nil)
    }

    @Test("检测阈值保持在合理范围")
    func thresholds() {
        #expect(MediaAnalyzer.similarThreshold > 0 && MediaAnalyzer.similarThreshold < 1)
        #expect(MediaAnalyzer.hashThreshold > 0 && MediaAnalyzer.hashThreshold < 64)
        #expect(MediaAnalyzer.blurThreshold > 0)
    }
}
