import SwiftUI
import UniformTypeIdentifiers

enum SidebarTab: String, CaseIterable, Identifiable {
    case files = "Files"
    case outline = "Outline"
    case packages = "Packages"
    case fonts = "Fonts"
    case bibliography = "BibTeX"
    case snippets = "LaTeX3"
    case templates = "Templates"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .files: return "folder"
        case .outline: return "list.bullet.indent"
        case .packages: return "shippingbox"
        case .fonts: return "textformat"
        case .bibliography: return "books.vertical"
        case .snippets: return "curlybraces.square"
        case .templates: return "doc.on.doc"
        }
    }
}

@MainActor
private final class MainWorkspaceUIState: ObservableObject {
    @Published var selectedRibbonTab: WorkspaceRibbonTab = .home
    @Published var isRibbonCollapsed: Bool = false
    @Published var showEditorFontPopover: Bool = false
    @Published var isSidebarFontDropTargeted: Bool = false
    @Published var showPaperBudgetPopover: Bool = false
    @Published var showSubmissionPreExportAlert: Bool = false
    @Published var wizardInitialTemplateId: String? = nil
    @Published var bibLibraryFilter: String = ""
    @Published var bibPageLocator: String = ""
    @Published var isBibDropTargeted: Bool = false
    @Published var expandedRawDiagnosticIDs: Set<String> = []
    @Published var pendingProjectToSwitch: AcademicProjectDescriptor? = nil
    @Published var showDirtySwitchAlert: Bool = false
    @Published var projectPendingDeletion: AcademicProjectDescriptor? = nil
    @Published var showDeleteProjectConfirm: Bool = false
    @Published var showNewSubfileForm: Bool = false
    @Published var newSubfilePathDraft: String = "sections/introduction.tex"
    @Published var insertInputIntoMainForNewSubfile: Bool = true
    @Published var subfileCreationError: String? = nil
    @Published var goToLineDraft: String = ""
    var clipboardFigurePopover: NSPopover? = nil
}

public struct MainWorkspaceView: View {
    @ObservedObject var viewModel: DocumentViewModel
    @StateObject private var uiState = MainWorkspaceUIState()
    @FocusState private var isFontsToolbarFocused: Bool
    @FocusState private var isVisualToolsToolbarFocused: Bool
    @FocusState private var isCiteToolbarFocused: Bool
    @FocusState private var isFigureToolbarFocused: Bool
    @FocusState private var isBudgetPillFocused: Bool
    @FocusState private var isWizardButtonFocused: Bool
    @FocusState private var isBibLookupFieldFocused: Bool
    @FocusState private var isCommitToolbarFocused: Bool
    @FocusState private var isRepoSidebarFocused: Bool
    @FocusState private var isHistoryTriggerFocused: Bool

    public init(viewModel: DocumentViewModel) {
        self.viewModel = viewModel
    }

