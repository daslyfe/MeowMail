import Foundation
import os

enum GmailError: LocalizedError {
    case http(Int, String)
    case notFound
    case rateLimited(retryAfter: TimeInterval?)

    var errorDescription: String? {
        switch self {
        case .http(let status, let message): return "Gmail error \(status): \(message)"
        case .notFound: return "Gmail couldn't find that item."
        case .rateLimited: return "Gmail is limiting requests right now. Try again in a minute."
        }
    }
}

/// Gmail's quota cost of each call, in units. A user gets 6,000 units a minute.
enum QuotaCost {
    static let profile = 1.0
    static let history = 2.0
    static let list = 10.0
    static let modify = 10.0
    static let attachment = 20.0
    static let threadMetadata = 40.0
    static let send = 100.0
    static let threadFull = 120.0
}

/// Spends each account's quota at a steady rate across every caller. Sync, channel
/// refreshes and searches can all run at once, so a per-loop pause doesn't cap the total.
actor RequestPacer {
    static let shared = RequestPacer()
    // Gmail allows 6,000 units a minute per user, and refused requests count too, so this keeps a margin.
    private static let perSecond = 5_000.0 / 60
    private static let burst = 1_000.0
    private var buckets: [String: (units: Double, updated: ContinuousClock.Instant)] = [:]

    func acquire(_ account: String, cost: Double) async throws {
        let now = ContinuousClock.now
        var bucket = buckets[account] ?? (Self.burst, now)
        let elapsed = now - bucket.updated
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        bucket.units = min(Self.burst, bucket.units + seconds * Self.perSecond) - cost
        bucket.updated = now
        // Saved before waiting, so callers that arrive meanwhile queue behind this one.
        buckets[account] = bucket
        if bucket.units < 0 {
            try await Task.sleep(for: .seconds(-bucket.units / Self.perSecond))
        }
    }
}

enum ThreadFormat {
    /// Headers, labels and snippet: enough for a list row, at a third of the cost.
    case metadata
    case full
}

struct HistoryRecord: Decodable {
    struct MessageRef: Decodable {
        var id: String
        var threadId: String
        var labelIds: [String]?
    }
    struct Added: Decodable { var message: MessageRef }
    struct LabelChange: Decodable {
        var message: MessageRef
        var labelIds: [String]?
    }

    var id: String
    var messagesAdded: [Added]?
    var messagesDeleted: [Added]?
    var labelsAdded: [LabelChange]?
    var labelsRemoved: [LabelChange]?
}

struct ThreadStub: Decodable {
    var id: String
    var historyId: String?
}

struct GmailAPI {
    let account: String
    let clientID: String
    let tokens: TokenProvider

    private static let log = Logger(subsystem: "dev.jaderowland.meowmail", category: "gmail")
    private static let base = "https://gmail.googleapis.com/gmail/v1/users/me"
    private static let upload = "https://gmail.googleapis.com/upload/gmail/v1/users/me/messages/send?uploadType=multipart"

    private struct ErrorBody: Decodable {
        struct Reason: Decodable { var reason: String? }
        struct Inner: Decodable {
            var message: String?
            var errors: [Reason]?
        }
        var error: Inner?
    }

    /// Gmail reports most quota limits as 403, the same status as a permissions failure.
    static func isRateLimit(status: Int, body: Data) -> Bool {
        if status == 429 { return true }
        guard status == 403, let error = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error else { return false }
        let reasons = error.errors?.compactMap(\.reason) ?? []
        return reasons.contains { $0.localizedCaseInsensitiveContains("RateLimit") }
            || error.message?.localizedCaseInsensitiveContains("quota exceeded") == true
    }

    private func perform(_ request: URLRequest, cost: Double) async throws -> Data {
        var request = request
        let token = try await tokens.accessToken(account: account, clientID: clientID)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        for attempt in 0..<3 {
            try await RequestPacer.shared.acquire(account, cost: cost)
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            Self.log.info("\(request.httpMethod ?? "GET", privacy: .public) \(request.url?.path ?? "", privacy: .public) cost=\(Int(cost), privacy: .public) status=\(status, privacy: .public)")
            if (200..<300).contains(status) { return data }
            if status == 404 { throw GmailError.notFound }
            // The quota is per minute, so retrying within seconds can't succeed.
            if Self.isRateLimit(status: status, body: data) {
                let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
                throw GmailError.rateLimited(retryAfter: header.flatMap(TimeInterval.init))
            }
            if status >= 500, attempt < 2 {
                try await Task.sleep(for: .seconds(1 << attempt))
                continue
            }
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error?.message
            throw GmailError.http(status, message ?? "Request failed")
        }
        throw GmailError.http(0, "Request failed")
    }

