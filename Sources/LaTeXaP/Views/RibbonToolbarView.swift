import AppKit
import SwiftUI

public enum WorkspaceRibbonTab: String, CaseIterable, Identifiable, Sendable {
    case home = "Home"
    case insert = "Insert"
    case design = "Design"
    case review = "Review & GitHub"
    case view = "View"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .home: return "house"
        case .insert: return "plus.square.on.square"
        case .design: return "paintbrush"
        case .review: return "checkmark.shield"
        case .view: return "sidebar.squares.left"
        }
    }
}

public struct RibbonToolbarView: View {
    @ObservedObject var viewModel: DocumentViewModel
    @Binding var selectedTab: WorkspaceRibbonTab
    @Binding var isCollapsed: Bool
    @Binding var showEditorFontPopover: Bool
    @Binding var showPaperBudgetPopover: Bool
    var onOpenPaperWizard: () -> Void
    var onExportSubmissionBundle: () -> Void

    public init(
        viewModel: DocumentViewModel,
        selectedTab: Binding<WorkspaceRibbonTab>,
        isCollapsed: Binding<Bool>,
        showEditorFontPopover: Binding<Bool>,
        showPaperBudgetPopover: Binding<Bool>,
        onOpenPaperWizard: @escaping () -> Void,
        onExportSubmissionBundle: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self._selectedTab = selectedTab
        self._isCollapsed = isCollapsed
        self._showEditorFontPopover = showEditorFontPopover
        self._showPaperBudgetPopover = showPaperBudgetPopover
        self.onOpenPaperWizard = onOpenPaperWizard
        self.onExportSubmissionBundle = onExportSubmissionBundle
    }

