import AppKit
import SwiftUI

private let heartColor = Color(nsColor: NoteColor.heart)
private let ink = Color(nsColor: NoteColor.ink)

/// A tiny picture of your screen; tap a corner to move the pad there.
private struct CornerPicker: View {
    @ObservedObject var settings: Settings

    private func alignment(_ corner: ScreenCorner) -> Alignment {
        switch corner {
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1.5)
            ForEach(ScreenCorner.allCases, id: \.rawValue) { corner in
                let selected = settings.corner == corner
                Button {
                    settings.corner = corner
                } label: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color(nsColor: Palette(theme: settings.theme, color: settings.lastColor).swatchFill) : Color.primary.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(selected ? Color(nsColor: Palette(theme: settings.theme, color: settings.lastColor).swatchEdge) : .clear, lineWidth: 1.5)
                        )
                        .overlay(
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(ink.opacity(selected ? 0.7 : 0))
                        )
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(corner.title)
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(corner))
            }
        }
        .frame(width: 124, height: 80)
    }
}

private struct FontChip: View {
    let style: FontStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text("Aa")
                    .font(Font(style.font(size: 19, bold: true) as CTFont))
                Text(style.label)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(selected ? heartColor.opacity(0.16) : Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(selected ? heartColor : .clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ThemeCard: View {
    let theme: Theme
    let color: NoteColor
    let dark: Bool
    let selected: Bool
    let action: () -> Void

    private var palette: Palette { Palette(theme: theme, color: color, dark: dark) }
    private var paper: Color { theme == .glass ? .clear : Color(nsColor: palette.background) }
    private var strip: Color { theme == .glass ? Color(nsColor: color.edge).opacity(0.5) : Color(nsColor: palette.strip) }
    private var ink: Color { Color(nsColor: theme == .glass ? (dark ? .white : NoteColor.ink) : palette.ink) }
    private var pop: Color { Color(nsColor: palette.pop) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .top) {
                    if theme == .glass {
                        LinearGradient(colors: [Color(nsColor: NoteColor.sky.edge), Color(nsColor: NoteColor.blush.edge)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(dark ? AnyShapeStyle(Color.black.opacity(0.45)) : AnyShapeStyle(.ultraThinMaterial))
                            .padding(6)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        strip.frame(height: 9)
                        HStack(spacing: 4) {
                            Circle().fill(pop).frame(width: 7, height: 7)
                            RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.55)).frame(width: 34, height: 4)
                        }.padding(.horizontal, 7)
                        HStack(spacing: 4) {
                            Circle().strokeBorder(ink.opacity(0.4), lineWidth: 1).frame(width: 7, height: 7)
                            RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.35)).frame(width: 26, height: 4)
                        }.padding(.horizontal, 7)
                        Spacer(minLength: 0)
                    }
                    .background(paper)
                    .overlay(alignment: .leading) {
                        if theme == .serious { Rectangle().fill(Color(nsColor: palette.line)).frame(width: 3) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if palette.isCute { FoldedCorner(color: Color(nsColor: color.edge)).frame(width: 12, height: 12) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: theme == .serious ? 6 : 8, style: .continuous))
                    .padding(theme == .glass ? 6 : 0)
                    if palette.isCute {
                        Rectangle().fill(Color(nsColor: color.edge).opacity(0.7)).frame(width: 30, height: 9)
                            .rotationEffect(.degrees(-3)).offset(y: -2)
                    }
                }
                .frame(height: 62)
                .rotationEffect(.degrees(palette.isCute ? -1.2 : 0))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? heartColor : Color.primary.opacity(0.12), lineWidth: selected ? 2 : 1)
                )
                Text(theme.label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(selected ? Color.primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The turned-up corner of a Cute sticky.
struct FoldedCorner: View {
    let color: Color
    var body: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: CGPoint(x: g.size.width, y: 0))
                p.addLine(to: CGPoint(x: 0, y: g.size.height))
                p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                p.closeSubpath()
            }
            .fill(Color.black.opacity(0.06))
            Path { p in
                p.move(to: CGPoint(x: g.size.width, y: 0))
                p.addLine(to: CGPoint(x: 0, y: g.size.height))
                p.addLine(to: CGPoint(x: 0, y: 0))
                p.closeSubpath()
            }
            .fill(color)
            .offset(x: g.size.width * 0, y: 0)
            .rotationEffect(.degrees(180), anchor: .center)
        }
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, look, tags, phone, shortcuts
    var id: String { rawValue }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .look: return "paintbrush"
        case .tags: return "tag"
        case .phone: return "iphone.gen3"
        case .shortcuts: return "keyboard"
        }
    }
}

