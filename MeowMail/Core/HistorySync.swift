import Foundation

/// Applies Gmail's change history to cached threads. Label changes (read, archive,
/// trash) and deletions are applied in place for free; only threads with new
/// messages need downloading.
struct HistoryPlan {
    var threads: [String: MailThread]
    /// Cached threads with their messages saved that got new messages.
    var downloadFull: Set<String> = []
    /// New inbox and sent threads, and header-only threads that got new messages.
    var downloadMetadata: Set<String> = []
    /// New threads outside the inbox, kept only if they belong to a person channel.
    var candidates: Set<String> = []

    init(records: [HistoryRecord], threads: [String: MailThread]) {
        self.threads = threads
        for record in records {
            for added in record.messagesAdded ?? [] {
                addMessage(added.message)
            }
            for deleted in record.messagesDeleted ?? [] {
                deleteMessage(deleted.message)
            }
            for change in record.labelsAdded ?? [] {
                changeLabels(change, added: true)
            }
            for change in record.labelsRemoved ?? [] {
                changeLabels(change, added: false)
            }
            // Matches the ID threads.list reports, so the thread isn't fetched again later.
            let messages: [HistoryRecord.MessageRef] = (record.messagesAdded ?? []).map(\.message)
                + (record.messagesDeleted ?? []).map(\.message)
            let labels: [HistoryRecord.MessageRef] = (record.labelsAdded ?? []).map(\.message)
                + (record.labelsRemoved ?? []).map(\.message)
            let touched = Set((messages + labels).map(\.threadId))
            for id in touched where self.threads[id] != nil {
                self.threads[id]?.historyID = record.id
            }
        }
        candidates.subtract(downloadMetadata)
    }

    private static let discarded: Set<String> = ["SPAM", "TRASH"]

    private static func isTimeline(_ labels: Set<String>) -> Bool {
        labels.contains("INBOX") && !labels.contains("CATEGORY_PROMOTIONS") && !labels.contains("CATEGORY_SOCIAL")
    }

    private mutating func addMessage(_ message: HistoryRecord.MessageRef) {
        let id = message.threadId
        let labels = Set(message.labelIds ?? [])
        if let cached = threads[id] {
            if cached.isPartial { downloadMetadata.insert(id) } else { downloadFull.insert(id) }
        } else if !labels.isDisjoint(with: Self.discarded) {
            return
        } else if Self.isTimeline(labels) || labels.contains("SENT") {
            // A sent message may start a thread, which shows in the timeline until answered.
            downloadMetadata.insert(id)
        } else {
            candidates.insert(id)
        }
    }

    private mutating func deleteMessage(_ message: HistoryRecord.MessageRef) {
        guard var thread = threads[message.threadId] else { return }
        thread.messages.removeAll { $0.id == message.id }
        threads[message.threadId] = thread.messages.isEmpty ? nil : thread
    }

    private mutating func changeLabels(_ change: HistoryRecord.LabelChange, added: Bool) {
        let id = change.message.threadId
        let labels = Set(change.labelIds ?? [])
        guard var thread = threads[id] else {
            // An uncached thread moved into the inbox, for example a snoozed one returning.
            if added, labels.contains("INBOX"), Self.isTimeline(Set(change.message.labelIds ?? ["INBOX"])) {
                downloadMetadata.insert(id)
            }
            return
        }
        guard let index = thread.messages.firstIndex(where: { $0.id == change.message.id }) else { return }
        if added {
            thread.messages[index].labels.formUnion(labels)
        } else {
            thread.messages[index].labels.subtract(labels)
        }
        threads[id] = thread
    }
}
