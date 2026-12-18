import Testing
@testable import PhotoSort

@Suite("ReviewPool 抽组状态机")
struct ReviewPoolTests {
    @Test("候选排除已保留、本轮看过、待删和冷却期")
    func candidatesFiltering() {
        var pool = ReviewPool()
        pool.apply(kept: ["k"])
        _ = pool.drawExactGroup(["a", "b"])
        _ = pool.markAppearedCurrent()
        _ = pool.swipeLeft()          // a 进 seenThisRound，到 b
        _ = pool.swipeUp()            // b 进 pendingDelete，到组尾
        // 现在 group=[a,b] index=2, seen={a}, pending={b}, kept={k}
        let drawn = pool.drawGroup(from: ["k", "a", "b", "c", "d"], size: 10, excluding: ["d"])
        #expect(drawn == 1)
        #expect(pool.group == ["c"])
        #expect(pool.currentID == "c")
    }

    @Test("每张只能抽到一次；每组张数不超过 size，最小 1")
    func drawGroupSize() {
        var pool = ReviewPool()
        #expect(pool.drawGroup(from: ["a", "b", "c", "d", "e"], size: 3) == 3)
        #expect(Set(pool.group).isSubset(of: ["a", "b", "c", "d", "e"]))
        #expect(pool.group.count == 3)
        #expect(pool.drawGroup(from: [], size: 3) == 0)
        #expect(pool.currentID == nil)
        #expect(pool.drawGroup(from: ["x"], size: 0) == 1)
    }

    @Test("drawExactGroup 保持传入顺序")
    func drawExactGroupOrder() {
        var pool = ReviewPool()
        #expect(pool.drawExactGroup(["c", "a", "b"]) == 3)
        #expect(pool.group == ["c", "a", "b"])
        #expect(pool.currentID == "c")
    }

    @Test("restore 截断游标、待删取交集，游标之前记为已看过")
    func restore() {
        var pool = ReviewPool()
        pool.restore(group: ["a", "b", "c"], cursor: 99, pending: ["c", "zzz"], kept: ["a"])
        #expect(pool.index == 3)
        #expect(pool.pendingDelete == ["c"])
        #expect(pool.seenThisRound == ["a", "b", "c"])
        #expect(pool.kept == ["a"])

        var pool2 = ReviewPool()
        pool2.restore(group: ["a", "b", "c"], cursor: -5, pending: [], kept: [])
        #expect(pool2.index == 0)
        #expect(pool2.seenThisRound.isEmpty)
    }

