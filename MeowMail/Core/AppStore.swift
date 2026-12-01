import Foundation
import Observation

@MainActor
@Observable
final class AppStore {
    /// Threads and history position are saved together, so they always match.
    private struct ThreadCache: Codable {
        var historyID: String?
        var threads: [String: MailThread]
    }

    private struct SavedState: Codable {
        var accounts: [Account]
        var selectedEmail: String?
    }

    var clientID: String {
        didSet { if !isDemo { UserDefaults.standard.set(clientID, forKey: "googleClientID") } }
    }
    var accounts: [Account] = []
    var threads: [String: [String: MailThread]] = [:]
    var selectedEmail: String?
    var selectedChannelID: String?
    var selectedThreadID: String?
    var searchResults: [String]?
    var isSearching = false
    var isSyncing = false
    var errorMessage: String?

    let isDemo: Bool
    private let tokens = TokenProvider()
    private let signIn = GoogleSignIn()
    private var lastSync = Date.distantPast
    private var pausedUntil: [String: Date] = [:]
    private var searchTask: Task<Void, Never>?
    /// Where each account's next sync resumes in Gmail's change history.
    private var historyIDs: [String: String] = [:]

    init(demo: Bool = false) {
        isDemo = demo
        clientID = GoogleConfig.isBuiltIn
            ? GoogleConfig.clientID
            : UserDefaults.standard.string(forKey: "googleClientID") ?? ""
        if demo {
            DemoData.load(into: self)
        } else {
            load()
        }
    }

    // MARK: Lookups

    var selectedAccount: Account? { accounts.first { $0.email == selectedEmail } }

    var selectedChannel: Channel? { selectedAccount?.channels.first { $0.id == selectedChannelID } }

    func thread(_ id: String) -> MailThread? {
        guard let selectedEmail else { return nil }
        return threads[selectedEmail]?[id]
    }

    func threads(in channel: Channel, account: String) -> [MailThread] {
        (threads[account]?.values.filter { $0.belongs(to: channel) } ?? [])
            .sorted { lhs, rhs in
                let leftPinned = channel.pinned.contains(lhs.id)
                let rightPinned = channel.pinned.contains(rhs.id)
                if leftPinned != rightPinned { return leftPinned }
                return lhs.lastDate > rhs.lastDate
            }
    }

    func newCount(_ channel: Channel, account: String) -> Int {
        threads(in: channel, account: account).filter { $0.hasNewActivity(since: channel.lastChecked) }.count
    }

    func hasNewThreads(_ account: Account) -> Bool {
        threads[account.email]?.values.contains { $0.inTimeline && $0.hasNewActivity(since: account.lastChecked) } ?? false
    }

    var knownContacts: [Address] {
        guard let selectedEmail, let mail = threads[selectedEmail] else { return [] }
        var seen: [String: Address] = [:]
        for thread in mail.values {
            for message in thread.messages {
                for address in [message.from] + message.to + message.cc where address.email != selectedEmail {
                    if seen[address.email]?.name == nil { seen[address.email] = address }
                }
            }
        }
        return seen.values.sorted { $0.display.lowercased() < $1.display.lowercased() }
    }

    // MARK: Navigation

    func select(account email: String) {
        selectedEmail = email
        selectedThreadID = nil
        clearSearch()
        mutateAccount(email) { $0.lastChecked = Date() }
        selectedChannelID = selectedAccount?.channels.first?.id
        save()
    }

    /// Clears a channel's badge. Gmail's read status is unchanged until a thread is opened.
    func open(channel id: String) {
        selectedChannelID = id
        selectedThreadID = nil
        clearSearch()
        guard let selectedEmail else { return }
        mutateChannel(selectedEmail, id) { $0.lastChecked = Date() }
        save()
    }

    /// Downloads the bodies of a thread that only has headers, and marks it read.
    func open(thread id: String) {
        selectedThreadID = id
        guard let selectedEmail, let thread = threads[selectedEmail]?[id] else { return }
        let unreadIDs = Set(thread.messages.filter(\.isUnread).map(\.id))
        if !unreadIDs.isEmpty { setUnread(false, ids: unreadIDs, thread: id, account: selectedEmail) }
        guard !isDemo, !unreadIDs.isEmpty || thread.isPartial else { return }
        let api = api(selectedEmail)
        Task {
            if thread.isPartial {
                do {
                    try await download([id], account: selectedEmail)
                    // The download may have finished before Gmail recorded the read.
                    setUnread(false, ids: unreadIDs, thread: id, account: selectedEmail)
                } catch {
                    report(error, account: selectedEmail)
                }
            }
            if !unreadIDs.isEmpty {
                do {
                    try await api.markRead(threadID: id)
                } catch {
                    setUnread(true, ids: unreadIDs, thread: id, account: selectedEmail)
                    report(error, account: selectedEmail, background: true)
                }
            }
            saveThreads(selectedEmail)
        }
    }

