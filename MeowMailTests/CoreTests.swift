import XCTest
@testable import MeowMail

final class CoreTests: XCTestCase {
    private func message(id: String = "m1", from: String = "a@x.com", to: [String] = [], cc: [String] = [],
                         labels: Set<String> = ["INBOX"], date: Date = Date(), text: String = "hi") -> Message {
        Message(id: id, threadID: "t1", from: Address(email: from), to: to.map { Address(email: $0) },
                cc: cc.map { Address(email: $0) }, subject: "Plans", date: date, labels: labels,
                plain: text, html: nil, chatText: text, isRichLayout: false,
                messageIDHeader: "<\(id)@mail>", references: nil, attachments: [])
    }

    private func thread(_ messages: [Message]) -> MailThread {
        MailThread(id: "t1", historyID: "1", snippet: "", messages: messages)
    }

    func testAddressParsingHandlesQuotedCommas() {
        let list = Address.parseList("\"Doe, Jane\" <Jane@X.com>, bob@y.com, not-an-address")
        XCTAssertEqual(list, [Address(name: "Doe, Jane", email: "jane@x.com"), Address(email: "bob@y.com")])
    }

    func testStripsGmailQuoteAcrossWrappedLine() {
        let text = "Sounds good!\n\nOn Tue, Oct 6, 2026 at 3:14 PM Moo Sella\n<moosella4@gmail.com> wrote:\n> old text"
        XCTAssertEqual(QuoteStripper.strip(text), "Sounds good!")
    }

    func testStripsSignatureAndOutlookBlock() {
        XCTAssertEqual(QuoteStripper.strip("Yes\n-- \nJade\nCEO"), "Yes")
        XCTAssertEqual(QuoteStripper.strip("Yes\n\nFrom: Bob\nSent: Monday\nTo: Jade\n\nold"), "Yes")
    }

    func testKeepsInlineRepliesBetweenQuotes() {
        XCTAssertEqual(QuoteStripper.strip("> question?\nanswer\n> other"), "> question?\nanswer")
    }

    func testLineFilterHidesWholeMatchingLinesOnly() {
        let text = "See you at 3.\nJade Rose\n\nHead of Cats  |  Meow Inc\n555-0100"
        let hidden = ["jade rose", "Head of Cats | Meow Inc", "  555-0100 ", ""]
        XCTAssertEqual(LineFilter.apply(text, hiding: hidden), "See you at 3.")
        XCTAssertEqual(LineFilter.apply("Ask Jade Rose first", hiding: hidden), "Ask Jade Rose first")
        XCTAssertEqual(LineFilter.apply("a\n\nx\n\nb", hiding: ["x"]), "a\n\nb")
    }

    func testLineFilterNeverReturnsBlank() {
        XCTAssertEqual(LineFilter.apply("Jade Rose", hiding: ["Jade Rose"]), "Jade Rose")
    }

    func testOldChannelsDecodeWithoutHiddenLines() throws {
        let json = #"{"id":"c1","kind":"person","name":"moo"}"#
        let channel = try JSONDecoder().decode(Channel.self, from: Data(json.utf8))
        XCTAssertEqual(channel.hiddenLines, [])
    }

    func testRecipientSuggestionsMatchPartialNames() {
        let people = [Address(name: "Moo Sella", email: "moosella4@gmail.com"),
                      Address(name: "Bob Moore", email: "bob@x.com"),
                      Address(email: "jade@y.com"),
                      Address(name: "Tim", email: "timmoo@z.com")]
        XCTAssertEqual(RecipientCompletion.suggestions(for: "moo", from: people).map(\.email),
                       ["moosella4@gmail.com", "bob@x.com", "timmoo@z.com"])
        XCTAssertEqual(RecipientCompletion.suggestions(for: "moosella4@gmail.com, ja", from: people).map(\.email),
                       ["jade@y.com"])
        XCTAssertEqual(RecipientCompletion.suggestions(for: "moosella4@gmail.com, mo", from: people).map(\.email),
                       ["bob@x.com", "timmoo@z.com"])
        XCTAssertTrue(RecipientCompletion.suggestions(for: "jade@y.com, ", from: people).isEmpty)
    }

    func testRecipientCompletionReplacesOnlyTheTypedName() {
        let moo = Address(name: "Moo Sella", email: "moosella4@gmail.com")
        XCTAssertEqual(RecipientCompletion.complete("bob@x.com, mo", with: moo), "bob@x.com, moosella4@gmail.com, ")
        XCTAssertEqual(RecipientCompletion.complete("mo", with: moo), "moosella4@gmail.com, ")
    }

