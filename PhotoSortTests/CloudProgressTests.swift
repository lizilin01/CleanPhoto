import Foundation
import Testing
@testable import PhotoSort

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

@Suite("iCloud 进度合并")
struct CloudProgressMergeTests {
    private func kept(_ id: String, cloud: String? = nil, kept: Bool, at offset: TimeInterval) -> SyncedKeptState {
        SyncedKeptState(localID: id, cloudID: cloud, isKept: kept, updatedAt: t0.addingTimeInterval(offset))
    }

    private func decision(
        _ id: UUID = UUID(), asset: String, cloud: String? = nil,
        action: DecisionAction = .keep, source: DecisionSource = .review,
        scope: String = "photos", at offset: TimeInterval
    ) -> SyncedDecision {
        SyncedDecision(
            id: id, localID: asset, cloudID: cloud,
            actionRaw: action.rawValue, sourceRaw: source.rawValue,
            scopeKey: scope, date: t0.addingTimeInterval(offset), assetDate: nil
        )
    }

    @Test("保留状态按时间戳取最新，较新的取消保留获胜")
    func keptLastWriterWins() {
        let local = CloudProgressPayload(keptStates: [kept("a", kept: true, at: 10)])
        let remote = CloudProgressPayload(keptStates: [kept("a", kept: false, at: 20)])
        let merged = CloudProgressMerger.merge(local: local, remote: remote)
        #expect(merged.keptStates.count == 1)
        #expect(merged.keptStates[0].isKept == false)

        let local2 = CloudProgressPayload(keptStates: [kept("a", kept: false, at: 30)])
        let remote2 = CloudProgressPayload(keptStates: [kept("a", kept: true, at: 20)])
        #expect(CloudProgressMerger.merge(local: local2, remote: remote2).keptStates[0].isKept == false)
    }

    @Test("同一 iCloud 标识但本机标识不同，合并成一条")
    func keptMatchesByCloudID() {
        let local = CloudProgressPayload(keptStates: [kept("L1", cloud: "C1", kept: true, at: 10)])
        let remote = CloudProgressPayload(keptStates: [kept("L2", cloud: "C1", kept: false, at: 20)])
        let merged = CloudProgressMerger.merge(local: local, remote: remote)
        #expect(merged.keptStates.count == 1)
        #expect(merged.keptStates[0].isKept == false)
        #expect(merged.keptStates[0].cloudID == "C1")
    }

    @Test("本机缺 cloudID 时从另一侧补全")
    func keptEnrichesCloudID() {
        let local = CloudProgressPayload(keptStates: [kept("L1", kept: true, at: 10)])
        let remote = CloudProgressPayload(keptStates: [kept("L1", cloud: "C1", kept: true, at: 20)])
        let merged = CloudProgressMerger.merge(local: local, remote: remote)
        #expect(merged.keptStates[0].cloudID == "C1")
    }

    @Test("决策按 UUID 去重；同一张的 seen 只保留最早一条")
    func decisionDedup() {
        let sameID = UUID()
        let earlySeen = decision(asset: "a", action: .seen, at: 1)
        let lateSeen = decision(asset: "a", action: .seen, at: 100)
        let otherSeen = decision(asset: "a", action: .seen, at: 50)
        let local = CloudProgressPayload(decisions: [earlySeen, lateSeen])
        let remote = CloudProgressPayload(decisions: [otherSeen])
        let merged = CloudProgressMerger.merge(local: local, remote: remote)
        #expect(merged.decisions.count == 1)
        #expect(merged.decisions[0].id == earlySeen.id)

        let local2 = CloudProgressPayload(decisions: [decision(sameID, asset: "a", action: .keep, at: 1)])
        let remote2 = CloudProgressPayload(decisions: [decision(sameID, asset: "a", action: .release, at: 2)])
        let merged2 = CloudProgressMerger.merge(local: local2, remote: remote2)
        #expect(merged2.decisions.count == 1)
        #expect(merged2.decisions[0].actionRaw == "keep")
    }

