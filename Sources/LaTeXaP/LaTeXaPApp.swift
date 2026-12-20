import AppKit
import SwiftUI

extension Notification.Name {
    static let latexapRequestSubmissionExport = Notification.Name("LaTeXaPRequestSubmissionExport")
}

enum AppMetadata {
    static let version = "0.6.2"
    static let build = "22"
    static let repoURLString = "https://github.com/jameslloyd/LaTeXaP"
    static let repoGitURLString = "https://github.com/jameslloyd/LaTeXaP.git"
    static let repoURL = URL(string: "https://github.com/jameslloyd/LaTeXaP")!

    @MainActor
    static func showAboutPanel() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 3

        let bodyFont = NSFont.systemFont(ofSize: 11.5)
        let linkFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)

        let credits = NSMutableAttributedString(
            string: "Modern macOS LaTeX3 (expl3 + xparse) Studio\nEmbedded Tectonic Engine • Live SyncTeX Preview\n\nGitHub Repository:\n",
            attributes: [
                .font: bodyFont,
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
        )

        let linkAttr = NSAttributedString(
            string: repoGitURLString,
            attributes: [
                .font: linkFont,
                .link: repoURL,
                .foregroundColor: NSColor.linkColor,
                .paragraphStyle: paragraph
            ]
        )
        credits.append(linkAttr)

        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "LaTeXaP",
            .applicationVersion: version,
            .version: build,
            .credits: credits
        ])
    }
}