    private func setUnread(_ unread: Bool, ids: Set<String>, thread id: String, account: String) {
        guard var thread = threads[account]?[id] else { return }
        for index in thread.messages.indices where ids.contains(thread.messages[index].id) {
            if unread { thread.messages[index].labels.insert("UNREAD") } else { thread.messages[index].labels.remove("UNREAD") }
        }
        threads[account]?[id] = thread
    }

    // MARK: Channels and pins

    func saveChannel(_ channel: Channel) {
        guard let selectedEmail else { return }
        mutateAccount(selectedEmail) { account in
            if let index = account.channels.firstIndex(where: { $0.id == channel.id }) {
                account.channels[index] = channel
            } else {
                account.channels.append(channel)
            }
        }
        save()
        Task { await syncChannel(channel, account: selectedEmail) }
    }

    func deleteChannel(_ id: String) {
        guard let selectedEmail else { return }
        mutateAccount(selectedEmail) { $0.channels.removeAll { $0.id == id && $0.kind != .all } }
        if selectedChannelID == id { selectedChannelID = selectedAccount?.channels.first?.id }
        save()
    }

    func addToProject(thread id: String, project projectID: String) {
        guard let selectedEmail else { return }
        mutateChannel(selectedEmail, projectID) { channel in
            if channel.kind == .project { channel.threadIDs.insert(id) }
        }
        save()
    }

    func removeFromProject(thread id: String, project projectID: String) {
        guard let selectedEmail else { return }
        mutateChannel(selectedEmail, projectID) { channel in
            channel.threadIDs.remove(id)
            channel.pinned.remove(id)
        }
        save()
    }

    func togglePin(thread id: String, channel channelID: String) {
        guard let selectedEmail else { return }
        mutateChannel(selectedEmail, channelID) { channel in
            if channel.pinned.remove(id) == nil { channel.pinned.insert(id) }
        }
        save()
    }

    func removeAccount(_ email: String) {
        accounts.removeAll { $0.email == email }
        threads[email] = nil
        historyIDs[email] = nil
        Keychain.delete(account: email)
        Task { await tokens.forget(account: email) }
        try? FileManager.default.removeItem(at: threadsURL(email))
        if selectedEmail == email {
            selectedEmail = nil
            if let next = accounts.first?.email { select(account: next) }
        }
        save()
    }

    // MARK: Sign-in

    func addAccount() async {
        guard !isDemo else { return }
        do {
            let result = try await signIn.signIn(clientID: clientID)
            // The address isn't known until the token works, so read it with a temporary key.
            let pending = "pending-\(UUID().uuidString)"
            Keychain.save(result.refresh, account: pending)
            await tokens.store(accessToken: result.access, expiresIn: result.expiresIn, account: pending)
            defer { Keychain.delete(account: pending) }
            let email = try await api(pending).profile().email

            Keychain.save(result.refresh, account: email)
            await tokens.store(accessToken: result.access, expiresIn: result.expiresIn, account: email)
            if accounts.contains(where: { $0.email == email }) {
                mutateAccount(email) { $0.needsReconnect = false }
            } else {
                accounts.append(Account(email: email))
            }
            select(account: email)
            await sync()
        } catch {
            report(error)
        }
    }

    // MARK: Sync

    private static let timelineQuery = "in:inbox -category:promotions -category:social"
    /// Threads you started have no inbox label until someone replies, so they're listed separately.
    private static let sentQuery = "in:sent"
    static let syncInterval: TimeInterval = 60
    // RequestPacer sets the overall rate; this only bounds how many are in flight.
    private static let batchSize = 3

    /// The Mac app becomes active on every window switch, so this skips syncs that aren't due.
    func syncIfDue() async {
        if Date().timeIntervalSince(lastSync) >= Self.syncInterval { await sync() }
    }

    func sync() async {
        guard !isDemo, !isSyncing else { return }
        isSyncing = true
        lastSync = Date()
        defer { isSyncing = false }
        for account in accounts where !account.needsReconnect {
            if let paused = pausedUntil[account.email], paused > Date() { continue }
            do {
                if let start = historyIDs[account.email] {
                    do {
                        try await syncHistory(account, since: start)
                    } catch GmailError.notFound {
                        // Gmail keeps about a week of history; older than that needs a full sync.
                        try await fullSync(account)
                    }
                } else {
                    try await fullSync(account)
                }
            } catch {
                report(error, account: account.email, background: true)
            }
            // Saved even after a failure, so downloaded threads aren't fetched again.
            saveThreads(account.email)
        }
    }