    @Test("同一秒的相同动作只保留一条，不同秒各保留")
    func decisionSemanticDedup() {
        let a = decision(asset: "a", action: .keep, at: 10)
        let b = decision(asset: "a", action: .keep, at: 10.4)
        let c = decision(asset: "a", action: .keep, at: 11)
        let merged = CloudProgressMerger.merge(
            local: CloudProgressPayload(decisions: [a, c]),
            remote: CloudProgressPayload(decisions: [b])
        )
        #expect(merged.decisions.count == 2)
        #expect(merged.decisions.count == 2)
        #expect(merged.decisions[1].date == c.date)
        #expect(merged.decisions[0].date == a.date || merged.decisions[0].date == b.date)
    }

    @Test("相册名脱敏，只保留 album 前缀")
    func scopeSanitized() {
        let d = decision(asset: "a", action: .keep, scope: "album:我家的猫", at: 1)
        let merged = CloudProgressMerger.merge(local: CloudProgressPayload(decisions: [d]), remote: CloudProgressPayload())
        #expect(merged.decisions[0].scopeKey == "album")
        #expect(CloudProgressMerger.sanitizeScopeKey("album:秘密") == "album")
        #expect(CloudProgressMerger.sanitizeScopeKey("photos") == "photos")
        #expect(CloudProgressMerger.sanitizeScopeKey("month:2026-3") == "month:2026-3")
    }

    @Test("断点取更新的；清空时间不早于断点时间则丢弃断点")
    func sessionMerge() {
        func session(at offset: TimeInterval, group: [SyncedAssetRef] = []) -> SyncedSession {
            SyncedSession(scopeKey: "photos", group: group, cursor: 1, pending: [], groupSize: 15, updatedAt: t0.addingTimeInterval(offset))
        }
        let local = CloudProgressPayload(session: session(at: 10))
        let remote = CloudProgressPayload(session: session(at: 20))
        #expect(CloudProgressMerger.merge(local: local, remote: remote).session?.updatedAt == t0.addingTimeInterval(20))

        let cleared = CloudProgressPayload(session: session(at: 10), sessionClearedAt: t0.addingTimeInterval(10))
        #expect(CloudProgressMerger.merge(local: cleared, remote: CloudProgressPayload()).session == nil)

        let olderClear = CloudProgressPayload(session: session(at: 20), sessionClearedAt: t0.addingTimeInterval(5))
        #expect(CloudProgressMerger.merge(local: olderClear, remote: CloudProgressPayload()).session != nil)
    }

    @Test("断点里的照片补全 cloudID，相册范围脱敏")
    func sessionEnriched() {
        let local = CloudProgressPayload(
            keptStates: [kept("a", cloud: "CA", kept: true, at: 1)],
            session: SyncedSession(
                scopeKey: "album:家",
                group: [SyncedAssetRef(localID: "a", cloudID: nil), SyncedAssetRef(localID: "b", cloudID: nil)],
                cursor: 0, pending: [SyncedAssetRef(localID: "a", cloudID: nil)],
                groupSize: 15, updatedAt: t0
            )
        )
        let merged = CloudProgressMerger.merge(local: local, remote: CloudProgressPayload())
        #expect(merged.session?.scopeKey == "album")
        #expect(merged.session?.group[0].cloudID == "CA")
        #expect(merged.session?.group[1].cloudID == nil)
        #expect(merged.session?.pending[0].cloudID == "CA")
    }

    @Test("偏好取更新时间较新的")
    func preferencesMerge() {
        let local = CloudProgressPayload(preferences: SyncedPreferences(groupSize: 10, cooldownMonths: 3, updatedAt: t0))
        let remote = CloudProgressPayload(preferences: SyncedPreferences(groupSize: 25, cooldownMonths: 36, updatedAt: t0.addingTimeInterval(5)))
        let merged = CloudProgressMerger.merge(local: local, remote: remote)
        #expect(merged.preferences?.groupSize == 25)
        #expect(merged.preferences?.cooldownMonths == 36)
    }

