import CoreText
import SwiftUI

// Meow Terminal design system: five colours (plus QUESTIONS, for message
// text only), one font, 1px lines, no rounded corners. Every colour and font in the app goes through `Theme` and
// `Font.mono`, so the user's choices in Settings restyle everything live.

@Observable
final class Palette {
    static let shared = Palette()

    enum Token: String, CaseIterable, Identifiable {
        case bg, text, accent, muted, border, question
        var id: String { rawValue }

        var label: String {
            switch self {
            case .bg: "BACKGROUND"
            case .text: "TEXT"
            case .accent: "ACCENT"
            case .muted: "MUTED"
            case .border: "BORDER"
            case .question: "QUESTIONS"
            }
        }

        var defaultHex: String {
            switch self {
            case .bg: "#000000"
            case .text: "#ffffff"
            case .accent: "#118ac1"
            case .muted: "#76787e"
            case .border: "#525252"
            case .question: "#39d353"
            }
        }
    }

    private var hex: [Token: String] = [:]

    private init() {
        for token in Token.allCases {
            hex[token] = UserDefaults.standard.string(forKey: key(token)) ?? token.defaultHex
        }
    }

    func color(_ token: Token) -> Color {
        Color(hex: hex[token] ?? token.defaultHex) ?? Color(hex: token.defaultHex)!
    }

    func binding(_ token: Token) -> Binding<Color> {
        Binding(get: { self.color(token) }, set: { self.set(token, $0) })
    }

    func set(_ token: Token, _ color: Color) {
        guard let value = color.hexString else { return }
        hex[token] = value
        UserDefaults.standard.set(value, forKey: key(token))
    }

    func reset() {
        for token in Token.allCases {
            hex[token] = token.defaultHex
            UserDefaults.standard.removeObject(forKey: key(token))
        }
    }

    private func key(_ token: Token) -> String { "colour.\(token.rawValue)" }
}

enum Theme {
    static var bg: Color { Palette.shared.color(.bg) }
    static var text: Color { Palette.shared.color(.text) }
    static var accent: Color { Palette.shared.color(.accent) }
    static var muted: Color { Palette.shared.color(.muted) }
    static var border: Color { Palette.shared.color(.border) }
    /// Sentences ending in `?` in message text. Not part of the five-colour design system; the user asked for it.
    static var question: Color { Palette.shared.color(.question) }

    /// ui-label: buttons, tabs, bars and most controls.
    static let label: CGFloat = 14
    /// ui-small: notes under a field.
    static let small: CGFloat = 13
    /// chat-body: message text and the editor.
    static let body: CGFloat = 16
}

extension Font {
    /// The user's chosen font (OpenDyslexic by default). Fonts with a bold
    /// file use it for `bold`; the rest ask SwiftUI for a heavier weight.
    static func mono(_ size: CGFloat = Theme.label, bold: Bool = false) -> Font {
        let settings = FontSettings.shared
        let face = settings.face
        let size = (size * settings.scale).rounded()
        if bold, let boldName = face.boldName {
            return Font.custom(boldName, fixedSize: size)
        }
        let font = Font.custom(face.name, fixedSize: size)
        return bold ? font.weight(.semibold) : font
    }
}

/// The font list from the design system's Font settings, in its order, plus
/// OpenDyslexic, which is this app's default.
enum MeowFont: String, CaseIterable, Identifiable {
    case hack, ibm3270, bigBlue, firaCode, vt323, shareTechMono, spaceMono, pressStart,
         silkscreen, pixelify, majorMono, openDyslexic,
         cherryBomb, dynaPuff, hachiMaruPop, mochiyPop, sniglet, pacifico

    static let defaultFont = MeowFont.openDyslexic

    var id: String { rawValue }