    func testNeverReturnsBlank() {
        XCTAssertEqual(QuoteStripper.strip("> only a quote"), "> only a quote")
    }

    func testHTMLDropsQuoteAndDecodesEntities() {
        let html = "<html><head><style>p{}</style></head><div>Tom &amp; Jerry&#39;s<br>next</div><div class=\"gmail_quote\">old</div></html>"
        XCTAssertEqual(HTMLText.plain(html, dropQuotes: true), "Tom & Jerry's\nnext")
    }

    func testTimelineExcludesPromotionsAndSocial() {
        XCTAssertTrue(thread([message()]).inTimeline)
        XCTAssertFalse(thread([message(labels: ["INBOX", "CATEGORY_PROMOTIONS"])]).inTimeline)
        XCTAssertFalse(thread([message(labels: ["INBOX", "CATEGORY_SOCIAL"])]).inTimeline)
    }

    func testPersonChannelMatchesCcEvenInPromotions() {
        var channel = Channel(kind: .person, name: "moo")
        channel.addresses = ["moosella4@gmail.com"]
        let cc = message(cc: ["moosella4@gmail.com"], labels: ["CATEGORY_PROMOTIONS"])
        XCTAssertTrue(thread([cc]).belongs(to: channel))
        XCTAssertFalse(thread([message()]).belongs(to: channel))
        XCTAssertFalse(thread([message(cc: ["moosella4@gmail.com"], labels: ["TRASH"])]).belongs(to: channel))
    }

    func testNewActivityIgnoresOwnAndReadMessages() {
        let checked = Date(timeIntervalSince1970: 100)
        let later = Date(timeIntervalSince1970: 200)
        XCTAssertTrue(thread([message(labels: ["UNREAD"], date: later)]).hasNewActivity(since: checked))
        XCTAssertFalse(thread([message(labels: [], date: later)]).hasNewActivity(since: checked))
        XCTAssertFalse(thread([message(labels: ["UNREAD", "SENT"], date: later)]).hasNewActivity(since: checked))
        XCTAssertFalse(thread([message(labels: ["UNREAD"], date: checked)]).hasNewActivity(since: checked))
    }

    func testReplyAllExcludesSelfAndKeepsCc() {
        let original = message(from: "a@x.com", to: ["me@gmail.com", "b@x.com"], cc: ["c@x.com"])
        let draft = Draft.reply(to: thread([original]), account: "me@gmail.com")
        XCTAssertEqual(draft.to, "a@x.com, b@x.com")
        XCTAssertEqual(draft.cc, "c@x.com")
        XCTAssertEqual(draft.subject, "Re: Plans")
        XCTAssertEqual(draft.inReplyTo, "<m1@mail>")
        XCTAssertTrue(draft.quoted.contains("> hi"))
    }

    func testReplyToOwnMessageGoesToOriginalRecipients() {
        let mine = message(from: "me@gmail.com", to: ["a@x.com"], labels: ["SENT"])
        XCTAssertEqual(Draft.reply(to: thread([mine]), account: "me@gmail.com").to, "a@x.com")
    }

    func testNewRecipientsAreDetected() {
        var draft = Draft.reply(to: thread([message(to: ["me@gmail.com"])]), account: "me@gmail.com")
        draft.cc = "new@x.com"
        XCTAssertEqual(draft.newRecipients(comparedTo: thread([message(to: ["me@gmail.com"])])).map(\.email), ["new@x.com"])
    }

    func testReplyQuoteDoesNotDoubleCRLFLines() {
        let original = message(to: ["me@gmail.com"], text: "one\r\ntwo")
        let draft = Draft.reply(to: thread([original]), account: "me@gmail.com")
        XCTAssertTrue(draft.quoted.hasSuffix("\n> one\n> two"))
    }

    func testReplyCarriesCollapsibleHTMLQuote() {
        var draft = Draft.reply(to: thread([message(to: ["me@gmail.com"], text: "a < b")]), account: "me@gmail.com")
        draft.body = "sounds good"
        XCTAssertTrue(draft.quotedHTML.contains("class=\"gmail_quote\""))
        XCTAssertTrue(draft.quotedHTML.contains("a &lt; b"))
        let raw = String(decoding: MIMEBuilder.build(draft, from: "me@gmail.com", boundary: "B"), as: UTF8.self)
        XCTAssertTrue(raw.contains("multipart/alternative; boundary=\"B-alt\""))
        XCTAssertTrue(raw.contains("Content-Type: text/plain"))
        XCTAssertTrue(raw.contains("Content-Type: text/html"))
        XCTAssertTrue(raw.hasSuffix("--B-alt--\r\n"))
    }