@main
struct LaTeXaPApp: App {
    @StateObject private var viewModel = DocumentViewModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        if let icnsPath = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
           let icon = NSImage(contentsOfFile: icnsPath) {
            NSApplication.shared.applicationIconImage = icon
        } else {
            let devIconURL = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/AppIcon.icns")
            if let icon = NSImage(contentsOf: devIconURL) {
                NSApplication.shared.applicationIconImage = icon
            }
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("LaTeXaP — Modern LaTeX3 Studio") {
            MainWorkspaceView(viewModel: viewModel)
                .frame(minWidth: 980, minHeight: 640)
                .onAppear {
                    if ProcessInfo.processInfo.environment["LATEXAP_EXPORT_SCREENSHOTS"] == "1" {
                        Task { @MainActor in
                            await Self.exportScreenshots(viewModel: viewModel)
                        }
                    }
                }
        }
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About LaTeXaP") {
                    AppMetadata.showAboutPanel()
                }
                Button("Check for Updates...") {
                    viewModel.checkForUpdatesInteractively()
                }
                Toggle("Automatically Update to Latest Release", isOn: $viewModel.autoUpdateEnabled)
                if let update = viewModel.availableUpdate {
                    Button("Install Update v\(update.latestVersion) & Relaunch...") {
                        viewModel.installAvailableUpdate()
                    }
                    .disabled(viewModel.isInstallingUpdate)
                }
                Button("GitHub Repository (jameslloyd/LaTeXaP)...") {
                    NSWorkspace.shared.open(AppMetadata.repoURL)
                }
            }

            CommandGroup(replacing: .help) {
                Button("LaTeXaP Version \(AppMetadata.version) (Build \(AppMetadata.build))") {
                    AppMetadata.showAboutPanel()
                }
                Button("Check for Updates...") {
                    viewModel.checkForUpdatesInteractively()
                }
                Toggle("Automatically Update to Latest Release", isOn: $viewModel.autoUpdateEnabled)
                if let update = viewModel.availableUpdate {
                    Button("Install Update v\(update.latestVersion) & Relaunch...") {
                        viewModel.installAvailableUpdate()
                    }
                    .disabled(viewModel.isInstallingUpdate)
                }
                Divider()
                Button("LaTeXaP on GitHub (https://github.com/jameslloyd/LaTeXaP.git)") {
                    NSWorkspace.shared.open(AppMetadata.repoURL)
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("New Blank Document") {
                    viewModel.createNewBlankDocument()
                }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(viewModel.isEditorLockedForUpdate)

                Button("New Academic Paper Wizard...") {
                    viewModel.showPaperWizardSheet = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(viewModel.isEditorLockedForUpdate)

                Menu("New from Starter Template") {
                    ForEach(LaTeXCatalog.templates) { template in
                        Button(template.name) {
                            viewModel.loadTemplate(template)
                        }
                    }
                }
                .disabled(viewModel.isEditorLockedForUpdate)

                Button("Open LaTeX File...") {
                    viewModel.openTexFile()
                }
                .keyboardShortcut("o", modifiers: [.command])
                .disabled(viewModel.isEditorLockedForUpdate)

                Menu("Open Recent") {
                    if viewModel.recentDocumentPaths.isEmpty {
                        Button("No Recent Documents") {}
                            .disabled(true)
                    } else {
                        ForEach(viewModel.recentDocumentPaths, id: \.self) { path in
                            let leaf = (path as NSString).lastPathComponent
                            let parent = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
                            Button("\(leaf) — \(parent)") {
                                viewModel.openRecentDocument(atPath: path)
                            }
                        }
                        Divider()
                        Button("Clear Menu") {
                            viewModel.clearRecentDocuments()
                        }
                    }
                }

                Divider()

                Button("Save") {
                    viewModel.saveDocument()
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button("Save & Commit with Message...") {
                    Task { await viewModel.prepareCustomCommitPopover() }
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(viewModel.activeRepo == nil || viewModel.activeProject == nil)

                Toggle("Suggest Commit Message on Save", isOn: $viewModel.suggestCommitDialogOnSave)

                Button("Save As...") {
                    viewModel.saveTexFile(saveAs: true)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("Export PDF...") {
                    viewModel.exportPDF()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Button("Export Submission Bundle (.zip)...") {
                    NotificationCenter.default.post(name: .latexapRequestSubmissionExport, object: nil)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift, .option])
            }

            CommandGroup(after: .textEditing) {
                Divider()

                Button("Find...") {
                    viewModel.openFindBar(withReplace: false)
                }
                .keyboardShortcut("f", modifiers: [.command])

                Button("Find and Replace...") {
                    viewModel.openFindBar(withReplace: true)
                }
                .keyboardShortcut("f", modifiers: [.command, .option])

                Button("Find Next") {
                    viewModel.findNextMatch()
                }
                .keyboardShortcut("g", modifiers: [.command])
                .disabled(viewModel.findQuery.isEmpty)

                Button("Find Previous") {
                    viewModel.findPreviousMatch()
                }
                .keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(viewModel.findQuery.isEmpty)

                Button("Use Selection for Find") {
                    viewModel.useSelectionForFind()
                }
                .keyboardShortcut("e", modifiers: [.command])

                Button("Go to Line...") {
                    viewModel.showGoToLinePopover = true
                }
                .keyboardShortcut("l", modifiers: [.command])

                Divider()

                Button("Toggle % Line Comment") {
                    viewModel.performEditorCommand(.toggleComment)
                }
                .keyboardShortcut("/", modifiers: [.command])
                .disabled(viewModel.isEditorLockedForUpdate)

                Button("Indent Lines") {
                    viewModel.performEditorCommand(.indentSelection)
                }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(viewModel.isEditorLockedForUpdate)

                Button("Outdent Lines") {
                    viewModel.performEditorCommand(.outdentSelection)
                }
                .keyboardShortcut("[", modifiers: [.command])
                .disabled(viewModel.isEditorLockedForUpdate)

                Menu("LaTeX Formatting") {
                    Button("Bold (\\textbf{...})") {
                        viewModel.performEditorCommand(.wrapBold)
                    }
                    .keyboardShortcut("b", modifiers: [.command, .control])

                    Button("Italic / Emphasis (\\emph{...})") {
                        viewModel.performEditorCommand(.wrapItalic)
                    }
                    .keyboardShortcut("i", modifiers: [.command])

                    Button("Monospace (\\texttt{...})") {
                        viewModel.performEditorCommand(.wrapMonospace)
                    }
                    .keyboardShortcut("m", modifiers: [.command, .shift])

                    Button("Inline Math ($...$)") {
                        viewModel.performEditorCommand(.wrapInlineMath)
                    }
                    .keyboardShortcut("m", modifiers: [.command, .control])

                    Button("Wrap in \\begin{...}...\\end{...}") {
                        viewModel.performEditorCommand(.wrapEnvironment("environment"))
                    }
                    .keyboardShortcut("e", modifiers: [.command, .control])
                }
                .disabled(viewModel.isEditorLockedForUpdate)

                Toggle("Auto-Pair Delimiters ({}, [], (), $$)", isOn: $viewModel.autoPairDelimitersEnabled)

                Divider()

                Button("Check Document Spelling (\(viewModel.effectiveSpellCheckLanguage.displayName))...") {
                    viewModel.openSpellCheckerBar()
                }
                .keyboardShortcut(";", modifiers: [.command, .shift])
            }

            CommandMenu("Typeset & LaTeX3") {
                Button("Compile Now (Tectonic)") {
                    Task { await viewModel.compileNow() }
                }
                .keyboardShortcut("b", modifiers: [.command])

                Toggle("Live Auto-Compile", isOn: $viewModel.autoCompileEnabled)

                Divider()

                Button("Quick Citation Picker...") {
                    viewModel.showCitationPickerPopover = true
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button("Forward SyncTeX (Editor → PDF)") {
                    viewModel.triggerForwardSync()
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])

                Toggle("Follow Cursor in PDF Preview (Auto-SyncTeX)", isOn: $viewModel.autoSyncPDFToCursorEnabled)
                    .keyboardShortcut("j", modifiers: [.command, .option])

                Button("Toggle Diagnostics Console") {
                    viewModel.showConsoleDrawer.toggle()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                Toggle(
                    "Alias \\emph to \\textit (\\let\\emph\\textit)",
                    isOn: Binding(
                        get: { viewModel.isEmphAliasToTextitEnabled },
                        set: { viewModel.toggleEmphToTextitAlias($0) }
                    )
                )

                Menu("Insert LaTeX3 (expl3 / xparse) Snippet") {
                    ForEach(LaTeXCatalog.snippets) { snippet in
                        Button(snippet.title) {
                            viewModel.insertSnippet(snippet)
                        }
                    }
                }
            }

            CommandMenu("View") {
                Toggle("Show Left Sidebar", isOn: $viewModel.showSidebar)

                Toggle("Show PDF Preview", isOn: $viewModel.showPDFPreview)
                    .keyboardShortcut("p", modifiers: [.command, .shift])

                Toggle("Show Diagnostics Console", isOn: $viewModel.showConsoleDrawer)

                Divider()

                Picker("Editing Pane Theme", selection: $viewModel.editorTheme) {
                    ForEach(EditorTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }

                Toggle("Light Editor Background", isOn: $viewModel.useLightEditorBackground)

                Toggle("Prose Spellcheck (\(viewModel.effectiveSpellCheckLanguage.shortBadge))", isOn: $viewModel.proseSpellCheckEnabled)
                    .keyboardShortcut(";", modifiers: [.command, .option])

                Menu("Spellcheck Dictionary") {
                    Picker("Language", selection: $viewModel.spellCheckLanguage) {
                        ForEach(SpellCheckLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                }

                Toggle(
                    "Student Mode (Hide LaTeX3 Metrics)",
                    isOn: Binding(
                        get: { viewModel.rubricTargets.studentModeHideExpl3 },
                        set: { newValue in
                            var updated = viewModel.rubricTargets
                            updated.studentModeHideExpl3 = newValue
                            viewModel.updateRubricTargets(updated)
                        }
                    )
                )

                Divider()

                Button("Add Custom Font...") {
                    viewModel.openImportFontPanel()
                }

                Button("Manage Fonts...") {
                    viewModel.showFontManagerSheet = true
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Reset Editor Font to Default") {
                    viewModel.resetEditorFontToDefault()
                }

                Divider()

                Button("Increase Editor Font Size") {
                    viewModel.editorFontSize = min(24, viewModel.editorFontSize + 1)
                }
                .keyboardShortcut("+", modifiers: [.command])

                Button("Decrease Editor Font Size") {
                    viewModel.editorFontSize = max(10, viewModel.editorFontSize - 1)
                }
                .keyboardShortcut("-", modifiers: [.command])

                Divider()

                Button("Zoom In PDF Preview") {
                    viewModel.zoomInPDF()
                }
                .keyboardShortcut("+", modifiers: [.command, .option])

                Button("Zoom Out PDF Preview") {
                    viewModel.zoomOutPDF()
                }
                .keyboardShortcut("-", modifiers: [.command, .option])

                Button("Zoom PDF Preview to Fit") {
                    viewModel.resetPDFZoomToFit()
                }
                .keyboardShortcut("0", modifiers: [.command, .option])
            }

            CommandMenu("GitHub") {
                Button("Connect GitHub Repository...") {
                    viewModel.showRepoSetupSheet = true
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])

                Button("New Project in Repository...") {
                    viewModel.showNewRepoProjectSheet = true
                }
                .disabled(viewModel.activeRepo == nil)

                Divider()

                Button("Sync with GitHub") {
                    Task { await viewModel.syncActiveRepository() }
                }
                .disabled(viewModel.activeRepo == nil || viewModel.gitSyncState.isBusy)

                Button("Project Commit History...") {
                    viewModel.showProjectHistorySheet = true
                }
                .keyboardShortcut("h", modifiers: [.command, .option])
                .disabled(viewModel.activeProject == nil)
            }
        }
    }

    @MainActor
    private static func exportScreenshots(viewModel: DocumentViewModel) async {
        let outDir = URL(fileURLWithPath: "/Users/james/code/LaTeXaP/docs/screenshots")
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // Wait for initial compilation & PDF render
        try? await Task.sleep(nanoseconds: 2_600_000_000)

        func snapshotWindow(to filename: String) {
            guard let window = NSApplication.shared.windows.first(where: { $0.isVisible && $0.frame.width > 600 }),
                  let contentView = window.contentView?.superview ?? window.contentView
            else { return }
            let bounds = contentView.bounds
            guard let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
            contentView.cacheDisplay(in: bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: outDir.appendingPathComponent(filename))
            }
        }

        // 1. Main Workspace: LaTeX3 Showcase + Outline + Context Suggestions Drawer
        viewModel.loadTemplate(LaTeXCatalog.defaultTemplate)
        viewModel.selectedSidebarTab = "Outline"
        viewModel.showConsoleDrawer = true
        viewModel.selectedDiagnosticTab = 2
        viewModel.cursorLine = 32
        try? await Task.sleep(nanoseconds: 2_800_000_000)
        snapshotWindow(to: "01-latex3-studio-workspace.png")

        // 2. Academic Research Article Template + Packages Sidebar (showing Python & LaTeX3 packages)
        if let academic = LaTeXCatalog.templates.first(where: { $0.id == "academic-paper" }) {
            viewModel.loadTemplate(academic)
        }
        viewModel.selectedSidebarTab = "Packages"
        viewModel.packageSearchText = ""
        viewModel.showConsoleDrawer = false
        try? await Task.sleep(nanoseconds: 2_800_000_000)
        snapshotWindow(to: "02-academic-paper-and-packages.png")

        // 3. Python & Scientific Computing Template + LaTeX3 Snippets Sidebar
        if let pythonTpl = LaTeXCatalog.templates.first(where: { $0.id == "python-scientific" }) {
            viewModel.loadTemplate(pythonTpl)
        }
        viewModel.selectedSidebarTab = "LaTeX3"
        viewModel.showConsoleDrawer = true
        viewModel.selectedDiagnosticTab = 0
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        snapshotWindow(to: "03-python-scientific-and-snippets.png")

        NSApplication.shared.terminate(nil)
    }
}