    /// Lists the inbox and each person channel. Runs on the first sync and when history has expired.
    private func fullSync(_ account: Account) async throws {
        let email = account.email
        // Read before listing, so changes made meanwhile are replayed by the next sync.
        let start = try await api(email).profile().historyID
        try await syncTimeline(email)
        try await fetch(query: Self.sentQuery, max: 25, account: email)
        for channel in account.channels where channel.kind == .person {
            try await fetch(query: channel.gmailQuery, max: 50, account: email)
        }
        historyIDs[email] = start
    }

    /// Asks Gmail only for what changed since the last sync, at 2 units per page of changes.
    private func syncHistory(_ account: Account, since start: String) async throws {
        let email = account.email
        let (records, latest) = try await api(email).history(since: start)
        let plan = HistoryPlan(records: records, threads: threads[email] ?? [:])
        threads[email] = plan.threads
        try await download(Array(plan.downloadFull), account: email)
        try await download(Array(plan.downloadMetadata), account: email, format: .metadata)
        let people = account.channels.filter { $0.kind == .person }
        if !people.isEmpty {
            try await download(Array(plan.candidates), account: email, format: .metadata) { thread in
                people.contains { thread.belongs(to: $0) }
            }
        }
        // Only advanced once everything succeeded, so a failed sync replays the same changes.
        historyIDs[email] = latest
    }

    private func syncChannel(_ channel: Channel, account: String) async {
        guard !isDemo, channel.kind == .person else { return }
        do {
            try await fetch(query: channel.gmailQuery, max: 100, account: account)
        } catch {
            report(error, account: account, background: true)
        }
        saveThreads(account)
    }

    private func syncTimeline(_ account: String) async throws {
        let stubs = try await fetch(query: Self.timelineQuery, max: 100, account: account)

        // Threads that dropped off the list were probably archived or deleted
        // elsewhere, so refresh them to pick up their current labels.
        let listed = Set(stubs.map(\.id))
        let oldest = stubs.compactMap { threads[account]?[$0.id]?.lastDate }.min() ?? .distantFuture
        let stale = threads[account]?.values
            .filter { $0.inTimeline && !listed.contains($0.id) && $0.lastDate >= oldest }
            .map(\.id) ?? []
        try await refresh(stale, account: account)
    }

    /// Downloads listed threads that are new or changed. New ones come as headers
    /// only, a third of the cost; their messages load when opened.
    @discardableResult
    private func fetch(query: String, max: Int, account: String) async throws -> [ThreadStub] {
        let stubs = try await api(account).listThreads(query: query, max: max)
        let changed = stubs.filter { threads[account]?[$0.id]?.historyID != $0.historyId }.map(\.id)
        try await refresh(changed, account: account)
        // Compare against the list's own value next time, so a thread whose
        // history ID differs between endpoints isn't downloaded on every sync.
        for stub in stubs {
            if let historyID = stub.historyId { threads[account]?[stub.id]?.historyID = historyID }
        }
        return stubs
    }

    /// Keeps cached threads at the detail they already have; anything new gets headers only.
    private func refresh(_ ids: [String], account: String) async throws {
        let full = ids.filter { threads[account]?[$0]?.isPartial == false }
        try await download(full, account: account)
        try await download(ids.filter { !full.contains($0) }, account: account, format: .metadata)
    }

    private func download(_ ids: [String], account: String, format: ThreadFormat = .full,
                          keep: ((MailThread) -> Bool)? = nil) async throws {
        let api = api(account)
        for start in stride(from: 0, to: ids.count, by: Self.batchSize) {
            let batch = ids[start..<min(start + Self.batchSize, ids.count)]
            try await withThrowingTaskGroup(of: (String, MailThread?).self) { group in
                for id in batch {
                    group.addTask {
                        do {
                            return (id, try await api.thread(id, format: format))
                        } catch GmailError.notFound {
                            return (id, nil)
                        }
                    }
                }
                for try await (id, thread) in group {
                    if let thread, let keep, !keep(thread) { continue }
                    threads[account, default: [:]][id] = thread
                }
            }
        }
    }

    func clearSearch() {
        searchTask?.cancel()
        searchResults = nil
        isSearching = false
    }

