import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @Environment(AppStore.self) private var store
    var thread: MailThread
    var onBack: (() -> Void)? = nil
    @State private var draft = Draft()
    @State private var showFiles = false

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if thread.isPartial {
                            Readout(text: "[..] LOADING MESSAGES", tone: .idle)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                        ForEach(Array(thread.messages.enumerated()), id: \.element.id) { index, message in
                            MessageRow(message: message, grouped: isGrouped(index), hiddenLines: hiddenLines)
                                .id(message.id)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .onAppear { proxy.scrollTo(thread.messages.last?.id, anchor: .bottom) }
                .onChange(of: thread.messages.count) {
                    proxy.scrollTo(thread.messages.last?.id, anchor: .bottom)
                }
            }
            if showFiles && !threadFiles.isEmpty {
                ThreadFilesBox(files: threadFiles)
            }
            Composer(draft: $draft, thread: thread, showAttachments: $showFiles, fileCount: threadFiles.count)
        }
        .background(Theme.bg)
        .onAppear { resetDraft() }
        .onChange(of: thread.messages.count) { resetDraftIfEmpty() }
        .onChange(of: thread.isPartial) { refreshQuote() }
    }

    private var header: some View {
        PaneHeader {
            HStack(spacing: 10) {
                if let onBack {
                    Button("[<]", action: onBack).buttonStyle(.term).accessibilityLabel("Back")
                }
                Text(thread.subject).truncationMode(.tail)
            }
        } trailing: {
            Readout(text: "PPL:\(thread.participants.count) MSG:\(thread.messages.count)", tone: .idle)
        }
    }

    /// Lines the channel this thread was opened from hides, such as signatures.
    private var hiddenLines: [String] { store.selectedChannel?.hiddenLines ?? [] }

    /// Every attachment in the thread, oldest first, with who sent it.
    private var threadFiles: [ThreadFile] {
        thread.messages.flatMap { message in
            message.attachments.map { ThreadFile(attachment: $0, message: message) }
        }
    }

    private func isGrouped(_ index: Int) -> Bool {
        guard index > 0 else { return false }
        let previous = thread.messages[index - 1]
        let current = thread.messages[index]
        return previous.from.email == current.from.email
            && current.date.timeIntervalSince(previous.date) < 600
            && previous.to == current.to
            && previous.cc == current.cc
    }

    private func resetDraft() {
        draft = .reply(to: thread, account: store.selectedEmail ?? "")
    }

    /// A thread opened before its messages loaded has nothing to quote yet; fill
    /// the quote in once they arrive, keeping anything already typed.
    private func refreshQuote() {
        let fresh = Draft.reply(to: thread, account: store.selectedEmail ?? "")
        draft.quoted = fresh.quoted
        draft.quotedHTML = fresh.quotedHTML
        draft.inReplyTo = fresh.inReplyTo
        draft.references = fresh.references
        if draft.to.isEmpty { draft.to = fresh.to }
        if draft.cc.isEmpty { draft.cc = fresh.cc }
    }

    private func resetDraftIfEmpty() {
        if draft.body.isEmpty && draft.attachments.isEmpty { resetDraft() }
    }
}

private struct MessageRow: View {
    @Environment(AppStore.self) private var store
    var message: Message
    var grouped: Bool
    var hiddenLines: [String] = []
    @State private var showOriginal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !grouped { heading }
            content
            if !message.attachments.isEmpty { attachmentChips }
            if canToggle {
                Button(showOriginal ? "[-] HIDE QUOTED" : "[+] SHOW QUOTED") { showOriginal.toggle() }
                    .buttonStyle(.term)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.top, grouped ? 2 : 6)
        .padding(.bottom, 4)
        .overlay(alignment: .top) {
            if !grouped { Rectangle().fill(Theme.border).frame(height: 1) }
        }
    }

    private var chatText: String { LineFilter.apply(message.chatText, hiding: hiddenLines) }

    private var canToggle: Bool { !message.isRichLayout && message.fullText != chatText }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            (Text("[\(message.date.lineStamp)] ").foregroundColor(Theme.muted)
                + Text(message.isFromMe ? "YOU" : message.from.display.uppercased())
                    .fontWeight(.semibold)
                    .foregroundColor(message.isFromMe ? Theme.accent : Theme.text))
                .font(.mono(Theme.body))
            Text(recipients).font(.mono(Theme.small)).foregroundStyle(Theme.muted).lineLimit(2)
        }
    }

    private var recipients: String {
        let to = message.to.map(\.firstName).joined(separator: ", ")
        let cc = message.cc.map(\.firstName).joined(separator: ", ")
        return (cc.isEmpty ? "TO \(to)" : "TO \(to) // CC \(cc)").uppercased()
    }

    @ViewBuilder private var content: some View {
        if message.isRichLayout, let html = message.html {
            HTMLMessageView(html: html)
        } else {
            Text(LinkedText.make(showOriginal ? message.fullText : chatText))
                .font(.mono(Theme.body))
                .lineSpacing(Theme.body * 0.4)
                .tint(Theme.accent)
                .textSelection(.enabled)
        }
    }

    private var attachmentChips: some View {
        AttachmentList(files: message.attachments.map { ThreadFile(attachment: $0, message: message) },
                       showSender: false)
            .padding(.top, 4)
    }
}