    @Test("contentEquals 忽略顶层时间，normalize 补齐规范字段")
    func contentEqualsAndNormalize() {
        let a = CloudProgressPayload(updatedAt: t0, keptStates: [kept("a", kept: true, at: 1)])
        var b = a
        b.updatedAt = t0.addingTimeInterval(999)
        #expect(a.contentEquals(b))
        b.keptStates = []
        #expect(!a.contentEquals(b))

        let normalized = CloudProgressMerger.normalize(CloudProgressPayload(
            keptStates: [kept("a", kept: true, at: 1), kept("a", kept: false, at: 2)]
        ))
        #expect(normalized.keptStates.count == 1)
        #expect(normalized.keptStates[0].isKept == false)
    }

    @Test("canonicalKey 优先用 iCloud 标识")
    func canonicalKey() {
        #expect(SyncedAssetRef(localID: "L", cloudID: "C").canonicalKey == "c:C")
        #expect(SyncedAssetRef(localID: "L", cloudID: nil).canonicalKey == "l:L")
        #expect(SyncedAssetRef(localID: "L", cloudID: "").canonicalKey == "l:L")
    }
}

@Suite("iCloud 进度编解码")
struct CloudProgressCodecTests {
    @Test("完整载荷编解码往返一致")
    func roundTrip() throws {
        let asset = SyncedAssetRef(localID: "ABC/L0/001", cloudID: "cloud-1")
        let payload = CloudProgressPayload(
            updatedAt: Date(timeIntervalSince1970: 1_700_000_123),
            keptStates: [
                SyncedKeptState(localID: "ABC/L0/001", cloudID: "cloud-1", isKept: true, updatedAt: Date(timeIntervalSince1970: 1_700_000_001)),
                SyncedKeptState(localID: "DEF/L0/001", cloudID: nil, isKept: false, updatedAt: Date(timeIntervalSince1970: 1_700_000_002))
            ],
            decisions: [
                SyncedDecision(
                    id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
                    localID: "ABC/L0/001", cloudID: "cloud-1",
                    actionRaw: "keep", sourceRaw: "review", scopeKey: "album:家庭",
                    date: Date(timeIntervalSince1970: 1_700_000_003), assetDate: Date(timeIntervalSince1970: 1_600_000_000)
                )
            ],
            session: SyncedSession(
                scopeKey: "photos",
                group: [asset, SyncedAssetRef(localID: "GHI/L0/001", cloudID: nil)],
                cursor: 1,
                pending: [asset],
                groupSize: 15,
                updatedAt: Date(timeIntervalSince1970: 1_700_000_004)
            ),
            sessionClearedAt: Date(timeIntervalSince1970: 1_700_000_005),
            preferences: SyncedPreferences(groupSize: 20, cooldownMonths: 6, updatedAt: Date(timeIntervalSince1970: 1_700_000_006))
        )
        let data = try CloudProgressCodec.encode(payload)
        #expect(data.prefix(4) == Data([0x50, 0x53, 0x5A, 0x02]))
        let decoded = try CloudProgressCodec.decode(data)
        #expect(decoded.contentEquals(payload))
        #expect(decoded.schemaVersion == payload.schemaVersion)
        #expect(decoded.session?.group == payload.session?.group)
        #expect(decoded.decisions[0].assetDate == payload.decisions[0].assetDate)
    }

