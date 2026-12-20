import AppKit
import Combine
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class DocumentViewModel: ObservableObject {
    @Published public var sourceText: String {
        didSet {
            if sourceText != oldValue {
                refreshDirtyFlag()
                refreshDerivedMetadata(immediateHeavyAnalysis: false)
                if activeEditorTarget == .tex, !findQuery.isEmpty,
                   (editorBarMode == .find || editorBarMode == .findAndReplace) {
                    scheduleDebouncedFindMatchesRecompute()
                }
                if autoCompileEnabled, !isInGitConflictState {
                    scheduleDebouncedCompilation()
                }
            }
        }
    }

    public static let minPDFZoomScale: CGFloat = 0.25
    public static let maxPDFZoomScale: CGFloat = 4.0
    public static let pdfZoomStep: CGFloat = 0.15

    @Published public var currentFileURL: URL?
    @Published public var cursorLine: Int = 1 {
        didSet {
            if cursorLine != oldValue {
                handleCursorLineChanged(to: cursorLine)
                scheduleDebouncedContextAnalysis()
            }
        }
    }
    @Published public var autoSyncPDFToCursorEnabled: Bool = false {
        didSet {
            userDefaults.set(autoSyncPDFToCursorEnabled, forKey: Self.autoSyncPDFToCursorDefaultsKey)
            if autoSyncPDFToCursorEnabled, !oldValue, activeEditorTarget == .tex {
                triggerForwardSync()
            } else if !autoSyncPDFToCursorEnabled {
                autoForwardSyncTask?.cancel()
            }
        }
    }
    @Published public var jumpToLineRequest: Int?
    @Published public var forwardSyncBox: SyncTeXBox?
    @Published public var pdfZoomScale: CGFloat = 1.0
    @Published public var pdfAutoScales: Bool = true

    @Published public var compilationState: CompilationState = .idle
    @Published public var diagnostics: [LaTeXDiagnostic] = []
    @Published public var staticLintWarnings: [LaTeXDiagnostic] = []
    @Published public var consoleLog: String = ""
    @Published public var pdfURL: URL?
    @Published public var pdfDocument: PDFDocument?
    @Published public var pdfRevision: Int = 0
    @Published public var synctexData: SyncTeXData?
    @Published public var fastDraftModeEnabled: Bool = false {
        didSet {
            if fastDraftModeEnabled != oldValue, autoCompileEnabled, !isInGitConflictState {
                scheduleDebouncedCompilation()
            }
        }
    }
    @Published public var outlineItems: [DocumentOutlineItem] = []
    @Published public var bibEntries: [BibEntry] = []
    @Published public var documentLabels: [DocumentLabelItem] = []
    @Published public var documentStats: DocumentStats = DocumentStats()

    @Published public var autoCompileEnabled: Bool = true {
        didSet {
            userDefaults.set(autoCompileEnabled, forKey: Self.autoCompileEnabledDefaultsKey)
            if autoCompileEnabled, !oldValue, !isInGitConflictState {
                scheduleDebouncedCompilation()
            }
        }
    }
    @Published public var showConsoleDrawer: Bool = true
    @Published public var showSidebar: Bool = true
    @Published public var showPDFPreview: Bool = true {
        didSet {
            userDefaults.set(showPDFPreview, forKey: Self.showPDFPreviewDefaultsKey)
            if !showPDFPreview {
                autoForwardSyncTask?.cancel()
            } else if showPDFPreview, !oldValue, autoSyncPDFToCursorEnabled, activeEditorTarget.isProseTeXDocument {
                triggerForwardSync()
            }
        }
    }
    @Published public var editorFontSize: CGFloat = 13.5 {
        didSet {
            let clamped = min(max(editorFontSize, 10.0), 24.0)
            if clamped != editorFontSize {
                editorFontSize = clamped
                return
            }
            userDefaults.set(Double(clamped), forKey: Self.editorFontSizeDefaultsKey)
        }
    }
    @Published public var editorTheme: EditorTheme = .studioLight {
        didSet {
            userDefaults.set(editorTheme.rawValue, forKey: Self.editorThemeDefaultsKey)
            userDefaults.set(editorTheme.isLight, forKey: Self.useLightEditorBackgroundDefaultsKey)
            if useLightEditorBackground != editorTheme.isLight {
                useLightEditorBackground = editorTheme.isLight
            }
        }
    }
    @Published public var useLightEditorBackground: Bool = true {
        didSet {
            userDefaults.set(useLightEditorBackground, forKey: Self.useLightEditorBackgroundDefaultsKey)
            if editorTheme.isLight != useLightEditorBackground {
                editorTheme = useLightEditorBackground ? .studioLight : .studioDark
            }
        }
    }
    @Published public var selectedSidebarTab: String = "Outline"
    @Published public var packageSearchText: String = ""
    @Published public var selectedDiagnosticTab: Int = 2

    // Custom & Editor Font State
    @Published public var customFonts: [CustomFontRecord] = []
    @Published public var fontSearchText: String = ""
    @Published public var isImportingFont: Bool = false
    @Published public var fontErrorMessage: String?
    @Published public var fontSuccessMessage: String?
    @Published public var showFontManagerSheet: Bool = false
    @Published public var editorFontName: String = "" {
        didSet {
            userDefaults.set(editorFontName, forKey: Self.editorFontNameDefaultsKey)
        }
    }

    // BibTeX DOI / arXiv lookup state
    @Published public var bibLookupQuery: String = ""
    @Published public var isFetchingBib: Bool = false
    @Published public var bibLookupError: String?

    // Visual Math / Matrix / Table Builder sheet state
    @Published public var showVisualToolsSheet: Bool = false
    @Published public var visualToolTab: Int = 0
    @Published public var matrixEnvType: String = "pmatrix"
    @Published public var matrixRows: Int = 3
    @Published public var matrixCols: Int = 3
    @Published public var matrixIdentityFill: Bool = false
    @Published public var csvInputText: String = "Method, Complexity, Rate\nGradient Descent, O(k log(1/e)), Linear\nNesterov AGD, O(sqrt(k) log(1/e)), Accelerated"
    @Published public var tableCaptionText: String = "Empirical performance comparison."
    @Published public var tableLabelText: String = "tab:comparison"

    // Non-intrusive GitHub release update notification & auto-update state
    @Published public var availableUpdate: AppReleaseUpdate?
    @Published public var isInstallingUpdate: Bool = false
    @Published public var updateStatusMessage: String?
    @Published public var showAutoUpdateLockDialog: Bool = false
    @Published public private(set) var isEditorLockedForUpdate: Bool = false
    @Published public private(set) var autoUpdateSavedWorkSummary: String = ""
    @Published public private(set) var updateInstallErrorMessage: String? = nil
    @Published public var autoUpdateEnabled: Bool = false {
        didSet {
            userDefaults.set(autoUpdateEnabled, forKey: Self.autoUpdateEnabledDefaultsKey)
            if autoUpdateEnabled,
               !oldValue,
               let update = availableUpdate,
               !isInstallingUpdate,
               postponedAutoUpdateVersion != update.latestVersion {
                installAvailableUpdate()
            }
        }
    }

    // MARK: - Academic Citations & Bibliography State (v0.2.0)
    @Published public var managedBibContent: String = "" {
        didSet {
            if managedBibContent != oldValue {
                refreshDirtyFlag()
                refreshDerivedMetadata(immediateHeavyAnalysis: false)
                if activeEditorTarget == .bib, !findQuery.isEmpty,
                   (editorBarMode == .find || editorBarMode == .findAndReplace) {
                    scheduleDebouncedFindMatchesRecompute()
                }
                if autoCompileEnabled, !isInGitConflictState {
                    scheduleDebouncedCompilation()
                }
            }
        }
    }
    @Published public var bibSearchResults: [BibEntry] = []
    @Published public var isSearchingCrossRef: Bool = false
    @Published public var selectedCitationStyle: CitationCommandStyle = .cite
    @Published public var selectedBibliographyStyle: BibliographyStylePreset = .apa
    @Published public var showCitationPickerPopover: Bool = false
    @Published public var activeEditorTarget: EditorBufferTarget = .tex {
        willSet {
            if newValue != activeEditorTarget {
                flushPendingEditorBuffer()
            }
        }
        didSet {
            if activeEditorTarget != oldValue {
                if !activeEditorTarget.isProseTeXDocument {
                    autoForwardSyncTask?.cancel()
                }
                if editorBarMode == .find || editorBarMode == .findAndReplace {
                    recomputeFindMatches(preserveActiveLocation: false)
                }
                refreshSpellingIssues()
            }
        }
    }
    @Published public var openBufferTabs: [EditorBufferTarget] = [.tex, .bib]
    @Published public var projectSubfileBuffers: [String: String] = [:]
    @Published public var projectFiles: [ProjectFileItem] = []
    @Published public var showBibEntryEditorSheet: Bool = false
    @Published public var editingBibEntry: BibEntry? = nil

    // MARK: - Academic Templates & Paper Wizard State (v0.2.0)
    @Published public var showPaperWizardSheet: Bool = false
    @Published public var isBlindReviewEnabled: Bool = false
    @Published public var isDoubleSpacedEnabled: Bool = false
    @Published public var isEmphAliasToTextitEnabled: Bool = false

    // MARK: - Academic Stats, Rubric Targets & Student Mode (v0.2.0)
    @Published public var academicStats: AcademicDocumentStats = AcademicDocumentStats()
    @Published public var rubricTargets: RubricTargetConfig = RubricTargetConfig()
    @Published public var preflightReport: AcademicPreflightReport = .empty
    @Published public var demystifiedDiagnostics: [DemystifiedDiagnostic] = []
    @Published public private(set) var contextAnalysis: ContextAnalysisSnapshot = ContextAnalysisSnapshot()

    // MARK: - Find & Replace, UK English Spellcheck & Cursor-Accurate Insertion
    @Published public var editorBarMode: EditorBarMode? = nil {
        didSet {
            if editorBarMode == .find || editorBarMode == .findAndReplace {
                recomputeFindMatches(preserveActiveLocation: true)
            } else if editorBarMode == .spellCheck {
                if !proseSpellCheckEnabled {
                    proseSpellCheckEnabled = true
                } else {
                    refreshSpellingIssues()
                }
                syncActiveSpellingIssueIndex()
            }
        }
    }
    @Published public var findQuery: String = "" {
        didSet {
            if findQuery != oldValue {
                findStatusMessage = nil
                recomputeFindMatches(preserveActiveLocation: false)
            }
        }
    }
    @Published public var replaceQuery: String = ""
    @Published public var findOptions: EditorFindOptions = EditorFindOptions() {
        didSet {
            if findOptions != oldValue {
                findStatusMessage = nil
                recomputeFindMatches(preserveActiveLocation: false)
            }
        }
    }
    @Published public var findMatches: [EditorFindMatch] = []
    @Published public var activeFindMatchIndex: Int? = nil
    @Published public var findErrorMessage: String? = nil
    @Published public var findStatusMessage: String? = nil
    @Published public var focusFindFieldTrigger: Int = 0
    public var currentEditorSelectionText: String = ""
    public var currentEditorSelectionLocation: Int = 0
    @Published public var pendingEditorReplacement: EditorReplacementRequest?
    @Published public var pendingEditorFocusRange: EditorFocusRangeRequest?

    @Published public var spellCheckLanguage: SpellCheckLanguage = .ukEnglish {
        didSet {
            userDefaults.set(spellCheckLanguage.rawValue, forKey: Self.spellCheckLanguageKey)
            refreshSpellingIssues()
        }
    }
    @Published public var proseSpellCheckEnabled: Bool = true {
        didSet {
            userDefaults.set(proseSpellCheckEnabled, forKey: Self.proseSpellCheckEnabledKey)
            refreshSpellingIssues()
        }
    }
    @Published public private(set) var magicSpellCheckDirective: LaTeXSpellCheckService.MagicSpellCheckDirective? = nil
    @Published public var spellingIssues: [SpellingIssue] = []
    @Published public var activeSpellingIssueIndex: Int? = nil
    @Published public private(set) var learnedSpellingWords: Set<String> = []
    @Published public var pendingEditorInsertion: EditorInsertionRequest?
    @Published public var pendingEditorCommand: EditorCommandRequest? = nil
    @Published public var autoPairDelimitersEnabled: Bool = true {
        didSet {
            userDefaults.set(autoPairDelimitersEnabled, forKey: Self.autoPairDelimitersKey)
        }
    }
    @Published public var showGoToLinePopover: Bool = false
    @Published public private(set) var recentDocumentPaths: [String] = []
    @Published public var showFigureAssistantSheet: Bool = false
    @Published public var pendingDroppedFigureURL: URL?

    // MARK: - Spreadsheet Table & PGFPlots Chart State (v0.2.0)
    @Published public var tableGridData: TableGridData = TableGridData()
    @Published public var chartConfig: PGFPlotChartConfig = PGFPlotChartConfig()

    // MARK: - Submission Export State (v0.2.0)
    @Published public var isExportingSubmissionBundle: Bool = false
    @Published public var submissionExportMessage: String?
    @Published public var lastExportedZipURL: URL?

    // MARK: - GitHub Multi-Project Storage State (v0.3.0)
    @Published public var connectedRepos: [GitHubRepoConnection] = []
    @Published public var activeRepo: GitHubRepoConnection?
    @Published public var repoProjects: [AcademicProjectDescriptor] = []
    @Published public var activeProject: AcademicProjectDescriptor?
    @Published public var gitSyncState: GitSyncState = .disconnected
    @Published public var pendingProjectChanges: [GitFileChange] = []
    @Published public var projectCommitHistory: [GitCommitRecord] = []
    @Published public var showRepoSetupSheet: Bool = false
    @Published public var showCommitMessagePopover: Bool = false
    @Published public var showCommitSuggestionSheet: Bool = false
    @Published public var showProjectHistorySheet: Bool = false
    @Published public var showNewRepoProjectSheet: Bool = false
    @Published public var commitMessageDraft: String = "" {
        didSet {
            if commitMessageDraft != oldValue, !isProgrammaticCommitDraftUpdate {
                hasUserEditedCommitDraftManually = true
            }
        }
    }
    @Published public var commitPushImmediately: Bool = true
    @Published public var hasUnsavedBufferEdits: Bool = false
    @Published public var repoStatusMessage: String?
    @Published public var lastCommitSummary: String?
    @Published public var availableGitHubRepos: [GitHubRemoteRepository] = []
    @Published public var authenticatedGitHubUser: GitHubAuthenticatedUser?
    @Published public var looseRepoTeXFiles: [String] = []

    // MARK: - Native Apple Silicon On-Device LLM Commit Assistant State
    @Published public var suggestCommitDialogOnSave: Bool = true {
        didSet {
            userDefaults.set(suggestCommitDialogOnSave, forKey: Self.suggestCommitDialogOnSaveKey)
        }
    }
    @Published public var localLLMBackendPreference: LocalLLMBackendPreference = .automatic {
        didSet {
            userDefaults.set(localLLMBackendPreference.rawValue, forKey: Self.localLLMBackendPreferenceKey)
        }
    }
    @Published public var selectedGGUFModelPreset: LocalGGUFModelPreset = .qwen25_1_5b_q4km {
        didSet {
            userDefaults.set(selectedGGUFModelPreset.rawValue, forKey: Self.selectedGGUFModelPresetKey)
            Task { [weak self] in
                await self?.refreshLocalLLMStatus()
            }
        }
    }
    @Published public var selectedOllamaModel: String = "" {
        didSet {
            userDefaults.set(selectedOllamaModel, forKey: Self.selectedOllamaModelKey)
        }
    }
    @Published public private(set) var installedGGUFModels: Set<LocalGGUFModelPreset> = []
    @Published public private(set) var localLLMInstallState: LocalLLMInstallState = .notInstalled
    @Published public private(set) var detectedOllamaModels: [String] = []
    @Published public private(set) var isGeneratingCommitSuggestion: Bool = false
    @Published public private(set) var commitSuggestionEngineBadge: String? = nil
    @Published public private(set) var commitSuggestionIsFromLLM: Bool = false
    @Published public private(set) var commitDiffSemanticBadges: [String] = []
    @Published public private(set) var hasUserEditedCommitDraftManually: Bool = false

    private static let editorFontNameDefaultsKey = "LaTeXaP.editorFontName"
    private static let editorFontSizeDefaultsKey = "LaTeXaP.editorFontSize"
    private static let autoCompileEnabledDefaultsKey = "LaTeXaP.autoCompileEnabled"
    private static let autoSyncPDFToCursorDefaultsKey = "LaTeXaP.autoSyncPDFToCursorEnabled"
    private static let autoUpdateEnabledDefaultsKey = "LaTeXaP.autoUpdateEnabled"
    private static let editorThemeDefaultsKey = "LaTeXaP.editorTheme"
    private static let useLightEditorBackgroundDefaultsKey = "LaTeXaP.useLightEditorBackground"
    private static let rubricTargetsDefaultsKey = "LaTeXaP.rubricTargets"
    private static let proseSpellCheckEnabledKey = "LaTeXaP.proseSpellCheckEnabled"
    private static let spellCheckLanguageKey = "LaTeXaP.spellCheckLanguage"
    private static let ignoredSpellingWordsKey = "LaTeXaP.ignoredSpellingWords"
    private static let learnedSpellingWordsKey = "LaTeXaP.learnedSpellingWords"
    private static let connectedGitHubReposKey = "LaTeXaP.connectedGitHubRepos"
    private static let activeGitHubRepoIDKey = "LaTeXaP.activeGitHubRepoID"
    private static let activeGitHubProjectIDKey = "LaTeXaP.activeGitHubProjectID"
    private static let suggestCommitDialogOnSaveKey = "LaTeXaP.suggestCommitDialogOnSave"
    private static let localLLMBackendPreferenceKey = "LaTeXaP.localLLMBackendPreference"
    private static let selectedGGUFModelPresetKey = "LaTeXaP.selectedGGUFModelPreset"
    private static let selectedOllamaModelKey = "LaTeXaP.selectedOllamaModel"
    private static let autoPairDelimitersKey = "LaTeXaP.autoPairDelimitersEnabled"
    private static let recentDocumentPathsKey = "LaTeXaP.recentDocumentPaths"
    private static let showPDFPreviewDefaultsKey = "LaTeXaP.showPDFPreview"

    private let tectonicService = TectonicService()
    private let fontLibraryService: FontLibraryService
    private let gitRepositoryService: GitRepositoryService
    private let gitCredentialStore: any GitCredentialStore
    private let commitLLMService: any CommitMessageGenerating
    private let userDefaults: UserDefaults
    public let tempFiguresDirectory: URL
    public let autoUpdateDraftRecoveryURL: URL
    private var debounceTask: Task<Void, Never>?
    private var metadataDebounceTask: Task<Void, Never>?
    private var findDebounceTask: Task<Void, Never>?
    private var contextAnalysisDebounceTask: Task<Void, Never>?
    private var autoForwardSyncTask: Task<Void, Never>?
    private var commitSuggestionTask: Task<Void, Never>?
    private var modelInstallTask: Task<Void, Never>?
    private var updateInstallTask: Task<Void, Never>?
    private var postponedAutoUpdateVersion: String?
    private var lastReleaseCheckAt: Date?
    private var latestCommitDiffSummary: LaTeXCommitDiffSummary?
    private var isProgrammaticCommitDraftUpdate: Bool = false
    private var editorTextFlushHandler: (() -> Void)?

    public func registerEditorTextFlushHandler(_ handler: @escaping () -> Void) {
        self.editorTextFlushHandler = handler
    }

    public func flushPendingEditorBuffer() {
        editorTextFlushHandler?()
    }
    private var suppressedAutoForwardSyncLine: Int?
    private var latestSyncTeXURL: URL?
    private var lastCompilerDiagnostics: [LaTeXDiagnostic] = []
    private var lastRenderedPageCount: Int = 0
    private var ignoredSpellingWords: Set<String> = []
    private var lastSavedSourceText: String = ""
    private var lastSavedBibContent: String = ""
    private var lastSavedSubfileBuffers: [String: String] = [:]
    private var lastCompiledSourceText: String?
    private var lastCompiledBibContent: String?
    private var lastCompiledDraftMode: Bool = false
    private var latestCompiledPDFData: Data?
    private var backgroundSyncTask: Task<Void, Never>?
    private var appActiveObserver: NSObjectProtocol?
    private var lastBackgroundFetchAt: Date?
    private let backgroundFetchIntervalSeconds: TimeInterval = 90
    private let focusFetchDebounceSeconds: TimeInterval = 10

    public init(
        initialTemplate: LaTeXTemplate = LaTeXCatalog.defaultTemplate,
        fontLibraryService: FontLibraryService = FontLibraryService(),
        userDefaults: UserDefaults = .standard,
        tempFiguresDirectory: URL? = nil,
        autoUpdateDraftRecoveryURL: URL? = nil,
        compileOnInit: Bool = true,
        gitRepositoryService: GitRepositoryService = GitRepositoryService(),
        gitCredentialStore: any GitCredentialStore = GitKeychainService.shared,
        commitLLMService: any CommitMessageGenerating = LocalCommitLLMService()
    ) {
        self.fontLibraryService = fontLibraryService
        self.userDefaults = userDefaults
        self.gitRepositoryService = gitRepositoryService
        self.gitCredentialStore = gitCredentialStore
        self.commitLLMService = commitLLMService
        if let tempFiguresDirectory {
            self.tempFiguresDirectory = tempFiguresDirectory.standardizedFileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.tempFiguresDirectory = appSupport
                .appendingPathComponent("LaTeXaP", isDirectory: true)
                .appendingPathComponent("TempFigures", isDirectory: true)
                .standardizedFileURL
        }
        try? FileManager.default.createDirectory(at: self.tempFiguresDirectory, withIntermediateDirectories: true)
        if let autoUpdateDraftRecoveryURL {
            self.autoUpdateDraftRecoveryURL = autoUpdateDraftRecoveryURL.standardizedFileURL
        } else {
            self.autoUpdateDraftRecoveryURL = self.tempFiguresDirectory
                .deletingLastPathComponent()
                .appendingPathComponent("AutoUpdateDraftRecovery.json")
                .standardizedFileURL
        }

        self.sourceText = initialTemplate.content
        self.lastSavedSourceText = initialTemplate.content
        self.lastSavedBibContent = ""
        self.editorFontName = userDefaults.string(forKey: Self.editorFontNameDefaultsKey) ?? ""
        if userDefaults.object(forKey: Self.editorFontSizeDefaultsKey) != nil {
            let storedSize = userDefaults.double(forKey: Self.editorFontSizeDefaultsKey)
            self.editorFontSize = CGFloat(min(max(storedSize, 10.0), 24.0))
        }
        if userDefaults.object(forKey: Self.autoCompileEnabledDefaultsKey) != nil {
            self.autoCompileEnabled = userDefaults.bool(forKey: Self.autoCompileEnabledDefaultsKey)
        }
        if userDefaults.object(forKey: Self.autoSyncPDFToCursorDefaultsKey) != nil {
            self.autoSyncPDFToCursorEnabled = userDefaults.bool(forKey: Self.autoSyncPDFToCursorDefaultsKey)
        }
        if userDefaults.object(forKey: Self.autoUpdateEnabledDefaultsKey) != nil {
            self.autoUpdateEnabled = userDefaults.bool(forKey: Self.autoUpdateEnabledDefaultsKey)
        }
        if userDefaults.object(forKey: Self.showPDFPreviewDefaultsKey) != nil {
            self.showPDFPreview = userDefaults.bool(forKey: Self.showPDFPreviewDefaultsKey)
        }
        if let storedThemeRaw = userDefaults.string(forKey: Self.editorThemeDefaultsKey),
           let storedTheme = EditorTheme(rawValue: storedThemeRaw) {
            self.editorTheme = storedTheme
            self.useLightEditorBackground = storedTheme.isLight
        } else if userDefaults.object(forKey: Self.useLightEditorBackgroundDefaultsKey) != nil {
            let isLight = userDefaults.bool(forKey: Self.useLightEditorBackgroundDefaultsKey)
            self.useLightEditorBackground = isLight
            self.editorTheme = isLight ? .studioLight : .studioDark
        }
        if let rubricData = userDefaults.data(forKey: Self.rubricTargetsDefaultsKey),
           let decodedRubric = try? JSONDecoder().decode(RubricTargetConfig.self, from: rubricData) {
            self.rubricTargets = decodedRubric
        }
        if let storedLangRaw = userDefaults.string(forKey: Self.spellCheckLanguageKey),
           let storedLang = SpellCheckLanguage(rawValue: storedLangRaw) {
            self.spellCheckLanguage = storedLang
        } else {
            self.spellCheckLanguage = .ukEnglish
        }
        if userDefaults.object(forKey: Self.proseSpellCheckEnabledKey) != nil {
            self.proseSpellCheckEnabled = userDefaults.bool(forKey: Self.proseSpellCheckEnabledKey)
        } else {
            self.proseSpellCheckEnabled = true
        }
        if let storedIgnored = userDefaults.stringArray(forKey: Self.ignoredSpellingWordsKey) {
            self.ignoredSpellingWords = Set(storedIgnored)
        }
        if let storedLearned = userDefaults.stringArray(forKey: Self.learnedSpellingWordsKey) {
            self.learnedSpellingWords = Set(storedLearned)
        }
        if userDefaults.object(forKey: Self.suggestCommitDialogOnSaveKey) != nil {
            self.suggestCommitDialogOnSave = userDefaults.bool(forKey: Self.suggestCommitDialogOnSaveKey)
        }
        if let storedPrefRaw = userDefaults.string(forKey: Self.localLLMBackendPreferenceKey),
           let storedPref = LocalLLMBackendPreference(rawValue: storedPrefRaw) {
            self.localLLMBackendPreference = storedPref
        }
        if let storedPresetRaw = userDefaults.string(forKey: Self.selectedGGUFModelPresetKey),
           let storedPreset = LocalGGUFModelPreset(rawValue: storedPresetRaw) {
            self.selectedGGUFModelPreset = storedPreset
        }
        if let storedOllama = userDefaults.string(forKey: Self.selectedOllamaModelKey) {
            self.selectedOllamaModel = storedOllama
        }
        if userDefaults.object(forKey: Self.autoPairDelimitersKey) != nil {
            self.autoPairDelimitersEnabled = userDefaults.bool(forKey: Self.autoPairDelimitersKey)
        }
        if let storedRecents = userDefaults.stringArray(forKey: Self.recentDocumentPathsKey) {
            self.recentDocumentPaths = storedRecents.filter { FileManager.default.fileExists(atPath: $0) }
        }

        if let repoData = userDefaults.data(forKey: Self.connectedGitHubReposKey),
           let decodedRepos = try? JSONDecoder().decode([GitHubRepoConnection].self, from: repoData) {
            self.connectedRepos = decodedRepos
            if let activeIDStr = userDefaults.string(forKey: Self.activeGitHubRepoIDKey),
               let activeUUID = UUID(uuidString: activeIDStr),
               let matched = decodedRepos.first(where: { $0.id == activeUUID }) {
                self.activeRepo = matched
                self.commitPushImmediately = matched.autoPushOnSave
            } else {
                self.activeRepo = decodedRepos.first
                self.commitPushImmediately = decodedRepos.first?.autoPushOnSave ?? true
            }
        }

        self.customFonts = fontLibraryService.registerAllStoredFonts()
        if activeRepo == nil {
            _ = restoreAutoUpdateDraftRecoveryIfPresent()
        }
        refreshProjectFileTree()
        refreshDerivedMetadata()
        if compileOnInit {
            if let repoToRestore = activeRepo {
                Task { [weak self] in
                    await self?.restoreActiveRepoOnLaunch(repoToRestore)
                }
            }
            Task { [weak self] in
                await self?.refreshLocalLLMStatus()
            }
            Task {
                await compileNow()
            }
            checkForUpdatesSilently()
            startBackgroundGitSyncMonitoring()
        }
    }

    deinit {
        metadataDebounceTask?.cancel()
        findDebounceTask?.cancel()
        contextAnalysisDebounceTask?.cancel()
        autoForwardSyncTask?.cancel()
        commitSuggestionTask?.cancel()
        modelInstallTask?.cancel()
        updateInstallTask?.cancel()
        backgroundSyncTask?.cancel()
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private struct AutoUpdateDraftRecoverySnapshot: Codable, Equatable, Sendable {
        let sourceText: String
        let managedBibContent: String
        let projectSubfileBuffers: [String: String]
        let openBufferTabs: [EditorBufferTarget]
        let activeEditorTarget: EditorBufferTarget
        let cursorLine: Int
    }

    public func checkForUpdatesSilently() {
        lastReleaseCheckAt = Date()
        Task { [weak self] in
            guard let self else { return }
            if let update = await UpdateCheckerService.checkForUpdate(currentVersion: AppMetadata.version) {
                self.handleDetectedReleaseUpdate(update, startInstallAutomatically: true)
            }
        }
    }

    /// Handles a newly detected release: when `autoUpdateEnabled` is active, immediately locks the editor,
    /// flushes and saves/preserves all unsaved work, opens the blocking update dialog, and begins installation.
    public func handleDetectedReleaseUpdate(
        _ update: AppReleaseUpdate,
        startInstallAutomatically: Bool = true
    ) {
        availableUpdate = update
        guard autoUpdateEnabled,
              postponedAutoUpdateVersion != update.latestVersion,
              !isInstallingUpdate else {
            return
        }
        engageAutoUpdateEditorLockAndSaveWork(for: update)
        if startInstallAutomatically {
            installAvailableUpdate(relaunch: true)
        }
    }

    /// Immediately stops editing, flushes the `NSTextView` coalesced buffer, persists open files (or snapshots an untitled draft),
    /// and opens the modal Auto-Update dialog so no work can be lost while updating.
    @discardableResult
    public func engageAutoUpdateEditorLockAndSaveWork(for update: AppReleaseUpdate) -> String {
        flushPendingEditorBuffer()
        debounceTask?.cancel()
        isEditorLockedForUpdate = true
        showAutoUpdateLockDialog = true
        updateInstallErrorMessage = nil
        updateStatusMessage = "Preparing update to LaTeXaP v\(update.latestVersion)..."
        let summary = preserveAllWorkBeforeUpdate()
        autoUpdateSavedWorkSummary = summary
        return summary
    }

    @discardableResult
    public func preserveAllWorkBeforeUpdate() -> String {
        flushPendingEditorBuffer()
        if let existingURL = currentFileURL {
            let hadEdits = hasUnsavedBufferEdits
            persistDocumentAndAssets(to: existingURL)
            try? FileManager.default.removeItem(at: autoUpdateDraftRecoveryURL)
            return hadEdits
                ? "All unsaved edits were saved to \(existingURL.lastPathComponent)."
                : "All changes in \(existingURL.lastPathComponent) are saved on disk."
        } else if hasUnsavedBufferEdits {
            let snapshot = AutoUpdateDraftRecoverySnapshot(
                sourceText: sourceText,
                managedBibContent: managedBibContent,
                projectSubfileBuffers: projectSubfileBuffers,
                openBufferTabs: openBufferTabs,
                activeEditorTarget: activeEditorTarget,
                cursorLine: cursorLine
            )
            let parentDir = autoUpdateDraftRecoveryURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
            if let encoded = try? JSONEncoder().encode(snapshot),
               !Self.isSymbolicLinkPath(autoUpdateDraftRecoveryURL) {
                try? encoded.write(to: autoUpdateDraftRecoveryURL, options: .atomic)
                try? FileManager.default.setAttributes(
                    [.posixPermissions: NSNumber(value: Int16(0o600))],
                    ofItemAtPath: autoUpdateDraftRecoveryURL.path
                )
            }
            return "Untitled draft preserved and will reopen automatically after relaunch."
        } else {
            try? FileManager.default.removeItem(at: autoUpdateDraftRecoveryURL)
            return "No unsaved changes — workspace is up to date."
        }
    }

    @discardableResult
    public func restoreAutoUpdateDraftRecoveryIfPresent() -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: autoUpdateDraftRecoveryURL.path),
              !Self.isSymbolicLinkPath(autoUpdateDraftRecoveryURL),
              let data = try? Data(contentsOf: autoUpdateDraftRecoveryURL),
              let snapshot = try? JSONDecoder().decode(AutoUpdateDraftRecoverySnapshot.self, from: data) else {
            return false
        }
        try? fm.removeItem(at: autoUpdateDraftRecoveryURL)
        currentFileURL = nil
        activeProject = nil
        openBufferTabs = snapshot.openBufferTabs.isEmpty ? [.tex, .bib] : snapshot.openBufferTabs
        projectSubfileBuffers = snapshot.projectSubfileBuffers
        lastSavedSubfileBuffers = [:]
        managedBibContent = snapshot.managedBibContent
        sourceText = snapshot.sourceText
        activeEditorTarget = openBufferTabs.contains(snapshot.activeEditorTarget) ? snapshot.activeEditorTarget : .tex
        cursorLine = max(1, snapshot.cursorLine)
        hasUnsavedBufferEdits = true
        return true
    }

    public func postponeAutomatedUpdateAndUnlockEditor() {
        updateInstallTask?.cancel()
        updateInstallTask = nil
        if let version = availableUpdate?.latestVersion {
            postponedAutoUpdateVersion = version
        }
        isInstallingUpdate = false
        updateInstallErrorMessage = nil
        updateStatusMessage = nil
        showAutoUpdateLockDialog = false
        isEditorLockedForUpdate = false
    }

    public func retryLockedUpdateInstall() {
        guard availableUpdate != nil else { return }
        postponedAutoUpdateVersion = nil
        installAvailableUpdate(relaunch: true)
    }

    public func installAvailableUpdate(relaunch: Bool = true) {
        guard let update = availableUpdate, !isInstallingUpdate else { return }
        postponedAutoUpdateVersion = nil
        engageAutoUpdateEditorLockAndSaveWork(for: update)
        updateInstallTask?.cancel()
        updateInstallTask = Task { [weak self] in
            await self?.installUpdate(update, relaunch: relaunch)
        }
    }

    public func installUpdate(
        _ update: AppReleaseUpdate,
        targetAppURL: URL? = nil,
        relaunch: Bool = true
    ) async {
        guard !isInstallingUpdate else { return }
        if !isEditorLockedForUpdate {
            engageAutoUpdateEditorLockAndSaveWork(for: update)
        } else {
            _ = preserveAllWorkBeforeUpdate()
        }
        isInstallingUpdate = true
        updateInstallErrorMessage = nil
        updateStatusMessage = "Downloading LaTeXaP v\(update.latestVersion)..."
        defer { isInstallingUpdate = false }

        do {
            _ = try await UpdateCheckerService.downloadAndInstallUpdate(
                update,
                targetAppURL: targetAppURL,
                relaunch: relaunch
            )
            guard !Task.isCancelled else { return }
            updateStatusMessage = relaunch
                ? "Update verified. Relaunching LaTeXaP v\(update.latestVersion)..."
                : "Installed LaTeXaP v\(update.latestVersion)."
            if relaunch {
                // Final safety check before termination
                _ = preserveAllWorkBeforeUpdate()
                NSApplication.shared.terminate(nil)
            } else {
                showAutoUpdateLockDialog = false
                isEditorLockedForUpdate = false
            }
        } catch is CancellationError {
            updateStatusMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            updateInstallErrorMessage = error.localizedDescription
            updateStatusMessage = error.localizedDescription
            repoStatusMessage = error.localizedDescription
            if !showAutoUpdateLockDialog {
                isEditorLockedForUpdate = false
            }
        }
    }

    public func checkForUpdatesInteractively() {
        Task { [weak self] in
            guard let self else { return }
            let status = await UpdateCheckerService.checkForUpdateInteractive(currentVersion: AppMetadata.version)
            let alert = NSAlert()
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Automatically update to the latest version when a new release is detected"
            alert.suppressionButton?.state = self.autoUpdateEnabled ? .on : .off

            switch status {
            case .updateAvailable(let update):
                self.availableUpdate = update
                alert.alertStyle = .informational
                alert.messageText = "LaTeXaP v\(update.latestVersion) is Available"
                alert.informativeText = "You are currently running LaTeXaP v\(AppMetadata.version). Release \(update.tagName) is ready to install. Editing will pause and your work will be saved automatically during installation."
                alert.addButton(withTitle: "Save & Install Now")
                alert.addButton(withTitle: "View on GitHub")
                alert.addButton(withTitle: "Later")
                let response = alert.runModal()
                if response != .alertFirstButtonReturn {
                    self.postponedAutoUpdateVersion = update.latestVersion
                } else {
                    self.postponedAutoUpdateVersion = nil
                }
                if let suppState = alert.suppressionButton?.state {
                    self.autoUpdateEnabled = (suppState == .on)
                }
                if response == .alertFirstButtonReturn {
                    self.installAvailableUpdate(relaunch: true)
                } else if response == .alertSecondButtonReturn {
                    NSWorkspace.shared.open(update.htmlURL)
                }
            case .upToDate(let current, let latestTag):
                alert.alertStyle = .informational
                alert.messageText = "You're Up to Date"
                if let latestTag {
                    alert.informativeText = "LaTeXaP v\(current) is the latest available version (\(latestTag))."
                } else {
                    alert.informativeText = "LaTeXaP v\(current) is the latest available version."
                }
                alert.addButton(withTitle: "OK")
                alert.runModal()
                if let suppState = alert.suppressionButton?.state {
                    self.autoUpdateEnabled = (suppState == .on)
                }
            case .failed(let message):
                alert.alertStyle = .warning
                alert.messageText = "Unable to Check for Updates"
                alert.informativeText = message
                alert.addButton(withTitle: "Open GitHub Releases")
                alert.addButton(withTitle: "OK")
                let response = alert.runModal()
                if let suppState = alert.suppressionButton?.state {
                    self.autoUpdateEnabled = (suppState == .on)
                }
                if response == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(UpdateCheckerService.releasesPageURL)
                }
            }
        }
    }

    private func scheduleDebouncedFindMatchesRecompute() {
        findDebounceTask?.cancel()
        findDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled, let self else { return }
            self.recomputeFindMatches(preserveActiveLocation: true)
        }
    }

    private func scheduleDebouncedContextAnalysis() {
        guard showConsoleDrawer else { return }
        contextAnalysisDebounceTask?.cancel()
        let sourceSnapshot = sourceText
        let lineSnapshot = cursorLine
        let diagsSnapshot = diagnostics
        contextAnalysisDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .utility) {
                let res = ContextSuggestionsEngine.analyze(
                    source: sourceSnapshot,
                    cursorLine: lineSnapshot,
                    diagnostics: diagsSnapshot
                )
                return ContextAnalysisSnapshot(contextBadge: res.contextBadge, items: res.items)
            }.value
            guard !Task.isCancelled, let self, self.sourceText == sourceSnapshot else { return }
            if self.contextAnalysis != computed {
                self.contextAnalysis = computed
            }
        }
    }

    private func syncLightweightMetadataSynchronously() {
        let subfilesMap = Self.resolvedTeXSubfilesMap(
            docDir: currentFileURL?.deletingLastPathComponent(),
            inMemoryBuffers: projectSubfileBuffers,
            mainSource: sourceText
        )
        let newOutline = OutlineParser.parseProject(mainSource: sourceText, subfiles: subfilesMap)
        if outlineItems != newOutline { outlineItems = newOutline }

        let newBibs = BibliographyService.extractEntries(fromSource: sourceText, bibFileContent: managedBibContent)
        if bibEntries != newBibs { bibEntries = newBibs }

        let combinedLabelSource = subfilesMap.isEmpty
            ? sourceText
            : ([sourceText] + subfilesMap.keys.sorted().compactMap { subfilesMap[$0] }).joined(separator: "\n")
        let newLabels = BibliographyService.extractLabels(from: combinedLabelSource)
        if documentLabels != newLabels { documentLabels = newLabels }

        let newBlind = sourceText.contains("\\linenumbers")
        if isBlindReviewEnabled != newBlind { isBlindReviewEnabled = newBlind }

        let newDouble = sourceText.contains("\\doublespacing")
        if isDoubleSpacedEnabled != newDouble { isDoubleSpacedEnabled = newDouble }

        let newAlias = Self.containsEmphToTextitAlias(in: sourceText)
        if isEmphAliasToTextitEnabled != newAlias { isEmphAliasToTextitEnabled = newAlias }
    }

    private func refreshDerivedMetadata(immediateHeavyAnalysis: Bool = true) {
        metadataDebounceTask?.cancel()
        if immediateHeavyAnalysis {
            syncLightweightMetadataSynchronously()
            applyHeavyDerivedMetadataSynchronously()
        } else {
            let sourceSnapshot = sourceText
            let bibContentSnapshot = managedBibContent
            let subfileBuffersSnapshot = projectSubfileBuffers
            let activeTargetSnapshot = activeEditorTarget
            let spellSourceSnapshot = activeSpellCheckProseSource
            let cursorLineSnapshot = cursorLine
            let compilerDiagsSnapshot = lastCompilerDiagnostics
            let pageCountSnapshot = lastRenderedPageCount
            let docDirSnapshot = currentFileURL?.deletingLastPathComponent()
            let tempFigsSnapshot = tempFiguresDirectory
            let rubricSnapshot = rubricTargets
            let spellEnabledSnapshot = proseSpellCheckEnabled
            let spellLangSnapshot = spellCheckLanguage
            let ignoredSnapshot = ignoredSpellingWords
            let learnedSnapshot = learnedSpellingWords

            metadataDebounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000) // 250ms debounce keeps editor typing locked at 120Hz
                guard !Task.isCancelled else { return }

                let computed = await Task.detached(priority: .utility) {
                    let subfilesMap = DocumentViewModel.resolvedTeXSubfilesMap(
                        docDir: docDirSnapshot,
                        inMemoryBuffers: subfileBuffersSnapshot,
                        mainSource: sourceSnapshot
                    )
                    let outline = OutlineParser.parseProject(mainSource: sourceSnapshot, subfiles: subfilesMap)
                    let bibs = BibliographyService.extractEntries(fromSource: sourceSnapshot, bibFileContent: bibContentSnapshot)
                    let combinedLabelSource = subfilesMap.isEmpty
                        ? sourceSnapshot
                        : ([sourceSnapshot] + subfilesMap.keys.sorted().compactMap { subfilesMap[$0] }).joined(separator: "\n")
                    let labels = BibliographyService.extractLabels(from: combinedLabelSource)
                    let blind = sourceSnapshot.contains("\\linenumbers")
                    let doubleSpaced = sourceSnapshot.contains("\\doublespacing")
                    let emphAlias = DocumentViewModel.containsEmphToTextitAlias(in: sourceSnapshot)

                    let docStats = Expl3Linter.computeStatistics(source: combinedLabelSource)
                    let lintWarnings = Expl3Linter.lint(source: sourceSnapshot)
                    let combinedDiags = compilerDiagsSnapshot + lintWarnings
                    let demystified = ContextSuggestionsEngine.demystify(diagnostics: combinedDiags, source: sourceSnapshot)
                    let ctxRaw = ContextSuggestionsEngine.analyze(
                        source: activeTargetSnapshot.isTeXLikeSource ? spellSourceSnapshot : sourceSnapshot,
                        cursorLine: cursorLineSnapshot,
                        diagnostics: combinedDiags
                    )
                    let ctxSnapshot = ContextAnalysisSnapshot(contextBadge: ctxRaw.contextBadge, items: ctxRaw.items)
                    let acadStats = Expl3Linter.computeAcademicStatistics(
                        source: combinedLabelSource,
                        bibEntries: bibs,
                        pageCount: pageCountSnapshot
                    )
                    let preflight = AcademicPreflightService.analyze(
                        source: combinedLabelSource,
                        bibEntries: bibs,
                        diagnostics: combinedDiags,
                        documentDirectory: docDirSnapshot,
                        tempFiguresDirectory: tempFigsSnapshot,
                        stats: acadStats,
                        rubricTargets: rubricSnapshot,
                        precomputedLabels: labels
                    )
                    let magic = LaTeXSpellCheckService.detectMagicDirective(in: spellSourceSnapshot)
                        ?? LaTeXSpellCheckService.detectMagicDirective(in: sourceSnapshot)
                    let resolvedLang: SpellCheckLanguage = {
                        if case .language(let overrideLang) = magic {
                            return overrideLang
                        }
                        return spellLangSnapshot
                    }()
                    let magicDisabled = (magic == .disabled)
                    let shouldScanSpelling = spellEnabledSnapshot && !magicDisabled && activeTargetSnapshot.isProseTeXDocument
                    let spelling: [SpellingIssue] = shouldScanSpelling
                        ? LaTeXSpellCheckService.scan(
                            source: spellSourceSnapshot,
                            language: resolvedLang,
                            ignoredWords: ignoredSnapshot,
                            learnedWords: learnedSnapshot
                        )
                        : []

                    return (
                        outline, bibs, labels, blind, doubleSpaced, emphAlias,
                        docStats, lintWarnings, combinedDiags, demystified,
                        ctxSnapshot, acadStats, preflight, spelling, magic
                    )
                }.value

                guard !Task.isCancelled,
                      let self,
                      self.sourceText == sourceSnapshot,
                      self.managedBibContent == bibContentSnapshot,
                      self.activeEditorTarget == activeTargetSnapshot else {
                    return
                }
                if self.outlineItems != computed.0 { self.outlineItems = computed.0 }
                if self.bibEntries != computed.1 { self.bibEntries = computed.1 }
                if self.documentLabels != computed.2 { self.documentLabels = computed.2 }
                if self.isBlindReviewEnabled != computed.3 { self.isBlindReviewEnabled = computed.3 }
                if self.isDoubleSpacedEnabled != computed.4 { self.isDoubleSpacedEnabled = computed.4 }
                if self.isEmphAliasToTextitEnabled != computed.5 { self.isEmphAliasToTextitEnabled = computed.5 }
                if self.documentStats != computed.6 { self.documentStats = computed.6 }
                if self.staticLintWarnings != computed.7 { self.staticLintWarnings = computed.7 }
                if self.diagnostics != computed.8 { self.diagnostics = computed.8 }
                if self.demystifiedDiagnostics != computed.9 { self.demystifiedDiagnostics = computed.9 }
                if self.contextAnalysis != computed.10 { self.contextAnalysis = computed.10 }
                if self.academicStats != computed.11 { self.academicStats = computed.11 }
                if self.preflightReport != computed.12 { self.preflightReport = computed.12 }
                if self.magicSpellCheckDirective != computed.14 { self.magicSpellCheckDirective = computed.14 }
                if self.proseSpellCheckEnabled {
                    if self.spellingIssues != computed.13 {
                        self.spellingIssues = computed.13
                    }
                    self.syncActiveSpellingIssueIndex()
                }
            }
        }
    }

    private func applyHeavyDerivedMetadataSynchronously() {
        documentStats = Expl3Linter.computeStatistics(source: sourceText)
        staticLintWarnings = Expl3Linter.lint(source: sourceText)
        diagnostics = lastCompilerDiagnostics + staticLintWarnings
        demystifiedDiagnostics = ContextSuggestionsEngine.demystify(diagnostics: diagnostics, source: sourceText)
        let ctxRaw = ContextSuggestionsEngine.analyze(
            source: sourceText,
            cursorLine: cursorLine,
            diagnostics: diagnostics
        )
        let ctxSnapshot = ContextAnalysisSnapshot(contextBadge: ctxRaw.contextBadge, items: ctxRaw.items)
        if contextAnalysis != ctxSnapshot {
            contextAnalysis = ctxSnapshot
        }
        academicStats = Expl3Linter.computeAcademicStatistics(
            source: sourceText,
            bibEntries: bibEntries,
            pageCount: lastRenderedPageCount
        )
        preflightReport = AcademicPreflightService.analyze(
            source: sourceText,
            bibEntries: bibEntries,
            diagnostics: diagnostics,
            documentDirectory: currentFileURL?.deletingLastPathComponent(),
            tempFiguresDirectory: tempFiguresDirectory,
            stats: academicStats,
            rubricTargets: rubricTargets,
            precomputedLabels: documentLabels
        )
        refreshSpellingIssues()
    }

    public nonisolated static func containsEmphToTextitAlias(in source: String) -> Bool {
        let lines = source.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }
            if trimmed.contains("\\let\\emph\\textit") ||
               trimmed.contains("\\let\\emph=\\textit") ||
               trimmed.contains("\\renewcommand{\\emph}[1]{\\textit{#1}}") ||
               trimmed.contains("\\renewcommand\\emph[1]{\\textit{#1}}") ||
               trimmed.contains("\\RenewDocumentCommand{\\emph}{ m }{\\textit{#1}}") ||
               trimmed.contains("\\RenewDocumentCommand{\\emph}{m}{\\textit{#1}}") {
                return true
            }
        }
        return false
    }

    public var effectiveSpellCheckLanguage: SpellCheckLanguage {
        if case .language(let overrideLang) = magicSpellCheckDirective {
            return overrideLang
        }
        return spellCheckLanguage
    }

    public var isSpellCheckOverriddenByMagicComment: Bool {
        magicSpellCheckDirective != nil
    }

    private var activeSpellCheckBufferTarget: EditorBufferTarget {
        activeEditorTarget.isProseTeXDocument ? activeEditorTarget : .tex
    }

    private var activeSpellCheckProseSource: String {
        switch activeSpellCheckBufferTarget {
        case .tex:
            return sourceText
        case .bib:
            return sourceText
        case .projectFile(let rel):
            return projectSubfileBuffers[rel] ?? sourceText
        }
    }

    public func refreshSpellingIssues() {
        let targetSource = activeSpellCheckProseSource
        let detectedMagic = LaTeXSpellCheckService.detectMagicDirective(in: targetSource)
            ?? LaTeXSpellCheckService.detectMagicDirective(in: sourceText)
        if magicSpellCheckDirective != detectedMagic {
            magicSpellCheckDirective = detectedMagic
        }
        guard proseSpellCheckEnabled,
              detectedMagic != .disabled,
              activeEditorTarget.isProseTeXDocument else {
            spellingIssues = []
            activeSpellingIssueIndex = nil
            return
        }
        spellingIssues = LaTeXSpellCheckService.scan(
            source: targetSource,
            language: effectiveSpellCheckLanguage,
            ignoredWords: ignoredSpellingWords,
            learnedWords: learnedSpellingWords
        )
        syncActiveSpellingIssueIndex()
    }

    private func syncActiveSpellingIssueIndex() {
        guard !spellingIssues.isEmpty else {
            activeSpellingIssueIndex = nil
            return
        }
        if let existing = activeSpellingIssueIndex, existing >= 0, existing < spellingIssues.count {
            return
        }
        if let idx = spellingIssues.firstIndex(where: { $0.nsRange.location >= currentEditorSelectionLocation }) {
            activeSpellingIssueIndex = idx
        } else {
            activeSpellingIssueIndex = 0
        }
    }

    public func scheduleDebouncedCompilation() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 550_000_000) // 550ms debounce for smooth realtime typing
            guard !Task.isCancelled else { return }
            await self?.compileNow(forceFull: false)
        }
    }

    public func compileNow(forceFull: Bool = false, ignoreDraftMode: Bool = false) async {
        flushPendingEditorBuffer()
        debounceTask?.cancel()
        compilationState = .compiling(status: "Running Tectonic (LaTeX3 + SyncTeX)...")

        let codeSnapshot = sourceText
        let bibSnapshot = managedBibContent
        let draftSnapshot = ignoreDraftMode ? false : fastDraftModeEnabled
        let shouldPreparseSyncTeX = autoSyncPDFToCursorEnabled
        let docDir = currentFileURL?.deletingLastPathComponent()
        var additionalTextFiles: [String: String] = [:]
        let trimmedBib = bibSnapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBib.isEmpty {
            additionalTextFiles[mainBibFileName] = trimmedBib + "\n"
            if mainBibFileName != "references.bib" {
                additionalTextFiles["references.bib"] = trimmedBib + "\n"
            }
        }
        for (relPath, subContent) in projectSubfileBuffers {
            if let validRel = TectonicService.validatedRelativeTextFilePath(relPath) {
                additionalTextFiles[validRel] = subContent
            }
        }

        var assetDirs: [URL] = [tempFiguresDirectory]
        if let docDir {
            assetDirs.insert(docDir, at: 0)
        }

        let result = await tectonicService.compile(
            source: codeSnapshot,
            documentDirectory: docDir,
            fontDirectories: [fontLibraryService.fontsDirectory],
            additionalTextFiles: additionalTextFiles,
            assetSearchDirectories: assetDirs,
            forceFull: forceFull,
            draftMode: draftSnapshot,
            parseSyncTeXImmediately: shouldPreparseSyncTeX
        )

        lastCompilerDiagnostics = result.diagnostics
        let combinedDiagnostics = lastCompilerDiagnostics + staticLintWarnings
        diagnostics = combinedDiagnostics
        consoleLog = result.logOutput

        let currentSourceSnapshot = sourceText
        let bibEntriesSnapshot = bibEntries
        let labelsSnapshot = documentLabels
        let tempFigsSnapshot = tempFiguresDirectory
        let rubricSnapshot = rubricTargets

        if result.success, let url = result.pdfURL {
            // Decode PDFDocument and compute post-build academic/preflight reports off @MainActor
            // so background auto-compilation never causes a typing hitch in the editor.
            let postBuild = await Task.detached(priority: .userInitiated) { () -> (Data?, PDFDocument?, Int, [DemystifiedDiagnostic], AcademicDocumentStats, AcademicPreflightReport) in
                let resolvedBytes = result.pdfData ?? (try? Data(contentsOf: url))
                let loadedDoc = resolvedBytes.flatMap { PDFDocument(data: $0) } ?? PDFDocument(url: url)
                let pages = loadedDoc?.pageCount ?? 1
                let demystified = ContextSuggestionsEngine.demystify(diagnostics: combinedDiagnostics, source: currentSourceSnapshot)
                let acadStats = Expl3Linter.computeAcademicStatistics(
                    source: currentSourceSnapshot,
                    bibEntries: bibEntriesSnapshot,
                    pageCount: pages
                )
                let preflight = AcademicPreflightService.analyze(
                    source: currentSourceSnapshot,
                    bibEntries: bibEntriesSnapshot,
                    diagnostics: combinedDiagnostics,
                    documentDirectory: docDir,
                    tempFiguresDirectory: tempFigsSnapshot,
                    stats: acadStats,
                    rubricTargets: rubricSnapshot,
                    precomputedLabels: labelsSnapshot
                )
                return (resolvedBytes, loadedDoc, pages, demystified, acadStats, preflight)
            }.value

            pdfURL = url
            pdfDocument = postBuild.1
            pdfRevision += 1
            lastCompiledSourceText = codeSnapshot
            lastCompiledBibContent = bibSnapshot
            lastCompiledDraftMode = draftSnapshot
            latestCompiledPDFData = postBuild.0
            syncCompiledPDFToActiveProjectIfNeeded()
            latestSyncTeXURL = result.synctexURL
            synctexData = result.synctexData
            lastRenderedPageCount = postBuild.2
            demystifiedDiagnostics = postBuild.3
            academicStats = postBuild.4
            preflightReport = postBuild.5
            compilationState = .success(durationMs: result.durationMs, pageCount: postBuild.2)
        } else {
            let postFail = await Task.detached(priority: .userInitiated) {
                let demystified = ContextSuggestionsEngine.demystify(diagnostics: combinedDiagnostics, source: currentSourceSnapshot)
                let preflight = AcademicPreflightService.analyze(
                    source: currentSourceSnapshot,
                    bibEntries: bibEntriesSnapshot,
                    diagnostics: combinedDiagnostics,
                    documentDirectory: docDir,
                    tempFiguresDirectory: tempFigsSnapshot,
                    stats: Expl3Linter.computeAcademicStatistics(source: currentSourceSnapshot, bibEntries: bibEntriesSnapshot, pageCount: 0),
                    rubricTargets: rubricSnapshot,
                    precomputedLabels: labelsSnapshot
                )
                return (demystified, preflight)
            }.value
            demystifiedDiagnostics = postFail.0
            preflightReport = postFail.1
            let errCount = max(1, result.diagnostics.filter { $0.severity == .error }.count)
            compilationState = .failed(errorCount: errCount)
            showConsoleDrawer = true
        }
    }

    private func resolvedSyncTeXData() -> SyncTeXData? {
        if let existing = synctexData {
            return existing
        }
        guard let url = latestSyncTeXURL,
              let parsed = SyncTeXParser.parse(synctexGzURL: url) else {
            return nil
        }
        synctexData = parsed
        return parsed
    }

    public func triggerForwardSync() {
        guard let sync = resolvedSyncTeXData() else { return }
        let targetRelFile = activeEditorTarget.isProseTeXDocument ? activeEditorTarget.relativeSubfilePath : nil
        if let box = sync.forwardSearch(
            relativeFile: targetRelFile,
            line: cursorLine,
            mainFileLeaf: mainTexFileName
        ) {
            forwardSyncBox = box
        }
    }

    private func handleCursorLineChanged(to newLine: Int) {
        autoForwardSyncTask?.cancel()
        if suppressedAutoForwardSyncLine == newLine {
            suppressedAutoForwardSyncLine = nil
            return
        }
        suppressedAutoForwardSyncLine = nil
        guard autoSyncPDFToCursorEnabled, showPDFPreview, activeEditorTarget.isProseTeXDocument else { return }
        autoForwardSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000) // 120ms debounce keeps rapid arrow-key navigation smooth
            guard !Task.isCancelled,
                  let self,
                  self.autoSyncPDFToCursorEnabled,
                  self.showPDFPreview,
                  self.activeEditorTarget.isProseTeXDocument else {
                return
            }
            self.triggerForwardSync()
        }
    }

    public func handleBackwardSync(page: Int, xPt: Double, yTopPt: Double) {
        guard let sync = resolvedSyncTeXData() else { return }
        guard let hit = sync.backwardSearchHit(page: page, xPt: xPt, yTopPt: yTopPt) else { return }

        var knownPaths = Set(projectFiles.filter(\.isEditableText).map(\.relativePath))
        for key in projectSubfileBuffers.keys {
            knownPaths.insert(key)
        }
        for included in OutlineParser.extractIncludedSubfilePaths(in: sourceText) {
            knownPaths.insert(included)
        }

        let matchedSubfile = SyncTeXData.resolveProjectSubfileRelativePath(
            fromSyncTeXInputPath: hit.inputPath,
            mainFileLeaf: mainTexFileName,
            knownProjectRelativePaths: knownPaths
        )

        autoForwardSyncTask?.cancel()
        if let subfile = matchedSubfile {
            let targetTab = EditorBufferTarget.projectFile(relativePath: subfile)
            let switchingTab = (activeEditorTarget != targetTab)
            if openProjectSubfile(subfile, jumpToLine: nil) {
                suppressedAutoForwardSyncLine = (!switchingTab && hit.line == cursorLine) ? nil : hit.line
                jumpToLineRequest = hit.line
                return
            }
        } else if activeEditorTarget != .tex {
            activeEditorTarget = .tex
        }
        suppressedAutoForwardSyncLine = (hit.line == cursorLine) ? nil : hit.line
        jumpToLineRequest = hit.line
    }

    public func zoomInPDF() {
        pdfAutoScales = false
        let stepped = ((pdfZoomScale + Self.pdfZoomStep) * 100).rounded() / 100
        pdfZoomScale = min(Self.maxPDFZoomScale, max(Self.minPDFZoomScale, stepped))
    }

    public func zoomOutPDF() {
        pdfAutoScales = false
        let stepped = ((pdfZoomScale - Self.pdfZoomStep) * 100).rounded() / 100
        pdfZoomScale = max(Self.minPDFZoomScale, min(Self.maxPDFZoomScale, stepped))
    }

    public func resetPDFZoomToFit() {
        pdfAutoScales = true
    }

    public func createNewBlankDocument() {
        loadTemplate(LaTeXCatalog.blankTemplate)
    }

    public func loadTemplate(_ template: LaTeXTemplate) {
        currentFileURL = nil
        activeProject = nil
        openBufferTabs = [.tex, .bib]
        projectSubfileBuffers = [:]
        lastSavedSubfileBuffers = [:]
        activeEditorTarget = .tex
        managedBibContent = ""
        bibSearchResults = []
        bibLookupError = nil
        lastExportedZipURL = nil
        sourceText = template.content
        refreshProjectFileTree()
        syncLightweightMetadataSynchronously()
        markSavedStateClean()
        Task {
            await compileNow()
        }
    }

    public func insertSnippet(_ snippet: LaTeXSnippet) {
        if snippet.id == "alias-emph-textit" {
            toggleEmphToTextitAlias(true)
            return
        }
        insertRawBlock(snippet.code)
    }

    public func toggleEmphToTextitAlias(_ enabled: Bool) {
        isEmphAliasToTextitEnabled = enabled
        let aliasDeclaration = "\\let\\emph\\textit"
        if enabled {
            guard !Self.containsEmphToTextitAlias(in: sourceText) else { return }
            var lines = sourceText.components(separatedBy: .newlines)
            if let beginDocIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\begin{document}") }) {
                lines.insert(aliasDeclaration, at: beginDocIndex)
                sourceText = lines.joined(separator: "\n")
            } else if let docClassIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\documentclass") }) {
                lines.insert(aliasDeclaration, at: docClassIndex + 1)
                sourceText = lines.joined(separator: "\n")
            } else {
                sourceText = aliasDeclaration + "\n" + sourceText
            }
        } else {
            var lines = sourceText.components(separatedBy: .newlines)
            lines.removeAll { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("%") { return false }
                return trimmed == "\\let\\emph\\textit" ||
                    trimmed == "\\let\\emph=\\textit" ||
                    trimmed == "\\renewcommand{\\emph}[1]{\\textit{#1}}" ||
                    trimmed == "\\renewcommand\\emph[1]{\\textit{#1}}" ||
                    trimmed == "\\RenewDocumentCommand{\\emph}{ m }{\\textit{#1}}" ||
                    trimmed == "\\RenewDocumentCommand{\\emph}{m}{\\textit{#1}}"
            }
            sourceText = lines.joined(separator: "\n")
        }
    }

    public func insertRawBlock(_ block: String) {
        let lines = sourceText.components(separatedBy: .newlines)
        let targetIndex = max(0, min(lines.count, cursorLine))
        var updated = lines
        updated.insert(block, at: targetIndex)
        sourceText = updated.joined(separator: "\n")
    }

    public func insertInlineText(_ token: String) {
        var lines = sourceText.components(separatedBy: .newlines)
        guard !lines.isEmpty else {
            sourceText = token
            return
        }
        let idx = max(0, min(lines.count - 1, cursorLine - 1))
        lines[idx] += " \(token)"
        sourceText = lines.joined(separator: "\n")
    }

    public func insertPackage(_ pkg: LaTeXPackagePreset) {
        let statement = pkg.usepackageStatement
        if sourceText.contains("\\usepackage{\(pkg.package)}") || sourceText.contains("{\(pkg.package)}") {
            return
        }
        var lines = sourceText.components(separatedBy: .newlines)
        if let docClassIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\documentclass") }) {
            lines.insert(statement, at: docClassIndex + 1)
            sourceText = lines.joined(separator: "\n")
        } else {
            sourceText = statement + "\n" + sourceText
        }
    }

    public func applyContextAdvice(_ advice: ContextAdviceItem) {
        if let pkgName = advice.packageToInsert,
           let preset = LaTeXCatalog.commonPackages.first(where: { $0.package == pkgName }) {
            insertPackage(preset)
        }
        if let snippet = advice.snippetToInsert {
            if sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sourceText = snippet
            } else {
                insertRawBlock(snippet)
            }
        }
    }

    // MARK: - BibTeX DOI / arXiv Fetch & Citation Insertion

    public func fetchAndAppendBibEntry() {
        let query = bibLookupQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isFetchingBib = true
        bibLookupError = nil

        Task {
            do {
                let entry = try await BibliographyService.fetchBibTeX(identifier: query)
                appendBibItemToSource(entry)
                bibLookupQuery = ""
            } catch {
                bibLookupError = "Could not fetch DOI/arXiv entry: \(error.localizedDescription)"
            }
            isFetchingBib = false
        }
    }

    public func appendBibItemToSource(_ entry: BibEntry) {
        let safeKey = AcademicSanitizer.sanitizeIdentifier(entry.key, fallback: "ref")
        let safeAuthor = AcademicSanitizer.sanitizeExternalMetadata(entry.author, fallback: "Unknown Author")
        let safeTitle = AcademicSanitizer.sanitizeExternalMetadata(entry.title, fallback: "Untitled")
        let safeYear = AcademicSanitizer.sanitizeIdentifier(String(entry.year.prefix(4)), fallback: "2026")
        let formattedItem = """
\\bibitem{\(safeKey)}
\(safeAuthor), ``\(safeTitle),'' \(safeYear).
"""
        if let range = sourceText.range(of: "\\end{thebibliography}") {
            sourceText.replaceSubrange(range, with: "\(formattedItem)\n\\end{thebibliography}")
        } else if let endDocRange = sourceText.range(of: "\\end{document}") {
            let bibSection = """

\\begin{thebibliography}{9}
\(formattedItem)
\\end{thebibliography}

\\end{document}
"""
            sourceText.replaceSubrange(endDocRange, with: bibSection)
        } else {
            sourceText += "\n\(formattedItem)\n"
        }
        syncLightweightMetadataSynchronously()
    }

    // MARK: - Figure / Image Import Assistant

    public func importFigureViaPanel() {
        let panel = NSOpenPanel()
        panel.title = "Insert Image or PDF Figure"
        panel.allowedContentTypes = [.png, .jpeg, .pdf, .tiff]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            handleDroppedImageURL(url)
        }
    }

    public func handleDroppedImageURL(_ url: URL) {
        guard let validatedURL = Self.validatedDroppedImageURL(url) else {
            pendingDroppedFigureURL = nil
            return
        }
        pendingDroppedFigureURL = validatedURL
        showFigureAssistantSheet = true
    }

    public static func validatedDroppedImageURL(_ url: URL) -> URL? {
        guard url.isFileURL else { return nil }
        let standardized = url.standardizedFileURL
        guard !isSymbolicLinkPath(standardized) else { return nil }
        let ext = standardized.pathExtension.lowercased()
        let allowedExts: Set<String> = ["png", "jpg", "jpeg", "pdf", "tiff", "tif"]
        guard allowedExts.contains(ext) else { return nil }

        let resolved = standardized.resolvingSymlinksInPath()
        let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values?.isRegularFile == true, values?.isSymbolicLink != true else { return nil }
        let size = Int64(values?.fileSize ?? 0)
        guard size <= SubmissionExportService.maxAssetBytes else { return nil }
        return resolved
    }

    // MARK: - File Operations (Open / Save / Export PDF)

    public func openTexFile() {
        let panel = NSOpenPanel()
        panel.title = "Open LaTeX Document"
        panel.allowedContentTypes = [UTType(filenameExtension: "tex") ?? .plainText, .plainText]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            if loadDocumentFromDisk(at: url) {
                Task { await compileNow() }
            }
        }
    }

    @discardableResult
    func loadDocumentFromDisk(at url: URL) -> Bool {
        guard let loaded = try? String(contentsOf: url, encoding: .utf8) else {
            return false
        }
        currentFileURL = url
        activeProject = nil
        openBufferTabs = [.tex, .bib]
        projectSubfileBuffers = [:]
        lastSavedSubfileBuffers = [:]
        activeEditorTarget = .tex
        bibSearchResults = []
        bibLookupError = nil
        lastExportedZipURL = nil
        let docDir = url.deletingLastPathComponent()
        let bibURL = docDir.appendingPathComponent("references.bib")
        if !Self.isSymbolicLinkPath(bibURL),
           let bibText = try? String(contentsOf: bibURL, encoding: .utf8) {
            managedBibContent = bibText
        } else {
            managedBibContent = ""
        }
        sourceText = loaded
        recordRecentDocument(url)
        refreshProjectFileTree()
        syncLightweightMetadataSynchronously()
        markSavedStateClean()
        return true
    }

    public func saveTexFile(saveAs: Bool = false) {
        flushPendingEditorBuffer()
        if !saveAs, let existingURL = currentFileURL {
            persistDocumentAndAssets(to: existingURL)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Save LaTeX3 Document"
        panel.nameFieldStringValue = currentFileURL?.lastPathComponent ?? "document.tex"
        panel.allowedContentTypes = [UTType(filenameExtension: "tex") ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            currentFileURL = url
            persistDocumentAndAssets(to: url)
        }
    }

    func persistDocumentAndAssets(to texURL: URL, bibURL explicitBibURL: URL? = nil) {
        guard texURL.isFileURL, !Self.isSymbolicLinkPath(texURL) else { return }
        try? sourceText.write(to: texURL, atomically: true, encoding: .utf8)
        if activeProject == nil {
            recordRecentDocument(texURL)
        }
        let docDir = texURL.deletingLastPathComponent()
        let fm = FileManager.default

        // Sync references.bib (or validated project bibFile) beside saved .tex file
        let trimmedBib = managedBibContent.trimmingCharacters(in: .whitespacesAndNewlines)
        let bibDest = explicitBibURL ?? docDir.appendingPathComponent("references.bib")
        if bibDest.isFileURL, !Self.isSymbolicLinkPath(bibDest) {
            if !trimmedBib.isEmpty {
                try? (trimmedBib + "\n").write(to: bibDest, atomically: true, encoding: .utf8)
            } else if activeProject != nil, fm.fileExists(atPath: bibDest.path) {
                try? "".write(to: bibDest, atomically: true, encoding: .utf8)
            }
        }

        // Persist any open/modified project subfile buffers safely inside docDir
        if !projectSubfileBuffers.isEmpty {
            let resolvedDocRoot = docDir.standardizedFileURL.resolvingSymlinksInPath().path
            let docRootPrefix = resolvedDocRoot.hasSuffix("/") ? resolvedDocRoot : resolvedDocRoot + "/"
            for (relPath, subContent) in projectSubfileBuffers {
                guard let validRel = TectonicService.validatedRelativeTextFilePath(relPath),
                      !Self.hasSymlinkAlongRelativePath(validRel, baseDir: docDir) else {
                    continue
                }
                let subURL = docDir.appendingPathComponent(validRel).standardizedFileURL
                let subParent = subURL.deletingLastPathComponent()
                if !fm.fileExists(atPath: subParent.path) {
                    try? fm.createDirectory(at: subParent, withIntermediateDirectories: true)
                }
                guard !Self.isSymbolicLinkPath(subParent), !Self.isSymbolicLinkPath(subURL) else {
                    continue
                }
                let resolvedParent = subParent.resolvingSymlinksInPath().path
                guard resolvedParent == resolvedDocRoot || resolvedParent.hasPrefix(docRootPrefix) else {
                    continue
                }
                try? subContent.write(to: subURL, atomically: true, encoding: .utf8)
            }
        }
        refreshProjectFileTree()

        // Migrate any TempFigures assets referenced in sourceText to <docDir>/figures/
        let figureRefs = AcademicPreflightService.extractFigurePaths(from: sourceText)
        guard !figureRefs.isEmpty else {
            markSavedStateClean()
            refreshDerivedMetadata()
            return
        }
        let resolvedTempDir = tempFiguresDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let tempPrefix = resolvedTempDir.path.hasSuffix("/") ? resolvedTempDir.path : resolvedTempDir.path + "/"

        if let docFiguresDir = Self.validatedContainedFiguresDirectory(in: docDir) {
            let resolvedFigDir = docFiguresDir.resolvingSymlinksInPath()
            let figPrefix = resolvedFigDir.path.hasSuffix("/") ? resolvedFigDir.path : resolvedFigDir.path + "/"

            for ref in figureRefs where ref.path.hasPrefix("figures/") {
                let leaf = String(ref.path.dropFirst("figures/".count))
                guard let validLeaf = AcademicSanitizer.validatedRelativeAssetPath(leaf) else { continue }
                let tempSrc = tempFiguresDirectory.appendingPathComponent(validLeaf).standardizedFileURL
                guard !Self.isSymbolicLinkPath(tempSrc) else { continue }
                let resolvedTempSrc = tempSrc.resolvingSymlinksInPath()
                guard resolvedTempSrc.path.hasPrefix(tempPrefix) else { continue }
                let srcVals = try? resolvedTempSrc.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard srcVals?.isRegularFile == true,
                      srcVals?.isSymbolicLink != true,
                      Int64(srcVals?.fileSize ?? 0) <= SubmissionExportService.maxAssetBytes else {
                    continue
                }

                let destURL = docFiguresDir.appendingPathComponent(validLeaf).standardizedFileURL
                guard !Self.isSymbolicLinkPath(destURL) else { continue }
                let destParent = destURL.deletingLastPathComponent()
                let resolvedParent = destParent.resolvingSymlinksInPath()
                guard resolvedParent.path == resolvedFigDir.path || resolvedParent.path.hasPrefix(figPrefix) else {
                    continue
                }
                if fm.fileExists(atPath: resolvedTempSrc.path), !fm.fileExists(atPath: destURL.path) {
                    try? fm.createDirectory(at: destParent, withIntermediateDirectories: true)
                    guard !Self.isSymbolicLinkPath(destParent) else { continue }
                    try? fm.copyItem(at: resolvedTempSrc, to: destURL)
                }
            }
        }
        refreshDerivedMetadata()
        markSavedStateClean()
    }

    public func exportPDF() {
        Task {
            if pdfURL == nil {
                await compileNow()
            }
            guard let builtPDF = pdfURL, FileManager.default.fileExists(atPath: builtPDF.path) else {
                return
            }
            let panel = NSSavePanel()
            panel.title = "Export Rendered PDF"
            let baseName = currentFileURL?.deletingPathExtension().lastPathComponent ?? "document"
            panel.nameFieldStringValue = "\(baseName).pdf"
            panel.allowedContentTypes = [.pdf]
            if panel.runModal() == .OK, let destURL = panel.url {
                try? FileManager.default.removeItem(at: destURL)
                try? FileManager.default.copyItem(at: builtPDF, to: destURL)
            }
        }
    }

    // MARK: - Custom Fonts & Editor Typography

    public var availableEditorFontNames: [String] {
        var result: [String] = []
        var seen = Set<String>()
        for font in customFonts where font.isMonospace {
            if seen.insert(font.postScriptName).inserted {
                result.append(font.postScriptName)
            }
        }
        for family in fontLibraryService.systemFontFamilies(monospaceOnly: true) {
            if seen.insert(family).inserted {
                result.append(family)
            }
        }
        return result
    }

    public var availableSystemFontFamilies: [String] {
        fontLibraryService.systemFontFamilies(monospaceOnly: false)
    }

    public func openImportFontPanel() {
        let panel = NSOpenPanel()
        panel.title = "Import Custom Fonts (.ttf, .otf, .ttc)"
        panel.message = "Select TrueType or OpenType font files to import into LaTeXaP."
        let fontTypes: [UTType] = ["ttf", "otf", "ttc"].compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = fontTypes.isEmpty ? [.font] : fontTypes
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            importCustomFonts(urls: panel.urls)
        }
    }

    public func importCustomFonts(urls: [URL]) {
        guard !urls.isEmpty else { return }
        isImportingFont = true
        fontErrorMessage = nil
        fontSuccessMessage = nil
        Task { [weak self] in
            await self?.importCustomFontsAsync(urls: urls)
        }
    }

    public func importCustomFontsAsync(urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isImportingFont = true
        fontErrorMessage = nil
        fontSuccessMessage = nil
        defer { isImportingFont = false }

        let service = fontLibraryService
        let outcome: (imported: [CustomFontRecord], errors: [String], refreshed: [CustomFontRecord]?) = await Task.detached(priority: .userInitiated) {
            var imported: [CustomFontRecord] = []
            var errors: [String] = []

            for url in urls {
                do {
                    let record = try service.importFont(from: url)
                    imported.append(record)
                } catch {
                    errors.append(error.localizedDescription)
                }
            }

            let refreshed = try? service.loadManifest()
            return (imported, errors, refreshed)
        }.value

        if let refreshed = outcome.refreshed {
            customFonts = refreshed
        }

        if !outcome.imported.isEmpty {
            if outcome.imported.count == 1 {
                fontSuccessMessage = "Added '\(outcome.imported[0].displayName)' — ready to preview and insert."
            } else {
                fontSuccessMessage = "Added \(outcome.imported.count) custom fonts — ready to preview and insert."
            }
        }

        if !outcome.errors.isEmpty {
            fontErrorMessage = outcome.errors.joined(separator: " ")
        }
    }

    public func deleteCustomFont(_ font: CustomFontRecord) {
        fontErrorMessage = nil
        fontSuccessMessage = nil
        do {
            try fontLibraryService.deleteFont(id: font.id)
            customFonts.removeAll { $0.id == font.id }
            if editorFontName == font.postScriptName || editorFontName == font.familyName {
                editorFontName = ""
            }
            fontSuccessMessage = "Removed '\(font.displayName)' from library."
        } catch {
            fontErrorMessage = error.localizedDescription
        }
    }

    public func renameCustomFont(_ font: CustomFontRecord, to newName: String) {
        fontErrorMessage = nil
        fontSuccessMessage = nil
        do {
            let updated = try fontLibraryService.renameFont(id: font.id, newDisplayName: newName)
            if let idx = customFonts.firstIndex(where: { $0.id == updated.id }) {
                customFonts[idx] = updated
            }
            fontSuccessMessage = "Renamed font to '\(updated.displayName)'."
        } catch {
            fontErrorMessage = error.localizedDescription
        }
    }

    public func applyCustomFontToDocument(
        _ font: CustomFontRecord,
        role: LaTeXFontRole,
        customCommand: String = "\\customfont"
    ) {
        let statement = fontLibraryService.generateFontspecBlock(
            for: font,
            role: role,
            customCommandName: customCommand
        )
        guard !statement.isEmpty else {
            fontErrorMessage = "Font filename contains no valid LaTeX characters."
            return
        }
        applyFontspecDeclaration(statement, role: role, customCommand: customCommand)
        fontErrorMessage = nil
        fontSuccessMessage = "Inserted \(statement) into preamble."
    }

    public func applySystemFontToDocument(
        familyName: String,
        role: LaTeXFontRole,
        customCommand: String = "\\customfont"
    ) {
        let statement = fontLibraryService.generateSystemFontspecBlock(
            familyName: familyName,
            role: role,
            customCommandName: customCommand
        )
        guard !statement.isEmpty else {
            fontErrorMessage = "Font family name contains no valid LaTeX characters."
            return
        }
        applyFontspecDeclaration(statement, role: role, customCommand: customCommand)
        fontErrorMessage = nil
        fontSuccessMessage = "Inserted \(statement) into preamble."
    }

    public func applyCTANFontPreset(_ preset: CTANFontPreset) {
        let statement = preset.usepackageStatement
        if !sourceText.contains("\\usepackage{\(preset.packageName)}") && !sourceText.contains(statement) {
            var lines = sourceText.components(separatedBy: .newlines)
            if let docClassIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\documentclass") }) {
                lines.insert(statement, at: docClassIndex + 1)
                sourceText = lines.joined(separator: "\n")
            } else {
                sourceText = statement + "\n" + sourceText
            }
        }
        fontErrorMessage = nil
        fontSuccessMessage = "Loaded CTAN font package '\(preset.name)'."
    }

    public func selectEditorFont(_ fontName: String) {
        editorFontName = fontName
        fontErrorMessage = nil
        if fontName.isEmpty {
            fontSuccessMessage = "Editor font set to System Monospaced."
        } else {
            fontSuccessMessage = "Editor font set to '\(fontName)'."
        }
    }

    public func resetEditorFontToDefault() {
        editorFontName = ""
        editorFontSize = 13.5
        fontErrorMessage = nil
        fontSuccessMessage = "Editor font reset to System Monospaced (13.5 pt)."
    }

    public func clearFontFeedback() {
        fontErrorMessage = nil
        fontSuccessMessage = nil
    }

    private func applyFontspecDeclaration(_ declaration: String, role: LaTeXFontRole, customCommand: String) {
        var lines = sourceText.components(separatedBy: .newlines)
        let beginDocIndex = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\begin{document}")
        })
        let preambleEnd = beginDocIndex ?? lines.count

        // 1. Ensure \usepackage{fontspec} is loaded in the preamble
        let fontspecPkgRegex = try? NSRegularExpression(
            pattern: #"\\usepackage(?:\[[^\]]*\])?\{[^}]*\bfontspec\b[^}]*\}"#
        )
        var fontspecLineIndex: Int?
        for idx in 0..<preambleEnd {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }
            let nsLine = lines[idx] as NSString
            if fontspecPkgRegex?.firstMatch(in: lines[idx], range: NSRange(location: 0, length: nsLine.length)) != nil {
                fontspecLineIndex = idx
                break
            }
        }

        var updatedPreambleEnd = preambleEnd
        if fontspecLineIndex == nil {
            if let docClassIdx = lines[0..<preambleEnd].firstIndex(where: {
                $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\documentclass")
            }) {
                lines.insert("\\usepackage{fontspec}", at: docClassIdx + 1)
                fontspecLineIndex = docClassIdx + 1
            } else {
                lines.insert("\\usepackage{fontspec}", at: 0)
                fontspecLineIndex = 0
            }
            updatedPreambleEnd += 1
        }

        // 2. Replace existing role declaration in preamble if present, else insert cleanly
        let replacePattern: String
        switch role {
        case .main:
            replacePattern = #"^\s*\\setmainfont(?:\[[^\]]*\])?\{[^}]*\}.*$"#
        case .sans:
            replacePattern = #"^\s*\\setsansfont(?:\[[^\]]*\])?\{[^}]*\}.*$"#
        case .mono:
            replacePattern = #"^\s*\\setmonofont(?:\[[^\]]*\])?\{[^}]*\}.*$"#
        case .customFamily:
            let sanitizedCmd = NSRegularExpression.escapedPattern(
                for: FontLibraryService.sanitizeCustomCommandName(customCommand)
            )
            replacePattern = #"^\s*\\newfontfamily\s*\{?\\\#(sanitizedCmd)\}?(?:\[[^\]]*\])?\{[^}]*\}.*$"#
        }

        let replaceRegex = try? NSRegularExpression(pattern: replacePattern)
        for idx in 0..<updatedPreambleEnd {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }
            let nsLine = lines[idx] as NSString
            if replaceRegex?.firstMatch(in: lines[idx], range: NSRange(location: 0, length: nsLine.length)) != nil {
                lines[idx] = declaration
                sourceText = lines.joined(separator: "\n")
                return
            }
        }

        // Insert after the last fontspec-related line in preamble, or right after \usepackage{fontspec}
        var insertAt = (fontspecLineIndex ?? 0) + 1
        for idx in 0..<updatedPreambleEnd {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("\\setmainfont") ||
                trimmed.hasPrefix("\\setsansfont") ||
                trimmed.hasPrefix("\\setmonofont") ||
                trimmed.hasPrefix("\\newfontfamily") {
                insertAt = idx + 1
            }
        }
        lines.insert(declaration, at: min(insertAt, updatedPreambleEnd))
        sourceText = lines.joined(separator: "\n")
    }

    // MARK: - Academic Paper Authoring Suite Actions (v0.2.0)

    public func searchCrossRefCitations() {
        let query = bibLookupQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isSearchingCrossRef = true
        isFetchingBib = true
        bibLookupError = nil

        Task { [weak self] in
            guard let self else { return }
            defer {
                self.isSearchingCrossRef = false
                self.isFetchingBib = false
            }
            do {
                let results = try await BibliographyService.smartLookup(query: query)
                self.bibSearchResults = results
                // If user pasted a direct DOI / arXiv / ISBN / URL yielding 1 exact entry, import automatically
                let isDirectID = query.lowercased().hasPrefix("10.") ||
                    query.lowercased().contains("doi.org/") ||
                    query.lowercased().contains("arxiv.org/") ||
                    query.lowercased().hasPrefix("arxiv:") ||
                    query.range(of: #"^\d{4}\.\d{4,5}"#, options: .regularExpression) != nil ||
                    BibliographyService.extractValidISBN(from: query) != nil
                if isDirectID, let first = results.first {
                    self.importBibEntry(first, intoBibFile: true)
                    self.bibLookupQuery = ""
                }
            } catch {
                self.bibLookupError = error.localizedDescription
            }
        }
    }

    public func importBibEntry(_ entry: BibEntry, intoBibFile: Bool = true) {
        if intoBibFile {
            let existing = (try? BibliographyService.parseBibContent(managedBibContent, strict: false)) ?? []
            if let existingSame = existing.first(where: { $0.key == entry.key && $0.title.caseInsensitiveCompare(entry.title) == .orderedSame }) {
                _ = existingSame
                return
            }
            let outcome = BibliographyService.mergeEntries(
                [entry],
                intoExistingBibContent: managedBibContent,
                replaceDuplicates: false
            )
            managedBibContent = outcome.mergedContent
            syncLightweightMetadataSynchronously()
            if let docDir = currentFileURL?.deletingLastPathComponent(),
               !Self.isSymbolicLinkPath(docDir) {
                let bibURL = docDir.appendingPathComponent("references.bib")
                if !Self.isSymbolicLinkPath(bibURL) {
                    try? managedBibContent.write(to: bibURL, atomically: true, encoding: .utf8)
                }
            }
        } else {
            appendBibItemToSource(entry)
        }
    }

    public func importBibFileViaPanel() {
        let panel = NSOpenPanel()
        panel.title = "Import BibTeX Library (.bib)"
        let bibTypes: [UTType] = [UTType(filenameExtension: "bib") ?? .plainText, .plainText]
        panel.allowedContentTypes = bibTypes
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            handleDroppedBibFileURL(url)
        }
    }

    public func handleDroppedBibFileURL(_ url: URL) {
        bibLookupError = nil
        do {
            let imported = try BibliographyService.parseBibFile(at: url)
            guard !imported.isEmpty else {
                bibLookupError = "No BibTeX entries were found in '\(url.lastPathComponent)'."
                return
            }
            let outcome = BibliographyService.mergeEntries(
                imported,
                intoExistingBibContent: managedBibContent,
                replaceDuplicates: false
            )
            managedBibContent = outcome.mergedContent
            syncLightweightMetadataSynchronously()
            if let docDir = currentFileURL?.deletingLastPathComponent(),
               !Self.isSymbolicLinkPath(docDir) {
                let bibURL = docDir.appendingPathComponent("references.bib")
                if !Self.isSymbolicLinkPath(bibURL) {
                    try? managedBibContent.write(to: bibURL, atomically: true, encoding: .utf8)
                }
            }
        } catch {
            bibLookupError = error.localizedDescription
        }
    }

    public func openNewBibEntrySheet() {
        editingBibEntry = nil
        showBibEntryEditorSheet = true
    }

    public func openEditBibEntrySheet(_ entry: BibEntry) {
        editingBibEntry = entry
        showBibEntryEditorSheet = true
    }

    @discardableResult
    public func saveBibEntry(_ entry: BibEntry, originalKey: String? = nil) -> String {
        let outcome = BibliographyService.upsertEntry(
            entry,
            originalKey: originalKey,
            in: managedBibContent
        )
        managedBibContent = outcome.updatedContent
        syncLightweightMetadataSynchronously()
        persistManagedBibIfPossible()
        return outcome.finalKey
    }

    @discardableResult
    public func deleteBibEntry(key: String) -> Bool {
        let outcome = BibliographyService.deleteEntry(key: key, from: managedBibContent)
        guard outcome.removed else { return false }
        managedBibContent = outcome.updatedContent
        syncLightweightMetadataSynchronously()
        persistManagedBibIfPossible()
        return true
    }

    @discardableResult
    public func duplicateBibEntry(key: String) -> BibEntry? {
        let outcome = BibliographyService.duplicateEntry(key: key, in: managedBibContent)
        guard let copy = outcome.duplicatedEntry else { return nil }
        managedBibContent = outcome.updatedContent
        syncLightweightMetadataSynchronously()
        persistManagedBibIfPossible()
        return copy
    }

    private func persistManagedBibIfPossible() {
        if let docDir = currentFileURL?.deletingLastPathComponent(),
           !Self.isSymbolicLinkPath(docDir) {
            let bibFileName = activeProject?.bibFile ?? "references.bib"
            let bibURL = docDir.appendingPathComponent(bibFileName)
            if !Self.isSymbolicLinkPath(bibURL) {
                try? managedBibContent.write(to: bibURL, atomically: true, encoding: .utf8)
            }
        }
    }

    public func insertFormattedCitation(_ entry: BibEntry, style: CitationCommandStyle, pageLocator: String?) {
        selectedCitationStyle = style
        // Ensure entry exists in bibliography library if not already present inline or in managed .bib
        if !bibEntries.contains(where: { $0.key == entry.key }) {
            importBibEntry(entry, intoBibFile: true)
        }
        let formatted = style.format(key: entry.key, pageLocator: pageLocator)
        insertTextAtCaret(formatted)
    }

    public func applyBibliographyStyle(_ style: BibliographyStylePreset) {
        selectedBibliographyStyle = style
        var updated = sourceText
        let styleOpt = style.biblatexStyleOption
        let desiredPkg = "\\usepackage[style=\(styleOpt),backend=bibtex]{biblatex}"

        if let bibRegex = try? NSRegularExpression(pattern: #"\\usepackage(?:\[[^\]]*\])?\{biblatex\}"#) {
            let ns = updated as NSString
            if bibRegex.firstMatch(in: updated, range: NSRange(location: 0, length: ns.length)) != nil {
                updated = bibRegex.stringByReplacingMatches(
                    in: updated,
                    range: NSRange(location: 0, length: ns.length),
                    withTemplate: NSRegularExpression.escapedTemplate(for: desiredPkg)
                )
            } else if let beginDocRange = updated.range(of: "\\begin{document}") {
                updated.insert(contentsOf: "\(desiredPkg)\n\\addbibresource{references.bib}\n", at: beginDocRange.lowerBound)
            } else {
                updated = "\(desiredPkg)\n\\addbibresource{references.bib}\n" + updated
            }
        }

        if !updated.contains("\\addbibresource"), let beginDocRange = updated.range(of: "\\begin{document}") {
            updated.insert(contentsOf: "\\addbibresource{references.bib}\n", at: beginDocRange.lowerBound)
        }
        if !updated.contains("\\printbibliography") && !updated.contains("\\bibliography{") && !updated.contains("\\begin{thebibliography}"),
           let endDocRange = updated.range(of: "\\end{document}") {
            updated.replaceSubrange(endDocRange, with: "\n\\printbibliography\n\n\\end{document}")
        }

        sourceText = updated
    }

    public func applyPaperSetupWizard(_ config: PaperSetupConfig) {
        currentFileURL = nil
        activeProject = nil
        selectedBibliographyStyle = config.bibliographyStyle
        isDoubleSpacedEnabled = config.doubleSpacing
        isBlindReviewEnabled = config.anonymizedBlindReview
        sourceText = LaTeXCatalog.generateWizardDocument(from: config)
        markSavedStateClean()
        if autoCompileEnabled {
            Task { await compileNow() }
        }
    }

    public func toggleBlindReview(_ enabled: Bool) {
        isBlindReviewEnabled = enabled
        if enabled {
            sourceText = SubmissionExportService.applyBlindReviewTransform(to: sourceText)
        } else {
            var lines = sourceText.components(separatedBy: .newlines)
            lines.removeAll { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed == "\\linenumbers" || trimmed == "\\usepackage{lineno}"
            }
            sourceText = lines.joined(separator: "\n")
        }
    }

    public func toggleDoubleSpacing(_ enabled: Bool) {
        isDoubleSpacedEnabled = enabled
        var updated = sourceText
        if enabled {
            if let setspacePreset = LaTeXCatalog.commonPackages.first(where: { $0.package == "setspace" }) {
                if !updated.contains("\\usepackage{setspace}") {
                    var lines = updated.components(separatedBy: .newlines)
                    if let docIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\documentclass") }) {
                        lines.insert(setspacePreset.usepackageStatement, at: docIdx + 1)
                        updated = lines.joined(separator: "\n")
                    } else {
                        updated = setspacePreset.usepackageStatement + "\n" + updated
                    }
                }
            }
            if !updated.contains("\\doublespacing") {
                if let beginDoc = updated.range(of: "\\begin{document}") {
                    updated.insert(contentsOf: "\\doublespacing\n", at: beginDoc.lowerBound)
                } else {
                    updated += "\n\\doublespacing"
                }
            }
        } else {
            var lines = updated.components(separatedBy: .newlines)
            lines.removeAll { $0.trimmingCharacters(in: .whitespaces) == "\\doublespacing" }
            updated = lines.joined(separator: "\n")
        }
        sourceText = updated
    }

    public func updateRubricTargets(_ targets: RubricTargetConfig) {
        rubricTargets = targets
        if let encoded = try? JSONEncoder().encode(targets) {
            userDefaults.set(encoded, forKey: Self.rubricTargetsDefaultsKey)
        }
        refreshDerivedMetadata()
        markSavedStateClean()
    }

    public func applyAcademicFix(_ op: AcademicFixOperation) {
        switch op {
        case .replaceLine(let lineNumber, let originalSubstring, let replacement):
            var lines = sourceText.components(separatedBy: .newlines)
            let idx = lineNumber - 1
            guard idx >= 0, idx < lines.count else { return }
            if let range = lines[idx].range(of: originalSubstring) {
                lines[idx].replaceSubrange(range, with: replacement)
                sourceText = lines.joined(separator: "\n")
            }

        case .insertPackage(let packageName, let options):
            let cleanPkg = AcademicSanitizer.sanitizeIdentifier(packageName, fallback: "")
            guard !cleanPkg.isEmpty else { return }
            let alreadyLoaded = sourceText.range(
                of: #"\\usepackage(?:\[[^\]]*\])?\{[^}]*\b"# + NSRegularExpression.escapedPattern(for: cleanPkg) + #"\b[^}]*\}"#,
                options: .regularExpression
            ) != nil
            guard !alreadyLoaded else { return }

            let stmt = options.isEmpty ? "\\usepackage{\(cleanPkg)}" : "\\usepackage[\(options)]{\(cleanPkg)}"
            var lines = sourceText.components(separatedBy: .newlines)
            if let docIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\documentclass") }) {
                lines.insert(stmt, at: docIdx + 1)
                if cleanPkg == "pgfplots" && !sourceText.contains("\\pgfplotsset") {
                    lines.insert("\\pgfplotsset{compat=1.18}", at: docIdx + 2)
                }
                sourceText = lines.joined(separator: "\n")
            } else {
                sourceText = stmt + "\n" + sourceText
            }

        case .wrapLineInMath(let lineNumber):
            var lines = sourceText.components(separatedBy: .newlines)
            let idx = lineNumber - 1
            guard idx >= 0, idx < lines.count else { return }
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.contains("$") else { return }
            let leadingWS = String(lines[idx].prefix(while: { $0 == " " || $0 == "\t" }))
            lines[idx] = "\(leadingWS)$\(trimmed)$"
            sourceText = lines.joined(separator: "\n")

        case .appendMissingBrace(let lineNumber):
            var lines = sourceText.components(separatedBy: .newlines)
            let idx = lineNumber - 1
            guard idx >= 0, idx < lines.count else { return }
            lines[idx] += "}"
            sourceText = lines.joined(separator: "\n")

        case .insertRawSnippet(let snippet):
            insertTextAtCaret(snippet)
        }
    }

    // MARK: - Editor Find & Replace + UK English Spell Checker Actions

    public var activeEditorBufferText: String {
        get {
            switch activeEditorTarget {
            case .tex:
                return sourceText
            case .bib:
                return managedBibContent
            case .projectFile(let rel):
                return projectSubfileBuffers[rel] ?? ""
            }
        }
        set {
            switch activeEditorTarget {
            case .tex:
                sourceText = newValue
            case .bib:
                managedBibContent = newValue
            case .projectFile(let rel):
                if projectSubfileBuffers[rel] != newValue {
                    projectSubfileBuffers[rel] = newValue
                    refreshDirtyFlag()
                    refreshDerivedMetadata(immediateHeavyAnalysis: false)
                    if !findQuery.isEmpty, (editorBarMode == .find || editorBarMode == .findAndReplace) {
                        scheduleDebouncedFindMatchesRecompute()
                    }
                    if autoCompileEnabled, !isInGitConflictState {
                        scheduleDebouncedCompilation()
                    }
                }
            }
        }
    }

    public var mainTexFileName: String {
        activeProject?.mainTexFile ?? currentFileURL?.lastPathComponent ?? "main.tex"
    }

    public var mainBibFileName: String {
        activeProject?.bibFile ?? "references.bib"
    }

    public func isBufferDirty(_ target: EditorBufferTarget) -> Bool {
        switch target {
        case .tex:
            return sourceText != lastSavedSourceText
        case .bib:
            return managedBibContent != lastSavedBibContent
        case .projectFile(let rel):
            let current = projectSubfileBuffers[rel] ?? ""
            let saved = lastSavedSubfileBuffers[rel] ?? ""
            return current != saved
        }
    }

    public nonisolated static func resolvedTeXSubfilesMap(
        docDir: URL?,
        inMemoryBuffers: [String: String],
        mainSource: String
    ) -> [String: String] {
        var result: [String: String] = [:]
        for (rel, content) in inMemoryBuffers where (rel as NSString).pathExtension.lowercased() == "tex" {
            result[rel] = content
        }
        guard let docDir, docDir.isFileURL else { return result }
        let resolvedRoot = docDir.standardizedFileURL.resolvingSymlinksInPath().path
        let rootPrefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"

        for relPath in OutlineParser.extractIncludedSubfilePaths(in: mainSource) where result[relPath] == nil {
            guard let validRel = TectonicService.validatedRelativeTextFilePath(relPath, allowedExtensions: ["tex", "ltx"]),
                  !hasSymlinkAlongRelativePath(validRel, baseDir: docDir) else {
                continue
            }
            let candidate = docDir.appendingPathComponent(validRel).standardizedFileURL
            guard !isSymbolicLinkPath(candidate),
                  candidate.resolvingSymlinksInPath().path.hasPrefix(rootPrefix),
                  let text = try? String(contentsOf: candidate, encoding: .utf8) else {
                continue
            }
            result[validRel] = text
        }
        return result
    }

    public func refreshProjectFileTree() {
        let mainLeaf = mainTexFileName
        let bibLeaf = mainBibFileName
        var itemsByRel: [String: ProjectFileItem] = [:]

        itemsByRel[mainLeaf] = ProjectFileItem(
            name: mainLeaf,
            relativePath: mainLeaf,
            folderPath: "",
            kind: .mainTex,
            byteSize: Int64(sourceText.utf8.count)
        )
        itemsByRel[bibLeaf] = ProjectFileItem(
            name: bibLeaf,
            relativePath: bibLeaf,
            folderPath: "",
            kind: .bibliography,
            byteSize: Int64(managedBibContent.utf8.count)
        )

        for (rel, content) in projectSubfileBuffers {
            guard rel != mainLeaf, rel != bibLeaf else { continue }
            let leaf = (rel as NSString).lastPathComponent
            let folder = (rel as NSString).deletingLastPathComponent
            let ext = (rel as NSString).pathExtension.lowercased()
            let kind: ProjectFileKind
            if ext == "bib" {
                kind = .bibliography
            } else if ["sty", "cls", "bst", "cfg", "def", "clo"].contains(ext) {
                kind = .styleOrClass
            } else {
                kind = .subTex
            }
            itemsByRel[rel] = ProjectFileItem(
                name: leaf,
                relativePath: rel,
                folderPath: folder == "." ? "" : folder,
                kind: kind,
                byteSize: Int64(content.utf8.count)
            )
        }

        if let docDir = currentFileURL?.deletingLastPathComponent(),
           docDir.isFileURL,
           !Self.isSymbolicLinkPath(docDir) {
            let fm = FileManager.default
            let resolvedRoot = docDir.standardizedFileURL.resolvingSymlinksInPath().path
            let rootPrefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"
            let editableExts: Set<String> = ["tex", "ltx", "bib", "sty", "cls", "tikz", "def", "clo", "bst", "cfg"]
            let figureExts: Set<String> = ["png", "jpg", "jpeg", "pdf", "tiff", "tif", "eps", "svg"]
            let mainPDFLeaf = ((mainLeaf as NSString).deletingPathExtension) + ".pdf"

            if let enumerator = fm.enumerator(
                at: docDir,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) {
                var scanned = 0
                for case let fileURL as URL in enumerator {
                    if scanned >= 250 { break }
                    let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
                    if vals?.isSymbolicLink == true {
                        if vals?.isDirectory == true { enumerator.skipDescendants() }
                        continue
                    }
                    let stdFile = fileURL.standardizedFileURL
                    let resolvedPath = stdFile.resolvingSymlinksInPath().path
                    guard resolvedPath.hasPrefix(rootPrefix) else {
                        if vals?.isDirectory == true { enumerator.skipDescendants() }
                        continue
                    }
                    let relPath = String(resolvedPath.dropFirst(rootPrefix.count))
                    let depth = relPath.split(separator: "/").count
                    if depth > 4 {
                        if vals?.isDirectory == true { enumerator.skipDescendants() }
                        continue
                    }
                    if vals?.isDirectory == true {
                        let dirName = stdFile.lastPathComponent.lowercased()
                        if ["build", ".build", "node_modules", "dist", "target", "projects"].contains(dirName) {
                            enumerator.skipDescendants()
                        }
                        continue
                    }
                    guard vals?.isRegularFile == true else { continue }
                    let leaf = stdFile.lastPathComponent
                    if leaf == "project.json" || leaf == mainPDFLeaf || leaf.hasSuffix(".synctex.gz") {
                        continue
                    }
                    let ext = stdFile.pathExtension.lowercased()
                    guard editableExts.contains(ext) || figureExts.contains(ext) else { continue }

                    scanned += 1
                    let folder = (relPath as NSString).deletingLastPathComponent
                    let cleanFolder = (folder == ".") ? "" : folder
                    let size = Int64(vals?.fileSize ?? 0)

                    if relPath == mainLeaf || relPath == bibLeaf {
                        continue
                    }
                    let kind: ProjectFileKind
                    if figureExts.contains(ext) {
                        kind = .figure
                    } else if ext == "bib" {
                        kind = .bibliography
                    } else if ["sty", "cls", "bst", "cfg", "def", "clo"].contains(ext) {
                        kind = .styleOrClass
                    } else {
                        kind = .subTex
                    }
                    if itemsByRel[relPath] == nil {
                        itemsByRel[relPath] = ProjectFileItem(
                            name: leaf,
                            relativePath: relPath,
                            folderPath: cleanFolder,
                            kind: kind,
                            byteSize: size
                        )
                    }
                }
            }
        }

        let sorted = itemsByRel.values.sorted { a, b in
            func rank(_ k: ProjectFileKind) -> Int {
                switch k {
                case .mainTex: return 0
                case .bibliography: return 1
                case .subTex: return 2
                case .styleOrClass: return 3
                case .figure: return 4
                }
            }
            let ra = rank(a.kind)
            let rb = rank(b.kind)
            if ra != rb && (ra <= 1 || rb <= 1) {
                return ra < rb
            }
            return a.relativePath.localizedStandardCompare(b.relativePath) == .orderedAscending
        }
        if projectFiles != sorted {
            projectFiles = sorted
        }
    }

    @discardableResult
    public func openProjectSubfile(_ relativePath: String, jumpToLine: Int? = nil) -> Bool {
        flushPendingEditorBuffer()
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == mainTexFileName {
            activeEditorTarget = .tex
            if let jumpToLine { jumpToLineRequest = jumpToLine }
            return true
        }
        if trimmed == mainBibFileName {
            activeEditorTarget = .bib
            if let jumpToLine { jumpToLineRequest = jumpToLine }
            return true
        }

        guard let validRel = TectonicService.validatedRelativeTextFilePath(trimmed) else {
            return false
        }

        if projectSubfileBuffers[validRel] == nil {
            guard let docDir = currentFileURL?.deletingLastPathComponent(),
                  docDir.isFileURL,
                  !Self.isSymbolicLinkPath(docDir),
                  !Self.hasSymlinkAlongRelativePath(validRel, baseDir: docDir) else {
                return false
            }
            let resolvedRoot = docDir.standardizedFileURL.resolvingSymlinksInPath().path
            let rootPrefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"
            let fileURL = docDir.appendingPathComponent(validRel).standardizedFileURL
            guard !Self.isSymbolicLinkPath(fileURL),
                  fileURL.resolvingSymlinksInPath().path.hasPrefix(rootPrefix),
                  let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
                return false
            }
            projectSubfileBuffers[validRel] = content
            lastSavedSubfileBuffers[validRel] = content
        }

        let target = EditorBufferTarget.projectFile(relativePath: validRel)
        if !openBufferTabs.contains(target) {
            openBufferTabs.append(target)
        }
        activeEditorTarget = target
        if let jumpToLine {
            jumpToLineRequest = jumpToLine
        }
        return true
    }

    @discardableResult
    public func createNewProjectSubfile(
        relativePath rawInput: String,
        initialContent: String? = nil,
        insertReferenceIntoMain: Bool = true
    ) -> Bool {
        flushPendingEditorBuffer()
        var cleaned = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix("./") || cleaned.hasPrefix("/") {
            cleaned.removeFirst()
        }
        guard !cleaned.isEmpty else { return false }
        if (cleaned as NSString).pathExtension.isEmpty {
            cleaned += ".tex"
        }
        guard let validRel = TectonicService.validatedRelativeTextFilePath(cleaned),
              validRel != mainTexFileName,
              validRel != mainBibFileName else {
            return false
        }

        let ext = (validRel as NSString).pathExtension.lowercased()
        let stemTitle = ((validRel as NSString).lastPathComponent as NSString)
            .deletingPathExtension
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
        let defaultBody: String = {
            if let initialContent { return initialContent }
            if ext == "sty" {
                let pkgStem = ((validRel as NSString).deletingPathExtension)
                return "\\ProvidesPackage{\(pkgStem)}[2026/12/20 Custom Package]\n\n% Add custom package macros here\n"
            } else if ext == "cls" {
                let clsStem = ((validRel as NSString).deletingPathExtension)
                return "\\ProvidesClass{\(clsStem)}[2026/12/20 Custom Class]\n\\LoadClass{article}\n"
            } else if ext == "bib" {
                return "% Additional BibTeX database: \(validRel)\n"
            } else {
                return "% !TEX root = \(mainTexFileName)\n\\section{\(stemTitle.isEmpty ? "New Section" : stemTitle)}\n\nWrite section content here.\n"
            }
        }()

        if let docDir = currentFileURL?.deletingLastPathComponent(),
           docDir.isFileURL,
           !Self.isSymbolicLinkPath(docDir) {
            guard !Self.hasSymlinkAlongRelativePath(validRel, baseDir: docDir) else { return false }
            let resolvedRoot = docDir.standardizedFileURL.resolvingSymlinksInPath().path
            let rootPrefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"
            let destURL = docDir.appendingPathComponent(validRel).standardizedFileURL
            let parentDir = destURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
            guard !Self.isSymbolicLinkPath(parentDir), !Self.isSymbolicLinkPath(destURL) else { return false }
            let resolvedParent = parentDir.resolvingSymlinksInPath().path
            guard resolvedParent == resolvedRoot || resolvedParent.hasPrefix(rootPrefix) else { return false }
            if FileManager.default.fileExists(atPath: destURL.path) {
                return openProjectSubfile(validRel)
            }
            do {
                try defaultBody.write(to: destURL, atomically: true, encoding: .utf8)
                lastSavedSubfileBuffers[validRel] = defaultBody
            } catch {
                return false
            }
        }

        projectSubfileBuffers[validRel] = defaultBody
        if currentFileURL == nil {
            lastSavedSubfileBuffers[validRel] = nil
        }

        if insertReferenceIntoMain {
            if ext == "tex" || ext == "ltx" {
                let noExt = (validRel as NSString).deletingPathExtension
                let inputStmt = "\\input{\(noExt)}"
                if !sourceText.contains(inputStmt) && !sourceText.contains("\\input{\(validRel)}") {
                    if let endDocRange = sourceText.range(of: "\\end{document}") {
                        sourceText.replaceSubrange(endDocRange, with: "\(inputStmt)\n\n\\end{document}")
                    } else {
                        sourceText += "\n\(inputStmt)\n"
                    }
                }
            } else if ext == "sty" {
                let noExt = (validRel as NSString).deletingPathExtension
                let pkgStmt = "\\usepackage{\(noExt)}"
                if !sourceText.contains(pkgStmt) {
                    var lines = sourceText.components(separatedBy: .newlines)
                    if let docIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\\documentclass") }) {
                        lines.insert(pkgStmt, at: docIdx + 1)
                        sourceText = lines.joined(separator: "\n")
                    }
                }
            }
        }

        let target = EditorBufferTarget.projectFile(relativePath: validRel)
        if !openBufferTabs.contains(target) {
            openBufferTabs.append(target)
        }
        refreshProjectFileTree()
        refreshDirtyFlag()
        refreshDerivedMetadata()
        activeEditorTarget = target
        return true
    }

    @discardableResult
    public func deleteProjectSubfile(_ relativePath: String) -> Bool {
        flushPendingEditorBuffer()
        guard let validRel = TectonicService.validatedRelativeTextFilePath(relativePath),
              validRel != mainTexFileName,
              validRel != mainBibFileName else {
            return false
        }
        let target = EditorBufferTarget.projectFile(relativePath: validRel)
        if activeEditorTarget == target {
            activeEditorTarget = .tex
        }
        openBufferTabs.removeAll { $0 == target }
        projectSubfileBuffers.removeValue(forKey: validRel)
        lastSavedSubfileBuffers.removeValue(forKey: validRel)

        if let docDir = currentFileURL?.deletingLastPathComponent(),
           docDir.isFileURL,
           !Self.isSymbolicLinkPath(docDir),
           !Self.hasSymlinkAlongRelativePath(validRel, baseDir: docDir) {
            let resolvedRoot = docDir.standardizedFileURL.resolvingSymlinksInPath().path
            let rootPrefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"
            let fileURL = docDir.appendingPathComponent(validRel).standardizedFileURL
            if !Self.isSymbolicLinkPath(fileURL),
               fileURL.resolvingSymlinksInPath().path.hasPrefix(rootPrefix),
               FileManager.default.fileExists(atPath: fileURL.path) {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        refreshProjectFileTree()
        refreshDirtyFlag()
        refreshDerivedMetadata()
        return true
    }

    public func closeBufferTab(_ target: EditorBufferTarget) {
        flushPendingEditorBuffer()
        guard case .projectFile = target else { return }
        if activeEditorTarget == target {
            activeEditorTarget = .tex
        }
        openBufferTabs.removeAll { $0 == target }
    }

    public func jumpToOutlineItem(_ item: DocumentOutlineItem) {
        flushPendingEditorBuffer()
        if let rel = item.relativeFile, !rel.isEmpty {
            _ = openProjectSubfile(rel, jumpToLine: item.line)
        } else {
            if activeEditorTarget != .tex {
                activeEditorTarget = .tex
            }
            jumpToLineRequest = item.line
        }
    }

    public func performEditorCommand(_ command: EditorTextCommand) {
        flushPendingEditorBuffer()
        pendingEditorCommand = EditorCommandRequest(command: command)
    }

    public func goToLine(_ line: Int) {
        flushPendingEditorBuffer()
        let clamped = max(1, line)
        showGoToLinePopover = false
        jumpToLineRequest = clamped
    }

    public func recordRecentDocument(_ url: URL) {
        guard url.isFileURL else { return }
        let stdPath = url.standardizedFileURL.path
        guard !stdPath.isEmpty else { return }
        var updated = recentDocumentPaths.filter { $0 != stdPath && FileManager.default.fileExists(atPath: $0) }
        updated.insert(stdPath, at: 0)
        if updated.count > 10 {
            updated = Array(updated.prefix(10))
        }
        if recentDocumentPaths != updated {
            recentDocumentPaths = updated
            userDefaults.set(updated, forKey: Self.recentDocumentPathsKey)
        }
    }

    @discardableResult
    public func openRecentDocument(atPath path: String) -> Bool {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            recentDocumentPaths.removeAll { $0 == path }
            userDefaults.set(recentDocumentPaths, forKey: Self.recentDocumentPathsKey)
            return false
        }
        let ok = loadDocumentFromDisk(at: url)
        if ok, autoCompileEnabled {
            Task { await compileNow() }
        }
        return ok
    }

    public func clearRecentDocuments() {
        recentDocumentPaths = []
        userDefaults.removeObject(forKey: Self.recentDocumentPathsKey)
    }

    public var ignoredSpellingWordsList: [String] {
        Array(ignoredSpellingWords).sorted()
    }

    public var learnedSpellingWordsList: [String] {
        Array(learnedSpellingWords).sorted()
    }

    public func openFindBar(withReplace: Bool = false, seedFromSelection: Bool = true) {
        flushPendingEditorBuffer()
        if seedFromSelection {
            let candidate = currentEditorSelectionText.trimmingCharacters(in: .newlines)
            if !candidate.isEmpty, !candidate.contains("\n"), candidate.count <= 160 {
                findQuery = candidate
            }
        }
        editorBarMode = withReplace ? .findAndReplace : .find
        focusFindFieldTrigger += 1
        recomputeFindMatches(preserveActiveLocation: true)
    }

    public func openSpellCheckerBar() {
        flushPendingEditorBuffer()
        if !activeEditorTarget.isProseTeXDocument {
            activeEditorTarget = .tex
        }
        editorBarMode = .spellCheck
        if let idx = activeSpellingIssueIndex, idx >= 0, idx < spellingIssues.count {
            focusEditorRange(spellingIssues[idx].nsRange, showPulse: true)
        }
    }

    public func closeEditorBar() {
        editorBarMode = nil
        findStatusMessage = nil
    }

    public func useSelectionForFind() {
        flushPendingEditorBuffer()
        let candidate = currentEditorSelectionText.trimmingCharacters(in: .newlines)
        guard !candidate.isEmpty else {
            openFindBar(withReplace: editorBarMode == .findAndReplace, seedFromSelection: false)
            return
        }
        findQuery = candidate
        if editorBarMode != .find && editorBarMode != .findAndReplace {
            editorBarMode = .find
        }
        recomputeFindMatches(preserveActiveLocation: false)
    }

    public func recomputeFindMatches(preserveActiveLocation: Bool) {
        guard !findQuery.isEmpty else {
            findMatches = []
            activeFindMatchIndex = nil
            findErrorMessage = nil
            return
        }

        let previousAnchorOffset: Int = {
            if preserveActiveLocation,
               let activeIdx = activeFindMatchIndex,
               activeIdx >= 0,
               activeIdx < findMatches.count {
                return findMatches[activeIdx].nsRange.location
            }
            return currentEditorSelectionLocation
        }()

        switch EditorFindReplaceService.findMatches(
            in: activeEditorBufferText,
            query: findQuery,
            options: findOptions
        ) {
        case .failure(let err):
            findMatches = []
            activeFindMatchIndex = nil
            findErrorMessage = err.localizedDescription
        case .success(let matches):
            findErrorMessage = nil
            findMatches = matches
            activeFindMatchIndex = EditorFindReplaceService.nearestMatchIndex(
                for: previousAnchorOffset,
                in: matches
            )
        }
    }

    public func findNextMatch() {
        if findMatches.isEmpty && !findQuery.isEmpty {
            recomputeFindMatches(preserveActiveLocation: false)
        }
        guard !findMatches.isEmpty else { return }
        let nextIndex: Int
        if let current = activeFindMatchIndex {
            nextIndex = (current + 1) % findMatches.count
        } else {
            nextIndex = EditorFindReplaceService.nearestMatchIndex(
                for: currentEditorSelectionLocation,
                in: findMatches
            ) ?? 0
        }
        activeFindMatchIndex = nextIndex
        focusEditorRange(findMatches[nextIndex].nsRange, showPulse: true)
    }

    public func findPreviousMatch() {
        if findMatches.isEmpty && !findQuery.isEmpty {
            recomputeFindMatches(preserveActiveLocation: false)
        }
        guard !findMatches.isEmpty else { return }
        let prevIndex: Int
        if let current = activeFindMatchIndex {
            prevIndex = (current - 1 + findMatches.count) % findMatches.count
        } else {
            prevIndex = max(0, findMatches.count - 1)
        }
        activeFindMatchIndex = prevIndex
        focusEditorRange(findMatches[prevIndex].nsRange, showPulse: true)
    }

    @discardableResult
    public func replaceCurrentFindMatch() -> Bool {
        if findMatches.isEmpty && !findQuery.isEmpty {
            recomputeFindMatches(preserveActiveLocation: true)
        }
        guard !findMatches.isEmpty else { return false }
        let idx = activeFindMatchIndex ?? 0
        guard idx >= 0, idx < findMatches.count else { return false }
        let targetMatch = findMatches[idx]

        switch EditorFindReplaceService.replaceMatch(
            at: idx,
            matches: findMatches,
            in: activeEditorBufferText,
            query: findQuery,
            replacement: replaceQuery,
            options: findOptions
        ) {
        case .failure(let err):
            findErrorMessage = err.localizedDescription
            return false
        case .success(let outcome):
            let anchorAfter = NSMaxRange(outcome.replacedRange)
            pendingEditorReplacement = EditorReplacementRequest(
                targetBuffer: activeEditorTarget,
                items: [EditorReplacementItem(nsRange: targetMatch.nsRange, replacementText: outcome.resolvedReplacement)],
                selectAfterRange: outcome.replacedRange
            )
            currentEditorSelectionLocation = anchorAfter
            activeEditorBufferText = outcome.updatedSource
            recomputeFindMatches(preserveActiveLocation: false)
            if let nextIdx = activeFindMatchIndex, nextIdx < findMatches.count {
                focusEditorRange(findMatches[nextIdx].nsRange, showPulse: true)
            }
            findStatusMessage = "Replaced 1 match"
            return true
        }
    }

    @discardableResult
    public func replaceAllFindMatches() -> Int {
        guard !findQuery.isEmpty else { return 0 }
        switch EditorFindReplaceService.replaceAll(
            in: activeEditorBufferText,
            query: findQuery,
            replacement: replaceQuery,
            options: findOptions
        ) {
        case .failure(let err):
            findErrorMessage = err.localizedDescription
            return 0
        case .success(let outcome):
            guard outcome.count > 0 else {
                findStatusMessage = "0 matches replaced"
                return 0
            }
            pendingEditorReplacement = EditorReplacementRequest(
                targetBuffer: activeEditorTarget,
                items: outcome.items,
                selectAfterRange: nil
            )
            activeEditorBufferText = outcome.updatedSource
            recomputeFindMatches(preserveActiveLocation: false)
            findStatusMessage = "Replaced \(outcome.count) match\(outcome.count == 1 ? "" : "es")"
            return outcome.count
        }
    }

    public func selectNextSpellingIssue() {
        guard !spellingIssues.isEmpty else { return }
        let next = ((activeSpellingIssueIndex ?? -1) + 1) % spellingIssues.count
        activeSpellingIssueIndex = next
        focusEditorRange(spellingIssues[next].nsRange, showPulse: true)
    }

    public func selectPreviousSpellingIssue() {
        guard !spellingIssues.isEmpty else { return }
        let current = activeSpellingIssueIndex ?? 0
        let prev = (current - 1 + spellingIssues.count) % spellingIssues.count
        activeSpellingIssueIndex = prev
        focusEditorRange(spellingIssues[prev].nsRange, showPulse: true)
    }

    private func focusEditorRange(_ range: NSRange, showPulse: Bool, makeEditorFirstResponder: Bool = false) {
        pendingEditorFocusRange = EditorFocusRangeRequest(
            nsRange: range,
            showFindPulse: showPulse,
            makeEditorFirstResponder: makeEditorFirstResponder
        )
    }

    public func applySpellingSuggestion(_ issue: SpellingIssue, replacement: String) {
        let targetBuf = activeSpellCheckBufferTarget
        let currentSource = activeSpellCheckProseSource
        let nsSource = currentSource as NSString
        guard issue.nsRange.location != NSNotFound,
              issue.nsRange.location + issue.nsRange.length <= nsSource.length else {
            return
        }
        let currentSlice = nsSource.substring(with: issue.nsRange)
        guard currentSlice == issue.word else {
            refreshSpellingIssues()
            return
        }
        let newRange = NSRange(location: issue.nsRange.location, length: (replacement as NSString).length)
        pendingEditorReplacement = EditorReplacementRequest(
            targetBuffer: targetBuf,
            items: [EditorReplacementItem(nsRange: issue.nsRange, replacementText: replacement)],
            selectAfterRange: newRange
        )
        currentEditorSelectionLocation = NSMaxRange(newRange)
        let updatedText = nsSource.replacingCharacters(in: issue.nsRange, with: replacement)
        switch targetBuf {
        case .tex, .bib:
            sourceText = updatedText
        case .projectFile(let rel):
            projectSubfileBuffers[rel] = updatedText
            refreshDirtyFlag()
            if autoCompileEnabled, !isInGitConflictState {
                scheduleDebouncedCompilation()
            }
        }
        refreshSpellingIssues()
        if editorBarMode == .spellCheck,
           let nextIdx = activeSpellingIssueIndex,
           nextIdx < spellingIssues.count {
            focusEditorRange(spellingIssues[nextIdx].nsRange, showPulse: true)
        }
    }

    @discardableResult
    public func replaceAllSpellingOccurrences(word: String, with replacement: String) -> Int {
        refreshSpellingIssues()
        let targetBuf = activeSpellCheckBufferTarget
        let currentSource = activeSpellCheckProseSource
        let matchingIssues = spellingIssues.filter { $0.word == word }
        guard !matchingIssues.isEmpty else { return 0 }
        let items = matchingIssues.map {
            EditorReplacementItem(nsRange: $0.nsRange, replacementText: replacement)
        }
        let mutable = NSMutableString(string: currentSource)
        for item in items.reversed() {
            if item.nsRange.location >= 0, NSMaxRange(item.nsRange) <= mutable.length {
                mutable.replaceCharacters(in: item.nsRange, with: item.replacementText)
            }
        }
        pendingEditorReplacement = EditorReplacementRequest(
            targetBuffer: targetBuf,
            items: items,
            selectAfterRange: nil
        )
        let updatedText = mutable as String
        switch targetBuf {
        case .tex, .bib:
            sourceText = updatedText
        case .projectFile(let rel):
            projectSubfileBuffers[rel] = updatedText
            refreshDirtyFlag()
            if autoCompileEnabled, !isInGitConflictState {
                scheduleDebouncedCompilation()
            }
        }
        refreshSpellingIssues()
        return items.count
    }

    public func ignoreSpellingWord(_ word: String) {
        let normalized = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        ignoredSpellingWords.insert(normalized)
        userDefaults.set(Array(ignoredSpellingWords).sorted(), forKey: Self.ignoredSpellingWordsKey)
        refreshSpellingIssues()
    }

    public func unignoreSpellingWord(_ word: String) {
        ignoredSpellingWords.remove(word)
        userDefaults.set(Array(ignoredSpellingWords).sorted(), forKey: Self.ignoredSpellingWordsKey)
        refreshSpellingIssues()
    }

    public func learnSpellingWord(_ word: String) {
        let normalized = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        learnedSpellingWords.insert(normalized)
        userDefaults.set(Array(learnedSpellingWords).sorted(), forKey: Self.learnedSpellingWordsKey)
        refreshSpellingIssues()
    }

    public func unlearnSpellingWord(_ word: String) {
        learnedSpellingWords.remove(word)
        userDefaults.set(Array(learnedSpellingWords).sorted(), forKey: Self.learnedSpellingWordsKey)
        refreshSpellingIssues()
    }

    public func insertTextAtCaret(_ text: String, backtrackOffset: Int = 0) {
        pendingEditorInsertion = EditorInsertionRequest(text: text, cursorBacktrackOffset: backtrackOffset)
    }

    public func insertFigureWithConfig(
        sourceURL: URL,
        secondaryURL: URL?,
        preferredFileName: String? = nil,
        config: FigureInsertConfig
    ) {
        guard let primaryRel = copyImageAssetToProjectFigures(from: sourceURL, preferredFileName: preferredFileName) else {
            return
        }
        var updatedConfig = config
        updatedConfig.primaryRelativePath = primaryRel

        if let secondaryURL {
            if let secondaryRel = copyImageAssetToProjectFigures(from: secondaryURL) {
                updatedConfig.secondaryRelativePath = secondaryRel
            }
        } else {
            updatedConfig.secondaryRelativePath = nil
        }

        applyAcademicFix(.insertPackage(packageName: "graphicx", options: ""))
        if updatedConfig.secondaryRelativePath != nil {
            applyAcademicFix(.insertPackage(packageName: "subcaption", options: ""))
        }

        let snippet = AcademicToolsGenerator.generateFigureSnippet(from: updatedConfig)
        insertTextAtCaret(snippet)
    }

    public func stageClipboardImageData(_ pngData: Data) -> URL? {
        guard !pngData.isEmpty, Int64(pngData.count) <= SubmissionExportService.maxAssetBytes else {
            return nil
        }
        guard !Self.isSymbolicLinkPath(tempFiguresDirectory) else { return nil }
        let fm = FileManager.default
        try? fm.createDirectory(at: tempFiguresDirectory, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileName = "pasted-figure-\(formatter.string(from: Date())).png"
        let destURL = tempFiguresDirectory.appendingPathComponent(fileName).standardizedFileURL
        guard !Self.isSymbolicLinkPath(destURL) else { return nil }
        do {
            try pngData.write(to: destURL, options: .atomic)
            return Self.validatedDroppedImageURL(destURL)
        } catch {
            return nil
        }
    }

    public func insertSpreadsheetTable() {
        applyAcademicFix(.insertPackage(packageName: "booktabs", options: ""))
        let latex = AcademicToolsGenerator.generateBooktabsTable(from: tableGridData)
        insertTextAtCaret(latex)
    }

    public func insertPGFPlotChart() {
        applyAcademicFix(.insertPackage(packageName: "pgfplots", options: ""))
        let latex = AcademicToolsGenerator.generatePGFPlotChart(from: chartConfig)
        insertTextAtCaret(latex)
    }

    public func exportSubmissionBundle(stripComments: Bool = false, anonymize: Bool = false) {
        flushPendingEditorBuffer()
        let panel = NSSavePanel()
        panel.title = "Export Clean Submission Bundle (.zip)"
        let baseName = currentFileURL?.deletingPathExtension().lastPathComponent ?? "paper"
        panel.nameFieldStringValue = "\(baseName)-submission.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let destURL = panel.url else {
            return
        }

        isExportingSubmissionBundle = true
        submissionExportMessage = nil
        lastExportedZipURL = nil
        let sourceSnapshot = sourceText
        let mainName = currentFileURL?.lastPathComponent ?? "main.tex"
        let bibSnapshot = managedBibContent
        let docDir = currentFileURL?.deletingLastPathComponent()
        let tempFigs = tempFiguresDirectory
        let fontsSnapshot = customFonts
        let fontDir = fontLibraryService.fontsDirectory

        Task { [weak self] in
            guard let self else { return }
            defer { self.isExportingSubmissionBundle = false }
            do {
                let result = try await SubmissionExportService.exportBundle(
                    source: sourceSnapshot,
                    mainFileName: mainName,
                    destinationZipURL: destURL,
                    managedBibContent: bibSnapshot,
                    documentDirectory: docDir,
                    tempFiguresDirectory: tempFigs,
                    customFonts: fontsSnapshot,
                    fontLibraryDirectory: fontDir,
                    stripComments: stripComments,
                    anonymize: anonymize,
                    verifyCompileWithTectonic: true
                )
                self.lastExportedZipURL = result.zipURL
                let warningNote = result.preflightWarnings.isEmpty ? "" : " (\(result.preflightWarnings.count) warning(s))"
                self.submissionExportMessage = "Exported \(result.includedFiles.count) file(s) to '\(result.zipURL.lastPathComponent)'\(warningNote)."
            } catch {
                self.submissionExportMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Private Asset Staging Helper

    private nonisolated static func isSymbolicLinkPath(_ url: URL) -> Bool {
        let std = url.standardizedFileURL
        if let vals = try? std.resourceValues(forKeys: [.isSymbolicLinkKey]), vals.isSymbolicLink == true {
            return true
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: std.path),
           (attrs[.type] as? FileAttributeType) == .typeSymbolicLink {
            return true
        }
        return false
    }

    static func validatedContainedFiguresDirectory(in docDir: URL) -> URL? {
        guard docDir.isFileURL, !isSymbolicLinkPath(docDir) else { return nil }
        let fm = FileManager.default
        let resolvedDocDir = docDir.standardizedFileURL.resolvingSymlinksInPath()
        let figuresDir = docDir.appendingPathComponent("figures", isDirectory: true).standardizedFileURL
        guard !isSymbolicLinkPath(figuresDir) else { return nil }

        var isDir: ObjCBool = false
        if fm.fileExists(atPath: figuresDir.path, isDirectory: &isDir) {
            guard isDir.boolValue else { return nil }
        } else {
            do {
                try fm.createDirectory(at: figuresDir, withIntermediateDirectories: true)
            } catch {
                return nil
            }
        }

        guard !isSymbolicLinkPath(figuresDir) else { return nil }
        let resolvedFigures = figuresDir.resolvingSymlinksInPath()
        let prefix = resolvedDocDir.path.hasSuffix("/") ? resolvedDocDir.path : resolvedDocDir.path + "/"
        guard resolvedFigures.path.hasPrefix(prefix) else { return nil }
        return figuresDir
    }

    func copyImageAssetToProjectFigures(from sourceURL: URL, preferredFileName: String? = nil) -> String? {
        guard let resolved = Self.validatedDroppedImageURL(sourceURL) else { return nil }

        let rawFileName: String
        if let preferred = preferredFileName?.trimmingCharacters(in: .whitespacesAndNewlines), !preferred.isEmpty {
            let ext = resolved.pathExtension.isEmpty ? "png" : resolved.pathExtension
            rawFileName = preferred.contains(".") ? preferred : "\(preferred).\(ext)"
        } else {
            rawFileName = resolved.lastPathComponent
        }
        let safeLeaf = AcademicSanitizer.sanitizeFigureFileName(rawFileName)
        let targetDir: URL
        if let docDir = currentFileURL?.deletingLastPathComponent() {
            guard let safeDocFigs = Self.validatedContainedFiguresDirectory(in: docDir) else {
                return nil
            }
            targetDir = safeDocFigs
        } else {
            guard !Self.isSymbolicLinkPath(tempFiguresDirectory) else { return nil }
            try? FileManager.default.createDirectory(at: tempFiguresDirectory, withIntermediateDirectories: true)
            targetDir = tempFiguresDirectory
        }

        let destURL = targetDir.appendingPathComponent(safeLeaf).standardizedFileURL
        guard !Self.isSymbolicLinkPath(destURL) else { return nil }
        let resolvedTarget = targetDir.resolvingSymlinksInPath()
        let resolvedDestParent = destURL.deletingLastPathComponent().resolvingSymlinksInPath()
        guard resolvedDestParent.path == resolvedTarget.path else { return nil }

        if resolved != destURL.resolvingSymlinksInPath() {
            try? FileManager.default.removeItem(at: destURL)
            do {
                try FileManager.default.copyItem(at: resolved, to: destURL)
            } catch {
                return nil
            }
        }
        return "figures/\(safeLeaf)"
    }

    // MARK: - GitHub Repository Multi-Project Storage Actions (v0.3.0)

    public var isInGitConflictState: Bool {
        if case .conflict = gitSyncState {
            return true
        }
        return false
    }

    public var remoteBehindCommitCount: Int {
        if case .idle(_, let behind, _) = gitSyncState {
            return behind
        }
        return 0
    }

    public var defaultCommitMessagePreview: String {
        GitHubWorkspaceValidator.defaultCommitMessage(projectName: activeProject?.displayName ?? "Project")
    }

    private func refreshDirtyFlag() {
        var isDirty: Bool
        if sourceText.utf16.count != lastSavedSourceText.utf16.count ||
           managedBibContent.utf16.count != lastSavedBibContent.utf16.count {
            isDirty = true
        } else {
            isDirty = (sourceText != lastSavedSourceText) || (managedBibContent != lastSavedBibContent)
        }
        if !isDirty && !projectSubfileBuffers.isEmpty {
            for (rel, current) in projectSubfileBuffers {
                if lastSavedSubfileBuffers[rel] != current {
                    isDirty = true
                    break
                }
            }
        }
        if hasUnsavedBufferEdits != isDirty {
            hasUnsavedBufferEdits = isDirty
        }
    }

    private func markSavedStateClean() {
        lastSavedSourceText = sourceText
        lastSavedBibContent = managedBibContent
        lastSavedSubfileBuffers = projectSubfileBuffers
        if hasUnsavedBufferEdits {
            hasUnsavedBufferEdits = false
        }
    }

    public func detectAndTestGitHubCLI() async -> GitHubAuthenticatedUser? {
        let store = gitCredentialStore
        let token = await Task.detached(priority: .userInitiated) {
            store.detectGitHubCLIToken()
        }.value
        guard let token, !token.isEmpty else {
            authenticatedGitHubUser = nil
            return nil
        }
        do {
            let user = try await GitHubAPIService.fetchAuthenticatedUser(token: token)
            authenticatedGitHubUser = user
            if let repos = try? await GitHubAPIService.listUserRepositories(token: token) {
                availableGitHubRepos = repos
            }
            return user
        } catch {
            repoStatusMessage = error.localizedDescription
            return nil
        }
    }

    public func validateAndFetchGitHubRepos(token: String) async throws -> [GitHubRemoteRepository] {
        let user = try await GitHubAPIService.fetchAuthenticatedUser(token: token)
        authenticatedGitHubUser = user
        let repos = try await GitHubAPIService.listUserRepositories(token: token)
        availableGitHubRepos = repos
        return repos
    }

    public func saveDocument() {
        flushPendingEditorBuffer()
        if activeRepo != nil && activeProject != nil {
            if suggestCommitDialogOnSave {
                Task { [weak self] in
                    await self?.presentCommitSuggestionDialog(asModalSheet: true, skipIfNoChanges: true)
                }
            } else {
                Task { [weak self] in
                    await self?.saveAndCommitCurrentProject(customMessage: nil, pushImmediately: nil)
                }
            }
        } else {
            saveTexFile(saveAs: false)
        }
    }

    public func connectGitHubRepository(
        remoteURL: String,
        branch: String = "main",
        authMethod: GitAuthMethod = .personalAccessToken,
        token: String? = nil,
        autoPushOnSave: Bool = true,
        includePDFsInCommits: Bool = false
    ) async {
        guard let parsed = await gitRepositoryService.parseRemoteURL(remoteURL) else {
            gitSyncState = .failed(message: "Enter a valid GitHub repository URL (https://github.com/owner/repo or owner/repo).")
            repoStatusMessage = "Invalid GitHub repository URL."
            return
        }
        guard let validBranch = GitHubWorkspaceValidator.validatedBranchName(branch) else {
            gitSyncState = .failed(message: "Invalid branch name '\(branch)'.")
            repoStatusMessage = "Invalid branch name."
            return
        }

        let cleanFolder = "\(parsed.owner)-\(parsed.repo)"
        let connection = GitHubRepoConnection(
            owner: parsed.owner,
            repoName: parsed.repo,
            remoteURLString: parsed.normalizedURL,
            branch: validBranch,
            authMethod: authMethod,
            localFolderName: cleanFolder,
            autoPushOnSave: autoPushOnSave,
            includePDFsInCommits: includePDFsInCommits,
            lastSyncedAt: nil
        )

        if authMethod == .personalAccessToken,
           let cleanToken = token?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cleanToken.isEmpty {
            do {
                try gitCredentialStore.saveToken(cleanToken, forAccount: connection.fullName)
            } catch {
                gitSyncState = .failed(message: error.localizedDescription)
                repoStatusMessage = error.localizedDescription
                return
            }
        }

        gitSyncState = .syncing(status: "Cloning \(connection.fullName)...")
        repoStatusMessage = nil

        do {
            let outcome = try await gitRepositoryService.cloneOrOpenRepository(connection: connection, token: token)
            var updatedConn = connection
            if case .idle(_, _, let lastSync) = outcome.syncState {
                updatedConn.lastSyncedAt = lastSync
            }
            upsertConnectedRepo(updatedConn)
            activeRepo = updatedConn
            commitPushImmediately = updatedConn.autoPushOnSave
            repoProjects = outcome.manifest.projects
            looseRepoTeXFiles = outcome.looseTeXPaths
            gitSyncState = outcome.syncState
            persistConnectedRepos()

            if let first = outcome.manifest.projects.first {
                await openProjectFromActiveRepo(first)
            } else {
                activeProject = nil
                currentFileURL = nil
                pendingProjectChanges = []
                projectCommitHistory = []
                userDefaults.removeObject(forKey: Self.activeGitHubProjectIDKey)
            }
            repoStatusMessage = "Connected to \(updatedConn.fullName)."
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    public func createAndConnectGitHubRepository(
        name: String,
        description: String = "",
        isPrivate: Bool = true,
        branch: String = "main",
        token: String,
        autoPushOnSave: Bool = true,
        includePDFsInCommits: Bool = false
    ) async {
        gitSyncState = .syncing(status: "Creating repository '\(name)' on GitHub...")
        repoStatusMessage = nil
        do {
            let created = try await GitHubAPIService.createRepository(
                name: name,
                description: description,
                isPrivate: isPrivate,
                autoInit: true,
                token: token
            )
            await connectGitHubRepository(
                remoteURL: created.cloneURL,
                branch: created.defaultBranch.isEmpty ? branch : created.defaultBranch,
                authMethod: .personalAccessToken,
                token: token,
                autoPushOnSave: autoPushOnSave,
                includePDFsInCommits: includePDFsInCommits
            )
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    public func switchActiveRepo(_ repo: GitHubRepoConnection) async {
        activeRepo = repo
        commitPushImmediately = repo.autoPushOnSave
        persistConnectedRepos()
        await restoreActiveRepoOnLaunch(repo)
    }

    public func updateActiveRepoSettings(autoPushOnSave: Bool, includePDFsInCommits: Bool) async {
        guard var repo = activeRepo else { return }
        repo.autoPushOnSave = autoPushOnSave
        repo.includePDFsInCommits = includePDFsInCommits
        upsertConnectedRepo(repo)
        activeRepo = repo
        commitPushImmediately = autoPushOnSave
        persistConnectedRepos()

        if let repoURL = try? await gitRepositoryService.localRepositoryURL(for: repo) {
            try? await gitRepositoryService.updateGitIgnore(in: repoURL, includePDFs: includePDFsInCommits)
            if includePDFsInCommits, let project = activeProject,
               let paths = Self.validatedProjectFilePaths(in: repoURL, project: project) {
                await ensureProjectPDFStagedIfNeeded(mainTexURL: paths.mainURL, repo: repo)
            }
            if let project = activeProject {
                pendingProjectChanges = (try? await gitRepositoryService.changedFiles(in: repoURL, projectRelativePath: project.relativePath)) ?? []
            }
        }
    }

    public func disconnectRepo(_ repo: GitHubRepoConnection, deleteLocalClone: Bool = false) {
        try? gitCredentialStore.deleteToken(forAccount: repo.fullName)
        connectedRepos.removeAll { $0.id == repo.id }
        if activeRepo?.id == repo.id {
            activeRepo = connectedRepos.first
            repoProjects = []
            activeProject = nil
            currentFileURL = nil
            pendingProjectChanges = []
            projectCommitHistory = []
            looseRepoTeXFiles = []
            userDefaults.removeObject(forKey: Self.activeGitHubProjectIDKey)
            gitSyncState = activeRepo == nil ? .disconnected : .idle(aheadCount: 0, behindCount: 0, lastSync: activeRepo?.lastSyncedAt)
            if let nextRepo = activeRepo {
                commitPushImmediately = nextRepo.autoPushOnSave
                Task { [weak self] in
                    await self?.restoreActiveRepoOnLaunch(nextRepo)
                }
            }
        }
        persistConnectedRepos()

        if deleteLocalClone {
            Task { [gitRepositoryService] in
                if let url = try? await gitRepositoryService.localRepositoryURL(for: repo) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
    }

    public func createProjectInActiveRepo(
        displayName: String,
        customSlug: String? = nil,
        template: LaTeXTemplate = LaTeXCatalog.defaultTemplate,
        importCurrentDocument: Bool = false
    ) async {
        guard let repo = activeRepo else {
            repoStatusMessage = "Connect a GitHub repository first."
            return
        }
        gitSyncState = .committing
        repoStatusMessage = nil

        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let mainText = importCurrentDocument ? sourceText : template.content
            let bibText = importCurrentDocument ? managedBibContent : ""
            let outcome = try await gitRepositoryService.createProject(
                in: repoURL,
                connection: repo,
                displayName: displayName,
                customSlug: customSlug,
                mainContent: mainText,
                bibContent: bibText,
                templateId: importCurrentDocument ? nil : template.id,
                rubricTargets: rubricTargets,
                copyFiguresFrom: importCurrentDocument ? tempFiguresDirectory : nil,
                token: nil
            )
            repoProjects = outcome.manifest.projects
            gitSyncState = outcome.syncState
            if case .idle(_, _, let syncedAt) = outcome.syncState, let syncedAt {
                var updatedRepo = repo
                updatedRepo.lastSyncedAt = syncedAt
                upsertConnectedRepo(updatedRepo)
                activeRepo = updatedRepo
                persistConnectedRepos()
            }
            await openProjectFromActiveRepo(outcome.project)
            if repo.includePDFsInCommits {
                await saveAndCommitCurrentProject(
                    customMessage: "Compile PDF for \(outcome.project.displayName)",
                    pushImmediately: repo.autoPushOnSave
                )
            }
            repoStatusMessage = "Created project '\(outcome.project.displayName)'."
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    public func importExistingTeXFileAsProject(relativeTeXPath: String, displayName: String) async {
        guard let repo = activeRepo else { return }
        gitSyncState = .committing
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let outcome = try await gitRepositoryService.importLooseTeXFileIntoProject(
                in: repoURL,
                connection: repo,
                relativeTeXPath: relativeTeXPath,
                displayName: displayName,
                token: nil
            )
            repoProjects = outcome.manifest.projects
            gitSyncState = outcome.syncState
            await openProjectFromActiveRepo(outcome.project)
            if repo.includePDFsInCommits {
                await saveAndCommitCurrentProject(
                    customMessage: "Compile PDF for \(outcome.project.displayName)",
                    pushImmediately: repo.autoPushOnSave
                )
            }
            await loadProjectCommitHistory()
            repoStatusMessage = "Imported '\(relativeTeXPath)' into project '\(outcome.project.displayName)'."
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    private nonisolated static func hasSymlinkAlongRelativePath(_ relativePath: String, baseDir: URL) -> Bool {
        var cursor = baseDir.standardizedFileURL
        for part in relativePath.split(separator: "/").map(String.init) {
            cursor = cursor.appendingPathComponent(part).standardizedFileURL
            if isSymbolicLinkPath(cursor) {
                return true
            }
        }
        return false
    }

    private static func validatedProjectFilePaths(
        in repoURL: URL,
        project: AcademicProjectDescriptor
    ) -> (projectDir: URL, mainURL: URL, bibURL: URL)? {
        guard GitHubWorkspaceValidator.isValidProjectSlug(project.slug),
              project.relativePath == "projects/\(project.slug)",
              let mainRel = GitHubWorkspaceValidator.validatedProjectRelativeFile(project.mainTexFile, allowedExtensions: ["tex"]),
              let bibRel = GitHubWorkspaceValidator.validatedProjectRelativeFile(project.bibFile, allowedExtensions: ["bib"]) else {
            return nil
        }

        let stdRepo = repoURL.standardizedFileURL
        let projectsRoot = stdRepo.appendingPathComponent("projects", isDirectory: true).standardizedFileURL
        let projectDir = projectsRoot.appendingPathComponent(project.slug, isDirectory: true).standardizedFileURL
        guard !isSymbolicLinkPath(stdRepo),
              !isSymbolicLinkPath(projectsRoot),
              !isSymbolicLinkPath(projectDir),
              !hasSymlinkAlongRelativePath(mainRel, baseDir: projectDir),
              !hasSymlinkAlongRelativePath(bibRel, baseDir: projectDir) else {
            return nil
        }

        let resolvedRepo = stdRepo.resolvingSymlinksInPath().path
        let repoPrefix = resolvedRepo.hasSuffix("/") ? resolvedRepo : resolvedRepo + "/"
        let resolvedProject = projectDir.resolvingSymlinksInPath().path
        guard resolvedProject.hasPrefix(repoPrefix) else {
            return nil
        }

        let mainURL = projectDir.appendingPathComponent(mainRel).standardizedFileURL
        let bibURL = projectDir.appendingPathComponent(bibRel).standardizedFileURL
        let projPrefix = resolvedProject.hasSuffix("/") ? resolvedProject : resolvedProject + "/"
        guard mainURL.resolvingSymlinksInPath().path.hasPrefix(projPrefix),
              bibURL.resolvingSymlinksInPath().path.hasPrefix(projPrefix) else {
            return nil
        }

        return (projectDir, mainURL, bibURL)
    }

    public func openProjectFromActiveRepo(_ project: AcademicProjectDescriptor) async {
        guard let repo = activeRepo else { return }
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            guard let paths = Self.validatedProjectFilePaths(in: repoURL, project: project) else {
                repoStatusMessage = "Refused to open unsafe or symlinked path inside repository project."
                return
            }

            let loadedMain = (try? String(contentsOf: paths.mainURL, encoding: .utf8)) ?? ""
            let loadedBib = (try? String(contentsOf: paths.bibURL, encoding: .utf8)) ?? ""

            activeProject = project
            currentFileURL = paths.mainURL
            openBufferTabs = [.tex, .bib]
            projectSubfileBuffers = [:]
            lastSavedSubfileBuffers = [:]
            activeEditorTarget = .tex
            bibSearchResults = []
            bibLookupError = nil
            lastExportedZipURL = nil
            if let projRubric = project.rubricTargets {
                rubricTargets = projRubric
            }
            managedBibContent = loadedBib
            sourceText = loadedMain
            refreshProjectFileTree()
            markSavedStateClean()
            userDefaults.set(project.id.uuidString, forKey: Self.activeGitHubProjectIDKey)

            pendingProjectChanges = (try? await gitRepositoryService.changedFiles(in: repoURL, projectRelativePath: project.relativePath)) ?? []
            await loadProjectCommitHistory()
            if autoCompileEnabled, !isInGitConflictState {
                await compileNow()
            }
        } catch {
            repoStatusMessage = error.localizedDescription
        }
    }

    public func discardUnsavedProjectEdits() async {
        if let project = activeProject {
            await openProjectFromActiveRepo(project)
        }
    }

    public func deleteProjectFromActiveRepo(_ project: AcademicProjectDescriptor, commitMessage: String? = nil) async {
        guard let repo = activeRepo else { return }
        gitSyncState = .committing
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let outcome = try await gitRepositoryService.deleteProject(
                in: repoURL,
                connection: repo,
                project: project,
                commitMessage: commitMessage,
                token: nil
            )
            repoProjects = outcome.manifest.projects
            gitSyncState = outcome.syncState
            if activeProject?.id == project.id {
                activeProject = nil
                currentFileURL = nil
                pendingProjectChanges = []
                projectCommitHistory = []
                userDefaults.removeObject(forKey: Self.activeGitHubProjectIDKey)
                if let next = repoProjects.first {
                    await openProjectFromActiveRepo(next)
                }
            }
            repoStatusMessage = "Deleted project '\(project.displayName)'."
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    public func saveActiveDocumentAndCommit(customMessage: String? = nil, push: Bool? = nil) async {
        await saveAndCommitCurrentProject(customMessage: customMessage, pushImmediately: push)
    }

    public func saveAndCommitCurrentProject(customMessage: String? = nil, pushImmediately: Bool? = nil) async {
        flushPendingEditorBuffer()
        guard var repo = activeRepo, let project = activeProject else {
            saveTexFile(saveAs: false)
            return
        }

        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            guard let paths = Self.validatedProjectFilePaths(in: repoURL, project: project) else {
                gitSyncState = .failed(message: "Refused to save to unsafe or symlinked project path.")
                repoStatusMessage = "Refused to save to unsafe or symlinked project path."
                return
            }
            let hadBufferEdits = hasUnsavedBufferEdits
            currentFileURL = paths.mainURL
            persistDocumentAndAssets(to: paths.mainURL, bibURL: paths.bibURL)
            let targetPDFURL = paths.mainURL.deletingPathExtension().appendingPathExtension("pdf").standardizedFileURL
            let hasOtherChanges = !((try? await gitRepositoryService.changedFiles(in: repoURL, projectRelativePath: project.relativePath)) ?? []).isEmpty
            if hadBufferEdits || hasOtherChanges || !FileManager.default.fileExists(atPath: targetPDFURL.path) {
                await ensureProjectPDFStagedIfNeeded(mainTexURL: paths.mainURL, repo: repo)
            }

            let defaultMsg = GitHubWorkspaceValidator.defaultCommitMessage(projectName: project.displayName)
            let chosenMsg = (customMessage?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? defaultMsg
            let shouldPush = pushImmediately ?? repo.autoPushOnSave

            gitSyncState = .committing
            let result = try await gitRepositoryService.commitProjectChanges(
                in: repoURL,
                connection: repo,
                project: project,
                message: chosenMsg,
                pushAfterCommit: shouldPush,
                token: nil
            )

            if case .idle(_, _, let syncedAt) = result.syncState, let syncedAt {
                repo.lastSyncedAt = syncedAt
                upsertConnectedRepo(repo)
                activeRepo = repo
                persistConnectedRepos()
            }

            gitSyncState = result.syncState
            let discovery = try await gitRepositoryService.discoverProjects(
                in: repoURL,
                defaultBranch: repo.branch,
                repoFullName: repo.fullName
            )
            repoProjects = discovery.manifest.projects
            looseRepoTeXFiles = discovery.looseTeXPaths
            if let updatedProj = repoProjects.first(where: { $0.slug == project.slug }) {
                activeProject = updatedProj
            }

            // Reload from disk if pushWithRebaseRecovery merged remote edits into the open project
            var reloadedFromRebase = false
            if !isInGitConflictState {
                let diskMain = (try? String(contentsOf: paths.mainURL, encoding: .utf8)) ?? sourceText
                let diskBib = (try? String(contentsOf: paths.bibURL, encoding: .utf8)) ?? managedBibContent
                if diskMain != sourceText || diskBib != managedBibContent {
                    managedBibContent = diskBib
                    sourceText = diskMain
                    markSavedStateClean()
                    reloadedFromRebase = true
                }
            }

            pendingProjectChanges = (try? await gitRepositoryService.changedFiles(in: repoURL, projectRelativePath: project.relativePath)) ?? []
            await loadProjectCommitHistory()

            if reloadedFromRebase, autoCompileEnabled, !isInGitConflictState {
                await compileNow()
            }

            if result.committed {
                lastCommitSummary = chosenMsg
                if case .offlinePendingPush = result.syncState {
                    repoStatusMessage = "Saved & committed locally (offline, push pending)."
                } else if case .conflict = result.syncState {
                    repoStatusMessage = "Commit saved locally, but remote changes caused a merge conflict."
                } else if reloadedFromRebase {
                    repoStatusMessage = "Committed \"\(chosenMsg)\" and merged remote updates."
                } else {
                    repoStatusMessage = "Committed \"\(chosenMsg)\"."
                }
            } else {
                repoStatusMessage = "No changes to commit in \(project.displayName)."
            }
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    public func prepareCustomCommitPopover() async {
        await presentCommitSuggestionDialog(asModalSheet: true, skipIfNoChanges: false)
    }

    public var isAppleSiliconLocalLLMSupported: Bool {
        commitLLMService.isAppleSiliconNative
    }

    public var hasActiveLocalLLMBackend: Bool {
        if localLLMBackendPreference == .heuristicOnly {
            return false
        }
        return !installedGGUFModels.isEmpty || !detectedOllamaModels.isEmpty
    }

    public func setProgrammaticCommitDraft(_ draft: String) {
        isProgrammaticCommitDraftUpdate = true
        commitMessageDraft = draft
        isProgrammaticCommitDraftUpdate = false
    }

    public func dismissCommitSuggestionDialog() {
        commitSuggestionTask?.cancel()
        isGeneratingCommitSuggestion = false
        showCommitSuggestionSheet = false
        showCommitMessagePopover = false
    }

    public func presentCommitSuggestionDialog(
        asModalSheet: Bool = true,
        skipIfNoChanges: Bool = false
    ) async {
        flushPendingEditorBuffer()
        guard let repo = activeRepo, let project = activeProject else { return }
        commitSuggestionTask?.cancel()
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            guard let paths = Self.validatedProjectFilePaths(in: repoURL, project: project) else {
                repoStatusMessage = "Refused to stage unsafe or symlinked project path."
                return
            }
            let hadBufferEdits = hasUnsavedBufferEdits
            currentFileURL = paths.mainURL
            persistDocumentAndAssets(to: paths.mainURL, bibURL: paths.bibURL)
            let targetPDFURL = paths.mainURL.deletingPathExtension().appendingPathExtension("pdf").standardizedFileURL
            let hasOtherChanges = !((try? await gitRepositoryService.changedFiles(in: repoURL, projectRelativePath: project.relativePath)) ?? []).isEmpty
            if hadBufferEdits || hasOtherChanges || !FileManager.default.fileExists(atPath: targetPDFURL.path) {
                await ensureProjectPDFStagedIfNeeded(mainTexURL: paths.mainURL, repo: repo)
            }

            let rawDiff = try await gitRepositoryService.projectDiffContext(in: repoURL, project: project)
            pendingProjectChanges = rawDiff.changedFiles
            if skipIfNoChanges && rawDiff.changedFiles.isEmpty {
                repoStatusMessage = "No changes to commit in \(project.displayName)."
                return
            }

            let summary = LaTeXCommitDiffSummarizer.summarize(rawDiff: rawDiff, currentSourceText: sourceText)
            latestCommitDiffSummary = summary
            commitDiffSemanticBadges = summary.semanticBadges
            commitPushImmediately = repo.autoPushOnSave
            hasUserEditedCommitDraftManually = false

            if rawDiff.changedFiles.isEmpty {
                setProgrammaticCommitDraft(GitHubWorkspaceValidator.defaultCommitMessage(projectName: project.displayName))
                commitSuggestionEngineBadge = "No Uncommitted Changes"
                commitSuggestionIsFromLLM = false
                isGeneratingCommitSuggestion = false
            } else {
                setProgrammaticCommitDraft(summary.heuristicSuggestion.combinedCommitMessage)
                commitSuggestionEngineBadge = summary.heuristicSuggestion.engineBadge
                commitSuggestionIsFromLLM = false
            }

            if asModalSheet {
                showCommitMessagePopover = false
                showCommitSuggestionSheet = true
            } else {
                showCommitSuggestionSheet = false
                showCommitMessagePopover = true
            }

            await refreshLocalLLMStatus()

            if !rawDiff.changedFiles.isEmpty, localLLMBackendPreference != .heuristicOnly {
                startAsyncCommitSuggestionGeneration(for: summary, forceOverwriteUserEdits: false)
            }
        } catch {
            repoStatusMessage = error.localizedDescription
        }
    }

    public func regenerateCommitMessageSuggestion() {
        guard let summary = latestCommitDiffSummary else { return }
        hasUserEditedCommitDraftManually = false
        startAsyncCommitSuggestionGeneration(for: summary, forceOverwriteUserEdits: true)
    }

    private func startAsyncCommitSuggestionGeneration(
        for summary: LaTeXCommitDiffSummary,
        forceOverwriteUserEdits: Bool
    ) {
        commitSuggestionTask?.cancel()
        isGeneratingCommitSuggestion = true
        let pref = localLLMBackendPreference
        let preset = selectedGGUFModelPreset
        let ollamaModel = selectedOllamaModel.isEmpty ? detectedOllamaModels.first : selectedOllamaModel
        let service = commitLLMService

        commitSuggestionTask = Task { [weak self] in
            let suggestion = await service.generateCommitSuggestion(
                for: summary,
                preference: pref,
                ggufPreset: preset,
                preferredOllamaModel: ollamaModel
            )
            guard !Task.isCancelled, let self else { return }
            self.isGeneratingCommitSuggestion = false
            if forceOverwriteUserEdits || !self.hasUserEditedCommitDraftManually {
                self.setProgrammaticCommitDraft(suggestion.combinedCommitMessage)
                self.commitSuggestionEngineBadge = suggestion.engineBadge
                self.commitSuggestionIsFromLLM = suggestion.isLLMGenerated
            }
        }
    }

    public func refreshLocalLLMStatus() async {
        let installed = await commitLLMService.installedPresets()
        installedGGUFModels = installed
        if !localLLMInstallState.isInstalling {
            localLLMInstallState = await commitLLMService.currentInstallState(for: selectedGGUFModelPreset)
        }
        let ollama = await commitLLMService.detectLocalOllamaModels()
        detectedOllamaModels = ollama
        if selectedOllamaModel.isEmpty, let first = ollama.first {
            selectedOllamaModel = first
        }
    }

    public func installSelectedGGUFModel(_ preset: LocalGGUFModelPreset? = nil) {
        let targetPreset = preset ?? selectedGGUFModelPreset
        if selectedGGUFModelPreset != targetPreset {
            selectedGGUFModelPreset = targetPreset
        }
        modelInstallTask?.cancel()
        localLLMInstallState = .installing(progress: 0.01, stepDescription: "Preparing \(targetPreset.shortName) download…")
        let service = commitLLMService

        modelInstallTask = Task { [weak self] in
            do {
                try await service.installModelPreset(targetPreset) { [weak self] state in
                    Task { @MainActor [weak self] in
                        self?.localLLMInstallState = state
                    }
                }
                guard !Task.isCancelled, let self else { return }
                await self.refreshLocalLLMStatus()
                self.localLLMInstallState = .ready(preset: targetPreset)
                // If the Commit Suggestion Dialog is currently open and untouched, upgrade the suggestion immediately!
                if (self.showCommitSuggestionSheet || self.showCommitMessagePopover),
                   let summary = self.latestCommitDiffSummary,
                   !self.hasUserEditedCommitDraftManually {
                    self.startAsyncCommitSuggestionGeneration(for: summary, forceOverwriteUserEdits: false)
                }
            } catch is CancellationError {
                guard let self else { return }
                self.localLLMInstallState = await service.currentInstallState(for: targetPreset)
            } catch {
                guard let self else { return }
                self.localLLMInstallState = .failed(message: error.localizedDescription)
            }
        }
    }

    public func cancelGGUFModelInstall() {
        modelInstallTask?.cancel()
        modelInstallTask = nil
        Task { [weak self] in
            guard let self else { return }
            self.localLLMInstallState = await self.commitLLMService.currentInstallState(for: self.selectedGGUFModelPreset)
        }
    }

    public func deleteInstalledGGUFModel(_ preset: LocalGGUFModelPreset) {
        Task { [weak self] in
            guard let self else { return }
            try? await self.commitLLMService.deleteModelPreset(preset)
            await self.refreshLocalLLMStatus()
        }
    }

    public func revealLocalLLMModelsInFinder() {
        Task { [weak self] in
            guard let self else { return }
            let dir = await self.commitLLMService.storageDirectoryURL()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.activateFileViewerSelecting([dir])
        }
    }

    public func syncActiveRepository() async {
        guard var repo = activeRepo else { return }
        gitSyncState = .syncing(status: "Syncing with GitHub...")
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let hadUnsavedEdits = hasUnsavedBufferEdits
            if hadUnsavedEdits,
               let project = activeProject,
               let paths = Self.validatedProjectFilePaths(in: repoURL, project: project) {
                // Flush unsaved editor edits to disk first so `git pull --rebase --autostash`
                // preserves them across the pull instead of discarding in-memory work.
                currentFileURL = paths.mainURL
                persistDocumentAndAssets(to: paths.mainURL, bibURL: paths.bibURL)
            }

            let token = effectiveStoredToken(for: repo)
            let state = await gitRepositoryService.syncRepository(
                in: repoURL,
                branch: repo.branch,
                token: token,
                authMethod: repo.authMethod
            )
            gitSyncState = state
            lastBackgroundFetchAt = Date()
            if case .idle(_, _, let syncedAt) = state, let syncedAt {
                repo.lastSyncedAt = syncedAt
                upsertConnectedRepo(repo)
                activeRepo = repo
                persistConnectedRepos()
            }
            let discovery = try await gitRepositoryService.discoverProjects(
                in: repoURL,
                defaultBranch: repo.branch,
                repoFullName: repo.fullName
            )
            repoProjects = discovery.manifest.projects
            looseRepoTeXFiles = discovery.looseTeXPaths
            if let currentSlug = activeProject?.slug,
               let refreshedProj = repoProjects.first(where: { $0.slug == currentSlug }) {
                await openProjectFromActiveRepo(refreshedProj)
                if hadUnsavedEdits && !pendingProjectChanges.isEmpty {
                    // Unsaved edits were preserved via --autostash and remain uncommitted on disk.
                    hasUnsavedBufferEdits = true
                    repoStatusMessage = "Synced with GitHub and preserved your uncommitted local edits."
                }
            }
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    /// Lightweight background check that fetches remote refs without modifying the working tree.
    /// If the remote is ahead and there are no unsaved edits or unpushed local commits, fast-forwards automatically.
    public func checkForRemoteUpdates(force: Bool = false) async {
        guard var repo = activeRepo else { return }
        guard !gitSyncState.isBusy, !isInGitConflictState else { return }
        if !force,
           let lastFetch = lastBackgroundFetchAt,
           Date().timeIntervalSince(lastFetch) < focusFetchDebounceSeconds {
            return
        }
        lastBackgroundFetchAt = Date()

        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let token = effectiveStoredToken(for: repo)
            let fetchedState = await gitRepositoryService.fetchRemoteStatus(
                in: repoURL,
                branch: repo.branch,
                token: token,
                authMethod: repo.authMethod,
                lastSyncedAt: repo.lastSyncedAt
            )

            guard activeRepo?.id == repo.id, !gitSyncState.isBusy, !isInGitConflictState else { return }

            switch fetchedState {
            case .idle(let ahead, let behind, _):
                if behind > 0 && ahead == 0 && !hasUnsavedBufferEdits {
                    let ff = await gitRepositoryService.fastForwardIfClean(
                        in: repoURL,
                        branch: repo.branch,
                        token: token,
                        authMethod: repo.authMethod,
                        lastSyncedAt: repo.lastSyncedAt
                    )
                    guard activeRepo?.id == repo.id, !gitSyncState.isBusy, !isInGitConflictState else { return }
                    gitSyncState = ff.syncState
                    if ff.updated {
                        if case .idle(_, _, let syncedAt) = ff.syncState, let syncedAt {
                            repo.lastSyncedAt = syncedAt
                            upsertConnectedRepo(repo)
                            activeRepo = repo
                            persistConnectedRepos()
                        }
                        let discovery = try await gitRepositoryService.discoverProjects(
                            in: repoURL,
                            defaultBranch: repo.branch,
                            repoFullName: repo.fullName
                        )
                        repoProjects = discovery.manifest.projects
                        looseRepoTeXFiles = discovery.looseTeXPaths
                        if !hasUnsavedBufferEdits,
                           let currentSlug = activeProject?.slug,
                           let refreshedProj = repoProjects.first(where: { $0.slug == currentSlug }) {
                            await openProjectFromActiveRepo(refreshedProj)
                        }
                        repoStatusMessage = "Synced \(behind) new commit\(behind == 1 ? "" : "s") from GitHub."
                    }
                } else {
                    gitSyncState = fetchedState
                }
            case .offlinePendingPush:
                gitSyncState = fetchedState
            case .failed(let message):
                if message.localizedCaseInsensitiveContains("authentication") {
                    gitSyncState = fetchedState
                }
            default:
                break
            }
        } catch {
            // Passive background check should not disrupt active editing on transient errors.
        }
    }

    private func startBackgroundGitSyncMonitoring() {
        backgroundSyncTask?.cancel()
        let intervalNanos = UInt64(backgroundFetchIntervalSeconds * 1_000_000_000)
        backgroundSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: intervalNanos)
                guard !Task.isCancelled else { break }
                await self?.checkForRemoteUpdates(force: false)
            }
        }

        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.checkForRemoteUpdates(force: false)
                if !self.isInstallingUpdate,
                   !self.showAutoUpdateLockDialog,
                   (self.lastReleaseCheckAt == nil || Date().timeIntervalSince(self.lastReleaseCheckAt!) >= 900) {
                    self.checkForUpdatesSilently()
                }
            }
        }
    }

    public func loadProjectCommitHistory() async {
        guard let repo = activeRepo, let project = activeProject else {
            projectCommitHistory = []
            return
        }
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            projectCommitHistory = try await gitRepositoryService.projectHistory(
                in: repoURL,
                projectRelativePath: project.relativePath,
                limit: 50
            )
        } catch {
            projectCommitHistory = []
        }
    }

    public func previewFileAtCommit(_ commit: GitCommitRecord, relativeFilePath: String) async -> String? {
        guard let repo = activeRepo else { return nil }
        guard let repoURL = try? await gitRepositoryService.localRepositoryURL(for: repo) else { return nil }
        return try? await gitRepositoryService.fileContentAtCommit(
            in: repoURL,
            commitSHA: commit.id,
            relativeFilePath: relativeFilePath
        )
    }

    public func previewFileDataAtCommit(_ commit: GitCommitRecord, relativeFilePath: String) async -> Data? {
        guard let repo = activeRepo else { return nil }
        guard let repoURL = try? await gitRepositoryService.localRepositoryURL(for: repo) else { return nil }
        return try? await gitRepositoryService.fileDataAtCommit(
            in: repoURL,
            commitSHA: commit.id,
            relativeFilePath: relativeFilePath
        )
    }

    public func previewDiffAtCommit(_ commit: GitCommitRecord) async -> String {
        guard let repo = activeRepo, let project = activeProject else { return "" }
        guard let repoURL = try? await gitRepositoryService.localRepositoryURL(for: repo) else { return "" }
        return (try? await gitRepositoryService.commitDiff(
            in: repoURL,
            commitSHA: commit.id,
            projectRelativePath: project.relativePath
        )) ?? ""
    }

    public func restoreProjectToCommit(_ commit: GitCommitRecord) async {
        guard let repo = activeRepo, let project = activeProject else { return }
        gitSyncState = .committing
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let state = try await gitRepositoryService.restoreProjectToCommit(
                in: repoURL,
                connection: repo,
                project: project,
                commit: commit,
                pushAfterRestore: repo.autoPushOnSave,
                token: nil
            )
            gitSyncState = state
            await openProjectFromActiveRepo(project)
            repoStatusMessage = "Restored '\(project.displayName)' to version \(commit.shortHash)."
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    public func resolveConflictFile(_ relativePath: String, choice: GitConflictResolutionChoice) async {
        await resolveConflicts([relativePath: choice], keepBothCopies: false)
    }

    public func resolveConflictKeepBoth() async {
        guard case .conflict(let files, _) = gitSyncState else { return }
        var map: [String: GitConflictResolutionChoice] = [:]
        for f in files {
            map[f] = .keepLocal
        }
        await resolveConflicts(map, keepBothCopies: true)
    }

    public func resolveConflicts(
        _ choices: [String: GitConflictResolutionChoice],
        keepBothCopies: Bool = false
    ) async {
        guard let repo = activeRepo, let project = activeProject else { return }
        gitSyncState = .syncing(status: "Resolving conflicts...")
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let state = try await gitRepositoryService.resolveConflict(
                in: repoURL,
                connection: repo,
                project: project,
                choices: choices,
                keepBothCopies: keepBothCopies,
                token: nil
            )
            gitSyncState = state
            await openProjectFromActiveRepo(project)
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
            repoStatusMessage = error.localizedDescription
        }
    }

    private func syncCompiledPDFToActiveProjectIfNeeded() {
        guard let repo = activeRepo,
              repo.includePDFsInCommits,
              activeProject != nil,
              let mainTexURL = currentFileURL else {
            return
        }
        let targetPDFURL = mainTexURL.deletingPathExtension().appendingPathExtension("pdf").standardizedFileURL
        guard hasUnsavedBufferEdits || !FileManager.default.fileExists(atPath: targetPDFURL.path) else {
            return
        }
        copyBuiltPDFAlongsideTexFile(mainTexURL)
    }

    private func ensureProjectPDFStagedIfNeeded(mainTexURL: URL, repo: GitHubRepoConnection) async {
        guard repo.includePDFsInCommits else { return }
        let fm = FileManager.default
        let hasBuiltPDF = (pdfURL.map { fm.fileExists(atPath: $0.path) } ?? false) || (latestCompiledPDFData != nil)
        let isPDFCurrent = (lastCompiledSourceText == sourceText) &&
            (lastCompiledBibContent == managedBibContent) &&
            !lastCompiledDraftMode &&
            hasBuiltPDF
        if !isPDFCurrent {
            await compileNow(forceFull: false, ignoreDraftMode: true)
        }
        copyBuiltPDFAlongsideTexFile(mainTexURL)
    }

    private func copyBuiltPDFAlongsideTexFile(_ mainTexURL: URL) {
        let fm = FileManager.default
        let resolvedData: Data? = {
            if let builtPDF = pdfURL,
               builtPDF.isFileURL,
               !Self.isSymbolicLinkPath(builtPDF),
               fm.fileExists(atPath: builtPDF.path),
               let diskData = try? Data(contentsOf: builtPDF) {
                return diskData
            }
            return latestCompiledPDFData
        }()
        guard let pdfData = resolvedData,
              !pdfData.isEmpty,
              Int64(pdfData.count) <= GitHubWorkspaceValidator.maxGitHubTrackedFileBytes else {
            return
        }
        let targetPDFURL = mainTexURL.deletingPathExtension().appendingPathExtension("pdf").standardizedFileURL
        let parentDir = targetPDFURL.deletingLastPathComponent().standardizedFileURL
        guard targetPDFURL.isFileURL,
              !Self.isSymbolicLinkPath(parentDir),
              !Self.isSymbolicLinkPath(targetPDFURL) else {
            return
        }
        try? pdfData.write(to: targetPDFURL, options: .atomic)
    }

    private func restoreActiveRepoOnLaunch(_ repo: GitHubRepoConnection) async {
        do {
            let repoURL = try await gitRepositoryService.localRepositoryURL(for: repo)
            let discovery = try await gitRepositoryService.discoverProjects(
                in: repoURL,
                defaultBranch: repo.branch,
                repoFullName: repo.fullName
            )
            repoProjects = discovery.manifest.projects
            looseRepoTeXFiles = discovery.looseTeXPaths
            gitSyncState = .idle(aheadCount: 0, behindCount: 0, lastSync: repo.lastSyncedAt)
            let preferredID = userDefaults.string(forKey: Self.activeGitHubProjectIDKey).flatMap(UUID.init(uuidString:))
            if let match = repoProjects.first(where: { $0.id == preferredID }) ?? repoProjects.first {
                await openProjectFromActiveRepo(match)
            }
            await checkForRemoteUpdates(force: true)
        } catch {
            gitSyncState = .failed(message: error.localizedDescription)
        }
    }

    private func upsertConnectedRepo(_ repo: GitHubRepoConnection) {
        if let idx = connectedRepos.firstIndex(where: { $0.id == repo.id || $0.fullName.caseInsensitiveCompare(repo.fullName) == .orderedSame }) {
            connectedRepos[idx] = repo
        } else {
            connectedRepos.append(repo)
        }
    }

    private func persistConnectedRepos() {
        if let encoded = try? JSONEncoder().encode(connectedRepos) {
            userDefaults.set(encoded, forKey: Self.connectedGitHubReposKey)
        }
        if let activeID = activeRepo?.id.uuidString {
            userDefaults.set(activeID, forKey: Self.activeGitHubRepoIDKey)
        } else {
            userDefaults.removeObject(forKey: Self.activeGitHubRepoIDKey)
        }
    }

    private func effectiveStoredToken(for connection: GitHubRepoConnection) -> String? {
        switch connection.authMethod {
        case .personalAccessToken:
            return gitCredentialStore.loadToken(forAccount: connection.fullName)
                ?? gitCredentialStore.loadToken(forAccount: "github.com")
        case .ghCLI:
            return gitCredentialStore.detectGitHubCLIToken()
                ?? gitCredentialStore.loadToken(forAccount: connection.fullName)
        case .sshKey:
            return nil
        }
    }
}
