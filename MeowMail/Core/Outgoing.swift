import Foundation

struct OutgoingAttachment: Identifiable, Hashable {
    var id = UUID()
    var filename: String
    var mimeType: String
    var data: Data
}

/// Suggests people you've emailed while a To or CC field is being typed.
enum RecipientCompletion {
    /// The partial name or address after the last comma.
    static func token(in field: String) -> String {
        let last = field.split(separator: ",", omittingEmptySubsequences: false).last ?? ""
        return last.trimmingCharacters(in: .whitespaces)
    }

    /// Contacts matching the token being typed, best first: a name or address
    /// that starts with it, then one with a word that starts with it, then any other match.
    static func suggestions(for field: String, from contacts: [Address], limit: Int = 5) -> [Address] {
        let typed = token(in: field).lowercased()
        guard !typed.isEmpty else { return [] }
        let chosen = Set(Address.parseList(field).map(\.email))
        func rank(_ person: Address) -> Int? {
            let name = person.name?.lowercased() ?? ""
            if name.hasPrefix(typed) || person.email.hasPrefix(typed) { return 0 }
            let separator: (Character) -> Bool = { !$0.isLetter && !$0.isNumber }
            let words = name.split(whereSeparator: separator) + person.email.split(whereSeparator: separator)
            if words.contains(where: { $0.hasPrefix(typed) }) { return 1 }
            if name.contains(typed) || person.email.contains(typed) { return 2 }
            return nil
        }
        var ranked: [(person: Address, rank: Int)] = []
        for person in contacts where !chosen.contains(person.email) {
            if let score = rank(person) { ranked.append((person, score)) }
        }
        ranked.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.person.display.lowercased() < b.person.display.lowercased()
        }
        return ranked.prefix(limit).map(\.person)
    }

    /// The field with the token being typed replaced by `person`, ready for the next name.
    static func complete(_ field: String, with person: Address) -> String {
        var parts = field.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        parts.removeLast()
        parts.removeAll { $0.isEmpty }
        return (parts + [person.email]).joined(separator: ", ") + ", "
    }
}

struct Draft: Hashable {
    var threadID: String?
    var to: String = ""
    var cc: String = ""
    var subject: String = ""
    var body: String = ""
    var inReplyTo: String?
    var references: String?
    var quoted: String = ""
    /// The same history as HTML, wrapped the way Gmail marks quotes so mail
    /// clients fold it away instead of showing the whole chain.
    var quotedHTML: String = ""
    var attachments: [OutgoingAttachment] = []

    static let attachmentLimit = 25 * 1024 * 1024

    var attachmentBytes: Int { attachments.reduce(0) { $0 + $1.data.count } }
    var toAddresses: [Address] { Address.parseList(to) }
    var ccAddresses: [Address] { Address.parseList(cc) }

    /// Reply-all to the latest message, leaving out the account's own address.
    static func reply(to thread: MailThread, account: String) -> Draft {
        guard let last = thread.messages.last else { return Draft(threadID: thread.id) }
        let me = account.lowercased()
        let primary = last.isFromMe ? last.to : [last.from] + last.to
        var seen: Set<String> = [me]
        let to = primary.filter { seen.insert($0.email).inserted }
        let cc = last.cc.filter { seen.insert($0.email).inserted }

        let subject = last.subject.lowercased().hasPrefix("re:") ? last.subject : "Re: \(last.subject)"
        let references = [last.references, last.messageIDHeader].compactMap { $0 }.joined(separator: " ")

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d, yyyy 'at' h:mm a"
        let sender = last.from.name.map { "\($0) <\(last.from.email)>" } ?? "<\(last.from.email)>"
        let attribution = "On \(formatter.string(from: last.date)) \(sender) wrote:"
        // Normalise CRLF first: splitting "\r\n" on .newlines yields an extra
        // empty line for every real one.
        let history = last.fullText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.isEmpty ? ">" : "> \($0)" }
            .joined(separator: "\n")
        let quoted = "\(attribution)\n\(history)"
        let previousHTML = last.html.map(HTMLQuote.bodyContent) ?? HTMLQuote.escape(last.fullText)
        let quotedHTML = """
        <div class="gmail_quote"><div dir="ltr" class="gmail_attr">\(HTMLQuote.escape(attribution))<br></div>\
        <blockquote class="gmail_quote" style="margin:0px 0px 0px 0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex">\
        \(previousHTML)</blockquote></div>
        """

