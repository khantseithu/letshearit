import AppKit
import SwiftUI

enum ListeningStyle {
    static let accent = Color(nsColor: .systemOrange)
    static let selection = Color(nsColor: .controlAccentColor)
    static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.115, green: 0.112, blue: 0.105, alpha: 1)
            : NSColor(calibratedRed: 0.985, green: 0.979, blue: 0.963, alpha: 1)
    })
    static let panel = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.135, green: 0.135, blue: 0.14, alpha: 1)
            : NSColor(calibratedRed: 0.975, green: 0.975, blue: 0.978, alpha: 1)
    })
    static let card = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.05)
            : NSColor(white: 0, alpha: 0.028)
    })
    static let control = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.09)
            : NSColor(white: 1, alpha: 1)
    })
}

/// Window-level layout state shared by the sidebar, reader, and inspector.
@MainActor @Observable
final class WindowUI {
    enum InspectorTab: String, CaseIterable { case content = "Content", audio = "Audio" }

    enum Route: Hashable { case library, nowPlaying }

    var route: Route = .library
    var showsSidebar = true
    var showsInspector = true
    var inspectorTab: InspectorTab = .content
    var filter: LibraryFilter = .all
    var playlistID: UUID?
    var sort: LibrarySort = .recentlyAdded
    var search = ""
    var wantsSearchFocus = false
    var pendingDelete: Book?
    /// The playlist being created (`nil` id) or edited in the playlist sheet.
    var editingPlaylist: Playlist?

    func openAudioSettings() {
        route = .nowPlaying
        inspectorTab = .audio
        showsInspector = true
    }

    func showLibrary(_ filter: LibraryFilter = .all, playlist: UUID? = nil) {
        route = .library
        self.filter = filter
        playlistID = playlist
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case recentlyAdded = "Recently Added", title = "Title", author = "Author", progress = "Progress"

    var id: Self { self }

    func sorted(_ books: [Book]) -> [Book] {
        switch self {
        case .recentlyAdded: books.sorted { $0.importedAt > $1.importedAt }
        case .title: books.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .author: books.sorted { ($0.author.isEmpty ? "\u{FFFF}" : $0.author).localizedStandardCompare($1.author.isEmpty ? "\u{FFFF}" : $1.author) == .orderedAscending }
        case .progress: books.sorted { $0.completion > $1.completion }
        }
    }
}

enum PlaylistSymbols {
    static let all = ["music.note.list", "laptopcomputer", "briefcase", "character.bubble", "person.crop.square",
                      "graduationcap", "lightbulb", "leaf", "heart.text.square", "star", "moon.stars", "globe"]
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "All Books", reading = "Reading", finished = "Finished", favorites = "Favorites"

    var id: Self { self }
    var symbol: String {
        switch self {
        case .all: "books.vertical"
        case .reading: "book"
        case .finished: "checkmark.circle"
        case .favorites: "heart"
        }
    }
}

enum ReaderFont: String, CaseIterable, Identifiable {
    case serif = "Serif", sans = "Sans Serif", rounded = "Rounded"

    var id: Self { self }
    var design: Font.Design {
        switch self {
        case .serif: .serif
        case .sans: .default
        case .rounded: .rounded
        }
    }
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case auto = "Auto", light = "Light", sepia = "Sepia", dark = "Dark"

    var id: Self { self }
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: nil
        case .light, .sepia: .light
        case .dark: .dark
        }
    }
    var canvas: Color {
        switch self {
        case .auto: ListeningStyle.canvas
        case .light: Color(red: 0.995, green: 0.993, blue: 0.985)
        case .sepia: Color(red: 0.961, green: 0.929, blue: 0.86)
        case .dark: Color(red: 0.115, green: 0.112, blue: 0.105)
        }
    }
    var text: Color {
        self == .sepia ? Color(red: 0.28, green: 0.2, blue: 0.12) : .primary
    }
}

enum ReaderDefaults {
    static let textSize = 19.0
    static let lineHeight = 1.6
    static let textSizes = 14.0...30.0
    static let lineHeights = 1.2...2.2
}

enum VoiceName {
    static func short(_ voice: String) -> String {
        switch voice {
        case "af_heart": "Heart"
        case "af_bella": "Bella"
        case "af_nicole": "Nicole"
        case "am_adam": "Adam"
        case "bf_emma": "Emma"
        case "chatterbox_default": "Default"
        default: "George"
        }
    }

    static func full(_ voice: String) -> String {
        switch voice {
        case "af_heart", "af_bella", "af_nicole", "am_adam": "\(short(voice)) · American"
        case "chatterbox_default": "Chatterbox · Default"
        default: "\(short(voice)) · British"
        }
    }
}

