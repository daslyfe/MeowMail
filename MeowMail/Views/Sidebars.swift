import SwiftUI

struct AccountRail: View {
    @Environment(AppStore.self) private var store
    @State private var confirmRemove: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(store.accounts) { account in
                    Button { store.select(account: account.email) } label: { icon(account) }
                        .buttonStyle(RowButtonStyle(selected: account.email == store.selectedEmail))
                        .accessibilityLabel(account.email)
                        .contextMenu {
                            Button("REMOVE ACCOUNT", role: .destructive) { confirmRemove = account.email }
                        }
                }
                Button("[+]") { Task { await store.addAccount() } }
                    .buttonStyle(.term)
                    .frame(width: 40, height: 40)
                    .accessibilityLabel("Add Gmail account")
            }
            .padding(8)
        }
        .frame(width: 56)
        .background(Theme.bg)
        .confirmationDialog("REMOVE THIS ACCOUNT FROM MEOWMAIL?", isPresented: Binding(
            get: { confirmRemove != nil },
            set: { if !$0 { confirmRemove = nil } }
        ), titleVisibility: .visible) {
            Button(">>REMOVE", role: .destructive) {
                if let confirmRemove { store.removeAccount(confirmRemove) }
            }
        } message: {
            Text("YOUR GMAIL IS NOT CHANGED. THIS DEVICE'S CHANNELS AND PINS FOR IT ARE DELETED.")
        }
    }

    private func icon(_ account: Account) -> some View {
        Text(account.email.prefix(1).uppercased())
            .font(.mono(18, bold: true))
            .frame(width: 40, height: 40)
            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if account.needsReconnect {
                    Text("!").font(.mono()).foregroundStyle(Theme.accent).padding(.trailing, 3)
                } else if store.hasNewThreads(account) {
                    Text("*").font(.mono()).foregroundStyle(Theme.accent).padding(.trailing, 3)
                }
            }
    }
}