    var label: String {
        let base = switch self {
        case .hack: "HACK"
        case .ibm3270: "IBM 3270"
        case .bigBlue: "BIGBLUE TERMINAL"
        case .firaCode: "FIRA CODE"
        case .vt323: "VT323"
        case .shareTechMono: "SHARE TECH MONO"
        case .spaceMono: "SPACE MONO"
        case .pressStart: "PRESS START 2P"
        case .silkscreen: "SILKSCREEN"
        case .pixelify: "PIXELIFY SANS"
        case .majorMono: "MAJOR MONO DISPLAY"
        case .openDyslexic: "OPENDYSLEXIC"
        case .cherryBomb: "CHERRY BOMB ONE (CUTE)"
        case .dynaPuff: "DYNAPUFF (CUTE)"
        case .hachiMaruPop: "HACHI MARU POP (CUTE)"
        case .mochiyPop: "MOCHIY POP ONE (CUTE)"
        case .sniglet: "SNIGLET (CUTE)"
        case .pacifico: "PACIFICO (CUTE)"
        }
        return self == Self.defaultFont ? "\(base) (DEFAULT)" : base
    }

    /// PostScript name of the regular face.
    var name: String {
        switch self {
        case .hack: "Hack-Regular"
        case .ibm3270: "3270-Regular"
        case .bigBlue: "BigBlueTermPlusNFM"
        case .firaCode: "FiraCodeLight-Regular"
        case .vt323: "VT323-Regular"
        case .shareTechMono: "ShareTechMono-Regular"
        case .spaceMono: "SpaceMono-Regular"
        case .pressStart: "PressStart2P-Regular"
        case .silkscreen: "Silkscreen-Regular"
        case .pixelify: "PixelifySans-Regular"
        case .majorMono: "MajorMonoDisplay-Regular"
        case .openDyslexic: "OpenDyslexic-Regular"
        case .cherryBomb: "CherryBombOne-Regular"
        case .dynaPuff: "DynaPuff-Regular"
        case .hachiMaruPop: "HachiMaruPop-Regular"
        case .mochiyPop: "MochiyPopOne-Regular"
        case .sniglet: "Sniglet-Regular"
        case .pacifico: "Pacifico-Regular"
        }
    }

    /// PostScript name of the bold face, for the fonts that ship one.
    var boldName: String? {
        switch self {
        case .hack: "Hack-Bold"
        case .openDyslexic: "OpenDyslexic-Bold"
        default: nil
        }
    }

    /// Registers every bundled font file for this process.
    static func register() {
        let urls = ["ttf", "otf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
        guard !urls.isEmpty else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }
}

/// The font and size the whole app is set in, saved with the colours.
@Observable
final class FontSettings {
    static let shared = FontSettings()
    private static let key = "font.face"
    private static let sizeKey = "font.size"

    /// FONT SIZE is the message text size; every other size scales with it.
    static let sizeRange: ClosedRange<Double> = 9...32
    static let defaultSize = Double(Theme.body)

    private(set) var face: MeowFont
    private(set) var size: Double

    /// Multiplier applied to every size in the app.
    var scale: CGFloat { size / Self.defaultSize }

    private init() {
        face = UserDefaults.standard.string(forKey: Self.key).flatMap(MeowFont.init(rawValue:)) ?? MeowFont.defaultFont
        let saved = UserDefaults.standard.double(forKey: Self.sizeKey)
        size = saved == 0 ? Self.defaultSize : saved.clamped(to: Self.sizeRange)
    }

    func setSize(_ value: Double) {
        size = value.rounded().clamped(to: Self.sizeRange)
        UserDefaults.standard.set(size, forKey: Self.sizeKey)
    }

    func set(_ face: MeowFont) {
        self.face = face
        UserDefaults.standard.set(face.rawValue, forKey: Self.key)
    }

    /// Steps through the list, wrapping at both ends.
    func step(_ offset: Int) {
        let all = MeowFont.allCases
        let index = all.firstIndex(of: face) ?? 0
        set(all[(index + offset + all.count) % all.count])
    }

    func reset() {
        face = MeowFont.defaultFont
        size = Self.defaultSize
        UserDefaults.standard.removeObject(forKey: Self.key)
        UserDefaults.standard.removeObject(forKey: Self.sizeKey)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

extension Color {
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((number >> 16) & 0xFF) / 255,
                  green: Double((number >> 8) & 0xFF) / 255,
                  blue: Double(number & 0xFF) / 255)
    }

