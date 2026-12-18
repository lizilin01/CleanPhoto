//
//  ReviewPool.swift
//  整理照片
//
//  第 1 节的状态机和抽组公式。只用 id 字符串，不依赖 PhotoKit，便于单元测试。
//

import Foundation

enum PoolMove: Equatable {
    case moved
    case groupEnd
    case blocked
}

struct ReviewPool {
    private(set) var group: [String] = []
    private(set) var index: Int = 0
    private(set) var seenThisRound: Set<String> = []
    private(set) var pendingDelete: Set<String> = []
    private(set) var kept: Set<String> = []

    private var countedInGroup: Set<String> = []

    var currentID: String? {
        group.indices.contains(index) ? group[index] : nil
    }

    func isPendingDelete(_ id: String) -> Bool { pendingDelete.contains(id) }

    // MARK: - 抽组

    /// 候选 = 当前能看见的静态图片 − 已保留 − 本轮已看过 − 待删 − 冷却期内的照片
    private func candidates(from visible: [String], excluding cooled: Set<String> = []) -> Set<String> {
        Set(visible)
            .subtracting(kept)
            .subtracting(seenThisRound)
            .subtracting(pendingDelete)
            .subtracting(cooled)
    }

    /// 抽出下一组，返回本组张数。
    /// 候选为空就停在这一轮，不自动重抽。「再看一轮」会重新开一轮。
    mutating func drawGroup(from visible: [String], size: Int, excluding cooled: Set<String> = []) -> Int {
        let pool = candidates(from: visible, excluding: cooled)
        group = Array(pool).shuffled().prefix(max(1, size)).map { $0 }
        index = 0
        countedInGroup = []
        return group.count
    }

    /// 相似组、模糊组这种指定内容，按调用方给的顺序从头看。
    mutating func drawExactGroup(_ ids: [String]) -> Int {
        group = ids
        index = 0
        countedInGroup = []
        return group.count
    }

    /// 杀进程后把上次的组接回来。游标之前都当作本轮看过，不再重复抽到。
    mutating func restore(group: [String], cursor: Int, pending: Set<String>, kept: Set<String>) {
        self.group = group
        self.index = min(max(cursor, 0), group.count)
        self.pendingDelete = pending.intersection(group)
        self.kept = kept
        countedInGroup = Set(group.prefix(self.index))
        seenThisRound.formUnion(group.prefix(self.index))
        seenThisRound.formUnion(self.pendingDelete)
    }

    /// 保留记录保存成功或重新 load 后同步进来。
    mutating func apply(kept ids: Set<String>) {
        kept = ids
        pendingDelete.subtract(ids)
    }

    // MARK: - 翻页

    /// 本组里第一次落到某张时返回 true，右滑回去不重复加。
    mutating func markAppearedCurrent() -> Bool {
        guard let id = currentID, !countedInGroup.contains(id) else { return false }
        countedInGroup.insert(id)
        return true
    }

    /// 左滑：记入「本轮已看过」，前往本组下一张。不写保留。
    mutating func swipeLeft() -> PoolMove {
        if let id = currentID { seenThisRound.insert(id) }
        return step(1)
    }

    /// 右滑：回到本组里更早的一张，已保留的跳过。待删的那张要能回到，才能取消删除。
    mutating func swipeRight() -> PoolMove {
        var probe = index
        while probe > 0 {
            probe -= 1
            if kept.contains(group[probe]) { continue }
            index = probe
            return .moved
        }
        return .blocked
    }

    /// 上滑：标为待删并飞出。已经是待删的那张只前进，不重复标记。
    mutating func swipeUp() -> PoolMove {
        if let id = currentID, !pendingDelete.contains(id) { pendingDelete.insert(id) }
        return step(1)
    }

    /// 下滑或点「留下」：调用方必须先把保留记录保存成功。
    /// 成功后移出待删和候选，再前往下一张。
    mutating func didKeepCurrent() -> PoolMove {
        if let id = currentID {
            kept.insert(id)
            pendingDelete.remove(id)
            seenThisRound.remove(id)
        }
        return step(1)
    }

    /// 右滑回到待删那张后点「取消删除」。之后可以被再次抽到。
    mutating func cancelPendingDelete(of id: String) {
        pendingDelete.remove(id)
    }

    /// 确认单里勾选去掉某几张不删：移出待删，记入「本轮已看过」。
    mutating func excludeFromPendingDelete(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        pendingDelete.subtract(ids)
        seenThisRound.formUnion(ids)
    }

    /// 确认单确认删除成功：照片离开图库，待删标记作废。不写保留。
    mutating func didConfirmDelete() -> [String] {
        let ids = Array(pendingDelete)
        pendingDelete.removeAll()
        return ids
    }

    /// 确认单取消：整组待删标记作废，这些照片记入「本轮已看过」。
    @discardableResult
    mutating func didCancelDeleteGroup() -> [String] {
        let ids = Array(pendingDelete)
        pendingDelete.removeAll()
        seenThisRound.formUnion(ids)
        return ids
    }

    /// 这张已经在盲盒里留下了，整理时直接跳过，不重复记「已看过」。
    mutating func passKeptCurrent() -> PoolMove {
        guard let id = currentID, kept.contains(id) else { return .blocked }
        return step(1)
    }

    /// 图库里已经取不到的照片跳过：不记入本轮已看过，只离开本组。
    mutating func skipMissingCurrent() -> PoolMove {
        if let id = currentID {
            pendingDelete.remove(id)
            countedInGroup.remove(id)
        }
        return step(1)
    }

    private mutating func step(_ delta: Int) -> PoolMove {
        guard !group.isEmpty else { return .blocked }
        let next = index + delta
        if next >= group.count {
            index = group.count
            return .groupEnd
        }
        if next < 0 { return .blocked }
        index = next
        return .moved
    }
}