struct ChannelSidebar: View {
    @Environment(AppStore.self) private var store
    @State private var editing: Channel?
    @State private var composing = false
    @State private var dropTarget: String?
    var onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let account = store.selectedAccount {
                PaneHeader {
                    Text(account.email).truncationMode(.middle)
                } trailing: {
                    Button(">>NEW") { composing = true }
                        .buttonStyle(.term)
                        .accessibilityLabel("New email")
                }

                if account.needsReconnect {
                    VStack(alignment: .leading, spacing: 4) {
                        Warning(text: "SIGN-IN EXPIRED")
                        Button(">>RECONNECT") { Task { await store.addAccount() } }.buttonStyle(.term)
                    }
                    .padding(10)
                    .hairline()
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(account.channels.filter { $0.kind == .all }) { row($0, account: account) }
                        HStack {
                            SectionTitle(title: "PEOPLE")
                            Button("[+]") { editing = Channel(kind: .person, name: "") }
                                .buttonStyle(.term)
                                .accessibilityLabel("New channel")
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 12)
                        .padding(.bottom, 4)
                        ForEach(account.channels.filter { $0.kind == .person }) { row($0, account: account) }
                        HStack {
                            SectionTitle(title: "PROJECTS")
                            Button("[+]") { editing = Channel(kind: .project, name: "") }
                                .buttonStyle(.term)
                                .accessibilityLabel("New project")
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 12)
                        .padding(.bottom, 4)
                        ForEach(account.channels.filter { $0.kind == .project }) { channel in
                            row(channel, account: account)
                                .overlay {
                                    if dropTarget == channel.id {
                                        Rectangle().strokeBorder(Theme.accent, lineWidth: 1)
                                    }
                                }
                                .dropDestination(for: String.self) { ids, _ in
                                    for id in ids { store.addToProject(thread: id, project: channel.id) }
                                    return !ids.isEmpty
                                } isTargeted: { targeted in
                                    if targeted { dropTarget = channel.id } else if dropTarget == channel.id { dropTarget = nil }
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .sheet(item: $editing) { ChannelEditor(channel: $0) }
        .sheet(isPresented: $composing) { NewEmailView() }
    }

    private func row(_ channel: Channel, account: Account) -> some View {
        let count = store.newCount(channel, account: account.email)
        let selected = channel.id == store.selectedChannelID
        return Button { onSelect(channel.id) } label: {
            HStack(spacing: 8) {
                Text("# \(channel.name)")
                    .fontWeight(count > 0 ? .semibold : .regular)
                    .lineLimit(1)
                Spacer()
                if count > 0 {
                    Text("NEW:\(count > 99 ? "99+" : "\(count)")")
                        .foregroundStyle(selected ? Theme.bg : Theme.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(RowButtonStyle(selected: selected))
        .contextMenu {
            if channel.kind == .person {
                Button("EDIT CHANNEL") { editing = channel }
                Button("DELETE CHANNEL", role: .destructive) { store.deleteChannel(channel.id) }
            } else if channel.kind == .project {
                Button("RENAME PROJECT") { editing = channel }
                Button("DELETE PROJECT", role: .destructive) { store.deleteChannel(channel.id) }
            }
        }
    }
}

struct ChannelEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var channel: Channel
    @State private var addressText = ""
    @State private var filter = ""
    @State private var hiddenText = ""

    private var parsed: Set<String> { Set(Address.parseList(addressText).map(\.email)) }

    private var suggestions: [Address] {
        store.knownContacts
            .filter { !parsed.contains($0.email) }
            .filter { filter.isEmpty || $0.display.localizedCaseInsensitiveContains(filter) || $0.email.contains(filter.lowercased()) }
            .prefix(30)
            .map { $0 }
    }

    private var isProject: Bool { channel.kind == .project }

    private var canSave: Bool {
        !channel.name.trimmingCharacters(in: .whitespaces).isEmpty && (isProject || !parsed.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader {
                Text(channel.name.isEmpty ? (isProject ? "NEW PROJECT" : "NEW CHANNEL") : "# \(channel.name)")
            } trailing: {
                Button(">>CANCEL") { dismiss() }.buttonStyle(.term)
                Button(">>SAVE") {
                    if !isProject { channel.addresses = parsed }
                    channel.hiddenLines = hiddenText.components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    store.saveChannel(channel)
                    dismiss()
                }
                .buttonStyle(.term)
                .disabled(!canSave)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: isProject ? "PROJECT" : "CHANNEL")
                    TextField("", text: $channel.name, prompt: Text("NAME").foregroundStyle(Theme.muted))
                        .termInput()
                        .autocorrectionDisabled()
                    hiddenFields
                    if !isProject { addressFields }
                }
                .padding(12)
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .onAppear {
            addressText = channel.addresses.sorted().joined(separator: ", ")
            hiddenText = channel.hiddenLines.joined(separator: "\n")
        }
        #if os(macOS)
        .frame(width: 440, height: isProject ? 320 : 640)
        #endif
    }

    @ViewBuilder private var hiddenFields: some View {
                    SectionTitle(title: "HIDDEN LINES").padding(.top, 8)
                    TextField("", text: $hiddenText,
                              prompt: Text("PASTE A SIGNATURE. ONE LINE PER LINE.").foregroundStyle(Theme.muted),
                              axis: .vertical)
                        .lineLimit(3...8)
                        .termInput()
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    Text("LINES THAT MATCH ONE OF THESE EXACTLY ARE HIDDEN IN THIS CHANNEL. [+] SHOW QUOTED STILL SHOWS THEM.")
                        .font(.mono(Theme.small))
                        .foregroundStyle(Theme.muted)
    }

    @ViewBuilder private var addressFields: some View {
                    SectionTitle(title: "EMAIL ADDRESSES").padding(.top, 8)
                    TextField("", text: $addressText,
                              prompt: Text("name@example.com, other@example.com").foregroundStyle(Theme.muted),
                              axis: .vertical)
                        .termInput()
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        #endif
                    SectionTitle(title: "PEOPLE YOU'VE EMAILED").padding(.top, 8)
                    TextField("", text: $filter, prompt: Text("FILTER").foregroundStyle(Theme.muted))
                        .termInput()
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(suggestions, id: \.email) { person in
                            Button {
                                addressText = (Array(parsed).sorted() + [person.email]).joined(separator: ", ")
                                if channel.name.isEmpty { channel.name = person.firstName.lowercased() }
                            } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(person.display)
                                    Text(person.email).font(.mono(Theme.small)).foregroundStyle(Theme.muted)
                                }
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(RowButtonStyle(selected: false))
                        }
                    }
    }
}

struct ThreadList: View {
    @Environment(AppStore.self) private var store
    var channel: Channel
    var onBack: (() -> Void)? = nil
    var onOpen: (String) -> Void
    @State private var query = ""

    private var account: String { store.selectedEmail ?? "" }

    private var rows: [MailThread] {
        if let ids = store.searchResults {
            return ids.compactMap(store.thread)
        }
        return store.threads(in: channel, account: account)
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader {
                HStack(spacing: 10) {
                    if let onBack {
                        Button("[<]", action: onBack).buttonStyle(.term).accessibilityLabel("Back")
                    }
                    Text("# \(channel.name)")
                }
            } trailing: {
                if store.isSyncing {
                    Readout(text: "[..]", tone: .idle)
                } else {
                    Button("[R]") { Task { await store.sync() } }
                        .buttonStyle(.term)
                        .keyboardShortcut("r")
                        .help("REFRESH")
                        .accessibilityLabel("Refresh")
                }
            }
            HStack {
                TextField("", text: $query, prompt: Text("SEARCH GMAIL").foregroundStyle(Theme.muted))
                    .textFieldStyle(.plain)
                    .font(.mono())
                    .autocorrectionDisabled()
                    .onSubmit { store.search(query) }
                    .onChange(of: query) { _, value in
                        if value.isEmpty { store.clearSearch() }
                    }
                if store.isSearching {
                    Readout(text: "> SEARCHING...", tone: .alert)
                } else if let ids = store.searchResults {
                    Readout(text: "HITS:\(ids.count)", tone: .idle)
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 10)
            .frame(minHeight: 22)
            .hairline()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row($0) }
                }
            }
            .refreshable { await store.sync() }
            .overlay {
                if rows.isEmpty {
                    Prompt(message: emptyMessage)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }

    private var emptyMessage: String {
        if store.isSearching { return "SEARCHING" }
        if store.searchResults != nil { return "NO MATCHES" }
        if store.isSyncing { return "LOADING" }
        return channel.kind == .project ? "DRAG THREADS HERE" : "NO THREADS HERE YET"
    }

    private var projects: [Channel] {
        store.selectedAccount?.channels.filter { $0.kind == .project } ?? []
    }

    private func row(_ thread: MailThread) -> some View {
        let pinned = channel.pinned.contains(thread.id)
        let selected = thread.id == store.selectedThreadID
        let secondary = selected ? Theme.bg : Theme.muted
        return Button { onOpen(thread.id) } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    if thread.isUnread {
                        Text("*").foregroundStyle(selected ? Theme.bg : Theme.accent)
                    }
                    if pinned {
                        Text("[P]").foregroundStyle(selected ? Theme.bg : Theme.accent)
                    }
                    Text(thread.subject)
                        .fontWeight(thread.isUnread ? .semibold : .regular)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(thread.lastDate.chatStamp).foregroundStyle(secondary)
                }
                Text(senders(thread).uppercased()).foregroundStyle(secondary).lineLimit(1)
                HStack(spacing: 6) {
                    if thread.attachmentCount > 0 {
                        Text("FILES:\(thread.attachmentCount)").foregroundStyle(secondary)
                    }
                    Text(thread.snippet).foregroundStyle(secondary).lineLimit(1)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hairline()
        }
        .buttonStyle(RowButtonStyle(selected: selected))
        .draggable(thread.id)
        .contextMenu {
            Button(pinned ? "UNPIN" : "PIN TO TOP OF CHANNEL") {
                store.togglePin(thread: thread.id, channel: channel.id)
            }
            let available = projects.filter { !$0.threadIDs.contains(thread.id) }
            if !available.isEmpty {
                Menu("ADD TO PROJECT") {
                    ForEach(available) { project in
                        Button(project.name) { store.addToProject(thread: thread.id, project: project.id) }
                    }
                }
            }
            if channel.kind == .project {
                Button("REMOVE FROM PROJECT", role: .destructive) {
                    store.removeFromProject(thread: thread.id, project: channel.id)
                }
            }
        }
        .swipeActions {
            Button(pinned ? "UNPIN" : "PIN") { store.togglePin(thread: thread.id, channel: channel.id) }
        }
    }

    private func senders(_ thread: MailThread) -> String {
        var names: [String] = []
        for message in thread.messages {
            let name = message.isFromMe ? "You" : message.from.firstName
            if !names.contains(name) { names.append(name) }
        }
        return names.joined(separator: ", ")
    }
}