    private func get(_ path: String, _ query: [URLQueryItem] = [], cost: Double) async throws -> Data {
        var components = URLComponents(string: "\(Self.base)/\(path)")!
        if !query.isEmpty { components.queryItems = query }
        return try await perform(URLRequest(url: components.url!), cost: cost)
    }

    func listThreads(query: String, max: Int) async throws -> [ThreadStub] {
        struct Page: Decodable { var threads: [ThreadStub]? }
        let data = try await get("threads", [.init(name: "q", value: query),
                                             .init(name: "maxResults", value: String(max))],
                             cost: QuotaCost.list)
        return try JSONDecoder().decode(Page.self, from: data).threads ?? []
    }

    func thread(_ id: String, format: ThreadFormat = .full) async throws -> MailThread {
        let data: Data
        switch format {
        case .full:
            data = try await get("threads/\(id)", [.init(name: "format", value: "full")], cost: QuotaCost.threadFull)
        case .metadata:
            let headers = ["From", "To", "Cc", "Subject", "Message-ID", "References"]
            data = try await get("threads/\(id)",
                                 [.init(name: "format", value: "metadata")]
                                     + headers.map { .init(name: "metadataHeaders", value: $0) },
                                 cost: QuotaCost.threadMetadata)
        }
        let payload = try JSONDecoder().decode(ThreadPayload.self, from: data)
        var thread = GmailParser.thread(payload)
        if format == .metadata { thread.isPartial = true }
        return thread
    }

    /// Every change since `startHistoryID`, and the ID to start from next time.
    /// Throws `GmailError.notFound` when Gmail no longer keeps history that old.
    func history(since startHistoryID: String) async throws -> (records: [HistoryRecord], latest: String) {
        struct Page: Decodable {
            var history: [HistoryRecord]?
            var historyId: String
            var nextPageToken: String?
        }
        var records: [HistoryRecord] = []
        var pageToken: String?
        while true {
            var query: [URLQueryItem] = [.init(name: "startHistoryId", value: startHistoryID),
                                         .init(name: "maxResults", value: "500")]
            if let pageToken { query.append(.init(name: "pageToken", value: pageToken)) }
            let page = try JSONDecoder().decode(Page.self, from: try await get("history", query, cost: QuotaCost.history))
            records += page.history ?? []
            guard let next = page.nextPageToken else { return (records, page.historyId) }
            pageToken = next
        }
    }

    func markRead(threadID: String) async throws {
        var request = URLRequest(url: URL(string: "\(Self.base)/threads/\(threadID)/modify")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"{"removeLabelIds":["UNREAD"]}"#.utf8)
        _ = try await perform(request, cost: QuotaCost.modify)
    }

    func attachment(messageID: String, attachmentID: String) async throws -> Data {
        struct Body: Decodable { var data: String }
        let raw = try await get("messages/\(messageID)/attachments/\(attachmentID)", cost: QuotaCost.attachment)
        let body = try JSONDecoder().decode(Body.self, from: raw)
        guard let data = Base64URL.decode(body.data) else { throw GmailError.http(0, "Attachment was damaged") }
        return data
    }

    /// Uses the upload endpoint because it accepts far larger messages than JSON.
    /// Returns the ID of the thread the message landed in.
    func send(raw: Data, threadID: String?) async throws -> String {
        struct Metadata: Encodable { var threadId: String? }
        let boundary = "meowmail-upload-\(UUID().uuidString)"
        var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
        body.append(try JSONEncoder().encode(Metadata(threadId: threadID)))
        body.append(Data("\r\n--\(boundary)\r\nContent-Type: message/rfc822\r\n\r\n".utf8))
        body.append(raw)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: URL(string: Self.upload)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        struct Sent: Decodable { var threadId: String }
        return try JSONDecoder().decode(Sent.self, from: try await perform(request, cost: QuotaCost.send)).threadId
    }

    func profile() async throws -> (email: String, historyID: String) {
        struct Profile: Decodable {
            var emailAddress: String
            var historyId: String
        }
        let profile = try JSONDecoder().decode(Profile.self, from: try await get("profile", cost: QuotaCost.profile))
        return (profile.emailAddress.lowercased(), profile.historyId)
    }
}
