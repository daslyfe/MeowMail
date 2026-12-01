import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case mail, settings, help
    var id: String { rawValue }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var tab: AppTab = Self.initialTab

    /// Demo mode can open on a given tab (`-demoTab help`) for screenshots.
    private static var initialTab: AppTab {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-demo"), let index = args.firstIndex(of: "-demoTab"), index + 1 < args.count else { return .mail }
        return AppTab(rawValue: args[index + 1]) ?? .mail
    }

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            TopTabs(selection: $tab)
                .pane()
                .padding([.horizontal, .top], 8)
            Group {
                switch tab {
                case .mail:
                    if store.accounts.isEmpty {
                        SetupView()
                    } else {
                        #if os(macOS)
                        DesktopLayout()
                        #else
                        PhoneLayout()
                        #endif
                    }
                case .settings:
                    SettingsView().pane().padding(8)
                case .help:
                    HelpView().pane().padding(8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(.mono(15))
        .foregroundStyle(Theme.text)
        .background(Theme.bg.ignoresSafeArea())
        .alert("! SOMETHING WENT WRONG", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

struct SetupView: View {
    @Environment(AppStore.self) private var store

    private var trimmedID: String { store.clientID.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 12) {
            Prompt(message: "MEOWMAIL")
            if !GoogleConfig.isBuiltIn {
                Text("PASTE THE IOS OAUTH CLIENT ID FROM GOOGLE CLOUD, THEN CONNECT YOUR FIRST GMAIL ACCOUNT.")
                    .font(.mono(Theme.small))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("", text: $store.clientID,
                          prompt: Text("123456-ABC.APPS.GOOGLEUSERCONTENT.COM").foregroundStyle(Theme.muted))
                    .termInput()
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            Button(">>CONNECT GMAIL") {
                store.clientID = trimmedID
                Task { await store.addAccount() }
            }
            .buttonStyle(.term)
            .disabled(GoogleSignIn.redirectScheme(for: trimmedID) == nil)
        }
        .padding(12)
        .frame(maxWidth: 480)
        .overlay(Rectangle().strokeBorder(Theme.accent, lineWidth: 1))
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }
}

/// The window's top-level tabs: equal cells split by hairlines, the current one inverted.
struct TopTabs: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { index, tab in
                if index > 0 { Rectangle().fill(Theme.border).frame(width: 1) }
                Button { selection = tab } label: {
                    Text(tab.rawValue.uppercased())
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(RowButtonStyle(selected: selection == tab))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The settings page: recolour the app and change its font live, reset to
/// the defaults.
struct SettingsView: View {
    private let palette = Palette.shared
    private let fonts = FontSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader {
                Text("SETTINGS")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "COLOURS")
                    ForEach(Palette.Token.allCases) { token in
                        HStack(spacing: 12) {
                            Text(token.label).font(.mono())
                            Spacer()
                            ColorPicker(token.label, selection: palette.binding(token), supportsOpacity: false)
                                .labelsHidden()
                                .frame(width: 80, height: 22)
                                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
                        }
                    }
                    Button(">>RESET COLOURS") { palette.reset() }
                        .buttonStyle(.term)
                        .padding(.top, 4)

                    SectionTitle(title: "FONT")
                        .padding(.top, 12)
                    HStack(spacing: 12) {
                        Text("FONT").font(.mono())
                        Spacer()
                        FontPicker(fonts: fonts)
                    }
                    HStack(spacing: 12) {
                        Text("FONT SIZE").font(.mono())
                        Spacer()
                        FontSizeSlider(fonts: fonts)
                    }
                    Button(">>RESET FONT") { fonts.reset() }
                        .buttonStyle(.term)
                        .padding(.top, 4)
                }
                .padding(12)
                .padding(.bottom, 4)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
    }
}

/// Slider: a track plus a number box, kept in step. Double-tap the track to
/// reset to the default size.
struct FontSizeSlider: View {
    var fonts: FontSettings
    @State private var typed = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 6) {
            Slider(value: Binding(get: { fonts.size }, set: { fonts.setSize($0) }),
                   in: FontSettings.sizeRange, step: 1)
                .tint(Theme.text)
                .onTapGesture(count: 2) { fonts.setSize(FontSettings.defaultSize) }
                .accessibilityLabel("Font size")
            TextField("", text: $typed)
                .termInput()
                .multilineTextAlignment(.trailing)
                .frame(width: 64)
                .focused($editing)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .onSubmit(commit)
                .onChange(of: editing) { if !editing { commit() } }
                .accessibilityLabel("Font size")
        }
        .frame(maxWidth: 260)
        .onAppear { typed = String(Int(fonts.size)) }
        .onChange(of: fonts.size) { if !editing { typed = String(Int(fonts.size)) } }
    }

    private func commit() {
        if let value = Double(typed.trimmingCharacters(in: .whitespaces)) { fonts.setSize(value) }
        typed = String(Int(fonts.size))
    }
}

/// Picker: `[<]` menu `[>]`. The arrows wrap and apply at once.
struct FontPicker: View {
    var fonts: FontSettings

    var body: some View {
        HStack(spacing: 6) {
            Button("[<]") { fonts.step(-1) }
                .buttonStyle(.term)
                .accessibilityLabel("Previous font")
            Menu {
                ForEach(MeowFont.allCases) { face in
                    Button(face.label) { fonts.set(face) }
                }
            } label: {
                Text(fonts.face.label)
                    .font(.mono())
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Font")
            Button("[>]") { fonts.step(1) }
                .buttonStyle(.term)
                .accessibilityLabel("Next font")
        }
        .frame(maxWidth: 260)
    }
}

#if os(macOS)
struct DesktopLayout: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 8) {
            AccountRail().pane()
            ChannelSidebar { store.open(channel: $0) }
                .frame(width: 230)
                .pane()
            if let channel = store.selectedChannel {
                ThreadList(channel: channel) { store.open(thread: $0) }
                    .frame(width: 320)
                    .pane()
            }
            Group {
                if let id = store.selectedThreadID, let thread = store.thread(id) {
                    ChatView(thread: thread).id(id)
                } else {
                    Prompt(message: "SELECT A THREAD")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .pane()
        }
        .padding(8)
        .background(Theme.bg)
    }
}
#else
struct PhoneLayout: View {
    @Environment(AppStore.self) private var store
    @State private var path: [Route] = []

    enum Route: Hashable {
        case channel(String)
        case thread(String)
    }

    var body: some View {
        NavigationStack(path: $path) {
            HStack(spacing: 0) {
                AccountRail()
                    .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
                ChannelSidebar { id in
                    store.open(channel: id)
                    path.append(.channel(id))
                }
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                if store.isDemo, path.isEmpty, let id = store.selectedThreadID {
                    path = [.thread(id)]
                }
            }
            .navigationDestination(for: Route.self) { route in
                Group {
                    switch route {
                    case .channel(let id):
                        if let channel = store.selectedAccount?.channels.first(where: { $0.id == id }) {
                            ThreadList(channel: channel, onBack: back) { threadID in
                                store.open(thread: threadID)
                                path.append(.thread(threadID))
                            }
                        }
                    case .thread(let id):
                        if let thread = store.thread(id) {
                            ChatView(thread: thread, onBack: back)
                        }
                    }
                }
                .background(Theme.bg)
                .toolbar(.hidden, for: .navigationBar)
            }
        }
    }

    private func back() {
        if !path.isEmpty { path.removeLast() }
    }
}
#endif
