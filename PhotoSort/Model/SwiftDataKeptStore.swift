//
//  SwiftDataKeptStore.swift
//  整理照片
//
//  已保留记录写在本机 SwiftData 里，杀进程也在。
//

import Foundation
import SwiftData

struct KeptRecord: Equatable, Sendable {
    let localIdentifier: String
    let keptAt: Date
}

nonisolated struct InitialStoreSnapshot: Sendable {
    let keptRecords: [KeptRecord]
    let decisions: [DecisionEntry]
    let session: ReviewSessionSnapshot?
}

@Model
final class KeptAsset {
    @Attribute(.unique) var localIdentifier: String
    var keptAt: Date

    init(localIdentifier: String, keptAt: Date = Date()) {
        self.localIdentifier = localIdentifier
        self.keptAt = keptAt
    }
}

/// 都在主线程调用（ReviewModel 是 @MainActor）。自建 ModelContext：container.mainContext 被标成 @MainActor，从这个非隔离类里取不到。
final class SwiftDataKeptStore {
    private let container: ModelContainer
    private let context: ModelContext
    private var cachedSessionRecord: ReviewSessionRecord?

    init(container: ModelContainer) {
        self.container = container
        self.context = ModelContext(container)
    }

    /// 冷启动时在后台独立 ModelContext 一次性读出保留记录、决策日志和断点，与 PhotoKit 枚举并行。
    func loadInitialSnapshotAsync() async -> InitialStoreSnapshot {
        let container = self.container
        return await Task.detached(priority: .userInitiated) {
            let bgContext = ModelContext(container)
            let keptDescriptor = FetchDescriptor<KeptAsset>(
                sortBy: [SortDescriptor(\KeptAsset.keptAt, order: .reverse)]
            )
            let kept = ((try? bgContext.fetch(keptDescriptor)) ?? []).map {
                KeptRecord(localIdentifier: $0.localIdentifier, keptAt: $0.keptAt)
            }

            let decisionDescriptor = FetchDescriptor<DecisionRecord>(
                sortBy: [SortDescriptor(\DecisionRecord.decidedAt, order: .forward)]
            )
            let decisions = ((try? bgContext.fetch(decisionDescriptor)) ?? []).map {
                DecisionEntry(
                    id: $0.id,
                    assetID: $0.assetID,
                    action: $0.action,
                    source: $0.source,
                    scopeKey: $0.scopeKey,
                    date: $0.decidedAt,
                    assetDate: $0.assetDate
                )
            }

            let slot = "active"
            let sessionDescriptor = FetchDescriptor<ReviewSessionRecord>(
                predicate: #Predicate<ReviewSessionRecord> { $0.slot == slot }
            )
            let session: ReviewSessionSnapshot?
            if let record = (try? bgContext.fetch(sessionDescriptor))?.first,
               let scope = ReviewScope(key: record.scopeKey) {
                session = ReviewSessionSnapshot(
                    scope: scope,
                    group: record.groupIDs,
                    cursor: record.cursor,
                    pending: record.pendingIDs,
                    groupSize: record.groupSize,
                    updatedAt: record.updatedAt
                )
            } else {
                session = nil
            }

            return InitialStoreSnapshot(keptRecords: kept, decisions: decisions, session: session)
        }.value
    }

