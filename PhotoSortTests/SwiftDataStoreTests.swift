import Foundation
import SwiftData
import Testing
@testable import PhotoSort

@MainActor
private func makeStore() throws -> SwiftDataKeptStore {
    let schema = Schema([
        KeptAsset.self,
        DecisionRecord.self,
        ReviewSessionRecord.self,
        ScreenshotTextRecord.self
    ])
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    return SwiftDataKeptStore(container: container)
}

@Suite("SwiftData 本机记录")
@MainActor
struct SwiftDataStoreTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("保留记录写入、去重、排序和取消")
    func keepAndUndo() throws {
        let store = try makeStore()
        try store.keep("a")
        try store.keep("b")
        try store.keep("a")
        let all = store.all()
        #expect(Set(all.map(\.localIdentifier)) == ["a", "b"])
        #expect(all.count == 2)

        try store.undoKeep("a")
        #expect(store.all().map(\.localIdentifier) == ["b"])
        try store.undoKeep("missing")
        #expect(store.all().count == 1)
    }

    @Test("一次事务同时写保留和留下决策")
    func keepAndRecordDecision() throws {
        let store = try makeStore()
        let id = UUID()
        try store.keepAndRecordDecision(
            "a", decisionID: id, source: .review, scope: .photos,
            at: t0, assetDate: t0.addingTimeInterval(-100)
        )
        #expect(store.all().map(\.localIdentifier) == ["a"])
        let decisions = store.loadDecisions()
        #expect(decisions.count == 1)
        #expect(decisions[0].id == id)
        #expect(decisions[0].action == .keep)
        #expect(decisions[0].source == .review)
        #expect(decisions[0].scopeKey == "photos")
        #expect(decisions[0].date == t0)
        #expect(decisions[0].assetDate == t0.addingTimeInterval(-100))

        // 重复保留不会重复写 KeptAsset，但仍会记录一次决策
        try store.keepAndRecordDecision("a", decisionID: UUID(), source: .look, scope: .photos, at: t0)
        #expect(store.all().count == 1)
        #expect(store.loadDecisions().count == 2)
    }

    @Test("批量删除保留记录")
    func removeSet() throws {
        let store = try makeStore()
        for id in ["a", "b", "c", "d"] { try store.keep(id) }
        try store.remove(["a", "c", "missing"])
        #expect(Set(store.all().map(\.localIdentifier)) == ["b", "d"])
        try store.remove([])
        #expect(store.all().count == 2)
    }

    @Test("决策日志按时间正序读回")
    func decisionOrdering() throws {
        let store = try makeStore()
        try store.recordDecision(assetID: "a", action: .seen, source: .review, scope: .photos, at: t0.addingTimeInterval(2))
        try store.recordDecision(assetID: "b", action: .release, source: .cleanup, scope: .screenshots, at: t0.addingTimeInterval(1))
        try store.recordDecision(assetID: "c", action: .keep, source: .blindBox, scope: .videos, at: t0.addingTimeInterval(3))
        let decisions = store.loadDecisions()
        #expect(decisions.map(\.assetID) == ["b", "a", "c"])
        #expect(decisions.map(\.action) == [.release, .seen, .keep])
        #expect(decisions.map(\.source) == [.cleanup, .review, .blindBox])
    }

    @Test("批量写入决策日志")
    func recordDecisionsBatch() throws {
        let store = try makeStore()
        let entries = (0..<5).map { i in
            DecisionEntry(
                assetID: "asset-\(i)", action: .seen, source: .review,
                scopeKey: "photos", date: t0.addingTimeInterval(Double(i)), assetDate: nil
            )
        }
        try store.recordDecisions(entries)
        #expect(store.loadDecisions().map(\.assetID) == entries.map(\.assetID))
        try store.recordDecisions([])
        #expect(store.loadDecisions().count == 5)
    }

    @Test("合并远端数据：新增、更新时间、删除、去重、重映射")
    func applySyncedData() throws {
        let store = try makeStore()
        try store.keep("keep-1")
        try store.keep("keep-2")
        let existingDecision = DecisionEntry(
            id: UUID(), assetID: "old-local", action: .keep, source: .review,
            scopeKey: "photos", date: t0, assetDate: nil
        )
        try store.recordDecisions([existingDecision])
        let duplicateID = UUID()
        try store.recordDecision(
            id: duplicateID, assetID: "keep-1", action: .keep, source: .review,
            scope: .photos, at: t0
        )

        let changed = try store.applySyncedData(
            upsertKept: [
                KeptRecord(localIdentifier: "keep-1", keptAt: t0.addingTimeInterval(50)),
                KeptRecord(localIdentifier: "new-remote", keptAt: t0)
            ],
            removeKeptIDs: ["keep-2"],
            insertDecisions: [
                DecisionEntry(
                    id: duplicateID, assetID: "keep-1", action: .keep, source: .review,
                    scopeKey: "photos", date: t0, assetDate: nil
                ),
                DecisionEntry(
                    id: UUID(), assetID: "new-remote", action: .keep, source: .look,
                    scopeKey: "album", date: t0.addingTimeInterval(10), assetDate: nil
                )
            ],
            remapDecisionAssetIDs: ["old-local": "new-local"]
        )
        #expect(changed)
        #expect(Set(store.all().map(\.localIdentifier)) == ["keep-1", "new-remote"])
        #expect(store.all().first { $0.localIdentifier == "keep-1" }?.keptAt == t0.addingTimeInterval(50))
        let decisions = store.loadDecisions()
        // 重复 ID 不重复插入，旧记录重映射，新记录插入
        #expect(decisions.count == 3)
        #expect(decisions.contains { $0.assetID == "new-local" })
        #expect(decisions.contains { $0.assetID == "new-remote" })
        #expect(!decisions.contains { $0.assetID == "old-local" })
    }

    @Test("无变化时 applySyncedData 返回 false")
    func applySyncedDataNoChange() throws {
        let store = try makeStore()
        try store.keep("a")
        let keptAt = store.all()[0].keptAt
        let changed = try store.applySyncedData(
            upsertKept: [KeptRecord(localIdentifier: "a", keptAt: keptAt)],
            removeKeptIDs: [],
            insertDecisions: [],
            remapDecisionAssetIDs: [:]
        )
        #expect(!changed)
    }

    @Test("截图文字保存与更新")
    func screenshotTexts() throws {
        let store = try makeStore()
        #expect(store.screenshotTexts().isEmpty)
        store.saveScreenshotTexts(["s1": "第一版", "s2": "发票"], at: t0)
        #expect(store.screenshotTexts() == ["s1": "第一版", "s2": "发票"])
        store.saveScreenshotTexts(["s1": "更新后"], at: t0.addingTimeInterval(1))
        #expect(store.screenshotTexts() == ["s1": "更新后", "s2": "发票"])
        store.saveScreenshotTexts([:])
        #expect(store.screenshotTexts().count == 2)
    }

    @Test("断点会话保存、更新、读取和清除")
    func sessionLifecycle() throws {
        let store = try makeStore()
        #expect(store.loadSession() == nil)

        let snapshot = ReviewSessionSnapshot(
            scope: .screenshots, group: ["a", "b", "c"], cursor: 1,
            pending: ["a"], groupSize: 15, updatedAt: t0
        )
        store.saveSession(snapshot)
        #expect(store.loadSession() == snapshot)

        var updated = snapshot
        updated.cursor = 2
        updated.scope = .album(title: "旅行")
        updated.updatedAt = t0.addingTimeInterval(1)
        store.saveSession(updated)
        #expect(store.loadSession() == updated)

        store.clearSession()
        #expect(store.loadSession() == nil)
        store.clearSession()
        #expect(store.loadSession() == nil)
    }

    @Test("冷启动快照一次读出保留、决策和断点")
    func initialSnapshot() async throws {
        let store = try makeStore()
        try store.keepAndRecordDecision("a", decisionID: UUID(), source: .review, scope: .photos, at: t0)
        try store.keep("b")
        let snapshot = ReviewSessionSnapshot(
            scope: .photos, group: ["a", "b"], cursor: 1,
            pending: [], groupSize: 15, updatedAt: t0
        )
        store.saveSession(snapshot)

        let loaded = await store.loadInitialSnapshotAsync()
        #expect(Set(loaded.keptRecords.map(\.localIdentifier)) == ["a", "b"])
        #expect(loaded.decisions.count == 1)
        #expect(loaded.session == snapshot)
    }

    @Test("超过单次 SQLite 绑定上限的 id 也能分批处理")
    func chunkedIDs() throws {
        let store = try makeStore()
        let ids = (0..<450).map { "asset-\($0)" }
        for id in ids { try store.keep(id) }
        #expect(store.all().count == 450)
        try store.remove(Set(ids.prefix(420)))
        #expect(store.all().count == 30)
    }
}

@Suite("年度报告纯数据")
struct YearReportTests {
    @Test("最忙月份和空报告")
    func busiestMonth() {
        let report = YearReport(
            year: 2026, heroID: "h", photoCount: 10, videoCount: 1, screenshotCount: 2,
            monthCounts: [0, 3, 1, 5, 0, 0, 0, 0, 0, 0, 0, 2],
            reviewedCount: 4, keptCount: 2, releasedCount: 1, activeDays: 3,
            keptMosaicIDs: ["a"]
        )
        #expect(report.busiestMonth == 4)
        #expect(report.busiestMonthCount == 5)
        #expect(!report.isEmpty)

        let empty = YearReport(
            year: 2026, heroID: nil, photoCount: 0, videoCount: 0, screenshotCount: 0,
            monthCounts: Array(repeating: 0, count: 12),
            reviewedCount: 0, keptCount: 0, releasedCount: 0, activeDays: 0, keptMosaicIDs: []
        )
        #expect(empty.busiestMonth == nil)
        #expect(empty.isEmpty)
    }
}