    func testMIMEPreventsHeaderInjection() {
        let draft = Draft(to: "a@x.com", subject: "Hi\r\nBcc: evil@x.com", body: "body")
        let raw = String(decoding: MIMEBuilder.build(draft, from: "me@gmail.com"), as: UTF8.self)
        XCTAssertFalse(raw.contains("\r\nBcc:"))
    }

    func testMIMEWithAttachmentRoundTrips() {
        let bytes = Data((0..<1000).map { UInt8($0 % 256) })
        var draft = Draft(to: "a@x.com", cc: "b@x.com", subject: "Résumé", body: "héllo")
        draft.attachments = [OutgoingAttachment(filename: "café.bin", mimeType: "application/octet-stream", data: bytes)]
        let raw = String(decoding: MIMEBuilder.build(draft, from: "me@gmail.com", boundary: "BOUND"), as: UTF8.self)

        XCTAssertTrue(raw.contains("Cc: b@x.com\r\n"))
        XCTAssertTrue(raw.contains("Subject: =?UTF-8?B?"))
        XCTAssertTrue(raw.contains("filename*=UTF-8''caf%C3%A9.bin"))
        XCTAssertTrue(raw.contains("multipart/mixed; boundary=\"BOUND\""))
        XCTAssertTrue(raw.hasSuffix("--BOUND--\r\n"))

        let parts = raw.components(separatedBy: "--BOUND")
        XCTAssertEqual(parts.count, 4)
        let encoded = parts[2].components(separatedBy: "\r\n\r\n")[1]
        XCTAssertEqual(Data(base64Encoded: encoded, options: .ignoreUnknownCharacters), bytes)
    }

    func testParsesNestedMultipartWithAttachment() throws {
        let json = """
        {"id":"t","historyId":"9","snippet":"a &amp; b","messages":[{"id":"m","threadId":"t","labelIds":["INBOX","UNREAD"],
        "internalDate":"1700000000000","payload":{"mimeType":"multipart/mixed","headers":[
        {"name":"From","value":"Moo <moosella4@gmail.com>"},{"name":"To","value":"me@gmail.com"},
        {"name":"Subject","value":"Trip"},{"name":"Message-ID","value":"<abc@mail>"}],
        "parts":[{"partId":"0","mimeType":"multipart/alternative","parts":[
        {"partId":"0.0","mimeType":"text/plain","body":{"data":"SGV5IQoKT24gTW9uLCBCb2Igd3JvdGU6Cj4gb2xk"}}]},
        {"partId":"1","mimeType":"application/pdf","filename":"map.pdf","body":{"attachmentId":"att","size":2048}}]}}]}
        """
        let thread = GmailParser.thread(try JSONDecoder().decode(ThreadPayload.self, from: Data(json.utf8)))
        let message = try XCTUnwrap(thread.messages.first)
        XCTAssertEqual(thread.snippet, "a & b")
        XCTAssertEqual(message.from, Address(name: "Moo", email: "moosella4@gmail.com"))
        XCTAssertEqual(message.chatText, "Hey!")
        XCTAssertEqual(message.attachments.map(\.filename), ["map.pdf"])
        XCTAssertTrue(message.isUnread)
    }

