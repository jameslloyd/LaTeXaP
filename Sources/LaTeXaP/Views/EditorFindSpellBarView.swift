import SwiftUI

@MainActor
private final class EditorFindSpellBarUIState: ObservableObject {
    @Published var showDictionaryPopover: Bool = false
}

public struct EditorFindSpellBarView: View {
    @ObservedObject var viewModel: DocumentViewModel
    @FocusState private var isFindFieldFocused: Bool
    @FocusState private var isReplaceFieldFocused: Bool
    @StateObject private var barUI = EditorFindSpellBarUIState()

    public init(viewModel: DocumentViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        if let mode = viewModel.editorBarMode {
            VStack(spacing: 0) {
                switch mode {
                case .find, .findAndReplace:
                    findAndReplaceContent(showReplace: mode == .findAndReplace)
                case .spellCheck:
                    spellCheckerContent
                }
                Divider()
            }
            .background(Color(NSColor.controlBackgroundColor).opacity(0.92))
            .onChange(of: viewModel.focusFindFieldTrigger) { _, _ in
                if viewModel.editorBarMode == .find || viewModel.editorBarMode == .findAndReplace {
                    DispatchQueue.main.async {
                        isFindFieldFocused = true
                    }
                }
            }
            .onAppear {
                if mode == .find || mode == .findAndReplace {
                    DispatchQueue.main.async {
                        isFindFieldFocused = true
                    }
                }
            }
            .onExitCommand {
                viewModel.closeEditorBar()
            }
        }
    }

    // MARK: - Find & Replace UI