    private func presentClipboardFigurePopover(
        payload: ClipboardImagePayload,
        cursorRect: NSRect,
        anchorView: NSView
    ) {
        let imageURL: URL?
        switch payload {
        case .fileURL(let url):
            imageURL = DocumentViewModel.validatedDroppedImageURL(url)
        case .pngData(let data):
            imageURL = viewModel.stageClipboardImageData(data)
        }
        guard let imageURL else { return }

        uiState.clipboardFigurePopover?.performClose(nil)
        viewModel.pendingDroppedFigureURL = imageURL

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let contentView = FigureAssistantSheetView(
            viewModel: viewModel,
            isFromClipboard: true,
            onDismissOverride: {
                popover.performClose(nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: contentView)
        popover.show(relativeTo: cursorRect, of: anchorView, preferredEdge: .maxY)
        uiState.clipboardFigurePopover = popover
    }

    public var body: some View {
        NavigationSplitView(
            columnVisibility: Binding(
                get: { viewModel.showSidebar ? .all : .detailOnly },
                set: { viewModel.showSidebar = ($0 != .detailOnly) }
            )
        ) {
            sidebarContent
                .disabled(viewModel.isEditorLockedForUpdate)
                .navigationSplitViewColumnWidth(min: 230, ideal: 265, max: 340)
        } detail: {
            VStack(spacing: 0) {
                RibbonToolbarView(
                    viewModel: viewModel,
                    selectedTab: $uiState.selectedRibbonTab,
                    isCollapsed: $uiState.isRibbonCollapsed,
                    showEditorFontPopover: $uiState.showEditorFontPopover,
                    showPaperBudgetPopover: $uiState.showPaperBudgetPopover,
                    onOpenPaperWizard: {
                        uiState.wizardInitialTemplateId = nil
                        viewModel.showPaperWizardSheet = true
                    },
                    onExportSubmissionBundle: {
                        triggerSubmissionExportFlow()
                    }
                )
                .disabled(viewModel.isEditorLockedForUpdate)
                Divider()

                if viewModel.isInGitConflictState {
                    gitConflictBanner
                    Divider()
                } else if viewModel.remoteBehindCommitCount > 0 {
                    remoteUpdatesBanner(behindCount: viewModel.remoteBehindCommitCount)
                    Divider()
                }

                if let exportMessage = viewModel.submissionExportMessage {
                    submissionExportBanner(message: exportMessage)
                    Divider()
                }

                HSplitView {
                    editorPane
                        .frame(minWidth: 360, idealWidth: 560, maxWidth: .infinity, maxHeight: .infinity)

                    if viewModel.showPDFPreview {
                        pdfPreviewPane
                            .frame(minWidth: 360, idealWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
                    }
                }

                if viewModel.showConsoleDrawer {
                    Divider()
                    DiagnosticsDrawerView(viewModel: viewModel)
                        .frame(minHeight: 140, idealHeight: 195, maxHeight: 320)
                        .transition(.move(edge: .bottom))
                }

                Divider()
                statusBar
            }
        }
        .onChange(of: viewModel.showCitationPickerPopover) { _, isShowing in
            if isShowing,
               uiState.isRibbonCollapsed || (uiState.selectedRibbonTab != .home && uiState.selectedRibbonTab != .insert) {
                uiState.selectedRibbonTab = .home
                uiState.isRibbonCollapsed = false
            }
        }
        .onChange(of: viewModel.showCommitMessagePopover) { _, isShowing in
            if isShowing, uiState.isRibbonCollapsed || uiState.selectedRibbonTab != .review {
                uiState.selectedRibbonTab = .review
                uiState.isRibbonCollapsed = false
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    viewModel.saveDocument()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .help(
                    viewModel.activeRepo != nil && viewModel.activeProject != nil
                        ? "Quick Save & Commit to GitHub (⌘S)"
                        : "Quick Save .tex file (⌘S)"
                )
                .accessibilityLabel("Quick Save")

                Button {
                    Task { await viewModel.compileNow(forceFull: true) }
                } label: {
                    Image(systemName: "play.fill")
                }
                .keyboardShortcut("b", modifiers: [.command])
                .help("Quick Compile with Tectonic (⌘B)")
                .accessibilityLabel("Quick Compile")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                compilationBadge

                if viewModel.isInstallingUpdate {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small)
                        Text("Updating...")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.blue.opacity(0.14))
                    .clipShape(Capsule())
                    .help(viewModel.updateStatusMessage ?? "Downloading and installing update...")
                } else if let update = viewModel.availableUpdate {
                    Menu {
                        Button {
                            viewModel.installAvailableUpdate()
                        } label: {
                            Label("Install v\(update.latestVersion) & Relaunch Now", systemImage: "arrow.down.circle.fill")
                        }

                        Toggle("Automatically Update When New Release Detected", isOn: $viewModel.autoUpdateEnabled)

                        Divider()

                        Button {
                            NSWorkspace.shared.open(update.htmlURL)
                        } label: {
                            Label("View Release Notes on GitHub...", systemImage: "safari")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.blue)
                            Text("Update v\(update.latestVersion)")
                                .font(.caption.weight(.semibold))
                        }
                    } primaryAction: {
                        viewModel.installAvailableUpdate()
                    }
                    .help("LaTeXaP \(update.tagName) is available — click to install & relaunch")
                }
            }
        }
        .sheet(isPresented: $viewModel.showVisualToolsSheet, onDismiss: {
            isVisualToolsToolbarFocused = true
        }) {
            VisualToolsSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showFontManagerSheet, onDismiss: {
            isFontsToolbarFocused = true
        }) {
            FontManagerView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showPaperWizardSheet, onDismiss: {
            uiState.wizardInitialTemplateId = nil
            isWizardButtonFocused = true
        }) {
            PaperWizardSheetView(viewModel: viewModel, initialTemplateId: uiState.wizardInitialTemplateId)
        }
        .sheet(isPresented: $viewModel.showFigureAssistantSheet, onDismiss: {
            viewModel.pendingDroppedFigureURL = nil
            isFigureToolbarFocused = true
        }) {
            FigureAssistantSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showRepoSetupSheet, onDismiss: {
            isRepoSidebarFocused = true
        }) {
            GitHubWorkspaceSetupSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showNewRepoProjectSheet, onDismiss: {
            isRepoSidebarFocused = true
        }) {
            NewRepoProjectSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showProjectHistorySheet, onDismiss: {
            isHistoryTriggerFocused = true
        }) {
            ProjectHistorySheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showCommitSuggestionSheet, onDismiss: {
            viewModel.dismissCommitSuggestionDialog()
            isCommitToolbarFocused = true
        }) {
            CommitSavePopoverView(viewModel: viewModel, isModalSheet: true)
        }
        .sheet(isPresented: $viewModel.showBibEntryEditorSheet) {
            BibEntryEditorSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showAutoUpdateLockDialog) {
            AutoUpdateLockDialogView(viewModel: viewModel)
                .interactiveDismissDisabled(true)
        }
        .alert("Unsaved Changes in Current Project", isPresented: $uiState.showDirtySwitchAlert, presenting: uiState.pendingProjectToSwitch) { nextProject in
            Button("Save & Commit, Then Switch") {
                uiState.pendingProjectToSwitch = nil
                Task {
                    await viewModel.saveAndCommitCurrentProject()
                    await viewModel.openProjectFromActiveRepo(nextProject)
                }
            }
            Button("Discard Edits & Switch", role: .destructive) {
                uiState.pendingProjectToSwitch = nil
                Task {
                    await viewModel.discardUnsavedProjectEdits()
                    await viewModel.openProjectFromActiveRepo(nextProject)
                }
            }
            Button("Cancel", role: .cancel) {
                uiState.pendingProjectToSwitch = nil
            }
        } message: { nextProject in
            let currentName = viewModel.activeProject?.displayName ?? "current project"
            Text("'\(currentName)' has uncommitted edits. Save & commit before opening '\(nextProject.displayName)'?")
        }
        .alert("Delete Project from Repository?", isPresented: $uiState.showDeleteProjectConfirm, presenting: uiState.projectPendingDeletion) { project in
            Button("Delete '\(project.displayName)'", role: .destructive) {
                uiState.projectPendingDeletion = nil
                Task { await viewModel.deleteProjectFromActiveRepo(project) }
            }
            Button("Cancel", role: .cancel) {
                uiState.projectPendingDeletion = nil
            }
        } message: { project in
            Text("This removes '\(project.relativePath)' from the repository and commits the deletion (earlier commits remain recoverable in Git history).")
        }
        .alert("Pre-Flight Checks Found Issues", isPresented: $uiState.showSubmissionPreExportAlert) {
            Button("Review Pre-Flight") {
                viewModel.selectedDiagnosticTab = 1
                viewModel.showConsoleDrawer = true
            }
            Button("Export Anyway") {
                viewModel.exportSubmissionBundle(stripComments: false, anonymize: false)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let blockers = viewModel.preflightReport.items.filter { $0.severity == .blocker }.count
            let warnings = viewModel.preflightReport.items.filter { $0.severity == .warning }.count
            Text("Pre-Flight detected \(blockers) blocker(s) and \(warnings) warning(s) that could cause grading or compilation failures. Review Pre-Flight before packaging or export anyway?")
        }
        .onChange(of: viewModel.showCitationPickerPopover) { _, isShown in
            if !isShown {
                isCiteToolbarFocused = true
            }
        }
        .onChange(of: viewModel.showCommitMessagePopover) { _, isShown in
            if !isShown {
                isCommitToolbarFocused = true
            }
        }
        .onChange(of: viewModel.repoStatusMessage) { _, message in
            if let message, !message.isEmpty {
                NSAccessibility.post(
                    element: NSApp as Any,
                    notification: .announcementRequested,
                    userInfo: [.announcement: message]
                )
            }
        }
        .onChange(of: uiState.showPaperBudgetPopover) { _, isShown in
            if !isShown {
                isBudgetPillFocused = true
            }
        }
        .onChange(of: viewModel.submissionExportMessage) { _, newMessage in
            if let newMessage, !newMessage.isEmpty {
                NSAccessibility.post(
                    element: NSApp as Any,
                    notification: .announcementRequested,
                    userInfo: [.announcement: newMessage]
                )
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .latexapRequestSubmissionExport)) { _ in
            triggerSubmissionExportFlow()
        }
    }

    private func triggerSubmissionExportFlow() {
        let issues = viewModel.preflightReport.items.filter { $0.severity != .pass }
        if !viewModel.preflightReport.isSubmissionReady || !issues.isEmpty {
            uiState.showSubmissionPreExportAlert = true
        } else {
            viewModel.exportSubmissionBundle(stripComments: false, anonymize: false)
        }
    }

    @ViewBuilder
    private func submissionExportBanner(message: String) -> some View {
        let isError = message.localizedCaseInsensitiveContains("failed") || message.localizedCaseInsensitiveContains("error")
        HStack(spacing: 8) {
            Image(systemName: isError ? "xmark.octagon.fill" : "checkmark.seal.fill")
                .foregroundStyle(isError ? .red : .green)
            Text(message)
                .font(.caption.weight(.medium))
                .lineLimit(2)
            Spacer()
            if !isError, let zipURL = viewModel.lastExportedZipURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([zipURL])
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
                .controlSize(.small)
                .accessibilityLabel("Reveal submission zip in Finder")
            }
            if isError {
                Button("Review Pre-Flight") {
                    viewModel.selectedDiagnosticTab = 1
                    viewModel.showConsoleDrawer = true
                }
                .controlSize(.small)
            }
            Button("Dismiss") {
                viewModel.submissionExportMessage = nil
                viewModel.lastExportedZipURL = nil
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isError ? Color.red.opacity(0.10) : Color.green.opacity(0.10))
        .accessibilityElement(children: .contain)
    }

    private var gitConflictBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("Merge conflict detected in \(viewModel.activeProject?.displayName ?? "active project"). Compilation is paused until conflicts are resolved.")
                .font(.caption.weight(.medium))
                .lineLimit(2)
            Spacer()
            Button("Resolve Conflicts...") {
                viewModel.showProjectHistorySheet = true
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Resolve merge conflicts")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.14))
        .accessibilityElement(children: .contain)
    }

    private func remoteUpdatesBanner(behindCount: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .foregroundStyle(.blue)
            Text(
                viewModel.hasUnsavedBufferEdits
                    ? "GitHub has \(behindCount) new commit\(behindCount == 1 ? "" : "s"). Pull & Sync will preserve your unsaved edits."
                    : "GitHub has \(behindCount) new commit\(behindCount == 1 ? "" : "s") available on \(viewModel.activeRepo?.branch ?? "main")."
            )
            .font(.caption.weight(.medium))
            .lineLimit(2)
            Spacer()
            Button("Pull & Sync") {
                Task { await viewModel.syncActiveRepository() }
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.gitSyncState.isBusy)
            .accessibilityLabel("Pull and sync remote commits from GitHub")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.blue.opacity(0.10))
        .accessibilityElement(children: .contain)
    }

    // MARK: - Sidebar

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            githubWorkspaceHeaderStrip

            Divider()