    @Test("空载荷也能往返")
    func emptyRoundTrip() throws {
        let payload = CloudProgressPayload(updatedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let decoded = try CloudProgressCodec.decode(CloudProgressCodec.encode(payload))
        #expect(decoded.isEmpty)
        #expect(decoded.updatedAt == payload.updatedAt)
    }

    @Test("兼容旧版未压缩 JSON")
    func legacyPlainJSON() throws {
        let payload = CloudProgressPayload(
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            keptStates: [SyncedKeptState(localID: "L", cloudID: nil, isKept: true, updatedAt: Date(timeIntervalSince1970: 1_700_000_000))]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoded = try CloudProgressCodec.decode(encoder.encode(payload))
        #expect(decoded.contentEquals(payload))
    }

    @Test("兼容旧版 LZFSE 压缩 JSON")
    func legacyLZFSE() throws {
        let payload = CloudProgressPayload(
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            decisions: [SyncedDecision(
                id: UUID(), localID: "L", cloudID: nil, actionRaw: "seen",
                sourceRaw: "review", scopeKey: "photos",
                date: Date(timeIntervalSince1970: 1_700_000_000), assetDate: nil
            )]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let raw = try encoder.encode(payload)
        let compressed = try (raw as NSData).compressed(using: .lzfse) as Data
        let decoded = try CloudProgressCodec.decode(compressed)
        #expect(decoded.contentEquals(payload))
    }

    @Test("损坏数据抛出错误而不是崩溃")
    func corruptedDataThrows() {
        #expect(throws: (any Error).self) {
            try CloudProgressCodec.decode(Data([0x50, 0x53, 0x5A, 0x02, 0xFF, 0x00, 0x12]))
        }
        #expect(throws: (any Error).self) {
            try CloudProgressCodec.decode(Data("not json".utf8))
        }
    }
}

@Suite("本机同步元数据")
struct LocalSyncStateTests {
    @Test("保留会清掉取消保留墓碑和未匹配远端项")
    func recordKeptClearsTombstone() {
        var state = LocalSyncState()
        state.recordUnkept(localID: "L", cloudID: "C", at: t0)
        #expect(state.unkeptTombstones.count == 1)
        state.recordKept(localID: "L", cloudID: "C")
        #expect(state.unkeptTombstones.isEmpty)
        #expect(state.knownCloudIDs["L"] == "C")
    }

    @Test("取消保留写墓碑，并复用已知 cloudID")
    func recordUnkeptUsesKnownCloudID() {
        var state = LocalSyncState()
        state.mergeKnownCloudIDs(["L": "C"])
        state.recordUnkept(localID: "L", cloudID: nil, at: t0)
        #expect(state.unkeptTombstones.count == 1)
        #expect(state.unkeptTombstones[0].cloudID == "C")
        #expect(state.unkeptTombstones[0].isKept == false)
        state.recordUnkept(localID: "L", cloudID: nil, at: t0.addingTimeInterval(1))
        #expect(state.unkeptTombstones.count == 1)
    }

    @Test("mergeKnownCloudIDs 给已有墓碑补 cloudID")
    func mergeFillsTombstones() {
        var state = LocalSyncState()
        state.recordUnkept(localID: "L", cloudID: nil, at: t0)
        #expect(state.unkeptTombstones[0].cloudID == nil)
        state.mergeKnownCloudIDs(["L": "C", "": "X", "M": ""])
        #expect(state.unkeptTombstones[0].cloudID == "C")
        #expect(state.knownCloudIDs["L"] == "C")
        #expect(state.knownCloudIDs[""] == nil)
        #expect(state.knownCloudIDs["M"] == nil)
    }

    @Test("本机状态可落盘再读回")
    func storeRoundTrip() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("photosort-syncstate-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LocalSyncStateStore(fileURL: url)
        var state = LocalSyncState()
        state.recordUnkept(localID: "L", cloudID: "C", at: t0)
        state.sessionClearedAt = t0
        state.preferencesUpdatedAt = t0
        state.lastSyncedAt = t0
        store.save(state)
        store.flush()
        let loaded = store.load()
        #expect(loaded == state)
    }

    @Test("文件不存在或损坏时返回空状态")
    func storeCorruptionFallback() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("photosort-syncstate-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LocalSyncStateStore(fileURL: url)
        #expect(store.load() == LocalSyncState())
        try Data("broken".utf8).write(to: url)
        #expect(store.load() == LocalSyncState())
    }
}