    static func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            KeptAsset.self,
            DecisionRecord.self,
            ReviewSessionRecord.self,
            ScreenshotTextRecord.self
        ])
        // App 已开启 CloudKit 权限用于自定义进度同步，必须显式关闭 SwiftData 自动 CloudKit 镜像，
        // 否则 SwiftData 会因模型包含 @Attribute(.unique) 而初始化失败。
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    func all() -> [KeptRecord] {
        fetchAll().map { KeptRecord(localIdentifier: $0.localIdentifier, keptAt: $0.keptAt) }
    }

    func keep(_ localIdentifier: String) throws {
        let target = localIdentifier
        let existing = try context.fetch(FetchDescriptor<KeptAsset>(predicate: #Predicate<KeptAsset> { $0.localIdentifier == target }))
        guard existing.isEmpty else { return }
        context.insert(KeptAsset(localIdentifier: target))
        try context.save()
    }

    /// 一次事务同时写入保留记录和「留下」决策，减少一次 SQLite 提交。
    func keepAndRecordDecision(
        _ localIdentifier: String,
        decisionID: UUID,
        source: DecisionSource,
        scope: ReviewScope,
        at date: Date = .now,
        assetDate: Date? = nil
    ) throws {
        let target = localIdentifier
        let existing = try context.fetch(FetchDescriptor<KeptAsset>(predicate: #Predicate<KeptAsset> { $0.localIdentifier == target }))
        if existing.isEmpty {
            context.insert(KeptAsset(localIdentifier: target, keptAt: date))
        }
        context.insert(
            DecisionRecord(
                id: decisionID,
                assetID: target,
                action: .keep,
                source: source,
                scopeKey: scope.key,
                decidedAt: date,
                assetDate: assetDate
            )
        )
        try context.save()
    }

    func undoKeep(_ localIdentifier: String) throws {
        let target = localIdentifier
        let matches = try context.fetch(FetchDescriptor<KeptAsset>(predicate: #Predicate<KeptAsset> { $0.localIdentifier == target }))
        for asset in matches { context.delete(asset) }
        try context.save()
    }

    func remove(_ localIdentifiers: Set<String>) throws {
        guard !localIdentifiers.isEmpty else { return }
        var changed = false
        for chunk in Self.chunks(Array(localIdentifiers)) {
            for asset in try keptAssets(withIDs: chunk) {
                context.delete(asset)
                changed = true
            }
        }
        if changed { try context.save() }
    }

    // MARK: - 决策日志

    func recordDecision(
        id: UUID = UUID(),
        assetID: String,
        action: DecisionAction,
        source: DecisionSource,
        scope: ReviewScope,
        at date: Date = .now,
        assetDate: Date? = nil
    ) throws {
        // 调用方（ReviewModel）已经保证同一张的「看过」只写一次，这里不再多查一次库。
        context.insert(
            DecisionRecord(
                id: id,
                assetID: assetID,
                action: action,
                source: source,
                scopeKey: scope.key,
                decidedAt: date,
                assetDate: assetDate
            )
        )
        try context.save()
    }

    func recordDecisions(_ entries: [DecisionEntry]) throws {
        guard !entries.isEmpty else { return }
        for entry in entries {
            context.insert(
                DecisionRecord(
                    id: entry.id,
                    assetID: entry.assetID,
                    action: entry.action,
                    source: entry.source,
                    scopeKey: entry.scopeKey,
                    decidedAt: entry.date,
                    assetDate: entry.assetDate
                )
            )
        }
        try context.save()
    }

    /// 按时间正序，调用方取每张照片最后一条即可得到当前状态。
    func loadDecisions() -> [DecisionEntry] {
        let descriptor = FetchDescriptor<DecisionRecord>(sortBy: [SortDescriptor(\DecisionRecord.decidedAt, order: .forward)])
        return ((try? context.fetch(descriptor)) ?? []).map {
            DecisionEntry(
                id: $0.id,
                assetID: $0.assetID,
                action: $0.action,
                source: $0.source,
                scopeKey: $0.scopeKey,
                date: $0.decidedAt,
                assetDate: $0.assetDate
            )
        }
    }

    /// 一次性把 iCloud 合并后的变更落盘，避免逐条 save。返回是否有任何变更。
    @discardableResult
    func applySyncedData(
        upsertKept: [KeptRecord],
        removeKeptIDs: Set<String>,
        insertDecisions: [DecisionEntry],
        remapDecisionAssetIDs: [String: String]
    ) throws -> Bool {
        var changed = false

        if !removeKeptIDs.isEmpty {
            for chunk in Self.chunks(Array(removeKeptIDs)) {
                for asset in try keptAssets(withIDs: chunk) {
                    context.delete(asset)
                    changed = true
                }
            }
        }

        if !upsertKept.isEmpty {
            var existingByID: [String: KeptAsset] = [:]
            for chunk in Self.chunks(upsertKept.map(\.localIdentifier)) {
                for asset in try keptAssets(withIDs: chunk) {
                    existingByID[asset.localIdentifier] = asset
                }
            }
            for record in upsertKept {
                if let existing = existingByID[record.localIdentifier] {
                    if existing.keptAt != record.keptAt {
                        existing.keptAt = record.keptAt
                        changed = true
                    }
                } else {
                    context.insert(KeptAsset(localIdentifier: record.localIdentifier, keptAt: record.keptAt))
                    changed = true
                }
            }
        }

        if !remapDecisionAssetIDs.isEmpty {
            for chunk in Self.chunks(Array(remapDecisionAssetIDs.keys)) {
                let matches = try context.fetch(
                    FetchDescriptor<DecisionRecord>(predicate: #Predicate { chunk.contains($0.assetID) })
                )
                for record in matches {
                    if let mapped = remapDecisionAssetIDs[record.assetID], record.assetID != mapped {
                        record.assetID = mapped
                        changed = true
                    }
                }
            }
        }

        if !insertDecisions.isEmpty {
            var existingIDs: Set<UUID> = []
            for chunk in Self.chunks(insertDecisions.map(\.id)) {
                let matches = try context.fetch(
                    FetchDescriptor<DecisionRecord>(predicate: #Predicate { chunk.contains($0.id) })
                )
                for match in matches { existingIDs.insert(match.id) }
            }
            for entry in insertDecisions where !existingIDs.contains(entry.id) {
                context.insert(
                    DecisionRecord(
                        id: entry.id,
                        assetID: entry.assetID,
                        action: entry.action,
                        source: entry.source,
                        scopeKey: entry.scopeKey,
                        decidedAt: entry.date,
                        assetDate: entry.assetDate
                    )
                )
                changed = true
            }
        }

        if changed {
            try context.save()
        }
        return changed
    }

    // MARK: - 截图文字

    func screenshotTexts() -> [String: String] {
        let descriptor = FetchDescriptor<ScreenshotTextRecord>()
        let records = (try? context.fetch(descriptor)) ?? []
        var map: [String: String] = [:]
        map.reserveCapacity(records.count)
        for record in records {
            map[record.assetID] = record.text
        }
        return map
    }

    func saveScreenshotTexts(_ texts: [String: String], at date: Date = .now) {
        guard !texts.isEmpty else { return }
        var existing: [String: ScreenshotTextRecord] = [:]
        for chunk in Self.chunks(Array(texts.keys)) {
            for record in screenshotRecords(withIDs: chunk) {
                existing[record.assetID] = record
            }
        }
        for (assetID, text) in texts {
            if let record = existing[assetID] {
                record.text = text
                record.indexedAt = date
            } else {
                context.insert(ScreenshotTextRecord(assetID: assetID, text: text, indexedAt: date))
            }
        }
        try? context.save()
    }

    // MARK: - 断点

    func loadSession() -> ReviewSessionSnapshot? {
        let slot = "active"
        let descriptor = FetchDescriptor<ReviewSessionRecord>(predicate: #Predicate<ReviewSessionRecord> { $0.slot == slot })
        guard let record = (try? context.fetch(descriptor))?.first, let scope = ReviewScope(key: record.scopeKey) else { return nil }
        return ReviewSessionSnapshot(
            scope: scope,
            group: record.groupIDs,
            cursor: record.cursor,
            pending: record.pendingIDs,
            groupSize: record.groupSize,
            updatedAt: record.updatedAt
        )
    }

    func saveSession(_ snapshot: ReviewSessionSnapshot) {
        let record: ReviewSessionRecord
        if let cached = cachedSessionRecord, !cached.isDeleted {
            record = cached
        } else {
            let slot = "active"
            let descriptor = FetchDescriptor<ReviewSessionRecord>(predicate: #Predicate<ReviewSessionRecord> { $0.slot == slot })
            if let existing = (try? context.fetch(descriptor))?.first {
                record = existing
            } else {
                let created = ReviewSessionRecord(
                    scopeKey: snapshot.scope.key,
                    groupIDs: snapshot.group,
                    cursor: snapshot.cursor,
                    pendingIDs: snapshot.pending,
                    groupSize: snapshot.groupSize,
                    updatedAt: snapshot.updatedAt
                )
                context.insert(created)
                cachedSessionRecord = created
                try? context.save()
                return
            }
            cachedSessionRecord = record
        }
        record.scopeKey = snapshot.scope.key
        record.groupIDs = snapshot.group
        record.cursor = snapshot.cursor
        record.pendingIDs = snapshot.pending
        record.groupSize = snapshot.groupSize
        record.updatedAt = snapshot.updatedAt
        try? context.save()
    }

    func clearSession() {
        cachedSessionRecord = nil
        let slot = "active"
        let descriptor = FetchDescriptor<ReviewSessionRecord>(predicate: #Predicate<ReviewSessionRecord> { $0.slot == slot })
        let matches = (try? context.fetch(descriptor)) ?? []
        guard !matches.isEmpty else { return }
        for record in matches { context.delete(record) }
        try? context.save()
    }

    private func keptAssets(withIDs ids: [String]) throws -> [KeptAsset] {
        try context.fetch(FetchDescriptor<KeptAsset>(predicate: #Predicate { ids.contains($0.localIdentifier) }))
    }

    private func screenshotRecords(withIDs ids: [String]) -> [ScreenshotTextRecord] {
        (try? context.fetch(FetchDescriptor<ScreenshotTextRecord>(predicate: #Predicate { ids.contains($0.assetID) }))) ?? []
    }

    private func fetchAll() -> [KeptAsset] {
        let descriptor = FetchDescriptor<KeptAsset>(sortBy: [SortDescriptor(\KeptAsset.keptAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// SQLite 一次绑定的变量有上限，按块查，避免一次塞进几千个 id。
    private static func chunks<T>(_ ids: [T], size: Int = 400) -> [[T]] {
        guard !ids.isEmpty else { return [] }
        var result: [[T]] = []
        var start = 0
        while start < ids.count {
            let end = min(start + size, ids.count)
            result.append(Array(ids[start..<end]))
            start = end
        }
        return result
    }
}