        return Draft(threadID: thread.id,
                     to: to.map(\.email).joined(separator: ", "),
                     cc: cc.map(\.email).joined(separator: ", "),
                     subject: subject,
                     inReplyTo: last.messageIDHeader,
                     references: references.isEmpty ? nil : references,
                     quoted: quoted,
                     quotedHTML: quotedHTML)
    }

    /// Recipients who have not been on this thread before.
    func newRecipients(comparedTo thread: MailThread) -> [Address] {
        (toAddresses + ccAddresses).filter { !thread.participants.contains($0.email) }
    }
}

enum MIMEBuilder {
    static func build(_ draft: Draft, from: String, date: Date = Date(), boundary: String = "meowmail-\(UUID().uuidString)") -> Data {
        var headers: [String] = []
        func add(_ name: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            headers.append("\(name): \(sanitize(value))")
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"

        add("From", from)
        add("To", draft.toAddresses.map(\.email).joined(separator: ", "))
        add("Cc", draft.ccAddresses.map(\.email).joined(separator: ", "))
        add("Subject", encodeHeader(draft.subject))
        add("Date", formatter.string(from: date))
        add("In-Reply-To", draft.inReplyTo)
        add("References", draft.references)
        add("MIME-Version", "1.0")

        let text = draft.quoted.isEmpty ? draft.body : "\(draft.body)\n\n\(draft.quoted)"
        let plainPart = textPart("text/plain", text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r\n"))
        let bodyPart: String
        if draft.quotedHTML.isEmpty {
            bodyPart = plainPart
        } else {
            // A reply carries an HTML version too, so the quoted history sits
            // in a gmail_quote block that clients collapse.
            let html = "<div dir=\"ltr\">\(HTMLQuote.escape(draft.body))</div><br>\(draft.quotedHTML)"
            let alternative = "\(boundary)-alt"
            bodyPart = "Content-Type: multipart/alternative; boundary=\"\(alternative)\"\r\n\r\n"
                + "--\(alternative)\r\n\(plainPart)"
                + "--\(alternative)\r\n\(textPart("text/html", html))"
                + "--\(alternative)--\r\n"
        }

        var data = Data()
        if draft.attachments.isEmpty {
            data.append(Data((headers.joined(separator: "\r\n") + "\r\n").utf8))
            data.append(Data(bodyPart.utf8))
            return data
        }

        headers.append("Content-Type: multipart/mixed; boundary=\"\(boundary)\"")
        data.append(Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8))
        data.append(Data("--\(boundary)\r\n".utf8))
        data.append(Data(bodyPart.utf8))
        for attachment in draft.attachments {
            let part = """
            --\(boundary)\r
            Content-Type: \(sanitize(attachment.mimeType))\r
            Content-Transfer-Encoding: base64\r
            Content-Disposition: attachment; \(filenameParameter(attachment.filename))\r
            \r
            \(wrappedBase64(attachment.data))\r\n
            """
            data.append(Data(part.utf8))
        }
        data.append(Data("--\(boundary)--\r\n".utf8))
        return data
    }

    private static func textPart(_ type: String, _ text: String) -> String {
        "Content-Type: \(type); charset=\"UTF-8\"\r\nContent-Transfer-Encoding: base64\r\n\r\n"
            + wrappedBase64(Data(text.utf8)) + "\r\n"
    }

    /// Strips line breaks so user input can never inject extra headers.
    private static func sanitize(_ value: String) -> String {
        value.components(separatedBy: .newlines).joined(separator: " ")
    }

    private static func encodeHeader(_ value: String) -> String {
        let clean = sanitize(value)
        guard clean.unicodeScalars.contains(where: { !$0.isASCII }) else { return clean }
        return "=?UTF-8?B?\(Data(clean.utf8).base64EncodedString())?="
    }

    private static func filenameParameter(_ filename: String) -> String {
        let clean = sanitize(filename)
        if clean.unicodeScalars.allSatisfy(\.isASCII) {
            let escaped = clean.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "filename=\"\(escaped)\""
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encoded = clean.addingPercentEncoding(withAllowedCharacters: allowed) ?? "attachment"
        return "filename*=UTF-8''\(encoded)"
    }

    private static func wrappedBase64(_ data: Data) -> String {
        data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
    }
}

enum HTMLQuote {
    /// Escapes plain text for HTML, keeping its line breaks.
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    /// The part of an HTML message that belongs inside a quote: no document
    /// wrapper, head, styles or scripts.
    static func bodyContent(_ html: String) -> String {
        var text = html
        for pattern in ["(?is)<head\\b.*?</head\\s*>", "(?is)<(style|script|title)\\b.*?</\\1\\s*>",
                        "(?is)<!doctype[^>]*>", "(?is)</?(html|body)\\b[^>]*>"] {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