enum ListeningTime {
    static let wordsPerMinute = 160.0

    static func seconds(words: Int, speed: Float) -> TimeInterval {
        Double(words) / (wordsPerMinute / 60) / Double(max(speed, 0.1))
    }

    static func label(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = total / 60 % 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) { view.material = material }
}

struct BookCover: View {
    let path: String?
    var cornerRadius: CGFloat = 5

    var body: some View {
        Group {
            if let path, let image = NSImage(contentsOfFile: path) {
                Color.clear.overlay {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            } else {
                ZStack(alignment: .leading) {
                    Rectangle().fill(ListeningStyle.accent.opacity(0.14))
                    Rectangle().fill(ListeningStyle.accent.opacity(0.42)).frame(width: 3)
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(ListeningStyle.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
    }
}

/// A rounded panel used throughout the inspector.
struct InspectorCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ListeningStyle.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.05), lineWidth: 0.5)
        }
    }
}

struct InspectorRow<Control: View>: View {
    let label: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.primary.opacity(0.85))
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 30)
    }
}

/// A value followed by joined minus / plus buttons, as in the reference inspector.
struct ValueStepper: View {
    let label: String
    let value: String
    let canDecrement: Bool
    let canIncrement: Bool
    let decrement: () -> Void
    let increment: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(value)
                .font(.system(size: 13).monospacedDigit())
                .frame(minWidth: 30, alignment: .trailing)
            HStack(spacing: 0) {
                button("minus", action: decrement, enabled: canDecrement, name: "Decrease \(label)")
                Divider().frame(height: 16)
                button("plus", action: increment, enabled: canIncrement, name: "Increase \(label)")
            }
            .background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private func button(_ symbol: String, action: @escaping () -> Void, enabled: Bool, name: String) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 34, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(name)
    }
}

/// A full-width segmented control styled like the reference inspector tabs.
struct SegmentedTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let isSelected = selection == value
                Button { selection = value } label: {
                    Text(title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(ListeningStyle.control)
                                    .shadow(color: .black.opacity(0.08), radius: 1.5, y: 0.5)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .animation(.easeInOut(duration: 0.18), value: selection)
    }
}

/// The bordered sidebar toggle shown in the sidebar header and, when collapsed, beside the content.
struct SidebarToggle: View {
    @Environment(WindowUI.self) private var ui
    @State private var isHovered = false

    var body: some View {
        let isOpen = ui.showsSidebar
        Button { ui.showsSidebar.toggle() } label: {
            Image(systemName: "sidebar.left").font(.system(size: 13, weight: .regular))
            .foregroundStyle(.primary.opacity(0.75))
            .frame(width: 40, height: 28)
            .background(ListeningStyle.control.opacity(isHovered ? 1 : 0.85), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.06), radius: 1.5, y: 0.5)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isOpen ? "Hide Sidebar (⌃⌘S)" : "Show Sidebar (⌃⌘S)")
        .accessibilityLabel(isOpen ? "Hide Sidebar" : "Show Sidebar")
    }
}

/// A borderless square icon button used in headers and the player.
struct IconButton: View {
    let symbol: String
    let label: String
    var isActive = false
    var size: CGFloat = 15
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(isActive ? ListeningStyle.accent : .primary.opacity(0.8))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

extension Book {
    var completion: Double { completion(at: progress) }

    func completion(at sentence: Int) -> Double {
        min(max(Double(sentence) / Double(max(sentences.count - 1, 1)), 0), 1)
    }
    var isFinished: Bool { !sentences.isEmpty && progress >= sentences.count - 1 }
    var isInProgress: Bool { progress > 0 && !isFinished }

    func chapterIndex(for sentence: Int) -> Int? {
        chapterStarts.lastIndex(where: { $0 <= sentence })
    }

    func chapterRange(_ index: Int) -> Range<Int> {
        let starts = chapterStarts
        let end = index + 1 < starts.count ? starts[index + 1] : sentences.count
        return starts[index]..<max(end, starts[index])
    }

    var contentsLabel: String { format == "PDF" ? "Pages" : "Contents" }

    enum Status { case unread, reading, finished }
    var status: Status { isFinished ? .finished : progress > 0 ? .reading : .unread }

    /// "Chapter 3" / "Page 12" for the chapter containing `sentence`, plus that chapter's title.
    func chapterLabel(at sentence: Int) -> (number: String, title: String)? {
        guard let index = chapterIndex(for: sentence), chapters.indices.contains(index) else { return nil }
        return ("\(format == "PDF" ? "Page" : "Chapter") \(index + 1)", chapters[index].title)
    }
}