    func testQuotaErrorsAreRateLimits() {
        let quota = Data(#"{"error":{"message":"Quota exceeded for quota metric 'Total Query Cost'","errors":[{"reason":"rateLimitExceeded"}]}}"#.utf8)
        let denied = Data(#"{"error":{"message":"Insufficient Permission","errors":[{"reason":"insufficientPermissions"}]}}"#.utf8)
        XCTAssertTrue(GmailAPI.isRateLimit(status: 403, body: quota))
        XCTAssertTrue(GmailAPI.isRateLimit(status: 429, body: Data()))
        XCTAssertFalse(GmailAPI.isRateLimit(status: 403, body: denied))
    }

    func testChannelQueryCoversFromToAndCc() {
        var channel = Channel(kind: .person, name: "moo")
        channel.addresses = ["m@x.com"]
        XCTAssertEqual(channel.gmailQuery, "from:m@x.com OR to:m@x.com OR cc:m@x.com")
    }

    // MARK: History sync

    private func record(_ json: String) throws -> [HistoryRecord] {
        try JSONDecoder().decode([HistoryRecord].self, from: Data(json.utf8))
    }

    func testHistoryAppliesLabelChangesWithoutDownloading() throws {
        let cached = ["t1": thread([message(id: "m1", labels: ["INBOX", "UNREAD"])])]
        let records = try record(#"""
        [{"id": "9", "labelsRemoved": [{"message": {"id": "m1", "threadId": "t1"}, "labelIds": ["UNREAD", "INBOX"]}]}]
        """#)
        let plan = HistoryPlan(records: records, threads: cached)
        XCTAssertEqual(plan.threads["t1"]?.messages[0].labels, [])
        XCTAssertEqual(plan.threads["t1"]?.historyID, "9")
        XCTAssertTrue(plan.downloadFull.isEmpty && plan.downloadMetadata.isEmpty && plan.candidates.isEmpty)
    }

    func testHistorySortsNewMessagesByWhereTheyLanded() throws {
        var partial = thread([message(id: "m1")])
        partial.id = "search"
        partial.isPartial = true
        let cached = ["t1": thread([message(id: "m1")]), "search": partial]
        let records = try record(#"""
        [{"id": "9", "messagesAdded": [
            {"message": {"id": "a", "threadId": "t1", "labelIds": ["INBOX"]}},
            {"message": {"id": "b", "threadId": "search", "labelIds": ["INBOX"]}},
            {"message": {"id": "c", "threadId": "new", "labelIds": ["INBOX", "UNREAD"]}},
            {"message": {"id": "d", "threadId": "promo", "labelIds": ["INBOX", "CATEGORY_PROMOTIONS"]}},
            {"message": {"id": "e", "threadId": "spam", "labelIds": ["SPAM"]}}
        ]}]
        """#)
        let plan = HistoryPlan(records: records, threads: cached)
        XCTAssertEqual(plan.downloadFull, ["t1"])
        XCTAssertEqual(plan.downloadMetadata, ["search", "new"])
        XCTAssertEqual(plan.candidates, ["promo"])
    }

    func testHistoryDropsThreadWhenLastMessageIsDeleted() throws {
        let cached = ["t1": thread([message(id: "m1")])]
        let records = try record(#"[{"id": "9", "messagesDeleted": [{"message": {"id": "m1", "threadId": "t1"}}]}]"#)
        XCTAssertNil(HistoryPlan(records: records, threads: cached).threads["t1"])
    }

    func testOldThreadCacheStillDecodes() throws {
        let old = try JSONEncoder().encode(thread([message()]))
        var json = try JSONSerialization.jsonObject(with: old) as! [String: Any]
        json["partial"] = nil
        let decoded = try JSONDecoder().decode(MailThread.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(decoded.isPartial)
    }

    // MARK: Questions, projects and sent threads

    func testFindsQuestionSentences() {
        let text = "Hi Jade,\nAre you free Thursday? I booked the room. Can Sam come too?\n> Old question?"
        let found = QuestionFinder.ranges(in: text).map { String(text[$0]) }
        XCTAssertEqual(found, ["Are you free Thursday?", "Can Sam come too?", "> Old question?"])
    }

    func testQuestionInsideQuotesCounts() {
        let text = "She asked \"is it on?\" Then left."
        XCTAssertEqual(QuestionFinder.ranges(in: text).map { String(text[$0]) }, ["She asked \"is it on?\""])
    }

    func testUnansweredSentThreadIsInTimeline() {
        XCTAssertTrue(thread([message(labels: ["SENT"])]).inTimeline)
        // Answered and later archived: no longer in the timeline.
        XCTAssertFalse(thread([message(id: "a", labels: ["SENT"]), message(id: "b", from: "b@x.com", labels: [])]).inTimeline)
        XCTAssertFalse(thread([message(labels: ["SENT", "TRASH"])]).inTimeline)
    }

    func testProjectHoldsOnlyItsThreads() {
        var project = Channel(kind: .project, name: "dublin show")
        project.threadIDs = ["t1"]
        XCTAssertTrue(thread([message()]).belongs(to: project))
        project.threadIDs = []
        XCTAssertFalse(thread([message()]).belongs(to: project))
    }

    func testChannelSavedBeforeProjectsStillDecodes() throws {
        let json = #"{"id": "c1", "kind": "person", "name": "moo", "addresses": ["a@x.com"]}"#
        let channel = try JSONDecoder().decode(Channel.self, from: Data(json.utf8))
        XCTAssertEqual(channel.addresses, ["a@x.com"])
        XCTAssertTrue(channel.threadIDs.isEmpty)
    }

    func testHistoryFetchesThreadYouStarted() throws {
        let records = try record(#"[{"id": "9", "messagesAdded": [{"message": {"id": "s", "threadId": "mine", "labelIds": ["SENT"]}}]}]"#)
        XCTAssertEqual(HistoryPlan(records: records, threads: [:]).downloadMetadata, ["mine"])
    }
}