    /// Starting a new search cancels the previous one, so repeated submits don't stack up requests.
    func search(_ query: String) {
        searchTask?.cancel()
        guard let selectedEmail else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = nil
            return
        }
        if isDemo {
            searchResults = threads[selectedEmail]?.values
                .filter { $0.subject.localizedCaseInsensitiveContains(trimmed) }
                .map(\.id)
            return
        }
        if let paused = pausedUntil[selectedEmail], paused > Date() {
            let seconds = Int(paused.timeIntervalSinceNow.rounded(.up))
            errorMessage = "Gmail is limiting requests right now. Try again in \(seconds)s."
            return
        }
        isSearching = true
        searchTask = Task {
            defer { if !Task.isCancelled { isSearching = false } }
            do {
                let stubs = try await api(selectedEmail).listThreads(query: trimmed, max: 50)
                guard !Task.isCancelled else { return }
                // Cached threads show at once; the rest appear as they download.
                searchResults = stubs.map(\.id)
                let missing = stubs.filter { threads[selectedEmail]?[$0.id] == nil }.map(\.id)
                try await download(missing, account: selectedEmail, format: .metadata)
            } catch {
                report(error, account: selectedEmail)
            }
            saveThreads(selectedEmail)
        }
    }

    // MARK: Sending and attachments

    func send(_ draft: Draft) async -> Bool {
        guard let selectedEmail else { return false }
        guard !isDemo else { return true }
        do {
            let raw = MIMEBuilder.build(draft, from: selectedEmail)
            let threadID = try await api(selectedEmail).send(raw: raw, threadID: draft.threadID)
            // Also fetches a brand-new thread, so it shows in the timeline before anyone replies.
            try await download([threadID], account: selectedEmail)
            saveThreads(selectedEmail)
            return true
        } catch {
            report(error, account: selectedEmail)
            return false
        }
    }

    /// Downloads an attachment to a private temporary folder and returns its location.
    func download(attachment: AttachmentRef, messageID: String) async -> URL? {
        guard let selectedEmail, !isDemo else { return nil }
        do {
            let data = try await api(selectedEmail).attachment(messageID: messageID, attachmentID: attachment.attachmentID)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = URL(fileURLWithPath: attachment.filename).lastPathComponent
            let url = folder.appendingPathComponent(name.isEmpty ? "attachment" : name)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            report(error, account: selectedEmail)
            return nil
        }
    }

    // MARK: Helpers

    private func api(_ account: String) -> GmailAPI {
        GmailAPI(account: account, clientID: clientID, tokens: tokens)
    }

    /// Background syncs stay quiet when offline or interrupted; they simply retry.
    private func report(_ error: Error, account: String? = nil, background: Bool = false) {
        if case AuthError.reconnectRequired(let email) = error {
            mutateAccount(email) { $0.needsReconnect = true }
            save()
        }
        if case GmailError.rateLimited(let retryAfter) = error, let account {
            pausedUntil[account] = Date().addingTimeInterval(max(retryAfter ?? 0, Self.syncInterval))
            if background { return }
        }
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        if background, error is URLError { return }
        if (error as NSError).domain == "com.apple.AuthenticationServices.WebAuthenticationSession" { return }
        errorMessage = error.localizedDescription
    }

    private func mutateAccount(_ email: String, _ change: (inout Account) -> Void) {
        guard let index = accounts.firstIndex(where: { $0.email == email }) else { return }
        change(&accounts[index])
    }

    private func mutateChannel(_ email: String, _ id: String, _ change: (inout Channel) -> Void) {
        mutateAccount(email) { account in
            guard let index = account.channels.firstIndex(where: { $0.id == id }) else { return }
            change(&account.channels[index])
        }
    }

    // MARK: Persistence

    private var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("MeowMail", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var stateURL: URL { folder.appendingPathComponent("state.json") }

    private func threadsURL(_ email: String) -> URL {
        folder.appendingPathComponent("threads-\(email).json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(SavedState.self, from: data) else { return }
        accounts = state.accounts
        selectedEmail = state.selectedEmail ?? accounts.first?.email
        selectedChannelID = selectedAccount?.channels.first?.id
        for account in accounts {
            guard let data = try? Data(contentsOf: threadsURL(account.email)) else { continue }
            if let cache = try? JSONDecoder().decode(ThreadCache.self, from: data) {
                threads[account.email] = cache.threads
                historyIDs[account.email] = cache.historyID
            } else if let mail = try? JSONDecoder().decode([String: MailThread].self, from: data) {
                // Saved before history sync existed, so the next sync is a full one.
                threads[account.email] = mail
            }
        }
    }

    private func save() {
        guard !isDemo else { return }
        let state = SavedState(accounts: accounts, selectedEmail: selectedEmail)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    private func saveThreads(_ email: String) {
        guard !isDemo, let mail = threads[email] else { return }
        let cache = ThreadCache(historyID: historyIDs[email], threads: mail)
        let url = threadsURL(email)
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(cache) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
