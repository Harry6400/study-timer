import Foundation

public struct RecordChange: Equatable, Sendable {
    public let before: StudyInterval?
    public let after: StudyInterval?
    public let pendingBefore: PendingStudyInterval?
    public let pendingAfter: PendingStudyInterval?
    public var id: UUID { after?.id ?? before?.id ?? pendingBefore?.id ?? pendingAfter!.id }
    public var reversed: RecordChange {
        RecordChange(before: after, after: before, pendingBefore: pendingAfter, pendingAfter: pendingBefore)
    }
    public init(before: StudyInterval?, after: StudyInterval?, pendingBefore: PendingStudyInterval? = nil,
                pendingAfter: PendingStudyInterval? = nil) {
        self.before = before; self.after = after
        self.pendingBefore = pendingBefore; self.pendingAfter = pendingAfter
    }
}

public struct RecordHistory: Sendable {
    private var undoStack: [[RecordChange]] = []
    private var redoStack: [[RecordChange]] = []
    public let limit: Int
    public init(limit: Int = 20) { self.limit = max(1, limit) }
    public var undo: RecordChange? { undoStack.last?.first }
    public var redo: RecordChange? { redoStack.last?.first }
    public var undoBatch: [RecordChange]? { undoStack.last }
    public var redoBatch: [RecordChange]? { redoStack.last }
    public var undoCount: Int { undoStack.count }
    public var redoCount: Int { redoStack.count }
    public mutating func record(_ change: RecordChange) {
        record([change])
    }
    public mutating func record(_ changes: [RecordChange]) {
        guard changes.contains(where: { $0.before != $0.after }) else { return }
        undoStack.append(changes)
        if undoStack.count > limit { undoStack.removeFirst(undoStack.count - limit) }
        redoStack.removeAll()
    }
    /// 仅在数据库提交成功后移动栈。
    public mutating func didUndo() { if let change = undoStack.popLast() { redoStack.append(change) } }
    public mutating func didRedo() { if let change = redoStack.popLast() { undoStack.append(change) } }
    public mutating func discardChanges(for ids: Set<UUID>) {
        undoStack.removeAll { $0.contains { ids.contains($0.id) } }
        redoStack.removeAll { $0.contains { ids.contains($0.id) } }
    }
    public mutating func clear() { undoStack.removeAll(); redoStack.removeAll() }
}