            Picker("", selection: $viewModel.selectedSidebarTab) {
                ForEach(SidebarTab.allCases) { tab in
                    Image(systemName: tab.icon)
                        .help(tab.rawValue)
                        .accessibilityLabel(tab.rawValue)
                        .tag(tab.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .padding(10)

            Divider()

            switch SidebarTab(rawValue: viewModel.selectedSidebarTab) ?? .outline {
            case .files:
                filesTabView
            case .outline:
                outlineTabView
            case .packages:
                packagesTabView
            case .fonts:
                fontsTabView
            case .bibliography:
                bibliographyTabView
            case .snippets:
                snippetsTabView
            case .templates:
                templatesTabView
            }
        }
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var filesTabView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("PROJECT FILES")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    viewModel.refreshProjectFileTree()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("Refresh project file tree")

                Button {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        uiState.subfileCreationError = nil
                        uiState.showNewSubfileForm.toggle()
                    }
                } label: {
                    Label("New File", systemImage: "doc.badge.plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Create a new .tex subfile, .sty package, or .cls class inside this project")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if uiState.showNewSubfileForm {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("sections/methods.tex or macros.sty", text: $uiState.newSubfilePathDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                        .onSubmit {
                            submitNewSubfileCreation()
                        }

                    Toggle("Insert \\input / \\usepackage in main .tex", isOn: $uiState.insertInputIntoMainForNewSubfile)
                        .controlSize(.mini)
                        .font(.system(size: 11))

                    if let err = uiState.subfileCreationError {
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }

                    HStack {
                        Button("Cancel") {
                            uiState.showNewSubfileForm = false
                            uiState.subfileCreationError = nil
                        }
                        .controlSize(.mini)
                        Spacer()
                        Button("Create & Open") {
                            submitNewSubfileCreation()
                        }
                        .controlSize(.mini)
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.07))
                .overlay(Divider(), alignment: .bottom)
            }

            List(viewModel.projectFiles) { file in
                let targetForFile: EditorBufferTarget? = {
                    if file.kind == .mainTex { return .tex }
                    if file.relativePath == viewModel.mainBibFileName { return .bib }
                    if file.isEditableText { return .projectFile(relativePath: file.relativePath) }
                    return nil
                }()
                let isActive = (targetForFile != nil && viewModel.activeEditorTarget == targetForFile)
                let isDirty = targetForFile.map { viewModel.isBufferDirty($0) } ?? false

                Button {
                    if file.isEditableText {
                        viewModel.openProjectSubfile(file.relativePath)
                    } else if file.kind == .figure {
                        viewModel.insertTextAtCaret("\\includegraphics[width=0.75\\linewidth]{\(file.relativePath)}")
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: file.kind.symbolName)
                            .font(.system(size: 11.5))
                            .foregroundStyle(isActive ? Color.accentColor : .secondary)
                            .frame(width: 15)

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(file.name)
                                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                                    .lineLimit(1)
                                if isDirty {
                                    Circle()
                                        .fill(Color.orange)
                                        .frame(width: 5.5, height: 5.5)
                                }
                            }
                            if !file.folderPath.isEmpty {
                                Text(file.folderPath)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        if file.kind == .mainTex {
                            Text("ROOT")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.14))
                                .foregroundStyle(Color.accentColor)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if file.isEditableText {
                        Button("Open in Editor") {
                            viewModel.openProjectSubfile(file.relativePath)
                        }
                    }
                    if file.kind == .subTex {
                        let noExt = (file.relativePath as NSString).deletingPathExtension
                        Button("Insert \\input{\(noExt)} at Cursor") {
                            viewModel.insertTextAtCaret("\\input{\(noExt)}")
                        }
                    }
                    if file.kind == .figure {
                        Button("Insert \\includegraphics at Cursor") {
                            viewModel.insertTextAtCaret("\\includegraphics[width=0.75\\linewidth]{\(file.relativePath)}")
                        }
                    }
                    if let docDir = viewModel.currentFileURL?.deletingLastPathComponent() {
                        Button("Reveal in Finder") {
                            let url = docDir.appendingPathComponent(file.relativePath)
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                    if file.kind == .subTex || file.kind == .styleOrClass || (file.kind == .bibliography && file.relativePath != viewModel.mainBibFileName) {
                        Divider()
                        Button("Delete File", role: .destructive) {
                            viewModel.deleteProjectSubfile(file.relativePath)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func submitNewSubfileCreation() {
        if viewModel.createNewProjectSubfile(
            relativePath: uiState.newSubfilePathDraft,
            insertReferenceIntoMain: uiState.insertInputIntoMainForNewSubfile
        ) {
            uiState.showNewSubfileForm = false
            uiState.subfileCreationError = nil
        } else {
            uiState.subfileCreationError = "Enter a valid relative path (.tex, .sty, .cls, .bib) inside the project."
        }
    }

    private var outlineTabView: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("DOCUMENT & EXPL3 STRUCTURE")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

            if viewModel.outlineItems.isEmpty {
                ContentUnavailableView(
                    "No Sections or Macros",
                    systemImage: "list.bullet.indent",
                    description: Text("Add \\section{...} or \\NewDocumentCommand to populate the outline.")
                )
            } else {
                List(viewModel.outlineItems) { item in
                    Button {
                        viewModel.jumpToOutlineItem(item)
                        viewModel.cursorLine = item.line
                        viewModel.triggerForwardSync()
                    } label: {
                        HStack(spacing: 8) {
                            Text(item.badge)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(badgeColor(for: item.badge).opacity(0.16))
                                .foregroundStyle(badgeColor(for: item.badge))
                                .clipShape(RoundedRectangle(cornerRadius: 4))

                            Text(item.title)
                                .font(.system(size: 12.5, weight: item.level == 1 ? .semibold : .regular))
                                .lineLimit(1)

                            Spacer()

                            if let rel = item.relativeFile {
                                Text((rel as NSString).lastPathComponent)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.secondary.opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }

                            Text("L\(item.line)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.leading, CGFloat(max(0, item.level - 1) * 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.sidebar)
            }
        }
    }

    private var packagesTabView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Filter CTAN packages...", text: $viewModel.packageSearchText)
                    .textFieldStyle(.plain)
            }
            .padding(8)
            .background(Color(NSColor.textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(10)

            Text("Tectonic automatically downloads any CTAN package on first use.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)

            let filtered = LaTeXCatalog.commonPackages.filter {
                viewModel.packageSearchText.isEmpty ||
                $0.package.localizedCaseInsensitiveContains(viewModel.packageSearchText) ||
                $0.description.localizedCaseInsensitiveContains(viewModel.packageSearchText) ||
                $0.category.localizedCaseInsensitiveContains(viewModel.packageSearchText)
            }

            List(filtered) { pkg in
                let isIncluded = viewModel.sourceText.contains("{\(pkg.package)}")
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(pkg.package)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        Text(pkg.category)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                        Spacer()
                        Button {
                            viewModel.insertPackage(pkg)
                        } label: {
                            Label(isIncluded ? "Added" : "Insert", systemImage: isIncluded ? "checkmark.circle.fill" : "plus.circle")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .disabled(isIncluded)
                    }
                    Text(pkg.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 3)
            }
            .listStyle(.plain)
        }
    }

    private var fontsTabView: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("FONTS & TYPOGRAPHY")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button {
                        viewModel.openImportFontPanel()
                    } label: {
                        Label("Add", systemImage: "plus")
                            .font(.caption)
                    }
                    .controlSize(.mini)
                    .accessibilityLabel("Add custom font files")
                }

                Button {
                    viewModel.showFontManagerSheet = true
                } label: {
                    Label("Manage & Add Fonts...", systemImage: "textformat")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityHint("Opens the Font Manager sheet (Shift-Command-F)")

                if viewModel.isImportingFont {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Importing font...")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let err = viewModel.fontErrorMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.caption2)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            viewModel.clearFontFeedback()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(6)
                    .background(Color.red.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                } else if let success = viewModel.fontSuccessMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(success)
                            .font(.caption2)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            viewModel.clearFontFeedback()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(6)
                    .background(Color.green.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(10)

            Divider()

            List {
                Section("Editor Typography & Theme") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(viewModel.editorFontName.isEmpty ? "System Monospaced" : viewModel.editorFontName)
                                .font(.system(size: 12, weight: .semibold))
                            Text("\(String(format: "%.1f", viewModel.editorFontSize)) pt • \(viewModel.editorTheme.displayName)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Change") {
                            uiState.showEditorFontPopover = true
                        }
                        .controlSize(.mini)
                    }
                    .padding(.vertical, 2)
                }

                Section("Custom Fonts (\(viewModel.customFonts.count))") {
                    if viewModel.customFonts.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Drop .ttf, .otf, or .ttc files here", systemImage: "doc.badge.plus")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(uiState.isSidebarFontDropTargeted ? Color.accentColor : Color.secondary)
                            Text("Or click Add to import fonts for XeTeX (fontspec) and the editor.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(
                                    uiState.isSidebarFontDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                                    style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                                )
                        )
                        .onDrop(of: [.fileURL], isTargeted: $uiState.isSidebarFontDropTargeted, perform: handleSidebarFontDrop(providers:))
                    } else {
                        ForEach(viewModel.customFonts) { font in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(font.displayName)
                                        .font(Font(LaTeXSyntaxHighlighter.resolveFont(name: font.postScriptName, size: 12.5, weight: .regular)))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(font.format.displayBadge)
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.14))
                                        .foregroundStyle(Color.accentColor)
                                        .clipShape(Capsule())
                                }
                                HStack(spacing: 6) {
                                    Button("Main") {
                                        viewModel.applyCustomFontToDocument(font, role: .main)
                                    }
                                    .controlSize(.mini)
                                    Button("Sans") {
                                        viewModel.applyCustomFontToDocument(font, role: .sans)
                                    }
                                    .controlSize(.mini)
                                    Button("Mono") {
                                        viewModel.applyCustomFontToDocument(font, role: .mono)
                                    }
                                    .controlSize(.mini)
                                    if font.isMonospace {
                                        Button("Editor") {
                                            viewModel.selectEditorFont(font.postScriptName)
                                        }
                                        .controlSize(.mini)
                                    }
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                Section("Command Aliases") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Alias \\emph to \\textit")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Inserts \\let\\emph\\textit in preamble")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(viewModel.isEmphAliasToTextitEnabled ? "Remove" : "Add Alias") {
                            viewModel.toggleEmphToTextitAlias(!viewModel.isEmphAliasToTextitEnabled)
                        }
                        .controlSize(.mini)
                        .accessibilityLabel(
                            viewModel.isEmphAliasToTextitEnabled
                                ? "Remove emph to textit alias"
                                : "Add emph to textit alias"
                        )
                    }
                    .padding(.vertical, 2)
                }

                Section("CTAN Font Packages") {
                    ForEach(LaTeXCatalog.ctanFontPresets) { preset in
                        let isIncluded = viewModel.sourceText.contains("{\(preset.packageName)}")
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(preset.classification)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(isIncluded ? "Added" : "Insert") {
                                viewModel.applyCTANFontPreset(preset)
                            }
                            .controlSize(.mini)
                            .disabled(isIncluded)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .listStyle(.plain)
            .onDrop(of: [.fileURL], isTargeted: $uiState.isSidebarFontDropTargeted, perform: handleSidebarFontDrop(providers:))
        }
    }

    private func handleSidebarFontDrop(providers: [NSItemProvider]) -> Bool {
        let lock = NSLock()
        var urls: [URL] = []
        let group = DispatchGroup()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil),
                   url.isFileURL {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                } else if let url = item as? URL, url.isFileURL {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
            }
        }
        group.notify(queue: .main) {
            if !urls.isEmpty {
                viewModel.importCustomFonts(urls: urls)
            }
        }
        return true
    }

    private var bibliographyTabView: some View {
        let filterText = uiState.bibLibraryFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredEntries = viewModel.bibEntries.filter { entry in
            filterText.isEmpty ||
            entry.key.localizedCaseInsensitiveContains(filterText) ||
            entry.title.localizedCaseInsensitiveContains(filterText) ||
            entry.author.localizedCaseInsensitiveContains(filterText) ||
            entry.year.localizedCaseInsensitiveContains(filterText)
        }
        let filteredLabels = viewModel.documentLabels.filter { item in
            filterText.isEmpty ||
            item.label.localizedCaseInsensitiveContains(filterText) ||
            item.contextPreview.localizedCaseInsensitiveContains(filterText)
        }
        let uncitedKeys = Set(viewModel.preflightReport.uncitedBibKeys)
        let locator: String? = {
            let trimmed = uiState.bibPageLocator.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }()

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Picker(
                        "Style",
                        selection: Binding(
                            get: { viewModel.selectedBibliographyStyle },
                            set: { viewModel.applyBibliographyStyle($0) }
                        )
                    ) {
                        ForEach(BibliographyStylePreset.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .accessibilityLabel("Bibliography formatting style")

                    Spacer()

                    Button {
                        viewModel.openNewBibEntrySheet()
                    } label: {
                        Label("New Entry", systemImage: "plus")
                            .font(.caption)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Add new bibliography entry")
                    .accessibilityHint("Opens form to create a new BibTeX entry")

                    Button {
                        viewModel.importBibFileViaPanel()
                    } label: {
                        Label("Import .bib", systemImage: "doc.badge.plus")
                            .font(.caption)
                    }
                    .controlSize(.small)
                    .accessibilityLabel("Import BibTeX file")
                    .accessibilityHint("Choose a .bib file to merge into your bibliography")
                }

                Button {
                    viewModel.activeEditorTarget = (viewModel.activeEditorTarget == .bib) ? .tex : .bib
                } label: {
                    Label(
                        viewModel.activeEditorTarget == .bib
                            ? "Switch Editor Back to .tex"
                            : "Edit Raw \(viewModel.activeProject?.bibFile ?? "references.bib") in Code Editor",
                        systemImage: viewModel.activeEditorTarget == .bib ? "doc.text" : "books.vertical"
                    )
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .accessibilityLabel(
                    viewModel.activeEditorTarget == .bib
                        ? "Switch editor back to main LaTeX document"
                        : "Open references.bib in code editor"
                )

                Text("SMART CITATION LOOKUP")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: 6) {
                    TextField("DOI, arXiv ID, ISBN, or Paper Title...", text: $viewModel.bibLookupQuery)
                        .textFieldStyle(.roundedBorder)
                        .focused($isBibLookupFieldFocused)
                        .onSubmit {
                            viewModel.searchCrossRefCitations()
                        }
                        .accessibilityLabel("Citation lookup query")
                        .accessibilityHint("Enter a DOI, arXiv ID, ISBN, or paper title and press Return")

                    Button {
                        viewModel.searchCrossRefCitations()
                    } label: {
                        if viewModel.isSearchingCrossRef || viewModel.isFetchingBib {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "magnifyingglass")
                        }
                    }
                    .disabled(
                        viewModel.bibLookupQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        viewModel.isSearchingCrossRef ||
                        viewModel.isFetchingBib
                    )
                    .help("Search CrossRef, arXiv, or ISBN and fetch BibTeX metadata")
                    .accessibilityLabel("Search citations")
                }

                if let err = viewModel.bibLookupError {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button {
                            viewModel.bibLookupError = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss citation error")
                    }
                    .padding(6)
                    .background(Color.red.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                if !viewModel.bibSearchResults.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("LOOKUP MATCHES (\(viewModel.bibSearchResults.count))")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Clear") {
                                viewModel.bibSearchResults = []
                            }
                            .font(.caption2)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }

                        ForEach(Array(viewModel.bibSearchResults.prefix(5))) { match in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(match.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                                Text([match.author, match.year, match.venue].filter { !$0.isEmpty }.joined(separator: " • "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Button("+ Add") {
                                        viewModel.importBibEntry(match, intoBibFile: true)
                                    }
                                    .controlSize(.mini)

                                    Button("+ Cite") {
                                        viewModel.importBibEntry(match, intoBibFile: true)
                                        viewModel.insertFormattedCitation(
                                            match,
                                            style: viewModel.selectedCitationStyle,
                                            pageLocator: locator
                                        )
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                    Spacer()
                                }
                            }
                            .padding(6)
                            .background(Color(NSColor.textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
            .padding(10)

            Divider()

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Filter saved citations & labels...", text: $uiState.bibLibraryFilter)
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .accessibilityLabel("Filter saved citations and labels")
                    if !uiState.bibLibraryFilter.isEmpty {
                        Button {
                            uiState.bibLibraryFilter = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear filter")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(NSColor.textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                HStack(spacing: 6) {
                    Text("Locator:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("e.g. p. 12", text: $uiState.bibPageLocator)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.mini)
                        .accessibilityLabel("Optional citation page locator")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Divider()

            if viewModel.bibEntries.isEmpty && viewModel.documentLabels.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("No Citations Yet", systemImage: "books.vertical")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(uiState.isBibDropTargeted ? Color.accentColor : Color.primary)
                    Text("Drop a .bib file from Zotero/Scholar here, click Import .bib, or search by DOI, arXiv, or title above.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(
                            uiState.isBibDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                            style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                        )
                )
                .padding(10)
                Spacer()
            } else {
                List {
                    if !filteredEntries.isEmpty {
                        Section("Bibliography Entries (\(filteredEntries.count))") {
                            ForEach(filteredEntries) { entry in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(entry.key)
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.pink)
                                        if !entry.year.isEmpty {
                                            Text(entry.year)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        if uncitedKeys.contains(entry.key) {
                                            Label("Uncited", systemImage: "exclamationmark.circle.fill")
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.orange.opacity(0.16))
                                                .foregroundStyle(.orange)
                                                .clipShape(Capsule())
                                        }
                                        Spacer()
                                    }
                                    Text(entry.title)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(2)
                                    if !entry.author.isEmpty {
                                        Text(entry.author)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    HStack(spacing: 5) {
                                        Button("\\cite") {
                                            viewModel.insertFormattedCitation(entry, style: .cite, pageLocator: locator)
                                        }
                                        .controlSize(.mini)
                                        .accessibilityLabel("Insert cite command for \(entry.key)")

                                        Button("\\parencite") {
                                            viewModel.insertFormattedCitation(entry, style: .parencite, pageLocator: locator)
                                        }
                                        .controlSize(.mini)
                                        .accessibilityLabel("Insert parencite command for \(entry.key)")

                                        Button("\\textcite") {
                                            viewModel.insertFormattedCitation(entry, style: .textcite, pageLocator: locator)
                                        }
                                        .controlSize(.mini)
                                        .accessibilityLabel("Insert textcite command for \(entry.key)")

                                        Spacer()

                                        if entry.entryType != "bibitem" {
                                            Button {
                                                viewModel.openEditBibEntrySheet(entry)
                                            } label: {
                                                Image(systemName: "pencil")
                                            }
                                            .controlSize(.mini)
                                            .help("Edit BibTeX entry '\(entry.key)'")
                                            .accessibilityLabel("Edit entry \(entry.key)")

                                            Button {
                                                _ = viewModel.duplicateBibEntry(key: entry.key)
                                            } label: {
                                                Image(systemName: "plus.square.on.square")
                                            }
                                            .controlSize(.mini)
                                            .help("Duplicate BibTeX entry '\(entry.key)'")
                                            .accessibilityLabel("Duplicate entry \(entry.key)")

                                            Button(role: .destructive) {
                                                _ = viewModel.deleteBibEntry(key: entry.key)
                                            } label: {
                                                Image(systemName: "trash")
                                            }
                                            .controlSize(.mini)
                                            .help("Delete BibTeX entry '\(entry.key)'")
                                            .accessibilityLabel("Delete entry \(entry.key)")
                                        }
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }

                    if !filteredLabels.isEmpty {
                        Section("Cross-Reference Labels (\(filteredLabels.count))") {
                            ForEach(filteredLabels) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.label)
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.cyan)
                                        Text("Line \(item.line) • \(item.contextPreview)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Button("\\ref") {
                                            viewModel.insertTextAtCaret("\\ref{\(item.label)}")
                                        }
                                        .controlSize(.mini)
                                        .accessibilityLabel("Insert ref to \(item.label)")

                                        Button("\\cref") {
                                            viewModel.insertTextAtCaret("\\cref{\(item.label)}")
                                        }
                                        .controlSize(.mini)
                                        .accessibilityLabel("Insert cleveref cref to \(item.label)")
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $uiState.isBibDropTargeted, perform: handleSidebarBibDrop(providers:))
        .onChange(of: viewModel.bibSearchResults) { _, results in
            if !results.isEmpty {
                NSAccessibility.post(
                    element: NSApp as Any,
                    notification: .announcementRequested,
                    userInfo: [.announcement: "\(results.count) citation lookup results found"]
                )
            }
        }
        .onChange(of: viewModel.bibLookupError) { _, error in
            if let error, !error.isEmpty {
                NSAccessibility.post(
                    element: NSApp as Any,
                    notification: .announcementRequested,
                    userInfo: [.announcement: "Citation lookup failed: \(error)"]
                )
            }
        }
    }

    private func handleSidebarBibDrop(providers: [NSItemProvider]) -> Bool {
        let lock = NSLock()
        var droppedBibURL: URL?
        let group = DispatchGroup()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let resolvedURL: URL?
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil),
                   url.isFileURL {
                    resolvedURL = url
                } else if let url = item as? URL, url.isFileURL {
                    resolvedURL = url
                } else {
                    resolvedURL = nil
                }

                if let url = resolvedURL, url.pathExtension.lowercased() == "bib" {
                    lock.lock()
                    if droppedBibURL == nil {
                        droppedBibURL = url
                    }
                    lock.unlock()
                }
            }
        }
        group.notify(queue: .main) {
            if let url = droppedBibURL {
                viewModel.handleDroppedBibFileURL(url)
            }
        }
        return true
    }

    private var snippetsTabView: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("LATEX3 (EXPL3 & XPARSE) SNIPPETS")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

            List(LaTeXCatalog.snippets) { snippet in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(snippet.title)
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Button("Insert") {
                            viewModel.insertSnippet(snippet)
                        }
                        .controlSize(.small)
                    }
                    Text(snippet.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(snippet.code)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.85))
                        .lineLimit(3)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .padding(.vertical, 4)
            }
            .listStyle(.plain)
        }
    }

    private var templatesTabView: some View {
        let orderedCategories = ["Academic Papers", "STEM & Theses", "LaTeX3 Core"]
        let extraCategories = Array(Set(LaTeXCatalog.templates.map(\.category)))
            .filter { !orderedCategories.contains($0) }
            .sorted()
        let categories = orderedCategories + extraCategories

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("ACADEMIC & LATEX3 TEMPLATES")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)

                Button {
                    viewModel.createNewBlankDocument()
                } label: {
                    Label("New Blank Document", systemImage: "doc.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("New Blank Document")
                .accessibilityHint("Creates a minimal Overleaf-style blank LaTeX document (Command-N)")

                Button {
                    uiState.wizardInitialTemplateId = nil
                    viewModel.showPaperWizardSheet = true
                } label: {
                    Label("New with Setup Wizard...", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .focused($isWizardButtonFocused)
                .accessibilityLabel("New with Setup Wizard")
                .accessibilityHint("Opens the Academic Paper Setup Wizard (Shift-Command-N)")
            }
            .padding(10)

            Divider()

            List {
                ForEach(categories, id: \.self) { category in
                    let items = LaTeXCatalog.templates.filter { $0.category == category }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { template in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Image(systemName: template.icon)
                                            .foregroundStyle(Color.accentColor)
                                        Text(template.name)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Spacer()
                                    }
                                    Text(template.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    HStack(spacing: 6) {
                                        Button("Load Starter") {
                                            viewModel.loadTemplate(template)
                                        }
                                        .controlSize(.mini)

                                        Button("Customize...") {
                                            uiState.wizardInitialTemplateId = template.id
                                            viewModel.showPaperWizardSheet = true
                                        }
                                        .controlSize(.mini)
                                        .buttonStyle(.bordered)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        } header: {
                            Text(category)
                                .font(.caption.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    // MARK: - Editor & PDF Panes

    private var editorPane: some View {
        let texFileName = viewModel.currentFileURL?.lastPathComponent ?? "Untitled.tex"
        let bibFileName = viewModel.activeProject?.bibFile ?? "references.bib"
        let isEditingBib = viewModel.activeEditorTarget.isBibSource
        let isProseTeXTab = viewModel.activeEditorTarget.isProseTeXDocument
        let activeTextBinding = Binding<String>(
            get: { viewModel.activeEditorBufferText },
            set: { viewModel.activeEditorBufferText = $0 }
        )

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(viewModel.openBufferTabs) { tab in
                            let isSelected = (viewModel.activeEditorTarget == tab)
                            let tabDirty = viewModel.isBufferDirty(tab)
                            let title = tab.tabTitle(mainTexName: texFileName, mainBibName: bibFileName)
                            let iconName: String = {
                                switch tab {
                                case .tex: return "chevron.left.forwardslash.chevron.right"
                                case .bib: return "books.vertical"
                                case .projectFile:
                                    if tab.isBibSource { return "books.vertical" }
                                    return tab.isProseTeXDocument ? "doc.text" : "slider.horizontal.3"
                                }
                            }()

                            HStack(spacing: 4) {
                                Button {
                                    viewModel.activeEditorTarget = tab
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: iconName)
                                        Text(title)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        if tab == .bib {
                                            Text("\(viewModel.bibEntries.filter { $0.entryType != "bibitem" }.count)")
                                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Color.pink.opacity(0.18))
                                                .foregroundStyle(.pink)
                                                .clipShape(Capsule())
                                        }
                                        if tabDirty {
                                            Circle()
                                                .fill(Color.orange)
                                                .frame(width: 5.5, height: 5.5)
                                        }
                                    }
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                }
                                .buttonStyle(.plain)
                                .help("Edit \(tab.displayName)")

                                if case .projectFile = tab {
                                    Button {
                                        viewModel.closeBufferTab(tab)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(.secondary)
                                            .padding(2)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Close tab \(title)")
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.08))
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
                            )
                        }

                        if !viewModel.rubricTargets.studentModeHideExpl3 && !isEditingBib {
                            Text("• LaTeX3")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 6)

                Button {
                    if viewModel.editorBarMode == .find || viewModel.editorBarMode == .findAndReplace {
                        viewModel.closeEditorBar()
                    } else {
                        viewModel.openFindBar(withReplace: false)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10))
                        Text(
                            (viewModel.editorBarMode == .find || viewModel.editorBarMode == .findAndReplace) && !viewModel.findMatches.isEmpty
                                ? "Find (\(viewModel.findMatches.count))"
                                : "Find"
                        )
                        .font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        (viewModel.editorBarMode == .find || viewModel.editorBarMode == .findAndReplace)
                            ? Color.accentColor.opacity(0.18)
                            : Color.secondary.opacity(0.09)
                    )
                    .foregroundStyle(
                        (viewModel.editorBarMode == .find || viewModel.editorBarMode == .findAndReplace)
                            ? Color.accentColor
                            : .secondary
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Find & Replace in Editor (⌘F / ⌥⌘F)")
                .accessibilityLabel("Find and Replace in Editor")

                if isProseTeXTab {
                    let activeLang = viewModel.effectiveSpellCheckLanguage
                    let magicOff = (viewModel.magicSpellCheckDirective == .disabled)
                    let spellActive = viewModel.proseSpellCheckEnabled && !magicOff
                    let hasIssues = spellActive && !viewModel.spellingIssues.isEmpty
                    let isSpellBarOpen = viewModel.editorBarMode == .spellCheck
                    Button {
                        if isSpellBarOpen {
                            viewModel.closeEditorBar()
                        } else {
                            viewModel.openSpellCheckerBar()
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: spellActive ? "textformat.abc" : "textformat.abc.dottedunderline")
                                .font(.system(size: 10))
                            Text(
                                !spellActive
                                    ? "\(activeLang.shortBadge) Off"
                                    : hasIssues
                                        ? "\(activeLang.shortBadge) • \(viewModel.spellingIssues.count)"
                                        : "\(activeLang.shortBadge) ✓"
                            )
                            .font(.system(size: 10, weight: .medium))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            isSpellBarOpen
                                ? Color.accentColor.opacity(0.18)
                                : hasIssues
                                    ? Color.orange.opacity(0.16)
                                    : Color.secondary.opacity(0.09)
                        )
                        .foregroundStyle(
                            isSpellBarOpen
                                ? Color.accentColor
                                : hasIssues
                                    ? .orange
                                    : .secondary
                        )
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("\(activeLang.displayName) Prose Spell Checker — click to inspect issues & suggestions (⇧⌘;)")
                    .accessibilityLabel("\(activeLang.displayName) Spell Checker")
                }

                Button {
                    uiState.goToLineDraft = "\(viewModel.cursorLine)"
                    viewModel.showGoToLinePopover.toggle()
                } label: {
                    Text("Ln \(viewModel.cursorLine)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.08))
                        .clipShape(Capsule())
                        .lineLimit(1)
                        .fixedSize()
                }
                .buttonStyle(.plain)
                .help("Go to Line... (⌘L)")
                .popover(isPresented: $viewModel.showGoToLinePopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Go to Line")
                            .font(.caption.weight(.semibold))
                        HStack(spacing: 6) {
                            TextField("Line #", text: $uiState.goToLineDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 96)
                                .onSubmit {
                                    if let line = Int(uiState.goToLineDraft.trimmingCharacters(in: .whitespaces)) {
                                        viewModel.goToLine(line)
                                    }
                                }
                            Button("Jump") {
                                if let line = Int(uiState.goToLineDraft.trimmingCharacters(in: .whitespaces)) {
                                    viewModel.goToLine(line)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            EditorFindSpellBarView(viewModel: viewModel)

            LaTeXCodeEditorView(
                text: activeTextBinding,
                cursorLine: $viewModel.cursorLine,
                jumpToLineRequest: $viewModel.jumpToLineRequest,
                pendingInsertion: $viewModel.pendingEditorInsertion,
                pendingReplacement: $viewModel.pendingEditorReplacement,
                pendingFocusRange: $viewModel.pendingEditorFocusRange,
                pendingCommand: $viewModel.pendingEditorCommand,
                diagnostics: viewModel.activeEditorTarget == .tex ? viewModel.diagnostics : [],
                fontSize: viewModel.editorFontSize,
                fontName: viewModel.editorFontName,
                customFonts: viewModel.customFonts,
                bibEntries: viewModel.bibEntries,
                spellingIssues: isProseTeXTab ? viewModel.spellingIssues : [],
                spellCheckEnabled: isProseTeXTab && viewModel.proseSpellCheckEnabled && viewModel.magicSpellCheckDirective != .disabled,
                activeSpellingIssueRange: (isProseTeXTab && viewModel.editorBarMode == .spellCheck)
                    ? {
                        let idx = viewModel.activeSpellingIssueIndex ?? 0
                        return (idx >= 0 && idx < viewModel.spellingIssues.count) ? viewModel.spellingIssues[idx].nsRange : nil
                    }()
                    : nil,
                findMatches: (viewModel.editorBarMode == .find || viewModel.editorBarMode == .findAndReplace)
                    ? viewModel.findMatches
                    : [],
                activeFindMatchIndex: (viewModel.editorBarMode == .find || viewModel.editorBarMode == .findAndReplace)
                    ? viewModel.activeFindMatchIndex
                    : nil,
                editorTheme: viewModel.editorTheme,
                lightBackground: viewModel.useLightEditorBackground,
                autoPairDelimiters: viewModel.autoPairDelimitersEnabled,
                isEditable: !viewModel.isEditorLockedForUpdate,
                onDropImageFile: { droppedURL in
                    viewModel.handleDroppedImageURL(droppedURL)
                },
                onPasteImage: { payload, cursorRect, anchorView in
                    presentClipboardFigurePopover(payload: payload, cursorRect: cursorRect, anchorView: anchorView)
                },
                onDropFontFiles: { droppedFontURLs in
                    viewModel.importCustomFonts(urls: droppedFontURLs)
                },
                onDropBibFile: { droppedBibURL in
                    viewModel.handleDroppedBibFileURL(droppedBibURL)
                },
                onApplySpellingFix: { issue, replacement in
                    viewModel.applySpellingSuggestion(issue, replacement: replacement)
                },
                onReplaceAllSpellingWord: { word, replacement in
                    viewModel.replaceAllSpellingOccurrences(word: word, with: replacement)
                },
                onIgnoreSpellingWord: { word in
                    viewModel.ignoreSpellingWord(word)
                },
                onLearnSpellingWord: { word in
                    viewModel.learnSpellingWord(word)
                },
                onSelectionContextChange: { selectedText, location in
                    viewModel.currentEditorSelectionText = selectedText
                    viewModel.currentEditorSelectionLocation = location
                },
                onOpenFindBar: { withReplace in
                    viewModel.openFindBar(withReplace: withReplace)
                },
                onFindNext: {
                    viewModel.findNextMatch()
                },
                onFindPrevious: {
                    viewModel.findPreviousMatch()
                },
                onUseSelectionForFind: {
                    viewModel.useSelectionForFind()
                },
                registerTextFlushHandler: { flushHandler in
                    viewModel.registerEditorTextFlushHandler(flushHandler)
                }
            )
        }
    }

    private var pdfPreviewPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text("Live PDF Preview")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()

                if viewModel.fastDraftModeEnabled {
                    Text("DRAFT")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.orange.opacity(0.18))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 4)

                Button {
                    viewModel.autoSyncPDFToCursorEnabled.toggle()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: viewModel.autoSyncPDFToCursorEnabled ? "scope" : "location.viewfinder")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Follow Cursor")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        viewModel.autoSyncPDFToCursorEnabled
                            ? Color.accentColor.opacity(0.18)
                            : Color.secondary.opacity(0.09)
                    )
                    .foregroundStyle(
                        viewModel.autoSyncPDFToCursorEnabled
                            ? Color.accentColor
                            : .secondary
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Automatically jump the rendered PDF preview to your editor cursor position as you move across lines (⌥⌘J)")
                .accessibilityLabel("Follow Cursor in PDF Preview")
                .accessibilityAddTraits(viewModel.autoSyncPDFToCursorEnabled ? [.isSelected] : [])

                Text("⌘-Click in PDF to jump to source")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.showPDFPreview = false
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(Color.secondary.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("Hide Live PDF Preview pane (⇧⌘P — restore from View → PDF Preview)")
                .accessibilityLabel("Hide PDF Preview")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            ZStack {
                PDFPreviewContainer(
                    pdfURL: viewModel.pdfURL,
                    pdfDocument: viewModel.pdfDocument,
                    pdfRevision: viewModel.pdfRevision,
                    forwardSyncBox: $viewModel.forwardSyncBox,
                    zoomScale: $viewModel.pdfZoomScale,
                    autoScales: $viewModel.pdfAutoScales,
                    onBackwardSync: { page, xPt, yTopPt in
                        viewModel.handleBackwardSync(page: page, xPt: xPt, yTopPt: yTopPt)
                    }
                )

                if viewModel.pdfURL == nil {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Compiling LaTeX3 document with Tectonic...")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    // MARK: - Badges & Status Bar

    @ViewBuilder
    private var compilationBadge: some View {
        switch viewModel.compilationState {
        case .idle:
            Label("Ready", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .compiling:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Rendering...")
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.12))
            .clipShape(Capsule())
        case .success(let durationMs, let pageCount):
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("PDF Ready (\(pageCount)p • \(durationMs) ms)")
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.green.opacity(0.12))
            .clipShape(Capsule())
        case .failed(let errorCount):
            Button {
                viewModel.showConsoleDrawer = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                    Text("\(errorCount) Error\(errorCount == 1 ? "" : "s")")
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.red.opacity(0.14))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var statusBar: some View {
        let errorCount = viewModel.diagnostics.filter { $0.severity == .error }.count
        let warningCount = viewModel.diagnostics.filter { $0.severity == .warning }.count
        let preflightIssueCount = viewModel.preflightReport.items.filter { $0.severity != .pass }.count
        let budgetDisplay = budgetPillDisplay()

        return HStack(spacing: 14) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showConsoleDrawer.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Label("\(errorCount)", systemImage: "xmark.circle.fill")
                        .foregroundStyle(errorCount > 0 ? .red : .secondary)
                    Label("\(warningCount)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(warningCount > 0 ? .orange : .secondary)
                }
                .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(errorCount) errors, \(warningCount) warnings")
            .accessibilityHint("Toggles the diagnostics drawer")

            Button {
                viewModel.selectedDiagnosticTab = 1
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showConsoleDrawer = true
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: preflightIssueCount == 0 ? "checkmark.seal.fill" : "checklist")
                        .foregroundStyle(preflightIssueCount == 0 ? .green : .orange)
                    Text(preflightIssueCount == 0 ? "Pre-Flight Ready" : "Pre-Flight: \(preflightIssueCount)")
                }
                .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(preflightIssueCount == 0 ? "Pre-Flight Ready" : "Pre-Flight \(preflightIssueCount) issues")
            .accessibilityHint("Opens the Academic Pre-Flight checklist tab")

            if let firstError = viewModel.diagnostics.first(where: { $0.severity == .error }) {
                Text(firstError.message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .lineLimit(1)
            } else if let repoMsg = viewModel.repoStatusMessage, !repoMsg.isEmpty {
                Text(repoMsg)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: budgetDisplay.icon)
                        .foregroundStyle(budgetDisplay.color)
                    Text(budgetDisplay.label)
                        .foregroundStyle(budgetDisplay.isWarning ? budgetDisplay.color : .secondary)
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .help(budgetDisplay.accessibilityValue)

                Text("•")
                    .foregroundStyle(.quaternary)
                Text("\(viewModel.documentStats.mathCount) math")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)

                if !viewModel.rubricTargets.studentModeHideExpl3 {
                    Text("•")
                        .foregroundStyle(.quaternary)
                    Text("\(viewModel.documentStats.expl3SymbolCount) expl3")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            Text("|")
                .foregroundStyle(.quaternary)

            // Microsoft Office–style bottom-right Zoom controls (or Show PDF button when hidden)
            if viewModel.showPDFPreview {
                HStack(spacing: 3) {
                    Button {
                        viewModel.zoomOutPDF()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 20, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(!viewModel.pdfAutoScales && viewModel.pdfZoomScale <= DocumentViewModel.minPDFZoomScale)
                    .help("Zoom Out PDF Preview (⌥⌘-)")
                    .accessibilityLabel("Zoom Out PDF Preview")

                    Button {
                        viewModel.resetPDFZoomToFit()
                    } label: {
                        Text("\(Int((viewModel.pdfZoomScale * 100).rounded()))%")
                            .font(.system(size: 11, weight: viewModel.pdfAutoScales ? .regular : .semibold).monospacedDigit())
                            .foregroundStyle(viewModel.pdfAutoScales ? .secondary : .primary)
                            .frame(minWidth: 38, minHeight: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.pdfAutoScales ? "Auto-Fit Width Active" : "Click to Reset PDF Zoom to Fit Width (⌥⌘0)")
                    .accessibilityLabel("Reset PDF Zoom to Fit Width")

                    Button {
                        viewModel.zoomInPDF()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 20, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(!viewModel.pdfAutoScales && viewModel.pdfZoomScale >= DocumentViewModel.maxPDFZoomScale)
                    .help("Zoom In PDF Preview (⌥⌘+)")
                    .accessibilityLabel("Zoom In PDF Preview")
                }
                .fixedSize()
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.showPDFPreview = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sidebar.right")
                            .font(.system(size: 10))
                        Text("Show PDF")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.secondary.opacity(0.10))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Show Live PDF Preview pane (⇧⌘P)")
                .accessibilityLabel("Show PDF Preview")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private func budgetPillDisplay() -> (
        label: String,
        icon: String,
        color: Color,
        isWarning: Bool,
        accessibilityValue: String
    ) {
        let proseWords = viewModel.academicStats.proseWordCount
        let pages = max(viewModel.academicStats.pageCount, 1)
        let targetWords = viewModel.rubricTargets.targetProseWords
        let maxPages = viewModel.rubricTargets.maxPageCount

        let wordPart: String
        if let targetWords, targetWords > 0 {
            wordPart = "\(proseWords) / \(targetWords) words"
        } else {
            wordPart = "\(proseWords) words"
        }

        let pagePart: String
        if let maxPages, maxPages > 0 {
            pagePart = "\(pages)/\(maxPages)p"
        } else {
            pagePart = "\(pages)p"
        }

        var isOver = false
        var isNear = false
        var statusSummary = "on track"

        if let targetWords, targetWords > 0 {
            let ratio = Double(proseWords) / Double(targetWords)
            if proseWords > targetWords {
                isOver = true
                statusSummary = "over word limit"
            } else if ratio >= 0.90 {
                isNear = true
                statusSummary = "near word limit"
            }
        }
        if let maxPages, maxPages > 0, pages > maxPages {
            isOver = true
            statusSummary = "over page limit"
        }

        let icon: String
        let color: Color
        if isOver {
            icon = "exclamationmark.octagon.fill"
            color = .red
        } else if isNear {
            icon = "exclamationmark.triangle.fill"
            color = .orange
        } else {
            icon = "doc.text"
            color = .secondary
        }

        let accessibilityValue = "\(wordPart), \(pagePart), \(statusSummary)"
        return ("\(wordPart) • \(pagePart)", icon, color, isOver || isNear, accessibilityValue)
    }

    private func badgeColor(for badge: String) -> Color {
        switch badge {
        case "expl3": return .purple
        case "xparse": return .indigo
        case "env": return .teal
        default: return .blue
        }
    }

    // MARK: - GitHub Multi-Project Sidebar Strip

    @ViewBuilder
    private var githubWorkspaceHeaderStrip: some View {
        if let repo = viewModel.activeRepo {
            let syncVisual = syncStatusVisual(for: viewModel.gitSyncState)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: syncVisual.icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(syncVisual.color)
                        .help("GitHub sync status: \(syncVisual.title)")
                        .accessibilityHidden(true)

                    Text(repo.fullName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)

                    Spacer()

                    Text(repo.branch)
                        .font(.system(size: 10, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(Capsule())
                }

                HStack(spacing: 6) {
                    Menu {
                        if viewModel.repoProjects.isEmpty {
                            Text("No projects yet")
                        } else {
                            ForEach(viewModel.repoProjects) { project in
                                Button {
                                    requestSwitchProject(project)
                                } label: {
                                    HStack {
                                        Text(project.displayName)
                                        if viewModel.activeProject?.id == project.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }

                        Divider()

                        Button {
                            viewModel.showNewRepoProjectSheet = true
                        } label: {
                            Label("New Project in Repo...", systemImage: "folder.badge.plus")
                        }

                        if let active = viewModel.activeProject {
                            Button {
                                viewModel.showProjectHistorySheet = true
                            } label: {
                                Label("Project Commit History...", systemImage: "clock.arrow.circlepath")
                            }

                            Button(role: .destructive) {
                                uiState.projectPendingDeletion = active
                                uiState.showDeleteProjectConfirm = true
                            } label: {
                                Label("Delete '\(active.displayName)'...", systemImage: "trash")
                            }
                        }

                        Divider()

                        Button {
                            viewModel.showRepoSetupSheet = true
                        } label: {
                            Label("Repository Settings & Switch Repo...", systemImage: "gearshape")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder.fill")
                                .font(.caption)
                                .foregroundStyle(.blue)
                            Text(viewModel.activeProject?.displayName ?? "Select or Create Project...")
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            if viewModel.hasUnsavedBufferEdits {
                                Circle()
                                    .fill(Color.orange)
                                    .frame(width: 6, height: 6)
                                    .help("Uncommitted edits")
                            }
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(NSColor.textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .menuStyle(.borderlessButton)
                    .accessibilityLabel("Active repository project")
                    .accessibilityValue(viewModel.activeProject?.displayName ?? "None selected")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(NSColor.windowBackgroundColor).opacity(0.65))
            .accessibilityElement(children: .contain)
        } else {
            HStack(spacing: 6) {
                Button {
                    viewModel.showRepoSetupSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "link.badge.plus")
                            .foregroundStyle(.blue)
                        Text("Connect GitHub Repo...")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(NSColor.textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .focused($isRepoSidebarFocused)
                .help("Connect a GitHub repository to manage and version multiple LaTeX projects (⇧⌘G)")
                .accessibilityLabel("Connect GitHub Repository")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    private func syncStatusVisual(for state: GitSyncState) -> (title: String, icon: String, color: Color, isWarning: Bool) {
        switch state {
        case .disconnected:
            return ("Disconnected", "icloud.slash", .secondary, false)
        case .idle(let ahead, let behind, _):
            if ahead > 0 && behind > 0 {
                return ("\(ahead)↑ \(behind)↓", "arrow.up.arrow.down.circle.fill", .orange, true)
            } else if ahead > 0 {
                return ("\(ahead) Ahead", "arrow.up.circle.fill", .blue, false)
            } else if behind > 0 {
                return ("\(behind) Behind", "arrow.down.circle.fill", .orange, true)
            }
            return ("Synced", "checkmark.icloud.fill", .green, false)
        case .committing:
            return ("Committing...", "arrow.triangle.branch", .blue, false)
        case .syncing(let status):
            return (status.isEmpty ? "Syncing..." : status, "arrow.triangle.2.circlepath", .blue, false)
        case .offlinePendingPush(let ahead):
            return ("\(max(1, ahead)) Local • Offline", "icloud.slash.fill", .orange, true)
        case .conflict(let files, _):
            return ("Conflict (\(max(1, files.count)))", "exclamationmark.triangle.fill", .red, true)
        case .failed:
            return ("Sync Error", "xmark.octagon.fill", .red, true)
        }
    }

    private func requestSwitchProject(_ project: AcademicProjectDescriptor) {
        guard project.id != viewModel.activeProject?.id else { return }
        if viewModel.hasUnsavedBufferEdits {
            uiState.pendingProjectToSwitch = project
            uiState.showDirtySwitchAlert = true
        } else {
            Task { await viewModel.openProjectFromActiveRepo(project) }
        }
    }
}

@MainActor
private final class DiagnosticsDrawerUIState: ObservableObject {
    @Published var expandedRawIDs: Set<String> = []
}

public struct DiagnosticsDrawerView: View {
    @ObservedObject var viewModel: DocumentViewModel
    @StateObject private var uiState = DiagnosticsDrawerUIState()
    @FocusState private var isDiagnosticsListFocused: Bool

    public var body: some View {
        let contextAnalysis = viewModel.contextAnalysis
        let preflightIssueCount = viewModel.preflightReport.items.filter { $0.severity != .pass }.count

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("", selection: $viewModel.selectedDiagnosticTab) {
                    Text("Diagnostics (\(viewModel.diagnostics.count))").tag(0)
                    Text("Pre-Flight (\(preflightIssueCount))").tag(1)
                    Text("Full TeX Transcript").tag(2)
                    Text("Context Suggestions (\(contextAnalysis.items.count))").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 620)

                if viewModel.selectedDiagnosticTab == 3 {
                    Label(contextAnalysis.contextBadge, systemImage: "sparkles")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12))
                        .clipShape(Capsule())
                }

                Spacer()

                Button {
                    viewModel.showConsoleDrawer = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close diagnostics drawer")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            if viewModel.selectedDiagnosticTab == 0 {
                diagnosticsTabContent
            } else if viewModel.selectedDiagnosticTab == 1 {
                PreflightChecklistView(viewModel: viewModel)
            } else if viewModel.selectedDiagnosticTab == 2 {
                VirtualTeXTranscriptView(
                    transcript: viewModel.consoleLog.isEmpty ? "No transcript output yet." : viewModel.consoleLog
                )
            } else {
                List(contextAnalysis.items) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundStyle(.yellow)
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(item.category)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14))
                                    .foregroundStyle(Color.accentColor)
                                    .clipShape(Capsule())
                            }

                            Text(item.explanation)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer()

                        if let actionLabel = item.actionLabel {
                            Button(actionLabel) {
                                viewModel.applyContextAdvice(item)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var diagnosticsTabContent: some View {
        if viewModel.diagnostics.isEmpty && viewModel.demystifiedDiagnostics.isEmpty {
            HStack {
                Spacer()
                Label("No errors or warnings reported by Tectonic.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.secondary)
                    .padding()
                Spacer()
            }
            .frame(maxHeight: .infinity)
            .focused($isDiagnosticsListFocused)
        } else if !viewModel.demystifiedDiagnostics.isEmpty {
            List(viewModel.demystifiedDiagnostics) { item in
                let isExpanded = uiState.expandedRawIDs.contains(item.id)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: iconName(for: item.severity))
                            .foregroundStyle(color(for: item.severity))

                        if let line = item.line {
                            Button("Line \(line)") {
                                viewModel.jumpToLineRequest = line
                                viewModel.cursorLine = line
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .accessibilityLabel("Jump to line \(line)")
                        } else {
                            Text("Global")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 56, alignment: .leading)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.shortTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(item.explanation)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer()

                        HStack(spacing: 6) {
                            if !item.rawMessage.isEmpty {
                                Button(isExpanded ? "Hide Log" : "Raw Log") {
                                    if isExpanded {
                                        uiState.expandedRawIDs.remove(item.id)
                                    } else {
                                        uiState.expandedRawIDs.insert(item.id)
                                    }
                                }
                                .buttonStyle(.borderless)
                                .font(.caption2)
                                .accessibilityLabel(isExpanded ? "Hide raw compiler message" : "Show raw compiler message")
                            }

                            if let fixTitle = item.fixButtonTitle, let op = item.fixOperation {
                                Button(fixTitle) {
                                    viewModel.applyAcademicFix(op)
                                    isDiagnosticsListFocused = true
                                    let lineSuffix = item.line.map { " on line \($0)" } ?? ""
                                    NSAccessibility.post(
                                        element: NSApp as Any,
                                        notification: .announcementRequested,
                                        userInfo: [.announcement: "Applied fix: \(fixTitle)\(lineSuffix)"]
                                    )
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .accessibilityLabel("Auto-fix: \(fixTitle)")
                                .accessibilityHint("Applies deterministic LaTeX fix and recompiles")
                            }
                        }
                    }

                    if isExpanded && !item.rawMessage.isEmpty {
                        Text(item.rawMessage)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 3)
                .accessibilityElement(children: .contain)
            }
            .listStyle(.plain)
            .focused($isDiagnosticsListFocused)
        } else {
            List(viewModel.diagnostics) { diag in
                Button {
                    if let line = diag.line {
                        viewModel.jumpToLineRequest = line
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: iconName(for: diag.severity))
                            .foregroundStyle(color(for: diag.severity))

                        if let line = diag.line {
                            Text("Line \(line)")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .frame(width: 64, alignment: .leading)
                        } else {
                            Text("Global")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 64, alignment: .leading)
                        }

                        Text(diag.message)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)

                        Spacer()
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
    }

    private func iconName(for severity: DiagnosticSeverity) -> String {
        switch severity {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func color(for severity: DiagnosticSeverity) -> Color {
        switch severity {
        case .error: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}

/// Non-contiguous AppKit `NSTextView` wrapper for multi-thousand-line TeX `.log` transcripts so opening or scrolling
/// the transcript drawer never triggers O(N) SwiftUI `Text` layout stalls.
struct VirtualTeXTranscriptView: NSViewRepresentable {
    let transcript: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(
            containerSize: NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = NSTextView(frame: .zero, textContainer: textContainer)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        textView.textColor = NSColor.labelColor
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.string = transcript

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != transcript {
            textView.string = transcript
        }
    }
}

private struct AutoUpdateLockDialogView: View {
    @ObservedObject var viewModel: DocumentViewModel

    var body: some View {
        let targetVersion = viewModel.availableUpdate?.latestVersion ?? "Latest"

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 42, height: 42)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Updating LaTeXaP to v\(targetVersion)")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Editing is paused while the update installs so no work can be lost.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            if !viewModel.autoUpdateSavedWorkSummary.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 14))
                    Text(viewModel.autoUpdateSavedWorkSummary)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.green.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.green.opacity(0.28), lineWidth: 1)
                )
            }

            if let err = viewModel.updateInstallErrorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text("Update Could Not Complete")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.red.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.red.opacity(0.25), lineWidth: 1)
                )
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(viewModel.updateStatusMessage ?? "Downloading and verifying LaTeXaP v\(targetVersion)...")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(.vertical, 4)
            }

            Divider()

            HStack {
                if let url = viewModel.availableUpdate?.htmlURL {
                    Button("Release Notes...") {
                        NSWorkspace.shared.open(url)
                    }
                    .controlSize(.small)
                }

                Spacer()

                if viewModel.updateInstallErrorMessage != nil {
                    Button("Postpone & Resume Editing") {
                        viewModel.postponeAutomatedUpdateAndUnlockEditor()
                    }
                    .controlSize(.regular)

                    Button("Retry Update") {
                        viewModel.retryLockedUpdateInstall()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                } else {
                    Button("Postpone Update") {
                        viewModel.postponeAutomatedUpdateAndUnlockEditor()
                    }
                    .controlSize(.regular)
                    .help("Cancel download for this session and unlock the editor")
                }
            }
        }
        .padding(22)
        .frame(width: 460)
    }
}