    public var body: some View {
        VStack(spacing: 0) {
            ribbonTabStrip

            if !isCollapsed {
                Divider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 10) {
                        switch selectedTab {
                        case .home:
                            homeTabGroups
                        case .insert:
                            insertTabGroups
                        case .design:
                            designTabGroups
                        case .review:
                            reviewTabGroups
                        case .view:
                            viewTabGroups
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 5)
                }
                .background(Color(NSColor.controlBackgroundColor).opacity(0.55))
            }
        }
        .background(Color(NSColor.windowBackgroundColor))
    }

    // MARK: - Tab Strip

    private var ribbonTabStrip: some View {
        HStack(spacing: 2) {
            ForEach(WorkspaceRibbonTab.allCases) { tab in
                let isActive = (selectedTab == tab) && !isCollapsed
                Button {
                    if selectedTab == tab {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            isCollapsed.toggle()
                        }
                    } else {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            selectedTab = tab
                            isCollapsed = false
                        }
                    }
                } label: {
                    VStack(spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: tab.iconName)
                                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? Color.accentColor : .secondary)
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                                .foregroundStyle(isActive ? .primary : .secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 5)

                        Capsule()
                            .fill(isActive ? Color.accentColor : Color.clear)
                            .frame(height: 2.5)
                            .padding(.horizontal, 6)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(tab.rawValue) Ribbon Tab (click active tab to collapse/expand)")
                .accessibilityLabel("\(tab.rawValue) tab")
                .accessibilityAddTraits(isActive ? [.isSelected] : [])
            }

            Spacer(minLength: 8)

            if let repo = viewModel.activeRepo {
                let syncVisual = gitSyncBadgeMeta(for: viewModel.gitSyncState)
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selectedTab = .review
                        isCollapsed = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: syncVisual.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(syncVisual.color)
                        Text(viewModel.activeProject.map { "\(repo.repoName) / \($0.displayName)" } ?? repo.fullName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Active GitHub Repository & Project — click to open Review & GitHub tab")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isCollapsed.toggle()
                }
            } label: {
                Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(isCollapsed ? "Expand Ribbon Bar" : "Collapse Ribbon Bar")
            .accessibilityLabel(isCollapsed ? "Expand Ribbon Bar" : "Collapse Ribbon Bar")
        }
        .padding(.horizontal, 10)
        .padding(.top, 2)
    }

    // MARK: - 1. Home Tab

    @ViewBuilder
    private var homeTabGroups: some View {
        RibbonSectionGroup(title: "File") {
            Menu {
                Button {
                    viewModel.createNewBlankDocument()
                } label: {
                    Label("New Blank Document", systemImage: "doc")
                }

                Button {
                    onOpenPaperWizard()
                } label: {
                    Label("Academic Paper Setup Wizard...", systemImage: "wand.and.stars")
                }

                Divider()

                Menu("New from Starter Template") {
                    ForEach(LaTeXCatalog.templates) { template in
                        Button(template.name) {
                            viewModel.loadTemplate(template)
                        }
                    }
                }
            } label: {
                RibbonButtonLabel(
                    title: "New",
                    systemImage: "doc.badge.plus",
                    hasDropdownChevron: true
                )
            } primaryAction: {
                viewModel.createNewBlankDocument()
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Create a new blank document (⌘N) or open menu for templates & wizard")

            RibbonActionButton(
                title: "Open",
                systemImage: "folder",
                help: "Open an existing .tex file (⌘O)"
            ) {
                viewModel.openTexFile()
            }

            RibbonActionButton(
                title: viewModel.activeRepo != nil && viewModel.activeProject != nil ? "Save & Sync" : "Save",
                systemImage: "square.and.arrow.down",
                badgeText: viewModel.hasUnsavedBufferEdits ? "•" : nil,
                badgeColor: .orange,
                help: viewModel.activeRepo != nil && viewModel.activeProject != nil
                    ? "Save & Commit active project to GitHub (⌘S)"
                    : "Save .tex document (⌘S)"
            ) {
                viewModel.saveDocument()
            }

            Menu {
                Button {
                    viewModel.exportPDF()
                } label: {
                    Label("Export PDF...", systemImage: "doc.richtext")
                }

                Button {
                    onExportSubmissionBundle()
                } label: {
                    Label("Export Submission Bundle (.zip)...", systemImage: "archivebox")
                }
            } label: {
                RibbonButtonLabel(
                    title: viewModel.isExportingSubmissionBundle ? "Exporting..." : "Export",
                    systemImage: "arrow.up.doc",
                    hasDropdownChevron: true
                )
            } primaryAction: {
                viewModel.exportPDF()
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Export compiled PDF (⇧⌘E) or clean Submission Bundle .zip (⌥⇧⌘E)")
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "Typeset") {
            RibbonActionButton(
                title: "Compile",
                systemImage: "play.fill",
                isProminent: true,
                help: "Run full Tectonic LaTeX3 compilation now (⌘B)"
            ) {
                Task { await viewModel.compileNow(forceFull: true) }
            }

            RibbonActionButton(
                title: viewModel.autoCompileEnabled ? "Auto: ON" : "Auto: OFF",
                systemImage: viewModel.autoCompileEnabled ? "bolt.fill" : "bolt.slash",
                isActive: viewModel.autoCompileEnabled,
                activeTint: .green,
                help: "Toggle automatic live PDF compilation while typing"
            ) {
                viewModel.autoCompileEnabled.toggle()
            }

            RibbonActionButton(
                title: "Fast Draft",
                systemImage: "gauge.with.dots.needle.67percent",
                isActive: viewModel.fastDraftModeEnabled,
                activeTint: .orange,
                help: "Fast Draft Mode: injects [draft] to skip heavy figure rendering while typing"
            ) {
                viewModel.fastDraftModeEnabled.toggle()
            }

            RibbonActionButton(
                title: "Sync PDF",
                systemImage: "arrow.left.and.right.square",
                help: "Forward SyncTeX: Jump PDF preview to the current editor line (⇧⌘J)"
            ) {
                viewModel.triggerForwardSync()
            }

            RibbonActionButton(
                title: "Follow Cursor",
                systemImage: "scope",
                isActive: viewModel.autoSyncPDFToCursorEnabled,
                activeTint: .teal,
                help: "Auto-SyncTeX: Automatically jump the PDF preview to follow editor cursor movements (⌥⌘J)"
            ) {
                viewModel.autoSyncPDFToCursorEnabled.toggle()
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "Quick Insert") {
            RibbonActionButton(
                title: "Cite",
                systemImage: "quote.bubble",
                isActive: viewModel.showCitationPickerPopover,
                help: "Open Quick Citation Picker & CrossRef Lookup (⇧⌘K)"
            ) {
                viewModel.showCitationPickerPopover.toggle()
            }
            .popover(isPresented: $viewModel.showCitationPickerPopover, arrowEdge: .bottom) {
                CitationPickerPopoverView(viewModel: viewModel)
            }

            RibbonActionButton(
                title: "Figure",
                systemImage: "photo.badge.plus",
                help: "Insert single or side-by-side figure into relative figures/ folder"
            ) {
                viewModel.pendingDroppedFigureURL = nil
                viewModel.showFigureAssistantSheet = true
            }

            RibbonActionButton(
                title: "Math & Tables",
                systemImage: "function",
                help: "Open Visual Math Palette, Matrix Builder, Table Grid & Chart Builder"
            ) {
                viewModel.showVisualToolsSheet = true
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "Editing") {
            RibbonActionButton(
                title: "Find",
                systemImage: "magnifyingglass",
                isActive: viewModel.editorBarMode == .find,
                help: "Find text or Regular Expression in the active editor buffer (⌘F)"
            ) {
                if viewModel.editorBarMode == .find {
                    viewModel.closeEditorBar()
                } else {
                    viewModel.openFindBar(withReplace: false)
                }
            }

            RibbonActionButton(
                title: "Replace",
                systemImage: "arrow.2.squarepath",
                isActive: viewModel.editorBarMode == .findAndReplace,
                help: "Find and Replace text or Regular Expression in the active editor buffer (⌥⌘F)"
            ) {
                if viewModel.editorBarMode == .findAndReplace {
                    viewModel.closeEditorBar()
                } else {
                    viewModel.openFindBar(withReplace: true)
                }
            }

            RibbonActionButton(
                title: "Comment %",
                systemImage: "percent",
                help: "Toggle % Line Comment on active line or selection (⌘/)"
            ) {
                viewModel.performEditorCommand(.toggleComment)
            }

            RibbonActionButton(
                title: "Spelling (\(viewModel.effectiveSpellCheckLanguage.shortBadge))",
                systemImage: "textformat.abc",
                isActive: viewModel.editorBarMode == .spellCheck,
                badgeText: (viewModel.proseSpellCheckEnabled && !viewModel.spellingIssues.isEmpty)
                    ? "\(viewModel.spellingIssues.count)"
                    : nil,
                badgeColor: .orange,
                help: "Open \(viewModel.effectiveSpellCheckLanguage.displayName) Spell Checker bar in the editor pane (⇧⌘;)"
            ) {
                if viewModel.editorBarMode == .spellCheck {
                    viewModel.closeEditorBar()
                } else {
                    viewModel.openSpellCheckerBar()
                }
            }
        }
    }

    // MARK: - 2. Insert Tab

    @ViewBuilder
    private var insertTabGroups: some View {
        RibbonSectionGroup(title: "Mathematics & Data") {
            RibbonActionButton(
                title: "Math Palette",
                systemImage: "function",
                help: "Open Math Symbols & Equation Templates"
            ) {
                viewModel.visualToolTab = 0
                viewModel.showVisualToolsSheet = true
            }

            RibbonActionButton(
                title: "Matrix",
                systemImage: "square.grid.3x3",
                help: "Open Interactive Matrix Builder (pmatrix, bmatrix, vmatrix)"
            ) {
                viewModel.visualToolTab = 1
                viewModel.showVisualToolsSheet = true
            }

            RibbonActionButton(
                title: "Table Grid",
                systemImage: "tablecells",
                help: "Open 2D Spreadsheet & CSV Booktabs Table Editor"
            ) {
                viewModel.visualToolTab = 2
                viewModel.showVisualToolsSheet = true
            }

            RibbonActionButton(
                title: "Chart",
                systemImage: "chart.xyaxis.line",
                help: "Open pgfplots Line, Bar & Scatter Chart Builder"
            ) {
                viewModel.visualToolTab = 3
                viewModel.showVisualToolsSheet = true
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "Media & Citations") {
            RibbonActionButton(
                title: "Figure",
                systemImage: "photo.badge.plus",
                help: "Open Figure Assistant to stage and insert PNG/JPG/PDF figures"
            ) {
                viewModel.pendingDroppedFigureURL = nil
                viewModel.showFigureAssistantSheet = true
            }

            RibbonActionButton(
                title: "Citation",
                systemImage: "quote.bubble",
                isActive: viewModel.showCitationPickerPopover,
                help: "Insert citation or search CrossRef / DOI / arXiv (⇧⌘K)"
            ) {
                viewModel.showCitationPickerPopover.toggle()
            }
            .popover(isPresented: $viewModel.showCitationPickerPopover, arrowEdge: .bottom) {
                CitationPickerPopoverView(viewModel: viewModel)
            }

            RibbonActionButton(
                title: "New .bib",
                systemImage: "doc.badge.plus",
                help: "Add a structured BibTeX entry to references.bib"
            ) {
                viewModel.openNewBibEntrySheet()
            }

            RibbonActionButton(
                title: "Import .bib",
                systemImage: "tray.and.arrow.down",
                help: "Import entries from an external .bib file"
            ) {
                viewModel.importBibFileViaPanel()
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "Structure & LaTeX3") {
            RibbonActionButton(
                title: "Paper Wizard",
                systemImage: "wand.and.stars",
                help: "Configure a new APA, IEEE, ACM, MLA, Thesis, or Lab Report (⇧⌘N)"
            ) {
                onOpenPaperWizard()
            }

            Menu {
                Button("\\section{...}") {
                    viewModel.insertTextAtCaret("\\section{Section Title}\n")
                }
                Button("\\subsection{...}") {
                    viewModel.insertTextAtCaret("\\subsection{Subsection Title}\n")
                }
                Divider()
                Button("Numbered Equation (\\begin{equation})") {
                    viewModel.insertTextAtCaret("\\begin{equation}\n  E = mc^2 \\label{eq:sample}\n\\end{equation}\n")
                }
                Button("Multi-Line Aligned Equations (\\begin{align})") {
                    viewModel.insertTextAtCaret("\\begin{align}\n  f(x) &= (x + 1)^2 \\\\\n       &= x^2 + 2x + 1\n\\end{align}\n")
                }
                Divider()
                Button("LaTeX3 Block (\\ExplSyntaxOn ... \\ExplSyntaxOff)") {
                    viewModel.insertTextAtCaret("\\ExplSyntaxOn\n\n\\ExplSyntaxOff\n", backtrackOffset: 16)
                }
            } label: {
                RibbonButtonLabel(
                    title: "Blocks",
                    systemImage: "curlybraces",
                    hasDropdownChevron: true
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Insert common LaTeX sections, multi-line equations, or expl3 blocks")

            RibbonActionButton(
                title: "Packages",
                systemImage: "shippingbox",
                help: "Browse & insert CTAN packages in the sidebar"
            ) {
                viewModel.showSidebar = true
                viewModel.selectedSidebarTab = SidebarTab.packages.rawValue
            }

            RibbonActionButton(
                title: "Snippets",
                systemImage: "curlybraces.square",
                help: "Browse LaTeX3 (expl3 / xparse) snippets in the sidebar"
            ) {
                viewModel.showSidebar = true
                viewModel.selectedSidebarTab = SidebarTab.snippets.rawValue
            }
        }
    }

    // MARK: - 3. Design Tab

    @ViewBuilder
    private var designTabGroups: some View {
        RibbonSectionGroup(title: "Document Typography") {
            RibbonActionButton(
                title: "Font Manager",
                systemImage: "textformat",
                help: "Manage custom & system fonts and apply XeTeX fontspec roles (⇧⌘F)"
            ) {
                viewModel.showFontManagerSheet = true
            }

            RibbonActionButton(
                title: "Import Font",
                systemImage: "plus.rectangle.on.folder",
                help: "Import a local .ttf, .otf, or .ttc font file"
            ) {
                viewModel.openImportFontPanel()
            }

            Menu {
                ForEach(LaTeXCatalog.ctanFontPresets) { preset in
                    Button("\(preset.name) (\(preset.classification))") {
                        viewModel.applyCTANFontPreset(preset)
                    }
                }
            } label: {
                RibbonButtonLabel(
                    title: "CTAN Fonts",
                    systemImage: "character.book.closed",
                    hasDropdownChevron: true
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Apply a one-click CTAN document font package to your preamble")

            Menu {
                ForEach(BibliographyStylePreset.allCases) { style in
                    Button(style.displayName) {
                        viewModel.applyBibliographyStyle(style)
                    }
                }
            } label: {
                RibbonButtonLabel(
                    title: "Bib Style",
                    systemImage: "books.vertical",
                    hasDropdownChevron: true
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Switch document bibliography style (APA, IEEE, ACM, MLA, Chicago, Nature)")

            RibbonActionButton(
                title: "\\emph→\\textit",
                systemImage: "italic",
                isActive: viewModel.isEmphAliasToTextitEnabled,
                help: "Toggle \\let\\emph\\textit alias in document preamble"
            ) {
                viewModel.toggleEmphToTextitAlias(!viewModel.isEmphAliasToTextitEnabled)
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "Editor Appearance") {
            RibbonActionButton(
                title: "\(String(format: "%.0f", viewModel.editorFontSize))pt Font",
                systemImage: "textformat.size",
                isActive: showEditorFontPopover,
                help: "Choose code editor font family, size, and theme preview"
            ) {
                showEditorFontPopover.toggle()
            }
            .popover(isPresented: $showEditorFontPopover, arrowEdge: .bottom) {
                EditorFontPopoverView(viewModel: viewModel)
            }

            Menu {
                Section("Light Themes") {
                    ForEach(EditorTheme.lightThemes) { theme in
                        Button {
                            viewModel.editorTheme = theme
                        } label: {
                            HStack {
                                Label(theme.displayName, systemImage: theme.iconName)
                                if viewModel.editorTheme == theme {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Section("Dark Themes") {
                    ForEach(EditorTheme.darkThemes) { theme in
                        Button {
                            viewModel.editorTheme = theme
                        } label: {
                            HStack {
                                Label(theme.displayName, systemImage: theme.iconName)
                                if viewModel.editorTheme == theme {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            } label: {
                RibbonButtonLabel(
                    title: viewModel.editorTheme.shortName,
                    systemImage: viewModel.editorTheme.iconName,
                    hasDropdownChevron: true
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Switch Code Editor Theme (\(viewModel.editorTheme.displayName))")

            RibbonActionButton(
                title: "Size −",
                systemImage: "textformat.size.smaller",
                help: "Decrease editor font size (⌘-)"
            ) {
                viewModel.editorFontSize = max(10, viewModel.editorFontSize - 1)
            }

            RibbonActionButton(
                title: "Size +",
                systemImage: "textformat.size.larger",
                help: "Increase editor font size (⌘+)"
            ) {
                viewModel.editorFontSize = min(24, viewModel.editorFontSize + 1)
            }
        }
    }

    // MARK: - 4. Review & GitHub Tab

    @ViewBuilder
    private var reviewTabGroups: some View {
        let errorCount = viewModel.diagnostics.filter { $0.severity == .error }.count
        let warningCount = viewModel.diagnostics.filter { $0.severity == .warning }.count
        let preflightIssues = viewModel.preflightReport.items.filter { $0.severity != .pass }.count

        RibbonSectionGroup(title: "Proofing & Quality") {
            RibbonActionButton(
                title: "Spellcheck",
                systemImage: "textformat.abc",
                isActive: viewModel.proseSpellCheckEnabled,
                badgeText: (viewModel.proseSpellCheckEnabled && !viewModel.spellingIssues.isEmpty)
                    ? "\(viewModel.spellingIssues.count)"
                    : nil,
                badgeColor: .orange,
                help: "Toggle LaTeX-aware \(viewModel.effectiveSpellCheckLanguage.displayName) prose spellcheck (⌥⌘;)"
            ) {
                viewModel.proseSpellCheckEnabled.toggle()
            }

            Menu {
                ForEach(SpellCheckLanguage.allCases) { lang in
                    Button {
                        viewModel.spellCheckLanguage = lang
                    } label: {
                        if viewModel.spellCheckLanguage == lang {
                            Label(lang.displayName, systemImage: "checkmark")
                        } else {
                            Text(lang.displayName)
                        }
                    }
                }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "globe")
                        .font(.system(size: 14, weight: .medium))
                        .frame(height: 18)
                    Text(viewModel.effectiveSpellCheckLanguage.shortBadge)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Choose Spellcheck Dictionary Language (currently \(viewModel.effectiveSpellCheckLanguage.displayName))")

            RibbonActionButton(
                title: "Spelling Bar",
                systemImage: "character.book.closed",
                isActive: viewModel.editorBarMode == .spellCheck,
                help: "Inspect \(viewModel.effectiveSpellCheckLanguage.displayName) spelling suggestions & manage custom dictionary (⇧⌘;)"
            ) {
                if viewModel.editorBarMode == .spellCheck {
                    viewModel.closeEditorBar()
                } else {
                    viewModel.openSpellCheckerBar()
                }
            }

            RibbonActionButton(
                title: "Pre-Flight",
                systemImage: preflightIssues == 0 ? "checkmark.seal" : "checklist",
                badgeText: preflightIssues > 0 ? "\(preflightIssues)" : nil,
                badgeColor: .orange,
                help: "Open Academic Pre-Flight Checklist"
            ) {
                viewModel.selectedDiagnosticTab = 1
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showConsoleDrawer = true
                }
            }

            RibbonActionButton(
                title: "Diagnostics",
                systemImage: "exclamationmark.triangle",
                isActive: viewModel.showConsoleDrawer,
                badgeText: (errorCount + warningCount) > 0 ? "\(errorCount + warningCount)" : nil,
                badgeColor: errorCount > 0 ? .red : .orange,
                help: "Toggle Diagnostics, Pre-Flight & TeX Transcript Drawer (⇧⌘L)"
            ) {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showConsoleDrawer.toggle()
                }
            }

            RibbonActionButton(
                title: "Word Budget",
                systemImage: "chart.bar.doc.horizontal",
                isActive: showPaperBudgetPopover,
                help: "Inspect word/page counts and configure rubric targets"
            ) {
                showPaperBudgetPopover.toggle()
            }
            .popover(isPresented: $showPaperBudgetPopover, arrowEdge: .bottom) {
                RubricTargetsPopoverView(viewModel: viewModel)
            }

            RibbonActionButton(
                title: "Student Mode",
                systemImage: "graduationcap",
                isActive: viewModel.rubricTargets.studentModeHideExpl3,
                help: "Hide advanced LaTeX3 programming metrics for standard academic writing"
            ) {
                var updated = viewModel.rubricTargets
                updated.studentModeHideExpl3.toggle()
                viewModel.updateRubricTargets(updated)
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "GitHub Version Control") {
            RibbonActionButton(
                title: viewModel.activeRepo == nil ? "Connect Repo" : "Repo Settings",
                systemImage: "externaldrive.badge.icloud",
                help: "Connect or configure GitHub Multi-Project Repository (⇧⌘G)"
            ) {
                viewModel.showRepoSetupSheet = true
            }

            RibbonActionButton(
                title: "Commit...",
                systemImage: "arrow.triangle.branch",
                isDisabled: viewModel.activeRepo == nil || viewModel.activeProject == nil,
                help: "Save & Commit with a custom commit message (⌥⌘S)"
            ) {
                Task { await viewModel.prepareCustomCommitPopover() }
            }
            .popover(isPresented: $viewModel.showCommitMessagePopover, arrowEdge: .bottom) {
                CommitSavePopoverView(viewModel: viewModel)
            }

            RibbonActionButton(
                title: viewModel.gitSyncState.isBusy ? "Syncing..." : "Sync GitHub",
                systemImage: "arrow.triangle.2.circlepath",
                isDisabled: viewModel.activeRepo == nil || viewModel.gitSyncState.isBusy,
                help: "Pull remote commits and push local commits to GitHub"
            ) {
                Task { await viewModel.syncActiveRepository() }
            }

            RibbonActionButton(
                title: "History",
                systemImage: "clock.arrow.circlepath",
                isDisabled: viewModel.activeProject == nil,
                help: "Browse Project Commit History, PDF Snapshots & Version Restore (⌥⌘H)"
            ) {
                viewModel.showProjectHistorySheet = true
            }

            RibbonActionButton(
                title: "New Project",
                systemImage: "folder.badge.plus",
                isDisabled: viewModel.activeRepo == nil,
                help: "Create a new isolated project inside projects/<slug>/"
            ) {
                viewModel.showNewRepoProjectSheet = true
            }

            if let repo = viewModel.activeRepo {
                RibbonActionButton(
                    title: "Commit PDF",
                    systemImage: repo.includePDFsInCommits ? "doc.richtext.fill" : "doc.richtext",
                    isActive: repo.includePDFsInCommits,
                    activeTint: .blue,
                    help: "Include compiled main.pdf in GitHub project commits on Save (⌘S)"
                ) {
                    Task {
                        await viewModel.updateActiveRepoSettings(
                            autoPushOnSave: repo.autoPushOnSave,
                            includePDFsInCommits: !repo.includePDFsInCommits
                        )
                    }
                }
            }
        }
    }

    // MARK: - 5. View Tab

    @ViewBuilder
    private var viewTabGroups: some View {
        RibbonSectionGroup(title: "Workspace Panels") {
            RibbonActionButton(
                title: "Sidebar",
                systemImage: "sidebar.left",
                isActive: viewModel.showSidebar,
                help: "Show or hide the left navigation sidebar"
            ) {
                viewModel.showSidebar.toggle()
            }

            RibbonActionButton(
                title: "PDF Preview",
                systemImage: "sidebar.right",
                isActive: viewModel.showPDFPreview,
                help: "Show or hide the right-hand Live PDF Preview pane (⇧⌘P)"
            ) {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showPDFPreview.toggle()
                }
            }

            RibbonActionButton(
                title: "Console",
                systemImage: "rectangle.bottomhalf.inset.filled",
                isActive: viewModel.showConsoleDrawer,
                help: "Show or hide the bottom Diagnostics & TeX Log drawer (⇧⌘L)"
            ) {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showConsoleDrawer.toggle()
                }
            }

            RibbonActionButton(
                title: "Files",
                systemImage: "folder",
                isActive: viewModel.showSidebar && viewModel.selectedSidebarTab == SidebarTab.files.rawValue,
                help: "Open Project Files & Subfiles Explorer in sidebar"
            ) {
                viewModel.showSidebar = true
                viewModel.selectedSidebarTab = SidebarTab.files.rawValue
            }

            RibbonActionButton(
                title: "Outline",
                systemImage: "list.bullet.indent",
                isActive: viewModel.showSidebar && viewModel.selectedSidebarTab == SidebarTab.outline.rawValue,
                help: "Open Document Outline in sidebar"
            ) {
                viewModel.showSidebar = true
                viewModel.selectedSidebarTab = SidebarTab.outline.rawValue
            }

            RibbonActionButton(
                title: "BibTeX",
                systemImage: "books.vertical",
                isActive: viewModel.showSidebar && viewModel.selectedSidebarTab == SidebarTab.bibliography.rawValue,
                help: "Open BibTeX Library in sidebar"
            ) {
                viewModel.showSidebar = true
                viewModel.selectedSidebarTab = SidebarTab.bibliography.rawValue
            }

            RibbonActionButton(
                title: "Templates",
                systemImage: "doc.on.doc",
                isActive: viewModel.showSidebar && viewModel.selectedSidebarTab == SidebarTab.templates.rawValue,
                help: "Open Starter Templates in sidebar"
            ) {
                viewModel.showSidebar = true
                viewModel.selectedSidebarTab = SidebarTab.templates.rawValue
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "Editor Buffer") {
            RibbonActionButton(
                title: "Main .tex",
                systemImage: "chevron.left.forwardslash.chevron.right",
                isActive: viewModel.activeEditorTarget == .tex,
                help: "Switch editor buffer to main LaTeX manuscript"
            ) {
                viewModel.activeEditorTarget = .tex
            }

            RibbonActionButton(
                title: "Bib .bib",
                systemImage: "books.vertical",
                isActive: viewModel.activeEditorTarget == .bib,
                help: "Switch editor buffer to references.bib"
            ) {
                viewModel.activeEditorTarget = .bib
            }
        }

        RibbonGroupDivider()

        RibbonSectionGroup(title: "PDF Preview Zoom") {
            RibbonActionButton(
                title: "Zoom Out",
                systemImage: "minus.magnifyingglass",
                isDisabled: !viewModel.showPDFPreview || (!viewModel.pdfAutoScales && viewModel.pdfZoomScale <= DocumentViewModel.minPDFZoomScale),
                help: "Zoom Out PDF Preview (⌥⌘-)"
            ) {
                viewModel.zoomOutPDF()
            }

            RibbonActionButton(
                title: viewModel.pdfAutoScales ? "Fit (\(Int((viewModel.pdfZoomScale * 100).rounded()))%)" : "\(Int((viewModel.pdfZoomScale * 100).rounded()))%",
                systemImage: "arrow.up.left.and.arrow.down.right.magnifyingglass",
                isActive: viewModel.showPDFPreview && viewModel.pdfAutoScales,
                isDisabled: !viewModel.showPDFPreview,
                help: "Reset PDF Preview to Auto-Fit Width (⌥⌘0)"
            ) {
                viewModel.resetPDFZoomToFit()
            }

            RibbonActionButton(
                title: "Zoom In",
                systemImage: "plus.magnifyingglass",
                isDisabled: !viewModel.showPDFPreview || (!viewModel.pdfAutoScales && viewModel.pdfZoomScale >= DocumentViewModel.maxPDFZoomScale),
                help: "Zoom In PDF Preview (⌥⌘+)"
            ) {
                viewModel.zoomInPDF()
            }
        }
    }

    private func gitSyncBadgeMeta(for state: GitSyncState) -> (icon: String, color: Color) {
        switch state {
        case .disconnected:
            return ("icloud.slash", .secondary)
        case .idle(let ahead, let behind, _):
            if ahead > 0 || behind > 0 {
                return ("arrow.triangle.2.circlepath.circle.fill", .orange)
            }
            return ("checkmark.icloud.fill", .green)
        case .committing, .syncing:
            return ("arrow.triangle.2.circlepath", .blue)
        case .offlinePendingPush:
            return ("icloud.slash.fill", .orange)
        case .conflict, .failed:
            return ("exclamationmark.triangle.fill", .red)
        }
    }
}

// MARK: - Reusable Office Ribbon Primitives

private struct RibbonSectionGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .center, spacing: 4) {
                content
            }
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 4)
    }
}

private struct RibbonGroupDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.18))
            .frame(width: 1, height: 48)
            .padding(.bottom, 4)
    }
}

private struct RibbonButtonLabel: View {
    let title: String
    let systemImage: String
    var isProminent: Bool = false
    var isActive: Bool = false
    var activeTint: Color = .accentColor
    var badgeText: String? = nil
    var badgeColor: Color = .orange
    var hasDropdownChevron: Bool = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: (isProminent || isActive) ? .semibold : .regular))
                    .foregroundStyle(foregroundIconColor)
                    .frame(width: 26, height: 20)

                if let badgeText {
                    Text(badgeText)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 0.5)
                        .background(badgeColor)
                        .clipShape(Capsule())
                        .offset(x: 7, y: -4)
                }
            }

            HStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 10.5, weight: (isProminent || isActive) ? .semibold : .medium))
                    .foregroundStyle(isProminent ? Color.accentColor : .primary)
                    .lineLimit(1)
                if hasDropdownChevron {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(minWidth: 54, minHeight: 46)
        .background(backgroundShape)
        .overlay(borderOverlay)
        .contentShape(RoundedRectangle(cornerRadius: 7))
    }

    private var foregroundIconColor: Color {
        if isProminent { return .accentColor }
        if isActive { return activeTint }
        return .primary
    }

    @ViewBuilder
    private var backgroundShape: some View {
        if isProminent {
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.accentColor.opacity(0.14))
        } else if isActive {
            RoundedRectangle(cornerRadius: 7)
                .fill(activeTint.opacity(0.15))
        } else {
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.clear)
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if isProminent {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
        } else if isActive {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(activeTint.opacity(0.50), lineWidth: 1)
        } else {
            EmptyView()
        }
    }
}

@MainActor
private final class RibbonHoverState: ObservableObject {
    @Published var isHovered: Bool = false
}

private struct RibbonActionButton: View {
    let title: String
    let systemImage: String
    var isProminent: Bool = false
    var isActive: Bool = false
    var activeTint: Color = .accentColor
    var isDisabled: Bool = false
    var badgeText: String? = nil
    var badgeColor: Color = .orange
    var help: String = ""
    let action: () -> Void

    @StateObject private var hoverState = RibbonHoverState()

    var body: some View {
        Button(action: action) {
            RibbonButtonLabel(
                title: title,
                systemImage: systemImage,
                isProminent: isProminent,
                isActive: isActive,
                activeTint: activeTint,
                badgeText: badgeText,
                badgeColor: badgeColor
            )
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(hoverState.isHovered && !isDisabled && !isActive && !isProminent ? Color.secondary.opacity(0.10) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering in
            hoverState.isHovered = hovering
        }
        .help(help)
        .accessibilityLabel(title)
    }
}