    private func findAndReplaceContent(showReplace: Bool) -> some View {
        let bufferName = viewModel.activeEditorTarget.tabTitle(
            mainTexName: viewModel.mainTexFileName,
            mainBibName: viewModel.mainBibFileName
        )

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        viewModel.editorBarMode = showReplace ? .find : .findAndReplace
                    }
                } label: {
                    Image(systemName: showReplace ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(showReplace ? "Hide Replace row" : "Expand Replace row (⌥⌘F)")
                .accessibilityLabel(showReplace ? "Hide Replace row" : "Show Replace row")

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    TextField("Find in \(bufferName)...", text: $viewModel.findQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .focused($isFindFieldFocused)
                        .onSubmit {
                            viewModel.findNextMatch()
                        }
                        .accessibilityLabel("Find query")

                    if !viewModel.findQuery.isEmpty {
                        Button {
                            viewModel.findQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("Clear search query")
                        .accessibilityLabel("Clear search query")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(NSColor.textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            viewModel.findErrorMessage != nil
                                ? Color.red.opacity(0.75)
                                : Color.secondary.opacity(0.25),
                            lineWidth: 1
                        )
                )
                .frame(minWidth: 150, maxWidth: 280)

                // Match Case / Whole Word / Regex Option Pills
                HStack(spacing: 3) {
                    findOptionToggle(
                        label: "Aa",
                        isOn: Binding(
                            get: { viewModel.findOptions.caseSensitive },
                            set: { viewModel.findOptions.caseSensitive = $0 }
                        ),
                        help: "Match Case"
                    )

                    findOptionToggle(
                        label: "Word",
                        isOn: Binding(
                            get: { viewModel.findOptions.wholeWord },
                            set: { viewModel.findOptions.wholeWord = $0 }
                        ),
                        help: "Match Whole Word (LaTeX command & prose boundary aware)"
                    )

                    findOptionToggle(
                        label: ".*",
                        isOn: Binding(
                            get: { viewModel.findOptions.useRegex },
                            set: { viewModel.findOptions.useRegex = $0 }
                        ),
                        help: "Use Regular Expression (supports $1, $2 capture groups in Replace)"
                    )
                }

                // Match count status
                matchCountLabel

                HStack(spacing: 2) {
                    Button {
                        viewModel.findPreviousMatch()
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.findMatches.isEmpty)
                    .help("Previous Match (⌥⌘G)")
                    .accessibilityLabel("Previous Match")

                    Button {
                        viewModel.findNextMatch()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.findMatches.isEmpty)
                    .help("Next Match (⌘G / Return)")
                    .accessibilityLabel("Next Match")
                }

                Spacer(minLength: 4)

                Button {
                    viewModel.openSpellCheckerBar()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "textformat.abc")
                            .font(.system(size: 10.5))
                        Text(viewModel.effectiveSpellCheckLanguage.shortBadge)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Switch to \(viewModel.effectiveSpellCheckLanguage.displayName) Spell Checker (⇧⌘;)")

                closeButton
            }

            if showReplace {
                HStack(spacing: 6) {
                    Color.clear
                        .frame(width: 18, height: 1)

                    HStack(spacing: 5) {
                        Image(systemName: "arrow.2.squarepath")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        TextField("Replace with...", text: $viewModel.replaceQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .focused($isReplaceFieldFocused)
                            .onSubmit {
                                viewModel.replaceCurrentFindMatch()
                            }
                            .accessibilityLabel("Replacement text")

                        if !viewModel.replaceQuery.isEmpty {
                            Button {
                                viewModel.replaceQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .help("Clear replacement text")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(NSColor.textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                    .frame(minWidth: 150, maxWidth: 280)

                    Button("Replace") {
                        viewModel.replaceCurrentFindMatch()
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .disabled(viewModel.findMatches.isEmpty)
                    .help("Replace active match and advance to next")

                    Button("Replace All") {
                        viewModel.replaceAllFindMatches()
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.findMatches.isEmpty)
                    .help("Replace all matches in \(bufferName) (single Undo step)")

                    if let status = viewModel.findStatusMessage {
                        Text(status)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
            }

            if let regexErr = viewModel.findErrorMessage {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                    Text(regexErr)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
                .padding(.leading, 24)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var matchCountLabel: some View {
        if viewModel.findQuery.isEmpty {
            Text("Type to search")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize()
        } else if viewModel.findErrorMessage != nil {
            Text("Invalid Regex")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.red)
                .fixedSize()
        } else if viewModel.findMatches.isEmpty {
            Text("No matches")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
                .fixedSize()
        } else {
            let activeDisplay = (viewModel.activeFindMatchIndex ?? 0) + 1
            Text("\(activeDisplay) of \(viewModel.findMatches.count)")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private func findOptionToggle(label: String, isOn: Binding<Bool>, help: String) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(isOn.wrappedValue ? Color.accentColor.opacity(0.20) : Color.secondary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(isOn.wrappedValue ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(isOn.wrappedValue ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn.wrappedValue ? [.isSelected] : [])
    }

    // MARK: - UK English Spell Checker Bar UI

    private var spellCheckerContent: some View {
        let issues = viewModel.spellingIssues
        let activeIdx = viewModel.activeSpellingIssueIndex ?? 0
        let currentIssue: SpellingIssue? = (!issues.isEmpty && activeIdx >= 0 && activeIdx < issues.count)
            ? issues[activeIdx]
            : issues.first
        let dictionaryWordCount = viewModel.learnedSpellingWordsList.count + viewModel.ignoredSpellingWordsList.count

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "textformat.abc")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("Spell Checker")
                        .font(.system(size: 11.5, weight: .semibold))
                }

                Picker("Dictionary", selection: $viewModel.spellCheckLanguage) {
                    ForEach(SpellCheckLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 158)
                .help("Active spell check dictionary (or add '% !TEX spellcheck = en_US' at top of file)")

                if let magic = viewModel.magicSpellCheckDirective {
                    Text(
                        magic == .disabled
                            ? "% !TEX: Off"
                            : "% !TEX: \(viewModel.effectiveSpellCheckLanguage.shortBadge)"
                    )
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.teal.opacity(0.16))
                    .foregroundStyle(.teal)
                    .clipShape(Capsule())
                    .help("Overridden for this file by leading '% !TEX spellcheck = ...' directive")
                }

                Toggle("Live Check", isOn: $viewModel.proseSpellCheckEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11))
                    .help("Toggle live LaTeX-aware prose spell checking (⌥⌘;)")

                Button {
                    barUI.showDictionaryPopover.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "character.book.closed")
                            .font(.system(size: 10.5))
                        Text("Custom Words (\(dictionaryWordCount))")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Manage learned UK English dictionary words and ignored words")
                .popover(isPresented: $barUI.showDictionaryPopover, arrowEdge: .bottom) {
                    dictionaryManagerPopover
                }

                Spacer(minLength: 4)

                Button {
                    viewModel.openFindBar(withReplace: false, seedFromSelection: false)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5))
                        Text("Find")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Switch to Find & Replace (⌘F)")

                closeButton
            }

            if !viewModel.proseSpellCheckEnabled {
                HStack(spacing: 8) {
                    Text("\(viewModel.spellCheckLanguage.displayName) prose spellcheck is currently turned off.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Button("Enable \(viewModel.spellCheckLanguage.displayName)") {
                        viewModel.proseSpellCheckEnabled = true
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
            } else if let issue = currentIssue {
                let duplicateCount = issues.filter { $0.word == issue.word }.count
                let displayIndex = (issues.firstIndex(of: issue) ?? 0) + 1

                HStack(spacing: 6) {
                    HStack(spacing: 2) {
                        Button {
                            viewModel.selectPreviousSpellingIssue()
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Previous spelling issue")

                        Text("\(displayIndex)/\(issues.count)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 3)
                            .fixedSize()

                        Button {
                            viewModel.selectNextSpellingIssue()
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Next spelling issue")
                    }

                    Button {
                        viewModel.pendingEditorFocusRange = EditorFocusRangeRequest(
                            nsRange: issue.nsRange,
                            showFindPulse: true
                        )
                    } label: {
                        HStack(spacing: 4) {
                            Text("“\(issue.word)”")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.red)
                            Text("Ln \(issue.line)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.red.opacity(0.11))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Click to locate “\(issue.word)” on line \(issue.line)")

                    Image(systemName: "arrow.right")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)

                    if issue.suggestions.isEmpty {
                        Text("No UK suggestions")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(Array(issue.suggestions.prefix(4).enumerated()), id: \.offset) { idx, suggestion in
                                    if idx == 0 {
                                        Button(suggestion) {
                                            viewModel.applySpellingSuggestion(issue, replacement: suggestion)
                                        }
                                        .controlSize(.small)
                                        .buttonStyle(.borderedProminent)
                                        .help("Replace “\(issue.word)” with “\(suggestion)”")
                                    } else {
                                        Button(suggestion) {
                                            viewModel.applySpellingSuggestion(issue, replacement: suggestion)
                                        }
                                        .controlSize(.small)
                                        .buttonStyle(.bordered)
                                        .help("Replace “\(issue.word)” with “\(suggestion)”")
                                    }
                                }

                                if let top = issue.suggestions.first, duplicateCount > 1 {
                                    Button("All \(duplicateCount) → \(top)") {
                                        viewModel.replaceAllSpellingOccurrences(word: issue.word, with: top)
                                    }
                                    .controlSize(.small)
                                    .buttonStyle(.bordered)
                                    .help("Replace all \(duplicateCount) prose occurrences of “\(issue.word)” with “\(top)”")
                                }
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    Button("Ignore") {
                        viewModel.ignoreSpellingWord(issue.word)
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .help("Ignore “\(issue.word)”")

                    Button("+ Dictionary") {
                        viewModel.learnSpellingWord(issue.word)
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .help("Add “\(issue.word)” to your \(viewModel.spellCheckLanguage.displayName) custom dictionary")
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 12))
                    Text("No \(viewModel.spellCheckLanguage.displayName) spelling issues found in document prose (LaTeX commands & math masked).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var dictionaryManagerPopover: some View {
        let learned = viewModel.learnedSpellingWordsList
        let ignored = viewModel.ignoredSpellingWordsList

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("\(viewModel.spellCheckLanguage.displayName) Custom Words", systemImage: "character.book.closed")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
            }

            Divider()

            if learned.isEmpty && ignored.isEmpty {
                Text("Words you add with “+ Dictionary” or “Ignore” appear here so you can remove them at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if !learned.isEmpty {
                            Text("LEARNED DICTIONARY (\(learned.count))")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(learned, id: \.self) { word in
                                HStack {
                                    Text(word)
                                        .font(.system(size: 12, design: .monospaced))
                                    Spacer()
                                    Button("Remove") {
                                        viewModel.unlearnSpellingWord(word)
                                    }
                                    .controlSize(.mini)
                                }
                            }
                        }

                        if !ignored.isEmpty {
                            Text("IGNORED WORDS (\(ignored.count))")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(ignored, id: \.self) { word in
                                HStack {
                                    Text(word)
                                        .font(.system(size: 12, design: .monospaced))
                                    Spacer()
                                    Button("Remove") {
                                        viewModel.unignoreSpellingWord(word)
                                    }
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private var closeButton: some View {
        Button {
            viewModel.closeEditorBar()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Close Bar (Esc)")
        .accessibilityLabel("Close Editor Bar")
    }
}
