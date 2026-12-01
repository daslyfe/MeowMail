import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @Environment(AppStore.self) private var store
    var thread: MailThread
    var onBack: (() -> Void)? = nil
    @State private var draft = Draft()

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
                            MessageRow(message: message, grouped: isGrouped(index))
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
            Composer(draft: $draft, thread: thread)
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
    @State private var showOriginal = false
    @State private var previewURL: URL?
    @State private var loadingAttachment: String?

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
        .quickLookPreview($previewURL)
    }

    private var canToggle: Bool { !message.isRichLayout && message.fullText != message.chatText }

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
            Text(LinkedText.make(showOriginal ? message.fullText : message.chatText))
                .font(.mono(Theme.body))
                .lineSpacing(Theme.body * 0.4)
                .tint(Theme.accent)
                .textSelection(.enabled)
        }
    }

    private var attachmentChips: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(message.attachments) { attachment in
                Button {
                    Task {
                        loadingAttachment = attachment.id
                        previewURL = await store.download(attachment: attachment, messageID: message.id)
                        loadingAttachment = nil
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(loadingAttachment == attachment.id ? "[..]" : ">>OPEN")
                        Text(attachment.filename).lineLimit(1).truncationMode(.middle)
                        Text(attachment.sizeText.uppercased()).foregroundStyle(Theme.muted)
                    }
                }
                .buttonStyle(.term(active: loadingAttachment == attachment.id))
                .accessibilityLabel("Open \(attachment.filename)")
            }
        }
        .padding(.top, 4)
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
    var onSent: () -> Void = {}

    @State private var showRecipients = false
    @State private var showFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isSending = false
    @State private var confirmNewPeople = false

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
                recipientField("TO", text: $draft.to)
                recipientField("CC", text: $draft.cc)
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

    private func recipientField(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Text(label).frame(width: 24, alignment: .leading)
            TextField("", text: text, prompt: Text("name@example.com, ...").foregroundStyle(Theme.muted))
                .termInput()
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
                #endif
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