    @Test("apply(kept:) 会清掉对应待删")
    func applyKeptClearsPending() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        _ = pool.swipeUp()
        #expect(pool.pendingDelete == ["a"])
        pool.apply(kept: ["a"])
        #expect(pool.kept == ["a"])
        #expect(pool.pendingDelete.isEmpty)
    }

    @Test("markAppearedCurrent 同一张只返回一次 true")
    func markAppearedOnce() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        #expect(pool.markAppearedCurrent() == true)
        #expect(pool.markAppearedCurrent() == false)
        _ = pool.swipeLeft()
        #expect(pool.markAppearedCurrent() == true)
        _ = pool.swipeRight()
        #expect(pool.markAppearedCurrent() == false)
    }

    @Test("左滑记入本轮已看过，滑到组尾返回 groupEnd")
    func swipeLeft() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        #expect(pool.swipeLeft() == .moved)
        #expect(pool.seenThisRound == ["a"])
        #expect(pool.currentID == "b")
        #expect(pool.swipeLeft() == .groupEnd)
        #expect(pool.currentID == nil)
        #expect(pool.seenThisRound == ["a", "b"])
    }

    @Test("右滑跳过已保留，能回到待删，到开头返回 blocked")
    func swipeRight() {
        var pool = ReviewPool()
        pool.restore(group: ["a", "b", "c"], cursor: 2, pending: ["b"], kept: ["a"])
        #expect(pool.swipeRight() == .moved)
        #expect(pool.currentID == "b")
        #expect(pool.swipeRight() == .blocked)
        #expect(pool.currentID == "b")
    }

    @Test("上滑标记待删且不重复标记")
    func swipeUp() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        #expect(pool.swipeUp() == .moved)
        #expect(pool.pendingDelete == ["a"])
        #expect(pool.currentID == "b")
        pool.restore(group: ["a", "b"], cursor: 0, pending: ["a"], kept: [])
        #expect(pool.swipeUp() == .moved)
        #expect(pool.pendingDelete == ["a"])
    }

    @Test("留下后移出待删和本轮已看过，并前进")
    func didKeepCurrent() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        _ = pool.swipeUp()
        _ = pool.swipeRight()
        pool.restore(group: ["a", "b"], cursor: 0, pending: ["a"], kept: [])
        #expect(pool.didKeepCurrent() == .moved)
        #expect(pool.kept == ["a"])
        #expect(pool.pendingDelete.isEmpty)
        #expect(pool.seenThisRound.isEmpty)
        #expect(pool.currentID == "b")
    }

    @Test("取消待删后可以被重新抽到")
    func cancelPendingDelete() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        _ = pool.swipeUp()
        pool.cancelPendingDelete(of: "a")
        #expect(pool.pendingDelete.isEmpty)
        let drawn = pool.drawGroup(from: ["a", "b"], size: 5)
        #expect(drawn == 2)
        #expect(Set(pool.group) == ["a", "b"])
    }

    @Test("确认单去掉的不删项移出待删并算作本轮看过")
    func excludeFromPendingDelete() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b", "c"])
        _ = pool.swipeUp()
        _ = pool.swipeUp()
        _ = pool.swipeUp()
        pool.excludeFromPendingDelete(["a"])
        #expect(pool.pendingDelete == ["b", "c"])
        #expect(pool.seenThisRound == ["a"])
        pool.excludeFromPendingDelete([])
        #expect(pool.pendingDelete == ["b", "c"])
    }

    @Test("确认删除清空待删，取消删除把待删记入已看过")
    func confirmAndCancelDelete() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        _ = pool.swipeUp()
        _ = pool.swipeUp()
        #expect(Set(pool.didConfirmDelete()) == ["a", "b"])
        #expect(pool.pendingDelete.isEmpty)
        #expect(pool.seenThisRound.isEmpty)

        var pool2 = ReviewPool()
        _ = pool2.drawExactGroup(["a", "b"])
        _ = pool2.swipeUp()
        _ = pool2.swipeUp()
        #expect(Set(pool2.didCancelDeleteGroup()) == ["a", "b"])
        #expect(pool2.pendingDelete.isEmpty)
        #expect(pool2.seenThisRound == ["a", "b"])
    }

    @Test("passKeptCurrent 仅对已保留的当前张生效")
    func passKeptCurrent() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        #expect(pool.passKeptCurrent() == .blocked)
        pool.apply(kept: ["a"])
        #expect(pool.passKeptCurrent() == .moved)
        #expect(pool.currentID == "b")
        #expect(pool.seenThisRound.isEmpty)
    }

    @Test("skipMissingCurrent 清掉待删和计数，但不算本轮看过")
    func skipMissingCurrent() {
        var pool = ReviewPool()
        _ = pool.drawExactGroup(["a", "b"])
        _ = pool.swipeUp()            // a 待删，当前 b
        #expect(pool.swipeRight() == .moved)  // 回到待删的 a
        #expect(pool.currentID == "a")
        #expect(pool.skipMissingCurrent() == .moved)
        #expect(pool.pendingDelete.isEmpty)
        #expect(pool.currentID == "b")
        #expect(!pool.seenThisRound.contains("a"))
    }

    @Test("空组的所有翻页操作都返回 blocked，不崩溃")
    func emptyGroup() {
        var pool = ReviewPool()
        #expect(pool.currentID == nil)
        #expect(pool.swipeLeft() == .blocked)
        #expect(pool.swipeRight() == .blocked)
        #expect(pool.swipeUp() == .blocked)
        #expect(pool.didKeepCurrent() == .blocked)
        #expect(pool.passKeptCurrent() == .blocked)
        #expect(pool.skipMissingCurrent() == .blocked)
        #expect(pool.markAppearedCurrent() == false)
        #expect(pool.didConfirmDelete().isEmpty)
        #expect(pool.didCancelDeleteGroup().isEmpty)
    }

    @Test("完整一轮：抽组 → 上滑标记 → 组尾 → 确认删除")
    func fullRound() {
        var pool = ReviewPool()
        pool.apply(kept: [])
        let visible = (0..<5).map { "photo-\($0)" }
        #expect(pool.drawGroup(from: visible, size: 3) == 3)
        let first = pool.currentID!
        #expect(pool.swipeUp() == .moved)
        #expect(pool.swipeLeft() == .moved)
        #expect(pool.swipeUp() == .groupEnd)
        #expect(pool.pendingDelete == [first, pool.group[2]])
        let expectedPending = pool.pendingDelete
        let deleted = pool.didConfirmDelete()
        #expect(Set(deleted) == expectedPending)
        #expect(pool.pendingDelete.isEmpty)
        // 剩下的 2 张 + 本轮看过的第三张仍不在候选
        let remainingVisible = visible.filter { !deleted.contains($0) }
        let next = pool.drawGroup(from: remainingVisible, size: 10)
        #expect(next == 2)
    }
}