    var hexString: String? {
        let resolved = resolve(in: EnvironmentValues())
        func byte(_ channel: Float) -> Int { Int((min(max(channel, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(resolved.red), byte(resolved.green), byte(resolved.blue))
    }
}

// MARK: Components

/// A text-only action: `>>VERB` or a bracketed glyph. Hover is accent,
/// disabled is muted, `active` (something running) is accent.
struct TermButtonStyle: ButtonStyle {
    var active = false
    var size: CGFloat = Theme.label

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, active: active, size: size)
    }

    private struct Label: View {
        var configuration: Configuration
        var active: Bool
        var size: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.mono(size))
                .foregroundStyle(!isEnabled ? Theme.muted : (active || hovering || configuration.isPressed) ? Theme.accent : Theme.text)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

extension ButtonStyle where Self == TermButtonStyle {
    static var term: TermButtonStyle { TermButtonStyle() }
    static func term(active: Bool) -> TermButtonStyle { TermButtonStyle(active: active) }
}

/// A list row that inverts when selected (`text` fill, `bg` copy) and turns
/// accent on hover.
struct RowButtonStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, selected: selected)
    }

    private struct Row: View {
        var configuration: Configuration
        var selected: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.mono())
                .foregroundStyle(selected ? Theme.bg : (hovering || configuration.isPressed) ? Theme.accent : Theme.text)
                .background(selected ? Theme.text : .clear)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// A hairline box. Panes sit 8px apart inside a window padded 8px.
struct PaneModifier: ViewModifier {
    var focused = false

    func body(content: Content) -> some View {
        content
            .background(Theme.bg)
            .overlay(Rectangle().strokeBorder(focused ? Theme.accent : Theme.border, lineWidth: 1))
    }
}

extension View {
    func pane(focused: Bool = false) -> some View { modifier(PaneModifier(focused: focused)) }

    /// A 1px rule under a header or between list rows.
    func hairline(_ edge: VerticalEdge = .bottom) -> some View {
        overlay(alignment: edge == .bottom ? .bottom : .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    /// A bordered text input on `bg`.
    func termInput() -> some View {
        self
            .textFieldStyle(.plain)
            .font(.mono())
            .foregroundStyle(Theme.text)
            .padding(.vertical, 2)
            .padding(.horizontal, 6)
            .background(Theme.bg)
            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
    }
}

/// A pane's header row: title or tabs on the left, controls on the right.
struct PaneHeader<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading
                .font(.mono())
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 10) { trailing }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 10)
        .frame(minHeight: 22)
        .hairline()
    }
}

extension PaneHeader where Trailing == EmptyView {
    init(@ViewBuilder leading: () -> Leading) {
        self.leading = leading()
        self.trailing = EmptyView()
    }
}

/// `// TITLE` heading for a group of settings.
struct SectionTitle: View {
    var title: String

    var body: some View {
        Text("// \(title)")
            .font(.mono(bold: true))
            .tracking(Theme.label * 0.06)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A status prompt with a blinking cursor: `> AWAITING SIGNAL_`.
struct Prompt: View {
    var message: String
    var color: Color? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let visible = Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            (Text("> \(message)") + Text("_").foregroundColor(visible ? (color ?? Theme.text) : .clear))
                .font(.mono(15))
                .foregroundStyle(color ?? Theme.text)
        }
    }
}

/// A KEY:VALUE readout. `alert` is accent, `idle` is muted.
struct Readout: View {
    enum Tone { case ok, idle, alert }
    var text: String
    var tone: Tone = .ok

    var body: some View {
        Text(text)
            .font(.mono())
            .foregroundStyle(tone == .alert ? Theme.accent : tone == .idle ? Theme.muted : Theme.text)
    }
}

/// A plain-text warning line starting `! `.
struct Warning: View {
    var text: String

    var body: some View {
        Text("! \(text.uppercased())")
            .font(.mono())
            .foregroundStyle(Theme.accent)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension Date {
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    /// `HH:MM` today, `YESTERDAY`, else `NOV 2`.
    var chatStamp: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return Date.clock.string(from: self) }
        if calendar.isDateInYesterday(self) { return "YESTERDAY" }
        return formatted(.dateTime.month(.abbreviated).day()).uppercased()
    }

    /// `[NOV 2 21:04]` for a message line.
    var lineStamp: String {
        let time = Date.clock.string(from: self)
        if Calendar.current.isDateInToday(self) { return time }
        return "\(formatted(.dateTime.month(.abbreviated).day()).uppercased()) \(time)"
    }
}