/// Which settings tab is showing (so other parts of Peel can open a particular one).
final class SettingsNav: ObservableObject {
    @Published var tab: SettingsTab = .general
}

/// Settings › Phone: sync with Peel on Android over the Wi-Fi.
struct PhoneSettingsView: View {
    @ObservedObject var sync: PhoneSync
    @State private var on = false

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .kerning(0.6)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("sync with my phone over Wi-Fi").font(.system(size: 13, design: .rounded))
                    Spacer()
                    Toggle("", isOn: Binding(get: { sync.enabled }, set: { sync.setEnabled($0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                Text("Your notes stay on your devices — no account, no cloud. They sync when your phone and this Mac are on the same Wi-Fi.")
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let problem = sync.problem {
                    Text(problem).font(.system(size: 11.5, design: .rounded)).foregroundStyle(.orange)
                } else if sync.enabled, let address = sync.address {
                    Text("ready on \(address)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.tertiary)
                        .help("If your phone can't find this Mac, type this address into Peel on the phone.")
                }
            }

            if sync.enabled {
                VStack(alignment: .leading, spacing: 10) {
                    label("pair a phone")
                    if let request = sync.request {
                        // A phone wants to pair: show the code to compare.
                        VStack(spacing: 10) {
                            Text("📱 \(request.phoneName) wants to pair")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text(request.code)
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .kerning(2)
                            Text("Does your phone show the same code?")
                                .font(.system(size: 11.5, design: .rounded)).foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button("Not me") { sync.answer(false) }
                                Button("Pair") { sync.answer(true) }
                                    .keyboardShortcut(.defaultAction)
                                    .tint(heartColor)
                            }
                            .controlSize(.large)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(heartColor.opacity(0.08)))
                    } else {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "iphone.radiowaves.left.and.right").foregroundStyle(heartColor)
                            Text("Open Peel on your phone and tap **Pair with Mac**. A little window pops up here with a code to check — no need to open anything first.")
                                .font(.system(size: 12, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
                        Text("Stuck on “saying hello”? School and café Wi-Fi often stop devices from seeing each other — try a phone hotspot or home Wi-Fi.")
                            .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    label("paired phones")
                    if sync.phones.isEmpty {
                        Text("none yet").font(.system(size: 12, design: .rounded)).foregroundStyle(.secondary)
                    }
                    ForEach(sync.phones) { phone in
                        HStack(spacing: 10) {
                            Image(systemName: "iphone.gen3").foregroundStyle(heartColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(phone.name).font(.system(size: 13, weight: .semibold, design: .rounded))
                                Text(phone.lastSyncAt.map { "synced " + Self.relative.localizedString(for: $0, relativeTo: Date()) } ?? "not synced yet")
                                    .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Forget") { sync.forget(phone) }.controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                label("peel for android")
                Link(destination: PhoneSync.androidApp) {
                    Label("Get the app (APK)", systemImage: "arrow.down.circle")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                Text("Open the link on your phone, install, then tap Pair with Mac.")
                    .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var store: Store
    let tagActions: TagActions
    let sync: PhoneSync
    let isLoginEnabled: () -> Bool
    let toggleLogin: () -> Void
    @State private var login = false
    @ObservedObject var nav: SettingsNav
    private var tab: SettingsTab { nav.tab }

    private func bind<T>(_ path: ReferenceWritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { settings[keyPath: path] }, set: { settings[keyPath: path] = $0 })
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .kerning(0.6)
            content()
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 13, design: .rounded))
            Spacer(minLength: 8)
            content()
        }
    }

    /// One shortcut: what it does on the left, the keys as little caps on the right.
    private func shortcut(_ title: String, _ key: String) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 12.5, design: .rounded))
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(["⌃", "⌥", key], id: \.self) { cap in
                    Text(cap)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .frame(minWidth: 20, minHeight: 20)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                }
            }
            .foregroundStyle(.secondary)
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 22) {
            section("corner") {
                HStack(alignment: .top, spacing: 14) {
                    CornerPicker(settings: settings)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("tap the corner where your pad of notes should live")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Toggle("show the little tab", isOn: bind(\.showTab))
                            .font(.system(size: 13, design: .rounded))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                if settings.corner.systemActionInUse {
                    Text("macOS uses this corner too — switch it off in System Settings › Desktop & Dock › Hot Corners so they don't both pop up.")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            section("new notes") {
                row("colour") {
                    HStack(spacing: 5) {
                        ForEach(NoteColor.allCases) { color in
                            let selected = !settings.surpriseColors && settings.lastColor == color
                            Button {
                                settings.surpriseColors = false
                                settings.lastColor = color
                            } label: {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: Palette(theme: settings.theme, color: color).swatchFill))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(selected ? ink.opacity(0.75) : Color(nsColor: Palette(theme: settings.theme, color: color).swatchEdge), lineWidth: selected ? 2 : 1.5)
                                    )
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain)
                            .help(color.label)
                        }
                        Button {
                            settings.surpriseColors.toggle()
                        } label: {
                            Text("🎲")
                                .font(.system(size: 13))
                                .frame(width: 26, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(settings.surpriseColors ? heartColor.opacity(0.2) : Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(settings.surpriseColors ? heartColor : .clear, lineWidth: 1.5)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Surprise me — a different colour every time")
                    }
                }
                row("size") {
                    Picker("", selection: bind(\.noteSize)) {
                        ForEach(NoteSize.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 190)
                }
                row("stay on top of other windows") {
                    Toggle("", isOn: bind(\.pinNewNotes)).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }

            section("extras") {
                row("open peel when i log in") {
                    Toggle("", isOn: Binding(get: { login }, set: { _ in
                        toggleLogin()
                        login = isLoginEnabled()
                    })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }

        }
    }

    private var lookPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            section("theme") {
                HStack(spacing: 10) {
                    ForEach([Theme.sticky, .serious, .glass].filter { $0 != .glass || Theme.glassAvailable }) { theme in
                        ThemeCard(theme: theme, color: settings.lastColor, dark: settings.darkNotes, selected: settings.style == theme) {
                            settings.style = theme
                        }
                    }
                }
                row("dark notes") {
                    Toggle("", isOn: bind(\.darkNotes)).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                if settings.darkNotes && settings.style == .sticky {
                    row("dark look") {
                        Picker("", selection: bind(\.darkLook)) {
                            ForEach(DarkLook.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 170)
                    }
                }
            }

            section("look") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(FontStyle.allCases) { style in
                        FontChip(style: style, selected: settings.fontStyle == style) { settings.fontStyle = style }
                    }
                }
                row("paper") {
                    Picker("", selection: bind(\.paperPattern)) {
                        ForEach(PaperPattern.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 190)
                }
                row("format bar") {
                    Picker("", selection: bind(\.formatBar)) {
                        ForEach(FormatBarMode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 220)
                }
                row("text size") {
                    Picker("", selection: bind(\.textSize)) {
                        ForEach(TextSize.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 190)
                }
                row("see-through at rest") {
                    Slider(value: bind(\.restingOpacity), in: 0.35...1)
                        .controlSize(.small)
                        .frame(width: 130)
                    Text(settings.restingOpacity > 0.99 ? "off" : "\(Int((1 - settings.restingOpacity) * 100))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, alignment: .trailing)
                }
            }

        }
    }

    private func formatRow(_ title: String, _ keys: [String], _ how: String? = nil) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, design: .rounded))
                if let how { Text(how).font(.system(size: 10.5, design: .rounded)).foregroundStyle(.tertiary) }
            }
            Spacer(minLength: 8)
            keyCaps(keys)
        }
    }

    private func keyCaps(_ keys: [String]) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, cap in
                Text(cap)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .frame(minWidth: 20, minHeight: 20)
                    .padding(.horizontal, cap.count > 1 ? 4 : 0)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
            }
        }
        .foregroundStyle(.secondary)
    }

    private var shortcutsPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            section("from anywhere") {
                VStack(spacing: 7) {
                    shortcut("New note", "N")
                    shortcut("Note from what you copied", "V")
                    shortcut("Clip the web page you're on", "C")
                    shortcut("Screenshot onto a note", "S")
                }
                HStack(spacing: 6) {
                    Image(systemName: "hand.point.up.left").font(.system(size: 10, weight: .semibold))
                    Text("or drag links, text and pictures onto the corner pad").font(.system(size: 11, design: .rounded))
                }
                .foregroundStyle(.secondary)
            }
            section("while writing") {
                VStack(spacing: 8) {
                    formatRow("Bold", ["⌘", "B"], "on the word you're in, or what you select")
                    formatRow("Highlight", ["⇧", "⌘", "H"], "same — or the highlighter on the format bar")
                    formatRow("Italic", ["⌘", "I"])
                    formatRow("Underline", ["⌘", "U"])
                    formatRow("Strikethrough", ["⇧", "⌘", "X"])
                    formatRow("Checklist", ["⇧", "⌘", "L"], "or type [] and a space")
                    formatRow("Bullet list", ["-", "space"])
                    formatRow("Indent a list item", ["tab"], "⇧ tab to bring it back")
                    formatRow("Next table cell", ["tab"], "return adds a row")
                    formatRow("Copy for Docs", ["⇧", "⌘", "C"])
                    formatRow("Keep on top", ["⇧", "⌘", "P"])
                }
                Text("right-click a note for everything else: tables, dividers, headings, colours, sharing")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var tagsPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("tap a tag to rename it, change its colour or emoji, or delete it")
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(.secondary)
            TagEditorView(settings: settings, store: store, noteID: nil, actions: tagActions, onDone: nil, width: nil)
                .padding(.horizontal, -12)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { item in
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { nav.tab = item }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.icon).font(.system(size: 14, weight: .medium))
                            Text(item.label).font(.system(size: 11, weight: .semibold, design: .rounded))
                        }
                        .frame(width: 70, height: 46)
                        .foregroundStyle(tab == item ? heartColor : Color.secondary)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(tab == item ? heartColor.opacity(0.12) : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 30)
            .padding(.bottom, 8)
            Divider()
            ScrollView {
                Group {
                    switch tab {
                    case .general: general
                    case .look: lookPage
                    case .tags: tagsPage
                    case .phone: PhoneSettingsView(sync: sync)
                    case .shortcuts: shortcutsPage
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: SettingsWindowController.size.width, height: SettingsWindowController.size.height)
        .onAppear { login = isLoginEnabled() }
    }
}

final class SettingsWindowController {
    static let size = NSSize(width: 420, height: 540)

    let window: NSWindow
    let hosting: NSHostingView<SettingsView>
    let nav = SettingsNav()

    init(app: AppDelegate) {
        let nav = self.nav
        hosting = NSHostingView(rootView: SettingsView(
            settings: app.settings,
            store: app.store,
            tagActions: app.tagActions(for: nil),
            sync: app.phoneSync,
            isLoginEnabled: { app.isLoginEnabled },
            toggleLogin: { app.toggleLoginItem() },
            nav: nav
        ))
        let size = Self.size
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Peel Settings"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.level = .floating
        window.contentView = hosting
        window.setContentSize(size)
        window.center()
        if Stealth { window.alphaValue = 0 }
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { nav.tab = tab }
        if Stealth {
            window.orderFrontRegardless()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }
}