struct ThreadFile: Identifiable {
    var attachment: AttachmentRef
    var message: Message
    var id: String { attachment.id }
}

/// The thread's files, docked above the composer, with filter and sort controls.
private struct ThreadFilesBox: View {
    var files: [ThreadFile]
    @State private var kind: FileKind = .all
    @State private var sender: String?
    @State private var search = ""
    @State private var sort: FileSort = .date
    @State private var ascending = false

    private var senders: [String] {
        var seen: Set<String> = []
        return files.compactMap { file in
            let name = senderName(file.message)
            return seen.insert(name).inserted ? name : nil
        }
    }

    private var shown: [ThreadFile] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = files.filter { file in
            (kind == .all || FileKind.of(file.attachment) == kind)
                && (sender == nil || senderName(file.message) == sender)
                && (query.isEmpty || file.attachment.filename.lowercased().contains(query))
        }
        let sorted = filtered.sorted { a, b in
            switch sort {
            case .date: a.message.date < b.message.date
            case .name: a.attachment.filename.localizedStandardCompare(b.attachment.filename) == .orderedAscending
            case .size: a.attachment.size < b.attachment.size
            case .from: senderName(a.message) < senderName(b.message)
            }
        }
        return ascending ? sorted : sorted.reversed()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("FILTER").foregroundStyle(Theme.muted)
                ForEach(FileKind.allCases) { option in
                    Button(option.label) { kind = option }
                        .buttonStyle(.term(active: kind == option))
                        .accessibilityLabel("Show \(option.label.lowercased())")
                }
                if senders.count > 1 { senderMenu }
            }
            .font(.mono())
            HStack(spacing: 10) {
                Text("SORT").foregroundStyle(Theme.muted)
                ForEach(FileSort.allCases) { option in
                    Button(option == sort ? "\(option.label)\(ascending ? "↑" : "↓")" : option.label) {
                        if sort == option { ascending.toggle() } else { sort = option; ascending = option.defaultAscending }
                    }
                    .buttonStyle(.term(active: sort == option))
                    .accessibilityLabel("Sort by \(option.label.lowercased())")
                }
            }
            .font(.mono())
            if files.count > 3 {
                TextField("", text: $search, prompt: Text("FIND A FILE").foregroundStyle(Theme.muted))
                    .termInput()
                    .autocorrectionDisabled()
            }
            ScrollView {
                if shown.isEmpty {
                    Readout(text: "NO FILES MATCH", tone: .idle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    AttachmentList(files: shown, showSender: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .hairline(.top)
    }

    private var senderMenu: some View {
        Menu {
            Button("EVERYONE") { sender = nil }
            ForEach(senders, id: \.self) { name in
                Button(name) { sender = name }
            }
        } label: {
            Text("FROM:\(sender ?? "ALL")")
                .font(.mono(Theme.label))
                .foregroundStyle(sender == nil ? Theme.text : Theme.accent)
                .lineLimit(1)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Filter by sender")
    }
}

private func senderName(_ message: Message) -> String {
    message.isFromMe ? "YOU" : message.from.firstName.uppercased()
}

private enum FileKind: CaseIterable, Identifiable {
    case all, images, docs, other
    var id: Self { self }

    var label: String {
        switch self {
        case .all: "ALL"
        case .images: "IMG"
        case .docs: "DOC"
        case .other: "OTHER"
        }
    }

    static func of(_ attachment: AttachmentRef) -> FileKind {
        let mime = attachment.mimeType.lowercased()
        let ext = URL(fileURLWithPath: attachment.filename).pathExtension.lowercased()
        if mime.hasPrefix("image/") { return .images }
        let docWords = ["pdf", "word", "text/", "spreadsheet", "excel", "presentation", "powerpoint", "rtf", "csv", "opendocument"]
        let docExts: Set = ["pdf", "doc", "docx", "txt", "md", "rtf", "csv", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "odt"]
        if docWords.contains(where: mime.contains) || docExts.contains(ext) { return .docs }
        return .other
    }
}

private enum FileSort: CaseIterable, Identifiable {
    case date, name, size, from
    var id: Self { self }

    var label: String {
        switch self {
        case .date: "DATE"
        case .name: "NAME"
        case .size: "SIZE"
        case .from: "FROM"
        }
    }

    /// Newest and biggest first; names A to Z.
    var defaultAscending: Bool { self == .name || self == .from }
}

/// `>>OPEN` rows that download an attachment and show it in Quick Look.
private struct AttachmentList: View {
    @Environment(AppStore.self) private var store
    var files: [ThreadFile]
    var showSender: Bool
    @State private var previewURL: URL?
    @State private var loading: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(files) { file in
                Button {
                    Task {
                        loading = file.id
                        previewURL = await store.download(attachment: file.attachment, messageID: file.message.id)
                        loading = nil
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(loading == file.id ? "[..]" : ">>OPEN")
                        Text(file.attachment.filename).lineLimit(1).truncationMode(.middle)
                        Text(file.attachment.sizeText.uppercased()).foregroundStyle(Theme.muted)
                        if showSender {
                            Text("// \(senderName(file.message)) \(file.message.date.chatStamp)")
                                .foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.term(active: loading == file.id))
                .accessibilityLabel("Open \(file.attachment.filename)")
            }
        }
        .quickLookPreview($previewURL)
    }
}

enum LinkedText {
    /// Colours questions and makes web addresses in plain text tappable.
    static func make(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        for range in QuestionFinder.ranges(in: text) {
            guard let start = AttributedString.Index(range.lowerBound, within: result),
                  let end = AttributedString.Index(range.upperBound, within: result) else { continue }
            result[start..<end].foregroundColor = Theme.question
        }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, let range = Range(match.range, in: text),
                  let start = AttributedString.Index(range.lowerBound, within: result),
                  let end = AttributedString.Index(range.upperBound, within: result) else { continue }
            result[start..<end].link = url
        }
        return result
    }
}

struct Composer: View {
    @Environment(AppStore.self) private var store
    @Binding var draft: Draft
    var thread: MailThread?
    var showAttachments: Binding<Bool>? = nil
    var fileCount = 0
    var onSent: () -> Void = {}

    @State private var showRecipients = false
    @State private var showFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isSending = false
    @State private var confirmNewPeople = false
    @State private var contacts: [Address] = []
    @FocusState private var focusedField: RecipientField?

    private enum RecipientField { case to, cc }

    private var isTooLarge: Bool { draft.attachmentBytes > Draft.attachmentLimit }

    private var canSend: Bool {
        !isSending && !isTooLarge && thread?.isPartial != true && !draft.toAddresses.isEmpty
            && !(draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.attachments.isEmpty)
    }

    private var newPeople: [Address] {
        guard let thread else { return [] }
        return draft.newRecipients(comparedTo: thread)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if thread != nil {
                Button("\(showRecipients ? "[-]" : "[+]") \(summary)") { showRecipients.toggle() }
                    .buttonStyle(.term)
                    .lineLimit(1)
                    .accessibilityLabel("Edit recipients")
            }
            if showRecipients || thread == nil {
                recipientField("TO", .to, text: $draft.to)
                recipientField("CC", .cc, text: $draft.cc)
            }
            if !draft.attachments.isEmpty { pendingAttachments }
            if isTooLarge {
                Warning(text: "ATTACHMENTS ARE OVER GMAIL'S 25 MB LIMIT")
            }
            TextField("", text: $draft.body,
                      prompt: Text(thread == nil ? "WRITE YOUR EMAIL" : "REPLY").foregroundStyle(Theme.muted),
                      axis: .vertical)
                .lineLimit(1...8)
                .termInput()
                .font(.mono(Theme.body))
            HStack(spacing: 16) {
                Button(">>FILE") { showFiles = true }
                    .buttonStyle(.term)
                    .accessibilityLabel("Attach file")
                PhotosPicker(">>PHOTO", selection: $photos, matching: .images)
                    .buttonStyle(.term)
                    .accessibilityLabel("Attach photo")
                Spacer()
                if let showAttachments, fileCount > 0 {
                    Button("\(showAttachments.wrappedValue ? "[-]" : "[+]") SHOW ATTACHMENTS (\(fileCount))") {
                        showAttachments.wrappedValue.toggle()
                    }
                    .buttonStyle(.term(active: showAttachments.wrappedValue))
                    .lineLimit(1)
                    .accessibilityLabel(showAttachments.wrappedValue ? "Hide attachments" : "Show \(fileCount) attachments")
                }
                Button(isSending ? ">>SENDING..." : ">>SEND") {
                    if newPeople.isEmpty { send() } else { confirmNewPeople = true }
                }
                .buttonStyle(.term(active: isSending))
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel("Send")
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Theme.bg)
        .hairline(.top)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls { addFile(url) }
        }
        .onChange(of: focusedField) { _, field in
            if field != nil && contacts.isEmpty { contacts = store.knownContacts }
        }
        .onChange(of: photos) { _, items in
            Task { await addPhotos(items) }
        }
        .confirmationDialog("ADD \(newPeople.map(\.email).joined(separator: ", "))?",
                            isPresented: $confirmNewPeople, titleVisibility: .visible) {
            Button(">>SEND") { send() }
        } message: {
            Text("THEY WILL BE ABLE TO READ THE EARLIER MESSAGES QUOTED IN THIS REPLY.")
        }
    }

    private var summary: String {
        let people = (draft.toAddresses + draft.ccAddresses).map(\.firstName).joined(separator: ", ")
        return "REPLY TO \(people.uppercased())"
    }

    private func recipientField(_ label: String, _ field: RecipientField, text: Binding<String>) -> some View {
        let suggestions = focusedField == field
            ? RecipientCompletion.suggestions(for: text.wrappedValue, from: contacts) : []
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(label).frame(width: 24, alignment: .leading)
                TextField("", text: text, prompt: Text("name or name@example.com, ...").foregroundStyle(Theme.muted))
                    .termInput()
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: field)
                    .onSubmit {
                        // Return picks the top suggestion and keeps typing in the same field.
                        if let first = suggestions.first {
                            text.wrappedValue = RecipientCompletion.complete(text.wrappedValue, with: first)
                            focusedField = field
                        }
                    }
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
            }
            ForEach(suggestions, id: \.email) { person in
                Button {
                    text.wrappedValue = RecipientCompletion.complete(text.wrappedValue, with: person)
                    focusedField = field
                } label: {
                    HStack(spacing: 8) {
                        Text(person.display).lineLimit(1)
                        if person.name != nil {
                            Text(person.email).font(.mono(Theme.small)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(RowButtonStyle(selected: false))
                .padding(.leading, 36)
                .accessibilityLabel("Add \(person.display)")
            }
        }
    }

    private var pendingAttachments: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(draft.attachments) { attachment in
                HStack(spacing: 8) {
                    Button("[X]") { draft.attachments.removeAll { $0.id == attachment.id } }
                        .buttonStyle(.term)
                        .accessibilityLabel("Remove \(attachment.filename)")
                    Text(attachment.filename).lineLimit(1).truncationMode(.middle)
                }
            }
        }
    }

    private func addFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            store.errorMessage = "COULD NOT READ \(url.lastPathComponent)"
            return
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        draft.attachments.append(OutgoingAttachment(filename: url.lastPathComponent, mimeType: mime, data: data))
    }

    private func addPhotos(_ items: [PhotosPickerItem]) async {
        for (index, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let type = item.supportedContentTypes.first ?? .jpeg
            let suffix = type.preferredFilenameExtension ?? "jpg"
            draft.attachments.append(OutgoingAttachment(filename: "photo-\(index + 1).\(suffix)",
                                                        mimeType: type.preferredMIMEType ?? "image/jpeg",
                                                        data: data))
        }
        photos = []
    }

    private func send() {
        isSending = true
        let outgoing = draft
        Task {
            let sent = await store.send(outgoing)
            isSending = false
            guard sent else { return }
            draft.body = ""
            draft.attachments = []
            if let thread {
                draft = .reply(to: store.thread(thread.id) ?? thread, account: store.selectedEmail ?? "")
            }
            onSent()
        }
    }
}

struct NewEmailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Draft()

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader {
                Text("NEW EMAIL")
            } trailing: {
                Button(">>CANCEL") { dismiss() }.buttonStyle(.term)
            }
            TextField("", text: $draft.subject, prompt: Text("SUBJECT").foregroundStyle(Theme.muted))
                .textFieldStyle(.plain)
                .font(.mono(Theme.body))
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .hairline()
            Spacer()
            Composer(draft: $draft, thread: nil) { dismiss() }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        #if os(macOS)
        .frame(width: 520, height: 420)
        #endif
    }
}
