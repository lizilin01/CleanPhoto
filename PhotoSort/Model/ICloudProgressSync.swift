//
//  ICloudProgressSync.swift
//  整理照片
//
//  把整理进度（已保留、决策日志、断点、偏好）压缩后同步到用户自己的 iCloud 私有空间
//  （iCloud Key-Value Storage + CloudKit 私有数据库双通道自动兜底）。
//  照片本身永不上传；跨设备通过 PHCloudIdentifier 关联同一张照片。
//

import CloudKit
import Foundation
import os

nonisolated enum ICloudSyncStatus: Equatable, Sendable {
    case disabled
    case idle
    case syncing
    case synced(Date)
    case unavailable(String)
    case failed(String)

    var isSyncing: Bool {
        if case .syncing = self { return true }
        return false
    }
}

nonisolated struct SyncedAssetRef: Codable, Equatable, Hashable, Sendable {
    var localID: String
    var cloudID: String?

    var canonicalKey: String {
        if let cloudID, !cloudID.isEmpty {
            return "c:\(cloudID)"
        }
        return "l:\(localID)"
    }
}

nonisolated struct SyncedKeptState: Codable, Equatable, Sendable {
    var localID: String
    var cloudID: String?
    var isKept: Bool
    var updatedAt: Date

    var canonicalKey: String {
        if let cloudID, !cloudID.isEmpty {
            return "c:\(cloudID)"
        }
        return "l:\(localID)"
    }
}

nonisolated struct SyncedDecision: Codable, Equatable, Sendable {
    var id: UUID
    var localID: String
    var cloudID: String?
    var actionRaw: String
    var sourceRaw: String
    var scopeKey: String
    var date: Date
    var assetDate: Date?

    var canonicalKey: String {
        if let cloudID, !cloudID.isEmpty {
            return "c:\(cloudID)"
        }
        return "l:\(localID)"
    }
}

nonisolated struct SyncedSession: Codable, Equatable, Sendable {
    var scopeKey: String
    var group: [SyncedAssetRef]
    var cursor: Int
    var pending: [SyncedAssetRef]
    var groupSize: Int
    var updatedAt: Date
}

nonisolated struct SyncedPreferences: Codable, Equatable, Sendable {
    var groupSize: Int
    var cooldownMonths: Int
    var updatedAt: Date
}

nonisolated struct CloudProgressPayload: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var updatedAt: Date
    var keptStates: [SyncedKeptState]
    var decisions: [SyncedDecision]
    var session: SyncedSession?
    var sessionClearedAt: Date?
    var preferences: SyncedPreferences?

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        updatedAt: Date = .now,
        keptStates: [SyncedKeptState] = [],
        decisions: [SyncedDecision] = [],
        session: SyncedSession? = nil,
        sessionClearedAt: Date? = nil,
        preferences: SyncedPreferences? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.keptStates = keptStates
        self.decisions = decisions
        self.session = session
        self.sessionClearedAt = sessionClearedAt
        self.preferences = preferences
    }

    var isEmpty: Bool {
        keptStates.isEmpty
            && decisions.isEmpty
            && session == nil
            && sessionClearedAt == nil
            && preferences == nil
    }

    /// 忽略顶层 updatedAt，比较两份快照的语义内容是否一致，避免无变化时重复上传。
    func contentEquals(_ other: CloudProgressPayload) -> Bool {
        keptStates == other.keptStates
            && decisions == other.decisions
            && session == other.session
            && sessionClearedAt == other.sessionClearedAt
            && preferences == other.preferences
    }
}

// MARK: - 确定性合并引擎

