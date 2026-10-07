import AppKit
import SwiftUI

struct InspectorView: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    let book: Book

    var body: some View {
        @Bindable var ui = ui
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                Menu { ContentsMenuItems(book: book) } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 15))
                        .frame(width: 40, height: 32)
                        .background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
                        .shadow(color: .black.opacity(0.04), radius: 1, y: 0.5)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help(book.contentsLabel).accessibilityLabel(book.contentsLabel)
                Spacer()
                IconButton(symbol: library.isCurrentSentenceBookmarked ? "bookmark.fill" : "bookmark",
                           label: library.isCurrentSentenceBookmarked ? "Remove Bookmark" : "Add Bookmark",
                           isActive: library.isCurrentSentenceBookmarked, size: 16) { library.toggleBookmark() }
                moreMenu
            }

            SegmentedTabs(selection: $ui.inspectorTab,
                          options: WindowUI.InspectorTab.allCases.map { ($0, $0.rawValue) })

            ScrollView {
                Group {
                    switch ui.inspectorTab {
                    case .content: ContentSettings(book: book)
                    case .audio: AudioSettings()
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, 14).padding(.top, 12)
        .background(ListeningStyle.panel.ignoresSafeArea())
    }

    private var moreMenu: some View {
        Menu {
            Button(library.isFavorite(book) ? "Remove from Favorites" : "Add to Favorites") {
                library.toggleFavorite(book)
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: book.sourcePath)])
            }
            Divider()
            Button("Hide Inspector") { ui.showsInspector = false }
            Divider()
            Button("Delete Book…", role: .destructive) { ui.pendingDelete = book }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15)).frame(width: 32, height: 32)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("More").accessibilityLabel("More options")
    }
}

private struct ContentSettings: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @AppStorage("readerFont") private var readerFont: ReaderFont = .serif
    @AppStorage("readerTextSize") private var textSize = ReaderDefaults.textSize
    @AppStorage("readerLineHeight") private var lineHeight = ReaderDefaults.lineHeight
    @AppStorage("readerTheme") private var theme: ReaderTheme = .auto
    let book: Book

    var body: some View {
        VStack(spacing: 12) {
            InspectorCard(title: "Text Options") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ForEach(ReaderTheme.allCases) { option in
                            PresetTile(isSelected: theme == option, label: "\(option.rawValue) theme") { theme = option } content: {
                                ThemeSwatch(theme: option, font: readerFont)
                            }
                        }
                    }
                    Text("Theme: \(theme.rawValue)").font(.caption).foregroundStyle(.secondary)
                }
                InspectorRow(label: "Font") {
                    Picker("Font", selection: $readerFont) {
                        ForEach(ReaderFont.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                InspectorRow(label: "Text Size") {
                    ValueStepper(label: "Text Size", value: textSize.formatted(),
                                 canDecrement: textSize > ReaderDefaults.textSizes.lowerBound,
                                 canIncrement: textSize < ReaderDefaults.textSizes.upperBound,
                                 decrement: { textSize = max(textSize - 1, ReaderDefaults.textSizes.lowerBound) },
                                 increment: { textSize = min(textSize + 1, ReaderDefaults.textSizes.upperBound) })
                }
                InspectorRow(label: "Line Height") {
                    ValueStepper(label: "Line Height", value: lineHeight.formatted(.number.precision(.fractionLength(1))),
                                 canDecrement: lineHeight > ReaderDefaults.lineHeights.lowerBound + 0.01,
                                 canIncrement: lineHeight < ReaderDefaults.lineHeights.upperBound - 0.01,
                                 decrement: { lineHeight = max((lineHeight * 10 - 1).rounded() / 10, ReaderDefaults.lineHeights.lowerBound) },
                                 increment: { lineHeight = min((lineHeight * 10 + 1).rounded() / 10, ReaderDefaults.lineHeights.upperBound) })
                }
                if readerFont != .serif || textSize != ReaderDefaults.textSize || lineHeight != ReaderDefaults.lineHeight || theme != .auto {
                    Button("Reset to Defaults") {
                        readerFont = .serif
                        textSize = ReaderDefaults.textSize
                        lineHeight = ReaderDefaults.lineHeight
                        theme = .auto
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            InspectorCard(title: "Playback") {
                InspectorRow(label: "Voice") {
                    Picker("Voice", selection: Binding(get: { book.voice }, set: { library.changeVoice($0) })) {
                        ForEach(library.voices, id: \.self) { Text(VoiceName.full($0)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .disabled(!library.worker.isReady)
                }
                InspectorRow(label: "Model") {
                    Picker("Model", selection: Binding(get: { library.worker.selectedModel }, set: { library.changeSpeechModel($0) })) {
                        ForEach(LocalSpeechModel.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .disabled(NarrationStatus.isBusy(library.worker))
                }
                InspectorRow(label: "Speed") {
                    ValueStepper(label: "Speed", value: SpeedMenu.label(library.speed),
                                 canDecrement: library.speed > 0.75 + 0.001, canIncrement: library.speed < 2 - 0.001,
                                 decrement: { library.changeSpeed(stepped(library.speed, by: -0.25)) },
                                 increment: { library.changeSpeed(stepped(library.speed, by: 0.25)) })
                }
                Button { ui.inspectorTab = .audio } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "slider.horizontal.3")
                        Text("More Audio Settings")
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
                    .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func stepped(_ speed: Float, by step: Float) -> Float {
        let snapped = (speed / 0.25).rounded(step > 0 ? .down : .up) * 0.25
        return snapped + step
    }
}

private struct PresetTile<Content: View>: View {
    let isSelected: Bool
    let label: String
    let action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(isSelected ? ListeningStyle.accent : .primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 0.5)
                }
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct ThemeSwatch: View {
    let theme: ReaderTheme
    let font: ReaderFont

    var body: some View {
        ZStack {
            if theme == .auto {
                HStack(spacing: 0) {
                    ReaderTheme.light.canvas
                    ReaderTheme.dark.canvas
                }
            } else {
                theme.canvas
            }
            Text("Aa")
                .font(.system(size: 15, weight: .medium, design: font.design))
                .foregroundStyle(swatchText)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .padding(4)
    }

    private var swatchText: Color {
        switch theme {
        case .auto: .gray
        case .light: .black
        case .sepia: theme.text
        case .dark: .white
        }
    }
}

private struct AudioSettings: View {
    @EnvironmentObject private var library: LibraryModel

    var body: some View {
        VStack(spacing: 12) {
            InspectorCard(title: "Speed") {
                HStack {
                    Text("Playback speed").font(.system(size: 13))
                    Spacer()
                    Text(SpeedMenu.label(library.speed)).font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: Binding(get: { Double(library.speed) }, set: { library.changeSpeed(Float($0)) }),
                       in: 0.75...2.0, step: 0.05)
                    .accessibilityLabel("Playback speed").accessibilityValue(SpeedMenu.label(library.speed))
                HStack {
                    Text("0.75×")
                    Spacer()
                    Button("Reset to 1×") { library.changeSpeed(1) }.buttonStyle(.link)
                    Spacer()
                    Text("2×")
                }
                .font(.caption).foregroundStyle(.secondary)
            }

            InspectorCard(title: "Sleep Timer") {
                Picker("Sleep timer", selection: Binding(get: { library.sleepMinutes ?? 0 },
                                                         set: { library.startSleepTimer(minutes: $0 == 0 ? nil : $0) })) {
                    Text("Off").tag(0)
                    Text("15 min").tag(15)
                    Text("30 min").tag(30)
                    Text("60 min").tag(60)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            NarrationSettings()
        }
    }
}