nonisolated enum CloudProgressMerger {
    /// 把本机和远端进度做无冲突合并：
    /// - 已保留状态按资产最新时间戳 LWW（带取消保留墓碑，不会复活已取消项）
    /// - 决策日志按事件并集去重，同一张照片只保留最早一条「看过」
    /// - 断点会话与清空时间戳按时间先后取最新
    /// - 偏好设置按更新时间取最新
    static func merge(
        local: CloudProgressPayload,
        remote: CloudProgressPayload,
        now: Date = .now
    ) -> CloudProgressPayload {
        let localToCloud = buildLocalToCloudMap(local: local, remote: remote)

        let mergedKept = mergeKeptStates(
            local.keptStates,
            remote.keptStates,
            localToCloud: localToCloud
        )
        let mergedDecisions = mergeDecisions(
            local.decisions,
            remote.decisions,
            localToCloud: localToCloud
        )

        let mergedClearedAt = maxDate(local.sessionClearedAt, remote.sessionClearedAt)
        let candidateSession = pickNewerSession(local.session, remote.session)
        let mergedSession: SyncedSession?
        if let candidateSession {
            if let mergedClearedAt, mergedClearedAt >= candidateSession.updatedAt {
                mergedSession = nil
            } else {
                mergedSession = enrichSession(candidateSession, localToCloud: localToCloud)
            }
        } else {
            mergedSession = nil
        }

        let mergedPreferences = pickNewerPreferences(local.preferences, remote.preferences)

        return CloudProgressPayload(
            schemaVersion: CloudProgressPayload.currentSchemaVersion,
            updatedAt: now,
            keptStates: mergedKept,
            decisions: mergedDecisions,
            session: mergedSession,
            sessionClearedAt: mergedClearedAt,
            preferences: mergedPreferences
        )
    }

    static func normalize(_ payload: CloudProgressPayload) -> CloudProgressPayload {
        merge(local: payload, remote: CloudProgressPayload(), now: payload.updatedAt)
    }

    /// 隐私脱敏：不把用户的自定义相册明文标题上传到云端。
    static func sanitizeScopeKey(_ key: String) -> String {
        key.hasPrefix("album:") ? "album" : key
    }

    private static func buildLocalToCloudMap(
        local: CloudProgressPayload,
        remote: CloudProgressPayload
    ) -> [String: String] {
        var map: [String: String] = [:]
        func record(_ localID: String, _ cloudID: String?) {
            guard !localID.isEmpty, let cloudID, !cloudID.isEmpty else { return }
            if map[localID] == nil { map[localID] = cloudID }
        }
        for state in local.keptStates + remote.keptStates {
            record(state.localID, state.cloudID)
        }
        for decision in local.decisions + remote.decisions {
            record(decision.localID, decision.cloudID)
        }
        for session in [local.session, remote.session].compactMap({ $0 }) {
            for ref in session.group + session.pending {
                record(ref.localID, ref.cloudID)
            }
        }
        return map
    }

    private static func mergeKeptStates(
        _ first: [SyncedKeptState],
        _ second: [SyncedKeptState],
        localToCloud: [String: String]
    ) -> [SyncedKeptState] {
        var byKey: [String: SyncedKeptState] = [:]
        byKey.reserveCapacity(first.count + second.count)

        for raw in first + second {
            var item = raw
            if item.cloudID == nil, let mapped = localToCloud[item.localID] {
                item.cloudID = mapped
            }
            let key = item.canonicalKey
            guard let existing = byKey[key] else {
                byKey[key] = item
                continue
            }

            let resolvedCloudID = item.cloudID ?? existing.cloudID
            let resolvedLocalID = item.localID.isEmpty ? existing.localID : item.localID

            if item.updatedAt > existing.updatedAt {
                byKey[key] = SyncedKeptState(
                    localID: resolvedLocalID,
                    cloudID: resolvedCloudID,
                    isKept: item.isKept,
                    updatedAt: item.updatedAt
                )
            } else if item.updatedAt < existing.updatedAt {
                byKey[key] = SyncedKeptState(
                    localID: existing.localID.isEmpty ? resolvedLocalID : existing.localID,
                    cloudID: resolvedCloudID,
                    isKept: existing.isKept,
                    updatedAt: existing.updatedAt
                )
            } else {
                byKey[key] = SyncedKeptState(
                    localID: existing.localID.isEmpty ? resolvedLocalID : existing.localID,
                    cloudID: resolvedCloudID,
                    isKept: existing.isKept || item.isKept,
                    updatedAt: existing.updatedAt
                )
            }
        }

        return byKey.values.sorted { lhs, rhs in
            if lhs.canonicalKey != rhs.canonicalKey {
                return lhs.canonicalKey < rhs.canonicalKey
            }
            return lhs.updatedAt < rhs.updatedAt
        }
    }

    private struct DecisionSemanticKey: Hashable {
        let canonicalKey: String
        let actionRaw: String
        let sourceRaw: String
        let secondBucket: Int64
    }

    private static func mergeDecisions(
        _ first: [SyncedDecision],
        _ second: [SyncedDecision],
        localToCloud: [String: String]
    ) -> [SyncedDecision] {
        var byID: [UUID: SyncedDecision] = [:]
        byID.reserveCapacity(first.count + second.count)

        for raw in first + second {
            var item = raw
            item.scopeKey = sanitizeScopeKey(item.scopeKey)
            if item.cloudID == nil, let mapped = localToCloud[item.localID] {
                item.cloudID = mapped
            }
            if let existing = byID[item.id] {
                if existing.cloudID == nil, item.cloudID != nil {
                    byID[item.id] = item
                }
            } else {
                byID[item.id] = item
            }
        }

        var earliestSeen: [String: SyncedDecision] = [:]
        var nonSeenBySemantic: [DecisionSemanticKey: SyncedDecision] = [:]

        for item in byID.values {
            if item.actionRaw == "seen" {
                let key = item.canonicalKey
                if let existing = earliestSeen[key] {
                    if item.date < existing.date || (item.date == existing.date && item.id.uuidString < existing.id.uuidString) {
                        earliestSeen[key] = item
                    }
                } else {
                    earliestSeen[key] = item
                }
            } else {
                let semantic = DecisionSemanticKey(
                    canonicalKey: item.canonicalKey,
                    actionRaw: item.actionRaw,
                    sourceRaw: item.sourceRaw,
                    secondBucket: Int64(item.date.timeIntervalSince1970.rounded())
                )
                if let existing = nonSeenBySemantic[semantic] {
                    if (existing.cloudID == nil && item.cloudID != nil)
                        || (existing.cloudID == item.cloudID && item.id.uuidString < existing.id.uuidString) {
                        nonSeenBySemantic[semantic] = item
                    }
                } else {
                    nonSeenBySemantic[semantic] = item
                }
            }
        }

        var result = Array(earliestSeen.values)
        result.append(contentsOf: nonSeenBySemantic.values)
        result.sort { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return result
    }

    private static func pickNewerSession(_ first: SyncedSession?, _ second: SyncedSession?) -> SyncedSession? {
        switch (first, second) {
        case (nil, nil): return nil
        case (let a?, nil): return a
        case (nil, let b?): return b
        case (let a?, let b?):
            return a.updatedAt >= b.updatedAt ? a : b
        }
    }

    private static func enrichSession(_ session: SyncedSession, localToCloud: [String: String]) -> SyncedSession {
        var copy = session
        copy.scopeKey = sanitizeScopeKey(copy.scopeKey)
        copy.group = session.group.map { ref in
            SyncedAssetRef(localID: ref.localID, cloudID: ref.cloudID ?? localToCloud[ref.localID])
        }
        copy.pending = session.pending.map { ref in
            SyncedAssetRef(localID: ref.localID, cloudID: ref.cloudID ?? localToCloud[ref.localID])
        }
        return copy
    }

    private static func pickNewerPreferences(
        _ first: SyncedPreferences?,
        _ second: SyncedPreferences?
    ) -> SyncedPreferences? {
        switch (first, second) {
        case (nil, nil): return nil
        case (let a?, nil): return a
        case (nil, let b?): return b
        case (let a?, let b?):
            return a.updatedAt >= b.updatedAt ? a : b
        }
    }

    private static func maxDate(_ a: Date?, _ b: Date?) -> Date? {
        switch (a, b) {
        case (nil, nil): return nil
        case (let x?, nil): return x
        case (nil, let y?): return y
        case (let x?, let y?): return max(x, y)
        }
    }
}

// MARK: - 压缩编解码（紧凑去重表 + LZMA，向下兼容旧版 LZFSE）

nonisolated enum CloudProgressCodec {
    private static let v2Header: [UInt8] = [0x50, 0x53, 0x5A, 0x02] // "PSZ\x02"

    private struct CompactKept: Codable {
        var a: Int
        var k: Int
        var t: Double
    }

    private struct CompactDecision: Codable {
        var id: UUID
        var a: Int
        var ac: Int
        var sr: Int
        var sc: Int
        var t: Double
        var at: Double?
    }

    private struct CompactSession: Codable {
        var sc: Int
        var g: [Int]
        var c: Int
        var p: [Int]
        var gs: Int
        var t: Double
    }

    private struct CompactEnvelopeV2: Codable {
        var sv: Int
        var u: Double
        var al: [String]
        var ac: [String]
        var acts: [String]
        var srcs: [String]
        var scps: [String]
        var k: [CompactKept]
        var d: [CompactDecision]
        var s: CompactSession?
        var scAt: Double?
        var pr: SyncedPreferences?
    }

    static func encode(_ payload: CloudProgressPayload) throws -> Data {
        var assetIndexByRef: [SyncedAssetRef: Int] = [:]
        var assetLocals: [String] = []
        var assetClouds: [String] = []

        func internAsset(localID: String, cloudID: String?) -> Int {
            let normalizedCloud = (cloudID?.isEmpty == false) ? cloudID : nil
            let ref = SyncedAssetRef(localID: localID, cloudID: normalizedCloud)
            if let idx = assetIndexByRef[ref] { return idx }
            let idx = assetLocals.count
            assetLocals.append(localID)
            assetClouds.append(normalizedCloud ?? "")
            assetIndexByRef[ref] = idx
            return idx
        }

        var actionMap: [String: Int] = [:]
        var actions: [String] = []
        func internAction(_ value: String) -> Int {
            if let idx = actionMap[value] { return idx }
            let idx = actions.count
            actions.append(value)
            actionMap[value] = idx
            return idx
        }

        var sourceMap: [String: Int] = [:]
        var sources: [String] = []
        func internSource(_ value: String) -> Int {
            if let idx = sourceMap[value] { return idx }
            let idx = sources.count
            sources.append(value)
            sourceMap[value] = idx
            return idx
        }

        var scopeMap: [String: Int] = [:]
        var scopes: [String] = []
        func internScope(_ value: String) -> Int {
            if let idx = scopeMap[value] { return idx }
            let idx = scopes.count
            scopes.append(value)
            scopeMap[value] = idx
            return idx
        }

        let compactKept: [CompactKept] = payload.keptStates.map { item in
            CompactKept(
                a: internAsset(localID: item.localID, cloudID: item.cloudID),
                k: item.isKept ? 1 : 0,
                t: item.updatedAt.timeIntervalSince1970
            )
        }

        let compactDecisions: [CompactDecision] = payload.decisions.map { item in
            CompactDecision(
                id: item.id,
                a: internAsset(localID: item.localID, cloudID: item.cloudID),
                ac: internAction(item.actionRaw),
                sr: internSource(item.sourceRaw),
                sc: internScope(item.scopeKey),
                t: item.date.timeIntervalSince1970,
                at: item.assetDate?.timeIntervalSince1970
            )
        }

        let compactSession: CompactSession? = payload.session.map { session in
            CompactSession(
                sc: internScope(session.scopeKey),
                g: session.group.map { internAsset(localID: $0.localID, cloudID: $0.cloudID) },
                c: session.cursor,
                p: session.pending.map { internAsset(localID: $0.localID, cloudID: $0.cloudID) },
                gs: session.groupSize,
                t: session.updatedAt.timeIntervalSince1970
            )
        }

        let envelope = CompactEnvelopeV2(
            sv: payload.schemaVersion,
            u: payload.updatedAt.timeIntervalSince1970,
            al: assetLocals,
            ac: assetClouds,
            acts: actions,
            srcs: sources,
            scps: scopes,
            k: compactKept,
            d: compactDecisions,
            s: compactSession,
            scAt: payload.sessionClearedAt?.timeIntervalSince1970,
            pr: payload.preferences
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let raw = try encoder.encode(envelope)
        let compressed = try (raw as NSData).compressed(using: .lzma) as Data
        var output = Data(Self.v2Header)
        output.append(compressed)
        return output
    }

    static func decode(_ data: Data) throws -> CloudProgressPayload {
        if data.count > Self.v2Header.count,
           Array(data.prefix(Self.v2Header.count)) == Self.v2Header {
            let body = data.dropFirst(Self.v2Header.count)
            let decompressed = try (Data(body) as NSData).decompressed(using: .lzma) as Data
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            let env = try decoder.decode(CompactEnvelopeV2.self, from: decompressed)
            return try restoreFromV2(env)
        }

        let raw: Data
        if let decompressed = try? (data as NSData).decompressed(using: .lzfse) as Data {
            raw = decompressed
        } else {
            raw = data
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(CloudProgressPayload.self, from: raw)
    }

    private static func restoreFromV2(_ env: CompactEnvelopeV2) throws -> CloudProgressPayload {
        func assetRef(at idx: Int) -> SyncedAssetRef? {
            guard env.al.indices.contains(idx), env.ac.indices.contains(idx) else { return nil }
            let cloud = env.ac[idx]
            return SyncedAssetRef(localID: env.al[idx], cloudID: cloud.isEmpty ? nil : cloud)
        }

        let keptStates: [SyncedKeptState] = env.k.compactMap { item in
            guard let ref = assetRef(at: item.a) else { return nil }
            return SyncedKeptState(
                localID: ref.localID,
                cloudID: ref.cloudID,
                isKept: item.k != 0,
                updatedAt: Date(timeIntervalSince1970: item.t)
            )
        }

        let decisions: [SyncedDecision] = env.d.compactMap { item in
            guard let ref = assetRef(at: item.a),
                  env.acts.indices.contains(item.ac),
                  env.srcs.indices.contains(item.sr),
                  env.scps.indices.contains(item.sc)
            else { return nil }
            return SyncedDecision(
                id: item.id,
                localID: ref.localID,
                cloudID: ref.cloudID,
                actionRaw: env.acts[item.ac],
                sourceRaw: env.srcs[item.sr],
                scopeKey: env.scps[item.sc],
                date: Date(timeIntervalSince1970: item.t),
                assetDate: item.at.map { Date(timeIntervalSince1970: $0) }
            )
        }

        let session: SyncedSession?
        if let rawSession = env.s, env.scps.indices.contains(rawSession.sc) {
            session = SyncedSession(
                scopeKey: env.scps[rawSession.sc],
                group: rawSession.g.compactMap(assetRef),
                cursor: rawSession.c,
                pending: rawSession.p.compactMap(assetRef),
                groupSize: rawSession.gs,
                updatedAt: Date(timeIntervalSince1970: rawSession.t)
            )
        } else {
            session = nil
        }

        return CloudProgressPayload(
            schemaVersion: env.sv,
            updatedAt: Date(timeIntervalSince1970: env.u),
            keptStates: keptStates,
            decisions: decisions,
            session: session,
            sessionClearedAt: env.scAt.map { Date(timeIntervalSince1970: $0) },
            preferences: env.pr
        )
    }
}

// MARK: - 本机同步元数据（墓碑、未匹配远端条目、cloudID 缓存）

nonisolated struct LocalSyncState: Codable, Equatable, Sendable {
    var unkeptTombstones: [SyncedKeptState] = []
    var remoteUnmatchedKept: [SyncedKeptState] = []
    var knownCloudIDs: [String: String] = [:]
    var sessionClearedAt: Date?
    var preferencesUpdatedAt: Date?
    var lastSyncedAt: Date?

    mutating func recordKept(localID: String, cloudID: String?) {
        let key = SyncedAssetRef(localID: localID, cloudID: cloudID).canonicalKey
        unkeptTombstones.removeAll { $0.canonicalKey == key || $0.localID == localID }
        remoteUnmatchedKept.removeAll { $0.canonicalKey == key || $0.localID == localID }
        if let cloudID, !cloudID.isEmpty {
            knownCloudIDs[localID] = cloudID
        }
    }

    mutating func recordUnkept(localID: String, cloudID: String?, at date: Date = .now) {
        let resolvedCloud = cloudID ?? knownCloudIDs[localID]
        let state = SyncedKeptState(
            localID: localID,
            cloudID: resolvedCloud,
            isKept: false,
            updatedAt: date
        )
        let key = state.canonicalKey
        unkeptTombstones.removeAll { $0.canonicalKey == key || $0.localID == localID }
        unkeptTombstones.append(state)
        remoteUnmatchedKept.removeAll { $0.canonicalKey == key || $0.localID == localID }
        if let resolvedCloud, !resolvedCloud.isEmpty {
            knownCloudIDs[localID] = resolvedCloud
        }
    }

    mutating func mergeKnownCloudIDs(_ mappings: [String: String]) {
        for (localID, cloudID) in mappings where !localID.isEmpty && !cloudID.isEmpty {
            knownCloudIDs[localID] = cloudID
        }
        for idx in unkeptTombstones.indices where unkeptTombstones[idx].cloudID == nil {
            if let mapped = knownCloudIDs[unkeptTombstones[idx].localID] {
                unkeptTombstones[idx].cloudID = mapped
            }
        }
    }
}

nonisolated final class LocalSyncStateStore: @unchecked Sendable {
    private let fileURL: URL
    private let writeQueue = DispatchQueue(label: "com.photosort.syncstate.write", qos: .utility)

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base
                .appendingPathComponent("PhotoSort", isDirectory: true)
                .appendingPathComponent("icloud-sync-state.json")
        }
    }

    func load() -> LocalSyncState {
        writeQueue.sync {
            guard let data = try? Data(contentsOf: fileURL) else { return LocalSyncState() }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            return (try? decoder.decode(LocalSyncState.self, from: data)) ?? LocalSyncState()
        }
    }

    /// 异步串行落盘，不阻塞主线程手势与翻页。
    func save(_ state: LocalSyncState) {
        let url = fileURL
        writeQueue.async {
            let folder = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            guard let data = try? encoder.encode(state) else { return }
            try? data.write(to: url, options: [.atomic])
        }
    }

    func flush() {
        writeQueue.sync {}
    }
}

// MARK: - iCloud 私有同步客户端（Key-Value Storage + CloudKit 双通道）

nonisolated enum ICloudSyncOutcome: Sendable {
    case synced(merged: CloudProgressPayload, uploaded: Bool, syncedAt: Date)
    case unavailable(String)
    case failed(String)
}

nonisolated enum ICloudDeleteOutcome: Sendable {
    case deleted
    case unavailable(String)
    case failed(String)
}

nonisolated final class ICloudProgressClient: Sendable {
    static let kvsPayloadKey = "photosort.progress.v1"

    private static let containerIdentifier = "iCloud.com.zc.photosort"
    private static let recordType = "ProgressSnapshot"
    private static let recordName = "photosort-progress-v1"
    private static let payloadAssetField = "payload"
    private static let payloadDataField = "payloadData"
    private static let schemaVersionField = "schemaVersion"
    private static let updatedAtField = "updatedAt"
    private static let maxConflictRetries = 3
    /// NSUbiquitousKeyValueStore 总配额为 1 MB，预留充足余量。
    private static let maxKVSPayloadBytes = 960 * 1024
    /// CloudKit 单条记录内联二进制保持在 900 KB 以内，避免小快照走 CKAsset 服务触发额外异常；超限自动切 CKAsset。
    private static let maxInlineRecordBytes = 900 * 1024
    /// CloudKit 容器未初始化或 500 时的自动同步冷却窗口（手动点同步不受影响），避免每次翻片都白等一次失败请求。
    private let cloudKitBackoffUntil = OSAllocatedUnfairLock<Date?>(initialState: nil)

    init() {}

    func sync(localPayload: CloudProgressPayload, manual: Bool = false) async -> ICloudSyncOutcome {
        let hasUbiquityAccount = FileManager.default.ubiquityIdentityToken != nil
        let container = CKContainer(identifier: Self.containerIdentifier)

        if !hasUbiquityAccount {
            do {
                let accountStatus = try await container.accountStatus()
                switch accountStatus {
                case .available:
                    break
                case .noAccount:
                    return .unavailable("未登录 iCloud，进度仍保存在本机")
                case .restricted:
                    return .unavailable("此设备已限制使用 iCloud")
                case .temporarilyUnavailable:
                    return .unavailable("iCloud 暂时不可用，稍后会自动重试")
                case .couldNotDetermine:
                    return .unavailable("暂时无法确认 iCloud 状态")
                @unknown default:
                    return .unavailable("暂时无法使用 iCloud 同步")
                }
            } catch {
                return classifyError(error)
            }
        }

        let normalizedLocal = CloudProgressMerger.normalize(localPayload)

        // 1. 读取 iCloud Key-Value Storage 快照（零后台配置、跨重装与多设备自动同步）
        let kvsResult = loadKVSPayload()

        // 2. 尝试读取 CloudKit 私有库快照（若容器尚未在控制台初始化或临时 500，不阻塞 KVS 通道）
        let database = container.privateCloudDatabase
        let recordID = CKRecord.ID(recordName: Self.recordName)
        var ckServerRecord: CKRecord?
        var ckRemotePayload: CloudProgressPayload?
        var ckErrorEncountered: Error?
        let skipCloudKitForBackoff: Bool = {
            guard !manual, hasUbiquityAccount else { return false }
            guard let until = cloudKitBackoffUntil.withLock({ $0 }) else { return false }
            return Date.now < until
        }()

        if !skipCloudKitForBackoff {
            do {
                Self.debugLog("ck fetch start container=\(container.containerIdentifier ?? "nil")")
                let record = try await fetchRecordWithTransientRetry(from: database, recordID: recordID)
                ckServerRecord = record
                ckRemotePayload = try record.flatMap { try decodePayload(from: $0) }
                cloudKitBackoffUntil.withLock { $0 = nil }
                Self.debugLog("ck fetch ok exists=\(record != nil)")
            } catch {
                Self.debugLog("ck fetch FAILED", error: error)
                ckErrorEncountered = error
                if let ckError = error as? CKError, Self.isContainerOrServerSetupError(ckError) {
                    cloudKitBackoffUntil.withLock { $0 = Date.now.addingTimeInterval(300) }
                }
            }
        }

        // 3. 合并所有可用端的数据
        var merged = normalizedLocal
        if let kvsPayload = kvsResult.payload {
            merged = CloudProgressMerger.merge(
                local: merged,
                remote: CloudProgressMerger.normalize(kvsPayload)
            )
        }
        if let ckPayload = ckRemotePayload {
            merged = CloudProgressMerger.merge(
                local: merged,
                remote: CloudProgressMerger.normalize(ckPayload)
            )
        }

        let encodedData: Data
        do {
            encodedData = try CloudProgressCodec.encode(merged)
        } catch {
            return .failed("本地进度编码失败：\(error.localizedDescription)")
        }

        // 4. 写入 iCloud Key-Value Storage（在容量预算内始终保持最新镜像）
        var kvsAvailable = false
        var kvsUploaded = false
        if hasUbiquityAccount && encodedData.count <= Self.maxKVSPayloadBytes {
            if merged.isEmpty && kvsResult.payload == nil {
                kvsAvailable = kvsResult.syncOK
            } else if let existingKVS = kvsResult.payload,
                      merged.contentEquals(CloudProgressMerger.normalize(existingKVS)) {
                kvsAvailable = true
            } else if saveKVSPayload(encodedData) {
                kvsAvailable = true
                kvsUploaded = true
                Self.debugLog("kvs save ok bytes=\(encodedData.count)")
            }
        }

        // 5. 若 CloudKit 可连通，同步写入 CloudKit（支持超大容量快照与冲突重试）
        var ckSucceeded = false
        var ckUploaded = false
        if !skipCloudKitForBackoff && ckErrorEncountered == nil {
            do {
                let result = try await saveToCloudKitIfNeeded(
                    database: database,
                    recordID: recordID,
                    initialServerRecord: ckServerRecord,
                    initialRemotePayload: ckRemotePayload,
                    baseLocal: merged,
                    preEncodedMerged: encodedData
                )
                merged = result.finalMerged
                ckSucceeded = true
                ckUploaded = result.uploaded
                if result.didReMergeForConflict,
                   hasUbiquityAccount,
                   let reEncoded = try? CloudProgressCodec.encode(merged),
                   reEncoded.count <= Self.maxKVSPayloadBytes {
                    _ = saveKVSPayload(reEncoded)
                }
            } catch {
                Self.debugLog("ck save FAILED", error: error)
                ckErrorEncountered = error
                if let ckError = error as? CKError, Self.isContainerOrServerSetupError(ckError) {
                    cloudKitBackoffUntil.withLock { $0 = Date.now.addingTimeInterval(300) }
                }
            }
        }

        if ckSucceeded || kvsAvailable {
            return .synced(merged: merged, uploaded: ckUploaded || kvsUploaded, syncedAt: .now)
        }

        if encodedData.count > Self.maxKVSPayloadBytes, ckErrorEncountered != nil {
            return .failed("整理记录较大，请先在 Apple CloudKit 控制台初始化容器后再同步")
        }

        if let error = ckErrorEncountered {
            return classifyError(error)
        }

        return .unavailable("暂时无法连接 iCloud，稍后会自动重试")
    }

    func deleteRemoteProgress() async -> ICloudDeleteOutcome {
        let hasUbiquityAccount = FileManager.default.ubiquityIdentityToken != nil
        let container = CKContainer(identifier: Self.containerIdentifier)

        if !hasUbiquityAccount {
            do {
                let accountStatus = try await container.accountStatus()
                switch accountStatus {
                case .available:
                    break
                case .noAccount:
                    return .unavailable("未登录 iCloud，无法清除云端记录")
                case .restricted:
                    return .unavailable("此设备已限制使用 iCloud")
                case .temporarilyUnavailable:
                    return .unavailable("iCloud 暂时不可用，请稍后再试")
                case .couldNotDetermine:
                    return .unavailable("暂时无法确认 iCloud 状态")
                @unknown default:
                    return .unavailable("暂时无法连接 iCloud")
                }
            } catch {
                return classifyDeleteError(error)
            }
        }

        let kvsCleared = clearKVSPayload()

        let database = container.privateCloudDatabase
        let recordID = CKRecord.ID(recordName: Self.recordName)

        do {
            _ = try await database.deleteRecord(withID: recordID)
            return .deleted
        } catch let ckError as CKError where ckError.code == .unknownItem {
            return .deleted
        } catch let ckError as CKError where kvsCleared && Self.isContainerOrServerSetupError(ckError) {
            Self.debugLog("ck delete skipped due to uninitialized/500 container, kvs cleared", error: ckError)
            return .deleted
        } catch {
            if kvsCleared && hasUbiquityAccount {
                Self.debugLog("ck delete failed after kvs clear", error: error)
            }
            return classifyDeleteError(error)
        }
    }

    // MARK: - Key-Value Storage 读写

    private func loadKVSPayload() -> (payload: CloudProgressPayload?, syncOK: Bool) {
        let store = NSUbiquitousKeyValueStore.default
        let syncOK = store.synchronize()
        guard let data = store.data(forKey: Self.kvsPayloadKey), !data.isEmpty else {
            return (nil, syncOK)
        }
        let decoded = try? CloudProgressCodec.decode(data)
        return (decoded, syncOK)
    }

    private func saveKVSPayload(_ data: Data) -> Bool {
        let store = NSUbiquitousKeyValueStore.default
        store.set(data, forKey: Self.kvsPayloadKey)
        let syncOK = store.synchronize()
        return syncOK && store.data(forKey: Self.kvsPayloadKey) != nil
    }

    private func clearKVSPayload() -> Bool {
        let store = NSUbiquitousKeyValueStore.default
        store.removeObject(forKey: Self.kvsPayloadKey)
        return store.synchronize()
    }

    // MARK: - CloudKit 读写

    private struct CloudKitSaveResult {
        var finalMerged: CloudProgressPayload
        var uploaded: Bool
        var didReMergeForConflict: Bool
    }

    private func saveToCloudKitIfNeeded(
        database: CKDatabase,
        recordID: CKRecord.ID,
        initialServerRecord: CKRecord?,
        initialRemotePayload: CloudProgressPayload?,
        baseLocal: CloudProgressPayload,
        preEncodedMerged: Data
    ) async throws -> CloudKitSaveResult {
        var currentServerRecord = initialServerRecord
        var currentRemotePayload = initialRemotePayload

        for attempt in 0..<Self.maxConflictRetries {
            let candidate: CloudProgressPayload
            let encoded: Data

            if attempt == 0 {
                if let remote = currentRemotePayload {
                    let normalizedRemote = CloudProgressMerger.normalize(remote)
                    if baseLocal.contentEquals(normalizedRemote) {
                        return CloudKitSaveResult(finalMerged: baseLocal, uploaded: false, didReMergeForConflict: false)
                    }
                } else if baseLocal.isEmpty {
                    return CloudKitSaveResult(finalMerged: baseLocal, uploaded: false, didReMergeForConflict: false)
                }
                candidate = baseLocal
                encoded = preEncodedMerged
            } else {
                if let remote = currentRemotePayload {
                    let normalizedRemote = CloudProgressMerger.normalize(remote)
                    candidate = CloudProgressMerger.merge(local: baseLocal, remote: normalizedRemote)
                    if candidate.contentEquals(normalizedRemote) {
                        return CloudKitSaveResult(finalMerged: candidate, uploaded: false, didReMergeForConflict: true)
                    }
                } else {
                    candidate = baseLocal
                }
                encoded = try CloudProgressCodec.encode(candidate)
            }

            let targetRecord = currentServerRecord ?? CKRecord(recordType: Self.recordType, recordID: recordID)
            var tempURL: URL?
            defer {
                if let tempURL {
                    try? FileManager.default.removeItem(at: tempURL)
                }
            }

            if encoded.count <= Self.maxInlineRecordBytes {
                targetRecord[Self.payloadDataField] = encoded as CKRecordValue
                targetRecord[Self.payloadAssetField] = nil
            } else {
                let url = try writeTempDataFile(encoded)
                tempURL = url
                targetRecord[Self.payloadAssetField] = CKAsset(fileURL: url)
                targetRecord[Self.payloadDataField] = nil
            }
            targetRecord[Self.schemaVersionField] = Int64(candidate.schemaVersion)
            targetRecord[Self.updatedAtField] = candidate.updatedAt

            do {
                Self.debugLog("ck save start attempt=\(attempt) isNew=\(currentServerRecord == nil) bytes=\(encoded.count)")
                _ = try await database.save(targetRecord)
                Self.debugLog("ck save ok")
                return CloudKitSaveResult(
                    finalMerged: candidate,
                    uploaded: true,
                    didReMergeForConflict: attempt > 0
                )
            } catch let ckError as CKError where ckError.code == .serverRecordChanged && attempt + 1 < Self.maxConflictRetries {
                if let serverRecord = ckError.serverRecord {
                    currentServerRecord = serverRecord
                    currentRemotePayload = try decodePayload(from: serverRecord)
                    continue
                }
                let refetched = try await fetchRecordIfExists(from: database, recordID: recordID)
                currentServerRecord = refetched
                currentRemotePayload = try refetched.flatMap { try decodePayload(from: $0) }
            }
        }

        throw CKError(.serverRecordChanged)
    }

    private func fetchRecordWithTransientRetry(from database: CKDatabase, recordID: CKRecord.ID) async throws -> CKRecord? {
        do {
            return try await fetchRecordIfExists(from: database, recordID: recordID)
        } catch let ckError as CKError where Self.isTransientServerError(ckError) {
            try? await Task.sleep(for: .milliseconds(700))
            return try await fetchRecordIfExists(from: database, recordID: recordID)
        }
    }

    private func fetchRecordIfExists(from database: CKDatabase, recordID: CKRecord.ID) async throws -> CKRecord? {
        do {
            return try await database.record(for: recordID)
        } catch let ckError as CKError where ckError.code == .unknownItem {
            return nil
        }
    }

    private func decodePayload(from record: CKRecord) throws -> CloudProgressPayload? {
        if let inlineData = record[Self.payloadDataField] as? Data, !inlineData.isEmpty {
            return try CloudProgressCodec.decode(inlineData)
        }
        guard let asset = record[Self.payloadAssetField] as? CKAsset,
              let fileURL = asset.fileURL
        else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try CloudProgressCodec.decode(data)
    }

    private func writeTempDataFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("photosort-sync-\(UUID().uuidString).psz")
        try data.write(to: url, options: [.atomic])
        return url
    }

    private static func isTransientServerError(_ ckError: CKError) -> Bool {
        if ckError.code == .serviceUnavailable || ckError.code == .zoneBusy {
            return true
        }
        if ckError.code == .serverRejectedRequest,
           (ckError as NSError).userInfo["CKHTTPStatus"] as? Int == 500 {
            return true
        }
        return false
    }

    private static func isContainerOrServerSetupError(_ ckError: CKError) -> Bool {
        switch ckError.code {
        case .serverRejectedRequest, .badContainer, .permissionFailure, .missingEntitlement:
            return true
        default:
            return false
        }
    }

    /// 仅 Debug 包输出，便于真机排查 iCloud 同步问题。
    private static func debugLog(_ message: String, error: Error? = nil) {
        #if DEBUG
        if let error {
            let ns = error as NSError
            let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
            let status = ns.userInfo["CKHTTPStatus"] ?? underlying?.userInfo["CKHTTPStatus"] ?? "-"
            let serverDesc = ns.userInfo["ServerErrorDescription"] ?? underlying?.userInfo["ServerErrorDescription"] ?? "-"
            print("[PhotoSortSync] \(message) domain=\(ns.domain) code=\(ns.code) underlying=\(underlying.map { "\($0.domain)(\($0.code))" } ?? "-") http=\(status) server=\(serverDesc) request=\(ns.userInfo["RequestUUID"] ?? "-")")
        } else {
            print("[PhotoSortSync] \(message)")
        }
        #endif
    }

    private func classifyError(_ error: Error) -> ICloudSyncOutcome {
        guard let ckError = error as? CKError else {
            return .failed("同步失败：\(error.localizedDescription)")
        }
        switch ckError.code {
        case .notAuthenticated:
            return .unavailable("未登录 iCloud，进度仍保存在本机")
        case .networkUnavailable, .networkFailure:
            return .unavailable("当前无网络，联网后会自动同步")
        case .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return .unavailable("iCloud 服务繁忙，稍后会自动重试")
        case .quotaExceeded:
            return .failed("iCloud 空间不足，请清理后重试")
        case .badContainer, .permissionFailure, .missingEntitlement:
            return .failed("当前无法访问 iCloud 同步，请稍后重试")
        case .serverRejectedRequest:
            return .failed("iCloud 同步服务暂时不可用，请稍后重试")
        default:
            return .failed("同步失败：\(ckError.localizedDescription)")
        }
    }

    private func classifyDeleteError(_ error: Error) -> ICloudDeleteOutcome {
        switch classifyError(error) {
        case .unavailable(let message):
            return .unavailable(message)
        case .failed(let message):
            return .failed(message.replacingOccurrences(of: "同步失败", with: "清除失败"))
        case .synced:
            return .deleted
        }
    }
}
