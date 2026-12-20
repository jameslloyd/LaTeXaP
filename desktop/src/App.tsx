import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import { open, save } from "@tauri-apps/plugin-dialog";
import {
  AlertCircle,
  AlertTriangle,
  BookOpen,
  ChevronDown,
  ChevronUp,
  Code2,
  Crosshair,
  Download,
  FileCode2,
  FilePlus2,
  FolderGit2,
  FolderOpen,
  Gauge,
  GitBranch,
  History,
  Home,
  LayoutPanelLeft,
  PanelRight,
  Lightbulb,
  ListTree,
  Moon,
  Package,
  PackageCheck,
  Palette,
  Play,
  Plus,
  RefreshCw,
  Replace,
  RotateCcw,
  Save,
  Search,
  ShieldCheck,
  Sparkles,
  SpellCheck,
  Sun,
  Table2,
  Terminal,
  Trash2,
  Type,
  Zap,
  ZoomIn,
  ZoomOut,
} from "lucide-react";
import { EditorFindSpellBar } from "./components/EditorFindSpellBar";
import {
  LaTeXEditor,
  type ClipboardImagePaste,
} from "./components/LaTeXEditor";
import { PdfPreview } from "./components/PdfPreview";
import {
  CitationPickerModal,
  ClipboardFigurePopover,
  CustomCommitModal,
  GitHubSetupModal,
  PaperWizardModal,
  PreflightExportModal,
  ProjectHistoryModal,
  VisualToolsModal,
} from "./components/StudioModals";
import {
  CODE_SNIPPETS,
  CTAN_FONT_PRESETS,
  CTAN_PACKAGES,
  STARTER_TEMPLATES,
} from "./templates";
import { parseDocumentOutline } from "./utils/outline";
import {
  computeDocumentStats,
  demystifyError,
  getContextSuggestions,
  parseBibEntries,
} from "./utils/academic";
import {
  buildReplaceAllItems,
  findMatchesInText,
  nearestMatchIndex,
  resolveReplacementString,
} from "./utils/findReplace";
import {
  ensureUkSpellCheckerLoaded,
  scanProseSpelling,
} from "./utils/spellcheck";
import {
  EDITOR_THEME_OPTIONS,
  SPELLCHECK_LANGUAGES,
  type AcademicProjectDescriptor,
  type CommitSyncResponse,
  type CompileResult,
  type ConnectRepoResponse,
  type EditorBarMode,
  type EditorFindOptions,
  type EditorReplacementItem,
  type EditorThemeId,
  type EngineInfo,
  type GitCommitRecord,
  type GitHubWorkspaceManifest,
  type GitRepoConnection,
  type GitSyncStatus,
  type LaTeXDiagnostic,
  type ManagedFont,
  type ProjectFilesPayload,
  type ReleaseUpdateInfo,
  type SpellCheckLanguageId,
  type SpellingIssue,
  type SyncTeXBox,
} from "./types";

const isTauriRuntime = () =>
  typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

type SidebarTab =
  | "projects"
  | "outline"
  | "packages"
  | "snippets"
  | "fonts"
  | "templates";

type ActiveModal =
  | null
  | "wizard"
  | "citations"
  | "visual"
  | "preflight"
  | "github-setup"
  | "custom-commit"
  | "history";

const REPO_STORAGE_KEY = "latexap.desktop.activeRepo";
const EDITOR_THEME_STORAGE_KEY = "latexap.desktop.editorTheme";
const SPELL_ENABLED_STORAGE_KEY = "latexap.desktop.spellEnabled";
const SPELL_LANG_STORAGE_KEY = "latexap.desktop.spellLanguage";
const SPELL_LEARNED_STORAGE_KEY = "latexap.desktop.learnedWords";
const SPELL_IGNORED_STORAGE_KEY = "latexap.desktop.ignoredWords";
const AUTO_SYNC_CURSOR_STORAGE_KEY = "latexap.desktop.autoSyncPdfToCursor";
const PDF_PREVIEW_OPEN_STORAGE_KEY = "latexap.desktop.pdfPreviewOpen";

export default function App() {
  const [source, setSource] = useState<string>(STARTER_TEMPLATES[1].content);
  const [bibContent, setBibContent] = useState<string>("");
  const [activeEditorTarget, setActiveEditorTarget] = useState<"tex" | "bib">(
    "tex"
  );
  const [currentFilePath, setCurrentFilePath] = useState<string | null>(null);
  const [isDirty, setIsDirty] = useState<boolean>(false);

  const [sidebarTab, setSidebarTab] = useState<SidebarTab>("outline");
  const [editorTheme, setEditorTheme] = useState<EditorThemeId>(() => {
    try {
      const saved = localStorage.getItem(EDITOR_THEME_STORAGE_KEY);
      if (saved && EDITOR_THEME_OPTIONS.some((t) => t.id === saved)) {
        return saved as EditorThemeId;
      }
    } catch {
      // ignore storage errors
    }
    return "studioDark";
  });

  const handleSelectEditorTheme = useCallback((nextTheme: EditorThemeId) => {
    setEditorTheme(nextTheme);
    try {
      localStorage.setItem(EDITOR_THEME_STORAGE_KEY, nextTheme);
    } catch {
      // ignore storage errors
    }
  }, []);
  const [editorFontSize, setEditorFontSize] = useState<number>(13.5);
  const [autoCompile, setAutoCompile] = useState<boolean>(true);
  const [drawerOpen, setDrawerOpen] = useState<boolean>(false);
  const [drawerTab, setDrawerTab] = useState<"diagnostics" | "suggestions" | "log">(
    "diagnostics"
  );
  const [activeModal, setActiveModal] = useState<ActiveModal>(null);
  const [pastedClipboardImage, setPastedClipboardImage] =
    useState<ClipboardImagePaste | null>(null);

  const [engineInfo, setEngineInfo] = useState<EngineInfo | null>(null);
  const [isCompiling, setIsCompiling] = useState<boolean>(false);
  const [fastDraftMode, setFastDraftMode] = useState<boolean>(false);
  const [pdfBytes, setPdfBytes] = useState<Uint8Array | null>(null);
  const [pdfRevision, setPdfRevision] = useState<number>(0);
  const [pdfZoom, setPdfZoom] = useState<number>(1.15);
  const [ribbonTab, setRibbonTab] = useState<
    "home" | "insert" | "design" | "review" | "view"
  >("home");
  const [ribbonCollapsed, setRibbonCollapsed] = useState<boolean>(false);
  const [sidebarOpen, setSidebarOpen] = useState<boolean>(true);
  const [pdfPreviewOpen, setPdfPreviewOpen] = useState<boolean>(() => {
    try {
      return localStorage.getItem(PDF_PREVIEW_OPEN_STORAGE_KEY) !== "false";
    } catch {
      return true;
    }
  });
  const handleTogglePdfPreview = useCallback(() => {
    setPdfPreviewOpen((prev) => {
      const next = !prev;
      try {
        localStorage.setItem(PDF_PREVIEW_OPEN_STORAGE_KEY, String(next));
      } catch {
        // ignore storage errors
      }
      return next;
    });
  }, []);
  const [hasSynctex, setHasSynctex] = useState<boolean>(false);
  const [diagnostics, setDiagnostics] = useState<LaTeXDiagnostic[]>([]);
  const [logOutput, setLogOutput] = useState<string>("");
  const [lastDurationMs, setLastDurationMs] = useState<number | null>(null);
  const [statusMessage, setStatusMessage] = useState<string>("Ready");

  // GitHub Multi-Project Storage state
  const [ghCliAvailable, setGhCliAvailable] = useState<boolean>(false);
  const [activeRepo, setActiveRepo] = useState<GitRepoConnection | null>(() => {
    try {
      const raw = localStorage.getItem(REPO_STORAGE_KEY);
      return raw ? (JSON.parse(raw) as GitRepoConnection) : null;
    } catch {
      return null;
    }
  });
  const [repoProjects, setRepoProjects] = useState<AcademicProjectDescriptor[]>([]);
  const [activeProject, setActiveProject] =
    useState<AcademicProjectDescriptor | null>(null);
  const [gitSyncStatus, setGitSyncStatus] = useState<GitSyncStatus | null>(null);
  const [gitBusy, setGitBusy] = useState<boolean>(false);
  const [newProjectName, setNewProjectName] = useState<string>("");
  const [commitHistory, setCommitHistory] = useState<GitCommitRecord[]>([]);

  // Custom Fonts & Updates
  const [managedFonts, setManagedFonts] = useState<ManagedFont[]>([]);
  const [updateInfo, setUpdateInfo] = useState<ReleaseUpdateInfo | null>(null);
  const [dismissedUpdate, setDismissedUpdate] = useState<boolean>(false);

  // Editor navigation & insertion
  const [cursorLine, setCursorLine] = useState<number>(1);
  const [jumpRequest, setJumpRequest] = useState<{ line: number; seq: number } | null>(
    null
  );
  const [insertRequest, setInsertRequest] = useState<{
    text: string;
    seq: number;
  } | null>(null);
  const [replaceRequest, setReplaceRequest] = useState<{
    items: EditorReplacementItem[];
    selectAfter?: { from: number; to: number } | null;
    seq: number;
  } | null>(null);
  const [focusRangeRequest, setFocusRangeRequest] = useState<{
    from: number;
    to: number;
    seq: number;
  } | null>(null);
  const [highlightBox, setHighlightBox] = useState<SyncTeXBox | null>(null);
  const [autoSyncPdfToCursor, setAutoSyncPdfToCursor] = useState<boolean>(() => {
    try {
      return localStorage.getItem(AUTO_SYNC_CURSOR_STORAGE_KEY) === "true";
    } catch {
      return false;
    }
  });
  const suppressedAutoSyncLineRef = useRef<number | null>(null);
  const autoSyncTimerRef = useRef<number | null>(null);

  // Editor Find & Replace + UK English Spell Checker state
  const [editorBarMode, setEditorBarMode] = useState<EditorBarMode>(null);
  const [findQuery, setFindQuery] = useState<string>("");
  const [replaceQuery, setReplaceQuery] = useState<string>("");
  const [findOptions, setFindOptions] = useState<EditorFindOptions>({
    caseSensitive: false,
    wholeWord: false,
    useRegex: false,
  });
  const [activeFindIndex, setActiveFindIndex] = useState<number | null>(null);
  const [findStatus, setFindStatus] = useState<string | null>(null);
  const [focusFindSeq, setFocusFindSeq] = useState<number>(0);
  const editorSelectionRef = useRef<{ text: string; offset: number }>({
    text: "",
    offset: 0,
  });

  const [spellDictReady, setSpellDictReady] = useState<boolean>(false);
  const [spellEnabled, setSpellEnabled] = useState<boolean>(() => {
    try {
      const stored = localStorage.getItem(SPELL_ENABLED_STORAGE_KEY);
      return stored === null ? true : stored === "true";
    } catch {
      return true;
    }
  });
  const [spellLanguage, setSpellLanguage] = useState<SpellCheckLanguageId>(() => {
    try {
      const stored = localStorage.getItem(SPELL_LANG_STORAGE_KEY);
      if (stored && SPELLCHECK_LANGUAGES.some((l) => l.id === stored)) {
        return stored as SpellCheckLanguageId;
      }
    } catch {
      // ignore storage errors
    }
    return "en_GB";
  });
  const [learnedWords, setLearnedWords] = useState<string[]>(() => {
    try {
      const raw = localStorage.getItem(SPELL_LEARNED_STORAGE_KEY);
      return raw ? (JSON.parse(raw) as string[]) : [];
    } catch {
      return [];
    }
  });
  const [ignoredWords, setIgnoredWords] = useState<string[]>(() => {
    try {
      const raw = localStorage.getItem(SPELL_IGNORED_STORAGE_KEY);
      return raw ? (JSON.parse(raw) as string[]) : [];
    } catch {
      return [];
    }
  });
  const [activeSpellingIndex, setActiveSpellingIndex] = useState<number | null>(
    null
  );

  useEffect(() => {
    void ensureUkSpellCheckerLoaded().then(() => setSpellDictReady(true));
  }, []);

  const handleToggleSpellEnabled = useCallback((next: boolean) => {
    setSpellEnabled(next);
    try {
      localStorage.setItem(SPELL_ENABLED_STORAGE_KEY, String(next));
    } catch {
      // ignore
    }
  }, []);

  const handleChangeSpellLanguage = useCallback((lang: SpellCheckLanguageId) => {
    setSpellLanguage(lang);
    try {
      localStorage.setItem(SPELL_LANG_STORAGE_KEY, lang);
    } catch {
      // ignore
    }
  }, []);

  const activeBufferText = activeEditorTarget === "bib" ? bibContent : source;

  const findResult = useMemo(() => {
    if (
      (editorBarMode !== "find" && editorBarMode !== "findAndReplace") ||
      !findQuery
    ) {
      return { matches: [], error: null };
    }
    return findMatchesInText(activeBufferText, findQuery, findOptions);
  }, [editorBarMode, findQuery, findOptions, activeBufferText]);

  useEffect(() => {
    if (findResult.matches.length === 0) {
      setActiveFindIndex(null);
      return;
    }
    setActiveFindIndex((prev) => {
      if (prev != null && prev >= 0 && prev < findResult.matches.length) {
        return prev;
      }
      return nearestMatchIndex(
        editorSelectionRef.current.offset,
        findResult.matches
      );
    });
  }, [findResult.matches]);

  const spellingIssues = useMemo<SpellingIssue[]>(() => {
    if (!spellEnabled) return [];
    void spellDictReady;
    return scanProseSpelling(source, {
      language: spellLanguage,
      ignoredWords,
      learnedWords,
    });
  }, [
    source,
    spellEnabled,
    spellLanguage,
    ignoredWords,
    learnedWords,
    spellDictReady,
  ]);

  useEffect(() => {
    if (spellingIssues.length === 0) {
      setActiveSpellingIndex(null);
      return;
    }
    setActiveSpellingIndex((prev) => {
      if (prev != null && prev >= 0 && prev < spellingIssues.length) {
        return prev;
      }
      const next = spellingIssues.findIndex(
        (i) => i.from >= editorSelectionRef.current.offset
      );
      return next >= 0 ? next : 0;
    });
  }, [spellingIssues]);

  const focusEditorRange = useCallback((from: number, to: number) => {
    setFocusRangeRequest((prev) => ({
      from,
      to,
      seq: (prev?.seq ?? 0) + 1,
    }));
  }, []);

  const openFindBar = useCallback((withReplace: boolean) => {
    const sel = editorSelectionRef.current.text.trim();
    if (sel && !sel.includes("\n") && sel.length <= 160) {
      setFindQuery(sel);
    }
    setFindStatus(null);
    setEditorBarMode(withReplace ? "findAndReplace" : "find");
    setFocusFindSeq((s) => s + 1);
  }, []);

  const openSpellCheckerBar = useCallback(() => {
    setActiveEditorTarget("tex");
    if (!spellEnabled) {
      handleToggleSpellEnabled(true);
    }
    setEditorBarMode("spellCheck");
  }, [spellEnabled, handleToggleSpellEnabled]);

  const handleFindNext = useCallback(() => {
    if (findResult.matches.length === 0) return;
    const nextIdx =
      activeFindIndex != null
        ? (activeFindIndex + 1) % findResult.matches.length
        : nearestMatchIndex(
            editorSelectionRef.current.offset,
            findResult.matches
          ) ?? 0;
    setActiveFindIndex(nextIdx);
    const m = findResult.matches[nextIdx];
    focusEditorRange(m.from, m.to);
  }, [findResult.matches, activeFindIndex, focusEditorRange]);

  const handleFindPrev = useCallback(() => {
    if (findResult.matches.length === 0) return;
    const prevIdx =
      activeFindIndex != null
        ? (activeFindIndex - 1 + findResult.matches.length) %
          findResult.matches.length
        : Math.max(0, findResult.matches.length - 1);
    setActiveFindIndex(prevIdx);
    const m = findResult.matches[prevIdx];
    focusEditorRange(m.from, m.to);
  }, [findResult.matches, activeFindIndex, focusEditorRange]);

  const handleReplaceCurrent = useCallback(() => {
    if (findResult.matches.length === 0) return;
    const idx =
      activeFindIndex != null && activeFindIndex < findResult.matches.length
        ? activeFindIndex
        : 0;
    const target = findResult.matches[idx];
    const resolved = resolveReplacementString(
      target,
      findQuery,
      replaceQuery,
      findOptions
    );
    const afterTo = target.from + resolved.length;
    setReplaceRequest((prev) => ({
      items: [{ from: target.from, to: target.to, insert: resolved }],
      selectAfter: { from: target.from, to: afterTo },
      seq: (prev?.seq ?? 0) + 1,
    }));
    editorSelectionRef.current.offset = afterTo;
    setFindStatus("Replaced 1 match");
  }, [
    findResult.matches,
    activeFindIndex,
    findQuery,
    replaceQuery,
    findOptions,
  ]);

  const handleReplaceAll = useCallback(() => {
    if (!findQuery) return;
    const { items, error } = buildReplaceAllItems(
      activeBufferText,
      findQuery,
      replaceQuery,
      findOptions
    );
    if (error || items.length === 0) {
      setFindStatus("0 matches replaced");
      return;
    }
    setReplaceRequest((prev) => ({
      items,
      selectAfter: null,
      seq: (prev?.seq ?? 0) + 1,
    }));
    setFindStatus(
      `Replaced ${items.length} match${items.length === 1 ? "" : "es"}`
    );
  }, [activeBufferText, findQuery, replaceQuery, findOptions]);

  const handleSpellNext = useCallback(() => {
    if (spellingIssues.length === 0) return;
    const next = ((activeSpellingIndex ?? -1) + 1) % spellingIssues.length;
    setActiveSpellingIndex(next);
    focusEditorRange(spellingIssues[next].from, spellingIssues[next].to);
  }, [spellingIssues, activeSpellingIndex, focusEditorRange]);

  const handleSpellPrev = useCallback(() => {
    if (spellingIssues.length === 0) return;
    const cur = activeSpellingIndex ?? 0;
    const prev = (cur - 1 + spellingIssues.length) % spellingIssues.length;
    setActiveSpellingIndex(prev);
    focusEditorRange(spellingIssues[prev].from, spellingIssues[prev].to);
  }, [spellingIssues, activeSpellingIndex, focusEditorRange]);

  const handleApplySpellingFix = useCallback(
    (issue: SpellingIssue, replacement: string) => {
      if (activeEditorTarget !== "tex") {
        setActiveEditorTarget("tex");
      }
      const afterTo = issue.from + replacement.length;
      setReplaceRequest((prev) => ({
        items: [{ from: issue.from, to: issue.to, insert: replacement }],
        selectAfter: { from: issue.from, to: afterTo },
        seq: (prev?.seq ?? 0) + 1,
      }));
      editorSelectionRef.current.offset = afterTo;
    },
    [activeEditorTarget]
  );

  const handleReplaceAllSpellingWord = useCallback(
    (word: string, replacement: string) => {
      const matching = spellingIssues.filter((i) => i.word === word);
      if (matching.length === 0) return;
      if (activeEditorTarget !== "tex") {
        setActiveEditorTarget("tex");
      }
      setReplaceRequest((prev) => ({
        items: matching.map((i) => ({
          from: i.from,
          to: i.to,
          insert: replacement,
        })),
        selectAfter: null,
        seq: (prev?.seq ?? 0) + 1,
      }));
    },
    [spellingIssues, activeEditorTarget]
  );

  const handleIgnoreWord = useCallback((word: string) => {
    const clean = word.trim();
    if (!clean) return;
    setIgnoredWords((prev) => {
      const next = Array.from(new Set([...prev, clean])).sort();
      try {
        localStorage.setItem(SPELL_IGNORED_STORAGE_KEY, JSON.stringify(next));
      } catch {
        // ignore
      }
      return next;
    });
  }, []);

  const handleUnignoreWord = useCallback((word: string) => {
    setIgnoredWords((prev) => {
      const next = prev.filter((w) => w !== word);
      try {
        localStorage.setItem(SPELL_IGNORED_STORAGE_KEY, JSON.stringify(next));
      } catch {
        // ignore
      }
      return next;
    });
  }, []);

  const handleLearnWord = useCallback((word: string) => {
    const clean = word.trim();
    if (!clean) return;
    setLearnedWords((prev) => {
      const next = Array.from(new Set([...prev, clean])).sort();
      try {
        localStorage.setItem(SPELL_LEARNED_STORAGE_KEY, JSON.stringify(next));
      } catch {
        // ignore
      }
      return next;
    });
  }, []);

  const handleUnlearnWord = useCallback((word: string) => {
    setLearnedWords((prev) => {
      const next = prev.filter((w) => w !== word);
      try {
        localStorage.setItem(SPELL_LEARNED_STORAGE_KEY, JSON.stringify(next));
      } catch {
        // ignore
      }
      return next;
    });
  }, []);

  const compileTimerRef = useRef<number | null>(null);
  const compileReqIdRef = useRef<number>(0);
  const highlightTimerRef = useRef<number | null>(null);
  const lastBgFetchRef = useRef<number>(0);

  const [debouncedSource, setDebouncedSource] = useState<string>(source);
  const [debouncedBibContent, setDebouncedBibContent] = useState<string>(bibContent);

  useEffect(() => {
    const timer = window.setTimeout(() => {
      setDebouncedSource(source);
    }, 220);
    return () => window.clearTimeout(timer);
  }, [source]);

  useEffect(() => {
    const timer = window.setTimeout(() => {
      setDebouncedBibContent(bibContent);
    }, 220);
    return () => window.clearTimeout(timer);
  }, [bibContent]);

  const outline = useMemo(() => parseDocumentOutline(debouncedSource), [debouncedSource]);
  const bibEntries = useMemo(() => parseBibEntries(debouncedBibContent), [debouncedBibContent]);
  const stats = useMemo(() => computeDocumentStats(debouncedSource), [debouncedSource]);
  const suggestions = useMemo(
    () => getContextSuggestions(debouncedSource, cursorLine),
    [debouncedSource, cursorLine]
  );

  const isEmphAliased = useMemo(
    () => /\\let\s*\\emph\s*\\textit/.test(debouncedSource),
    [debouncedSource]
  );
  const errorCount = useMemo(
    () => diagnostics.filter((d) => d.severity === "error").length,
    [diagnostics]
  );
  const warningCount = useMemo(
    () => diagnostics.filter((d) => d.severity === "warning").length,
    [diagnostics]
  );

  const jumpToLine = useCallback((line: number) => {
    setJumpRequest((prev) => ({ line, seq: (prev?.seq ?? 0) + 1 }));
  }, []);

  const insertAtCaret = useCallback((text: string) => {
    setInsertRequest((prev) => ({ text, seq: (prev?.seq ?? 0) + 1 }));
  }, []);

  const insertInPreamble = useCallback((snippet: string) => {
    setSource((prev) => {
      if (prev.includes(snippet)) return prev;
      const idx = prev.indexOf("\\begin{document}");
      if (idx === -1) return `${snippet}\n${prev}`;
      return `${prev.slice(0, idx)}${snippet}\n${prev.slice(idx)}`;
    });
    setIsDirty(true);
  }, []);

  const toggleEmphAlias = useCallback(() => {
    setSource((prev) => {
      if (/\\let\s*\\emph\s*\\textit\s*\n?/.test(prev)) {
        return prev.replace(/\\let\s*\\emph\s*\\textit\s*\n?/g, "");
      }
      const idx = prev.indexOf("\\begin{document}");
      if (idx === -1) return `\\let\\emph\\textit\n${prev}`;
      return `${prev.slice(0, idx)}\\let\\emph\\textit\n${prev.slice(idx)}`;
    });
    setIsDirty(true);
  }, []);

  const compileNow = useCallback(
    async (
      textOverride?: string,
      bibOverride?: string,
      forceFull = false
    ) => {
      if (!isTauriRuntime()) {
        setStatusMessage("Browser preview mode — run inside Tauri to compile.");
        return;
      }
      const reqId = ++compileReqIdRef.current;
      setIsCompiling(true);
      setStatusMessage("Compiling with Tectonic...");
      try {
        const res = await invoke<CompileResult>("compile_latex", {
          source: textOverride ?? source,
          bibContent: bibOverride ?? bibContent,
          documentPath: currentFilePath,
          forceFull,
          draftMode: fastDraftMode,
        });
        // Ignore superseded runs cancelled on the Rust side when typing rapidly
        if (res.cancelled || reqId !== compileReqIdRef.current) {
          return;
        }
        setDiagnostics(res.diagnostics);
        setLogOutput(res.log_output);
        setLastDurationMs(res.duration_ms);
        if (res.success && res.has_pdf) {
          const rawPdfBuffer = await invoke<ArrayBuffer>("read_compiled_pdf");
          if (reqId !== compileReqIdRef.current) return;
          setPdfBytes(new Uint8Array(rawPdfBuffer));
          setPdfRevision(res.pdf_revision);
          setHasSynctex(res.has_synctex);
          const modeTag = res.fast_pass
            ? " (fast 1-pass)"
            : fastDraftMode
              ? " (draft)"
              : "";
          setStatusMessage(
            `Compiled cleanly in ${(res.duration_ms / 1000).toFixed(2)}s${modeTag}`
          );
        } else {
          setDrawerOpen(true);
          setDrawerTab("diagnostics");
          setStatusMessage(
            `Build failed (${res.diagnostics.filter((d) => d.severity === "error").length} error(s))`
          );
        }
      } catch (err) {
        if (reqId === compileReqIdRef.current) {
          setStatusMessage(
            err instanceof Error ? err.message : "Compilation failed."
          );
        }
      } finally {
        if (reqId === compileReqIdRef.current) {
          setIsCompiling(false);
        }
      }
    },
    [source, bibContent, currentFilePath, fastDraftMode]
  );

  // Initial startup checks: Tectonic engine, gh CLI, Custom Fonts, Release Update
  useEffect(() => {
    if (!isTauriRuntime()) return;
    void invoke<EngineInfo>("get_engine_info").then((info) => {
      setEngineInfo(info);
      if (info.available) {
        void compileNow(STARTER_TEMPLATES[1].content, "", true);
      } else {
        setStatusMessage("Tectonic engine not found on PATH or bundled resources.");
      }
    });
    void invoke<boolean>("git_detect_gh_cli").then(setGhCliAvailable);
    void invoke<ManagedFont[]>("list_fonts")
      .then(setManagedFonts)
      .catch(() => {});
    void invoke<ReleaseUpdateInfo>("check_for_update")
      .then((info) => {
        if (info.update_available) setUpdateInfo(info);
      })
      .catch(() => {});
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Debounced Auto-Compile (550ms with Rust-side process cancellation & single-pass reuse)
  useEffect(() => {
    if (!autoCompile || !isTauriRuntime() || gitSyncStatus?.state === "conflict") {
      return;
    }
    if (compileTimerRef.current) {
      window.clearTimeout(compileTimerRef.current);
    }
    compileTimerRef.current = window.setTimeout(() => {
      void compileNow(undefined, undefined, false);
    }, 550);
    return () => {
      if (compileTimerRef.current) {
        window.clearTimeout(compileTimerRef.current);
      }
    };
  }, [source, bibContent, fastDraftMode, autoCompile, compileNow, gitSyncStatus?.state]);

  // GitHub Repository Actions
  const openRepoProject = useCallback(
    async (conn: GitRepoConnection, project: AcademicProjectDescriptor) => {
      const files = await invoke<ProjectFilesPayload>("git_open_project", {
        connection: conn,
        project,
      });
      setActiveProject(project);
      setSource(files.mainTex);
      setBibContent(files.bibContent);
      setCurrentFilePath(files.mainTexPath);
      setIsDirty(false);
      setStatusMessage(`Opened project '${project.displayName}'`);
    },
    []
  );

  const handleConnectRepo = useCallback(
    async (args: {
      remoteUrl: string;
      branch: string;
      authMethod: GitRepoConnection["authMethod"];
      token: string;
      autoPushOnSave: boolean;
      includePdfsInCommits: boolean;
    }) => {
      setGitBusy(true);
      try {
        const res = await invoke<ConnectRepoResponse>("git_connect_repo", {
          remoteUrl: args.remoteUrl,
          branch: args.branch,
          authMethod: args.authMethod,
          token: args.token || null,
          autoPushOnSave: args.autoPushOnSave,
          includePdfsInCommits: args.includePdfsInCommits,
        });
        setActiveRepo(res.connection);
        localStorage.setItem(REPO_STORAGE_KEY, JSON.stringify(res.connection));
        setRepoProjects(res.manifest.projects);
        setGitSyncStatus(res.syncStatus);
        setSidebarTab("projects");
        if (res.manifest.projects.length > 0) {
          await openRepoProject(res.connection, res.manifest.projects[0]);
        } else {
          setStatusMessage(`Connected ${res.connection.owner}/${res.connection.repoName}`);
        }
      } finally {
        setGitBusy(false);
      }
    },
    [openRepoProject]
  );

  const handleCreateProject = useCallback(async () => {
    if (!activeRepo || !newProjectName.trim()) return;
    setGitBusy(true);
    try {
      const [proj, manifest, status] = await invoke<
        [AcademicProjectDescriptor, GitHubWorkspaceManifest, GitSyncStatus]
      >("git_create_project", {
        connection: activeRepo,
        displayName: newProjectName.trim(),
        mainContent: STARTER_TEMPLATES[0].content,
        bibContent: "",
      });
      setNewProjectName("");
      setRepoProjects(manifest.projects);
      setGitSyncStatus(status);
      await openRepoProject(activeRepo, proj);
    } catch (err) {
      setStatusMessage(err instanceof Error ? err.message : String(err));
    } finally {
      setGitBusy(false);
    }
  }, [activeRepo, newProjectName, openRepoProject]);

  const handleSaveAndCommitProject = useCallback(
    async (customMessage?: string, pushOverride?: boolean) => {
      if (!activeRepo || !activeProject) return;
      setGitBusy(true);
      try {
        if (
          activeRepo.includePdfsInCommits &&
          isTauriRuntime() &&
          (isDirty || !pdfBytes || fastDraftMode)
        ) {
          setStatusMessage("Compiling fresh PDF for commit...");
          const compileRes = await invoke<CompileResult>("compile_latex", {
            source,
            bibContent,
            documentPath: currentFilePath,
            forceFull: false,
            draftMode: false,
          });
          if (compileRes.success && compileRes.has_pdf) {
            const rawPdfBuffer = await invoke<ArrayBuffer>("read_compiled_pdf");
            setPdfBytes(new Uint8Array(rawPdfBuffer));
            setPdfRevision(compileRes.pdf_revision);
            setHasSynctex(compileRes.has_synctex);
          }
        }
        const res = await invoke<CommitSyncResponse>("git_save_and_commit", {
          connection: activeRepo,
          project: activeProject,
          mainTex: source,
          bibContent,
          compiledPdfBase64: null,
          customMessage: customMessage ?? null,
          pushImmediately: pushOverride ?? activeRepo.autoPushOnSave,
        });
        setRepoProjects(res.manifest.projects);
        setGitSyncStatus(res.syncStatus);
        setIsDirty(false);
        if (res.rebasedRemoteUpdates && res.reloadedMainTex != null) {
          setSource(res.reloadedMainTex);
          if (res.reloadedBibContent != null) {
            setBibContent(res.reloadedBibContent);
          }
          setStatusMessage("Committed and merged remote updates from GitHub.");
        } else {
          setStatusMessage(
            res.syncStatus.message ??
              (res.committed ? "Saved & committed to GitHub." : "No changes to commit.")
          );
        }
      } catch (err) {
        setStatusMessage(err instanceof Error ? err.message : String(err));
      } finally {
        setGitBusy(false);
      }
    },
    [
      activeRepo,
      activeProject,
      source,
      bibContent,
      isDirty,
      pdfBytes,
      fastDraftMode,
      currentFilePath,
    ]
  );

  const handleSyncRepo = useCallback(async () => {
    if (!activeRepo) return;
    setGitBusy(true);
    try {
      const [status, manifest, files] = await invoke<
        [GitSyncStatus, GitHubWorkspaceManifest, ProjectFilesPayload | null]
      >("git_sync_repo", {
        connection: activeRepo,
        activeProject,
        unsavedMainTex: isDirty ? source : null,
        unsavedBib: isDirty ? bibContent : null,
      });
      setGitSyncStatus(status);
      setRepoProjects(manifest.projects);
      if (files) {
        setSource(files.mainTex);
        setBibContent(files.bibContent);
      }
      setStatusMessage(status.message ?? "Synced with GitHub.");
    } catch (err) {
      setStatusMessage(err instanceof Error ? err.message : String(err));
    } finally {
      setGitBusy(false);
    }
  }, [activeRepo, activeProject, isDirty, source, bibContent]);

  // v0.3.4 Background GitHub Fetch (90s interval + window focus, debounced 10s)
  const checkForRemoteUpdates = useCallback(
    async (force = false) => {
      if (!isTauriRuntime() || !activeRepo || gitBusy) return;
      if (gitSyncStatus?.state === "conflict") return;
      const now = Date.now();
      if (!force && now - lastBgFetchRef.current < 10_000) return;
      lastBgFetchRef.current = now;
      try {
        const [status, fastForwarded] = await invoke<[GitSyncStatus, boolean]>(
          "git_fetch_remote_status",
          {
            connection: activeRepo,
            allowFastForward: !isDirty,
          }
        );
        setGitSyncStatus(status);
        if (fastForwarded && activeProject && !isDirty) {
          await openRepoProject(activeRepo, activeProject);
          if (status.message) setStatusMessage(status.message);
        }
      } catch {
        // Ignore transient offline background fetch errors
      }
    },
    [activeRepo, activeProject, gitBusy, gitSyncStatus?.state, isDirty, openRepoProject]
  );

  useEffect(() => {
    if (!activeRepo || !isTauriRuntime()) return;
    const interval = window.setInterval(() => {
      void checkForRemoteUpdates(false);
    }, 90_000);
    const onFocus = () => {
      void checkForRemoteUpdates(false);
    };
    window.addEventListener("focus", onFocus);
    return () => {
      window.clearInterval(interval);
      window.removeEventListener("focus", onFocus);
    };
  }, [activeRepo, checkForRemoteUpdates]);

  const handleOpenHistory = useCallback(async () => {
    if (!activeRepo || !activeProject) return;
    const commits = await invoke<GitCommitRecord[]>("git_project_history", {
      connection: activeRepo,
      project: activeProject,
    });
    setCommitHistory(commits);
    setActiveModal("history");
  }, [activeRepo, activeProject]);

  const handleRestoreCommit = useCallback(
    async (sha: string) => {
      if (!activeRepo || !activeProject) return;
      const [status, files] = await invoke<[GitSyncStatus, ProjectFilesPayload]>(
        "git_restore_commit",
        {
          connection: activeRepo,
          project: activeProject,
          commitSha: sha,
        }
      );
      setGitSyncStatus(status);
      setSource(files.mainTex);
      setBibContent(files.bibContent);
      setIsDirty(false);
      setStatusMessage(`Restored ${activeProject.displayName} to ${sha.slice(0, 7)}`);
    },
    [activeRepo, activeProject]
  );

  // Local file & PDF actions
  const handleOpenFile = useCallback(async () => {
    if (!isTauriRuntime()) return;
    const selected = await open({
      multiple: false,
      filters: [{ name: "LaTeX Document", extensions: ["tex"] }],
    });
    if (typeof selected === "string") {
      const content = await invoke<string>("read_text_file", { path: selected });
      const dir = selected.replace(/[/\\][^/\\]+$/, "");
      let loadedBib = "";
      if (dir && dir !== selected) {
        try {
          loadedBib = await invoke<string>("read_text_file", {
            path: `${dir}/references.bib`,
          });
        } catch {
          loadedBib = "";
        }
      }
      setActiveProject(null);
      setSource(content);
      setBibContent(loadedBib);
      setCurrentFilePath(selected);
      setIsDirty(false);
      setStatusMessage(`Opened ${selected}`);
    }
  }, []);

  const handleSaveFile = useCallback(
    async (forceSaveAs = false) => {
      if (!isTauriRuntime()) return;
      if (!forceSaveAs && activeRepo && activeProject) {
        await handleSaveAndCommitProject();
        return;
      }
      let targetPath = forceSaveAs ? null : currentFilePath;
      if (!targetPath) {
        const chosen = await save({
          defaultPath: "main.tex",
          filters: [{ name: "LaTeX Document", extensions: ["tex"] }],
        });
        if (!chosen) return;
        targetPath = chosen;
      }
      await invoke("write_text_file", { path: targetPath, content: source });
      const dir = targetPath.replace(/[/\\][^/\\]+$/, "");
      if (dir && dir !== targetPath && bibContent.trim()) {
        try {
          await invoke("write_text_file", {
            path: `${dir}/references.bib`,
            content: `${bibContent.trim()}\n`,
          });
        } catch {
          // ignore auxiliary bib write failure
        }
      }
      setCurrentFilePath(targetPath);
      setIsDirty(false);
      setStatusMessage(`Saved ${targetPath}`);
    },
    [activeRepo, activeProject, currentFilePath, source, bibContent, handleSaveAndCommitProject]
  );

  const handleExportPdf = useCallback(async () => {
    if (!isTauriRuntime() || !pdfBytes) return;
    const chosen = await save({
      defaultPath: "document.pdf",
      filters: [{ name: "PDF Document", extensions: ["pdf"] }],
    });
    if (!chosen) return;
    await invoke("export_compiled_pdf", { path: chosen });
    setStatusMessage(`Exported PDF to ${chosen}`);
  }, [pdfBytes]);

  const handleImportFont = useCallback(async () => {
    if (!isTauriRuntime()) return;
    const selected = await open({
      multiple: false,
      filters: [{ name: "Fonts", extensions: ["ttf", "otf", "ttc"] }],
    });
    if (typeof selected !== "string") return;
    try {
      const added = await invoke<ManagedFont>("import_font", {
        sourcePath: selected,
      });
      setManagedFonts((prev) => [...prev.filter((f) => f.id !== added.id), added]);
      setStatusMessage(`Imported font '${added.display_name}'`);
    } catch (err) {
      setStatusMessage(err instanceof Error ? err.message : String(err));
    }
  }, []);

  const handleForwardSync = useCallback(
    async (lineOverride?: number) => {
      if (!isTauriRuntime() || !hasSynctex) return;
      const box = await invoke<SyncTeXBox | null>("synctex_forward", {
        line: lineOverride ?? cursorLine,
      });
      if (!box) return;
      setHighlightBox(box);
      if (highlightTimerRef.current) {
        window.clearTimeout(highlightTimerRef.current);
      }
      highlightTimerRef.current = window.setTimeout(() => {
        setHighlightBox(null);
      }, 2400);
    },
    [hasSynctex, cursorLine]
  );

  const handleToggleAutoSyncPdfToCursor = useCallback(
    (next?: boolean) => {
      setAutoSyncPdfToCursor((prev) => {
        const resolved = next ?? !prev;
        try {
          localStorage.setItem(AUTO_SYNC_CURSOR_STORAGE_KEY, String(resolved));
        } catch {
          // ignore storage errors
        }
        return resolved;
      });
    },
    []
  );

  // Automatically jump rendered PDF preview to editor cursor line when Follow Cursor is active
  useEffect(() => {
    if (autoSyncTimerRef.current) {
      window.clearTimeout(autoSyncTimerRef.current);
      autoSyncTimerRef.current = null;
    }
    if (suppressedAutoSyncLineRef.current === cursorLine) {
      suppressedAutoSyncLineRef.current = null;
      return;
    }
    suppressedAutoSyncLineRef.current = null;
    if (!autoSyncPdfToCursor || activeEditorTarget !== "tex" || !hasSynctex) {
      return;
    }
    autoSyncTimerRef.current = window.setTimeout(() => {
      autoSyncTimerRef.current = null;
      void handleForwardSync(cursorLine);
    }, 120);
    return () => {
      if (autoSyncTimerRef.current) {
        window.clearTimeout(autoSyncTimerRef.current);
        autoSyncTimerRef.current = null;
      }
    };
  }, [cursorLine, autoSyncPdfToCursor, activeEditorTarget, hasSynctex, handleForwardSync]);

  const handleBackwardSync = useCallback(
    async (page: number, xPt: number, yPt: number) => {
      if (!isTauriRuntime() || !hasSynctex) return;
      const line = await invoke<number | null>("synctex_backward", {
        page,
        x: xPt,
        y: yPt,
      });
      if (line != null) {
        if (autoSyncTimerRef.current) {
          window.clearTimeout(autoSyncTimerRef.current);
          autoSyncTimerRef.current = null;
        }
        suppressedAutoSyncLineRef.current = line === cursorLine ? null : line;
        jumpToLine(line);
        setStatusMessage(`SyncTeX: Jumped to line ${line}`);
      }
    },
    [cursorLine, hasSynctex, jumpToLine]
  );

  // Global cross-platform keyboard shortcuts
  useEffect(() => {
    function onKeyDown(e: KeyboardEvent) {
      const mod = e.ctrlKey || e.metaKey;
      if (!mod) return;
      const key = e.key.toLowerCase();
      if (key === "s" && e.altKey && activeRepo && activeProject) {
        e.preventDefault();
        setActiveModal("custom-commit");
      } else if (key === "s") {
        e.preventDefault();
        void handleSaveFile(e.shiftKey);
      } else if (key === "o") {
        e.preventDefault();
        void handleOpenFile();
      } else if (key === "b") {
        e.preventDefault();
        void compileNow(undefined, undefined, true);
      } else if (key === "n" && e.shiftKey) {
        e.preventDefault();
        setActiveModal("wizard");
      } else if (key === "k" && e.shiftKey) {
        e.preventDefault();
        setActiveModal("citations");
      } else if (key === "g" && e.shiftKey) {
        e.preventDefault();
        if (activeRepo) void handleSyncRepo();
        else setActiveModal("github-setup");
      } else if (key === "h" && e.altKey && activeRepo && activeProject) {
        e.preventDefault();
        void handleOpenHistory();
      } else if (key === "e" && e.shiftKey && e.altKey) {
        e.preventDefault();
        setActiveModal("preflight");
      } else if (key === "j" && e.shiftKey) {
        e.preventDefault();
        void handleForwardSync();
      } else if (key === "j" && e.altKey && !e.shiftKey) {
        e.preventDefault();
        handleToggleAutoSyncPdfToCursor();
      } else if (key === "f" && !e.shiftKey) {
        e.preventDefault();
        openFindBar(e.altKey);
      } else if (key === "h" && !e.altKey && !e.shiftKey) {
        e.preventDefault();
        openFindBar(true);
      } else if (key === ";" && e.altKey) {
        e.preventDefault();
        handleToggleSpellEnabled(!spellEnabled);
      } else if ((key === ";" || key === ":") && e.shiftKey) {
        e.preventDefault();
        openSpellCheckerBar();
      }
    }
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [
    activeRepo,
    activeProject,
    handleSaveFile,
    handleOpenFile,
    compileNow,
    handleSyncRepo,
    handleOpenHistory,
    handleForwardSync,
    handleToggleAutoSyncPdfToCursor,
    openFindBar,
    openSpellCheckerBar,
    handleToggleSpellEnabled,
    spellEnabled,
  ]);

  const fileLabel = activeProject
    ? `${activeProject.displayName} (${activeProject.mainTexFile})`
    : currentFilePath
      ? currentFilePath.split(/[\\/]/).pop()
      : "Untitled.tex";
  const bibFileLabel = activeProject?.bibFile ?? "references.bib";

  return (
    <div className="app-shell">
      <header className="ribbon-shell">
        <div className="ribbon-tab-strip">
          <div className="ribbon-tabs-left">
            <div className="brand-pill">
              <span className="brand-mark">TeX</span>
              <span className="brand-name">LaTeXaP</span>
              <span className="brand-ver">v0.6.2</span>
            </div>

            {(
              [
                { id: "home", label: "Home", icon: <Home size={13} /> },
                { id: "insert", label: "Insert", icon: <Plus size={13} /> },
                { id: "design", label: "Design", icon: <Palette size={13} /> },
                {
                  id: "review",
                  label: "Review & GitHub",
                  icon: <ShieldCheck size={13} />,
                },
                {
                  id: "view",
                  label: "View",
                  icon: <LayoutPanelLeft size={13} />,
                },
              ] as const
            ).map((tab) => {
              const isActive = ribbonTab === tab.id && !ribbonCollapsed;
              return (
                <button
                  key={tab.id}
                  type="button"
                  className={`ribbon-tab-btn ${isActive ? "active" : ""}`}
                  onClick={() => {
                    if (ribbonTab === tab.id) {
                      setRibbonCollapsed((c) => !c);
                    } else {
                      setRibbonTab(tab.id);
                      setRibbonCollapsed(false);
                    }
                  }}
                >
                  {tab.icon}
                  <span>{tab.label}</span>
                </button>
              );
            })}
          </div>

          <div className="ribbon-tabs-right">
            {activeRepo && (
              <button
                type="button"
                className="hint-chip"
                style={{ border: "none", cursor: "pointer" }}
                onClick={() => {
                  setRibbonTab("review");
                  setRibbonCollapsed(false);
                }}
                title="Open Review & GitHub Ribbon Tab"
              >
                {activeRepo.repoName}
                {activeProject ? ` / ${activeProject.displayName}` : ""}
              </button>
            )}
            <button
              type="button"
              className="icon-btn"
              title={ribbonCollapsed ? "Expand Ribbon" : "Collapse Ribbon"}
              onClick={() => setRibbonCollapsed((c) => !c)}
            >
              {ribbonCollapsed ? (
                <ChevronDown size={14} />
              ) : (
                <ChevronUp size={14} />
              )}
            </button>
          </div>
        </div>

        {!ribbonCollapsed && (
          <div className="ribbon-deck scroller">
            {ribbonTab === "home" && (
              <>
                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn"
                      title="New Blank Document (Ctrl+N)"
                      onClick={() => {
                        setActiveProject(null);
                        setSource(STARTER_TEMPLATES[0].content);
                        setCurrentFilePath(null);
                        setIsDirty(false);
                      }}
                    >
                      <FilePlus2 size={17} />
                      <span>New</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      title="Open .tex File (Ctrl+O)"
                      onClick={() => void handleOpenFile()}
                    >
                      <FolderOpen size={17} />
                      <span>Open</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      title={
                        activeRepo && activeProject
                          ? "Save & Commit Project (Ctrl+S)"
                          : "Save .tex File (Ctrl+S)"
                      }
                      onClick={() => void handleSaveFile(false)}
                    >
                      <Save size={17} />
                      <span>
                        {activeRepo && activeProject ? "Save & Sync" : "Save"}
                        {isDirty ? "*" : ""}
                      </span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      disabled={!pdfBytes}
                      onClick={() => void handleExportPdf()}
                      title="Export compiled PDF"
                    >
                      <Download size={17} />
                      <span>Export PDF</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">File</div>
                </div>

                <div className="ribbon-divider" />

                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn ribbon-btn-prominent"
                      disabled={isCompiling}
                      onClick={() => void compileNow(undefined, undefined, true)}
                      title="Compile Now (Ctrl+B)"
                    >
                      <Play size={17} />
                      <span>{isCompiling ? "Building..." : "Compile"}</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${autoCompile ? "ribbon-btn-active-green" : ""}`}
                      onClick={() => setAutoCompile((v) => !v)}
                      title="Automatically compile PDF as you type"
                    >
                      <Zap size={17} />
                      <span>Auto: {autoCompile ? "ON" : "OFF"}</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${fastDraftMode ? "ribbon-btn-active-amber" : ""}`}
                      onClick={() => setFastDraftMode((v) => !v)}
                      title="Fast Draft Mode: passes [draft] to skip heavy figure rendering while typing"
                    >
                      <Gauge size={17} />
                      <span>Fast Draft</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      disabled={!hasSynctex}
                      onClick={() => void handleForwardSync()}
                      title="Forward SyncTeX (Ctrl+Shift+J)"
                    >
                      <Crosshair size={17} />
                      <span>Sync PDF</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${autoSyncPdfToCursor ? "ribbon-btn-active-green" : ""}`}
                      onClick={() => handleToggleAutoSyncPdfToCursor()}
                      title="Follow Cursor: Automatically jump the rendered PDF preview to your editor cursor position (Ctrl+Alt+J)"
                    >
                      <Crosshair size={17} />
                      <span>Follow Cursor</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">Typeset</div>
                </div>

                <div className="ribbon-divider" />

                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn"
                      title="Smart Citations & CrossRef (Ctrl+Shift+K)"
                      onClick={() => setActiveModal("citations")}
                    >
                      <BookOpen size={17} />
                      <span>Cite</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      title="Visual Tables, Charts & Figures"
                      onClick={() => setActiveModal("visual")}
                    >
                      <Table2 size={17} />
                      <span>Math &amp; Tables</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      title="Academic Paper Setup Wizard (Ctrl+Shift+N)"
                      onClick={() => setActiveModal("wizard")}
                    >
                      <Sparkles size={17} />
                      <span>Paper Wizard</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">Quick Insert</div>
                </div>

                <div className="ribbon-divider" />

                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className={`ribbon-btn ${editorBarMode === "find" ? "ribbon-btn-active" : ""}`}
                      title="Find in active editor buffer (Ctrl+F)"
                      onClick={() =>
                        editorBarMode === "find"
                          ? setEditorBarMode(null)
                          : openFindBar(false)
                      }
                    >
                      <Search size={17} />
                      <span>Find</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${editorBarMode === "findAndReplace" ? "ribbon-btn-active" : ""}`}
                      title="Find and Replace in active editor buffer (Ctrl+H)"
                      onClick={() =>
                        editorBarMode === "findAndReplace"
                          ? setEditorBarMode(null)
                          : openFindBar(true)
                      }
                    >
                      <Replace size={17} />
                      <span>Replace</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${editorBarMode === "spellCheck" ? "ribbon-btn-active" : ""}`}
                      title="Open English (UK) Spell Checker Bar (Ctrl+Shift+;)"
                      onClick={() =>
                        editorBarMode === "spellCheck"
                          ? setEditorBarMode(null)
                          : openSpellCheckerBar()
                      }
                    >
                      <SpellCheck size={17} />
                      <span>
                        Spelling (UK)
                        {spellEnabled && spellingIssues.length > 0
                          ? ` (${spellingIssues.length})`
                          : ""}
                      </span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">Editing</div>
                </div>
              </>
            )}

            {ribbonTab === "insert" && (
              <>
                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => setActiveModal("visual")}
                    >
                      <Table2 size={17} />
                      <span>Visual Tools</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() =>
                        insertAtCaret(
                          "\\begin{equation}\n  E = mc^2 \\label{eq:sample}\n\\end{equation}\n"
                        )
                      }
                    >
                      <Code2 size={17} />
                      <span>Equation</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() =>
                        insertAtCaret(
                          "\\begin{align}\n  f(x) &= (x + 1)^2 \\\\\n       &= x^2 + 2x + 1\n\\end{align}\n"
                        )
                      }
                    >
                      <Code2 size={17} />
                      <span>Aligned Math</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">Mathematics &amp; Tables</div>
                </div>

                <div className="ribbon-divider" />

                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => setActiveModal("citations")}
                    >
                      <BookOpen size={17} />
                      <span>Citations &amp; .bib</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => setActiveModal("wizard")}
                    >
                      <Sparkles size={17} />
                      <span>Paper Wizard</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => {
                        setSidebarOpen(true);
                        setSidebarTab("packages");
                      }}
                    >
                      <Package size={17} />
                      <span>Packages</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => {
                        setSidebarOpen(true);
                        setSidebarTab("snippets");
                      }}
                    >
                      <Code2 size={17} />
                      <span>Snippets</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">References &amp; Structure</div>
                </div>
              </>
            )}

            {ribbonTab === "design" && (
              <>
                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => {
                        setSidebarOpen(true);
                        setSidebarTab("fonts");
                      }}
                    >
                      <Type size={17} />
                      <span>Fonts Panel</span>
                    </button>
                    <div className="theme-picker-wrap" style={{ height: 42 }}>
                      {EDITOR_THEME_OPTIONS.find((t) => t.id === editorTheme)
                        ?.isLight ? (
                        <Sun size={14} />
                      ) : (
                        <Moon size={14} />
                      )}
                      <select
                        aria-label="Code editor theme"
                        className="theme-select"
                        value={editorTheme}
                        onChange={(e) =>
                          handleSelectEditorTheme(e.target.value as EditorThemeId)
                        }
                      >
                        <optgroup label="Light Themes">
                          {EDITOR_THEME_OPTIONS.filter((t) => t.isLight).map(
                            (themeOpt) => (
                              <option key={themeOpt.id} value={themeOpt.id}>
                                {themeOpt.label}
                              </option>
                            )
                          )}
                        </optgroup>
                        <optgroup label="Dark Themes">
                          {EDITOR_THEME_OPTIONS.filter((t) => !t.isLight).map(
                            (themeOpt) => (
                              <option key={themeOpt.id} value={themeOpt.id}>
                                {themeOpt.label}
                              </option>
                            )
                          )}
                        </optgroup>
                      </select>
                    </div>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() =>
                        setEditorFontSize((s) => Math.max(10, s - 1))
                      }
                    >
                      <Type size={14} />
                      <span>Size −</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() =>
                        setEditorFontSize((s) => Math.min(24, s + 1))
                      }
                    >
                      <Type size={18} />
                      <span>Size + ({editorFontSize}pt)</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">Typography &amp; Theme</div>
                </div>
              </>
            )}

            {ribbonTab === "review" && (
              <>
                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className={`ribbon-btn ${spellEnabled ? "ribbon-btn-active-green" : ""}`}
                      title="Toggle LaTeX-aware English (UK) Prose Spellcheck (Ctrl+Alt+;)"
                      onClick={() => handleToggleSpellEnabled(!spellEnabled)}
                    >
                      <SpellCheck size={17} />
                      <span>
                        Spellcheck (UK)
                        {spellEnabled && spellingIssues.length > 0
                          ? ` (${spellingIssues.length})`
                          : ""}
                      </span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${editorBarMode === "spellCheck" ? "ribbon-btn-active" : ""}`}
                      title="Open English (UK) Spell Checker Bar (Ctrl+Shift+;)"
                      onClick={() =>
                        editorBarMode === "spellCheck"
                          ? setEditorBarMode(null)
                          : openSpellCheckerBar()
                      }
                    >
                      <SpellCheck size={17} />
                      <span>Spelling Bar</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => setActiveModal("preflight")}
                    >
                      <PackageCheck size={17} />
                      <span>Pre-Flight &amp; .zip</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${drawerOpen ? "ribbon-btn-active" : ""}`}
                      onClick={() => setDrawerOpen((v) => !v)}
                    >
                      <Terminal size={17} />
                      <span>Diagnostics ({diagnostics.length})</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">Proofing &amp; Submission</div>
                </div>

                <div className="ribbon-divider" />

                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => setActiveModal("github-setup")}
                    >
                      <FolderGit2 size={17} />
                      <span>{activeRepo ? "Repo Settings" : "Connect Repo"}</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      disabled={!activeRepo || !activeProject}
                      onClick={() => setActiveModal("custom-commit")}
                    >
                      <GitBranch size={17} />
                      <span>Commit...</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      disabled={!activeRepo || gitBusy}
                      onClick={() => void handleSyncRepo()}
                    >
                      <RefreshCw size={17} />
                      <span>{gitBusy ? "Syncing..." : "Sync GitHub"}</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      disabled={!activeRepo || !activeProject}
                      onClick={() => void handleOpenHistory()}
                    >
                      <History size={17} />
                      <span>History</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">GitHub Version Control</div>
                </div>
              </>
            )}

            {ribbonTab === "view" && (
              <>
                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className={`ribbon-btn ${sidebarOpen ? "ribbon-btn-active" : ""}`}
                      onClick={() => setSidebarOpen((v) => !v)}
                    >
                      <LayoutPanelLeft size={17} />
                      <span>Sidebar</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${pdfPreviewOpen ? "ribbon-btn-active" : ""}`}
                      onClick={handleTogglePdfPreview}
                      title="Show or hide the Live PDF Preview pane"
                    >
                      <PanelRight size={17} />
                      <span>PDF Preview</span>
                    </button>
                    <button
                      type="button"
                      className={`ribbon-btn ${drawerOpen ? "ribbon-btn-active" : ""}`}
                      onClick={() => setDrawerOpen((v) => !v)}
                    >
                      <Terminal size={17} />
                      <span>Console</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => {
                        setSidebarOpen(true);
                        setSidebarTab("outline");
                      }}
                    >
                      <ListTree size={17} />
                      <span>Outline</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">Workspace Panels</div>
                </div>

                <div className="ribbon-divider" />

                <div className="ribbon-group">
                  <div className="ribbon-group-items">
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() =>
                        setPdfZoom((z) =>
                          Math.max(0.5, Number((z - 0.15).toFixed(2)))
                        )
                      }
                    >
                      <ZoomOut size={17} />
                      <span>Zoom Out</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() => setPdfZoom(1.15)}
                    >
                      <RotateCcw size={17} />
                      <span>Reset ({Math.round(pdfZoom * 100)}%)</span>
                    </button>
                    <button
                      type="button"
                      className="ribbon-btn"
                      onClick={() =>
                        setPdfZoom((z) =>
                          Math.min(2.5, Number((z + 0.15).toFixed(2)))
                        )
                      }
                    >
                      <ZoomIn size={17} />
                      <span>Zoom In</span>
                    </button>
                  </div>
                  <div className="ribbon-group-title">PDF Preview Zoom</div>
                </div>
              </>
            )}
          </div>
        )}
      </header>

      {/* Banners: Conflict / Remote Updates / New Release */}
      {gitSyncStatus?.state === "conflict" && (
        <div className="banner banner-warning">
          <AlertTriangle size={15} />
          <span>
            Merge conflict detected in{" "}
            {gitSyncStatus.conflictedFiles.join(", ") || "project files"}.
            Compilation is paused until resolved.
          </span>
          <button
            type="button"
            className="tb-btn tb-btn-primary"
            onClick={() => void handleSyncRepo()}
          >
            Retry Sync
          </button>
        </div>
      )}

      {gitSyncStatus &&
        gitSyncStatus.state !== "conflict" &&
        gitSyncStatus.behind > 0 && (
          <div className="banner banner-info">
            <RefreshCw size={14} />
            <span>
              GitHub has {gitSyncStatus.behind} new commit
              {gitSyncStatus.behind === 1 ? "" : "s"} on{" "}
              {activeRepo?.branch ?? "main"}.
              {isDirty ? " Pull & Sync will preserve your unsaved edits." : ""}
            </span>
            <button
              type="button"
              className="tb-btn tb-btn-primary"
              disabled={gitBusy}
              onClick={() => void handleSyncRepo()}
            >
              Pull &amp; Sync
            </button>
          </div>
        )}

      {updateInfo?.update_available && !dismissedUpdate && (
        <div className="banner banner-info">
          <Download size={14} />
          <span>
            LaTeXaP v{updateInfo.latest_version} is available (you have v
            {updateInfo.current_version}).
          </span>
          <a
            className="tb-btn tb-btn-primary"
            href={updateInfo.windows_installer_url ?? updateInfo.release_url}
            target="_blank"
            rel="noreferrer"
          >
            Download Update
          </a>
          <button
            type="button"
            className="icon-btn"
            onClick={() => setDismissedUpdate(true)}
          >
            Dismiss
          </button>
        </div>
      )}

      <div className="workspace-body">
        {sidebarOpen && (
          <aside className="sidebar">
          <div className="sidebar-tabs-6" role="tablist">
            {(
              [
                ["projects", FolderGit2, "GitHub Projects"],
                ["outline", ListTree, "Document Outline"],
                ["packages", Package, "CTAN Packages"],
                ["snippets", Code2, "Snippets"],
                ["fonts", Type, "Fonts & Typography"],
                ["templates", FileCode2, "Starter Templates"],
              ] as const
            ).map(([id, Icon, label]) => (
              <button
                key={id}
                type="button"
                role="tab"
                title={label}
                aria-label={label}
                aria-selected={sidebarTab === id}
                className={`sidebar-tab ${sidebarTab === id ? "active" : ""}`}
                onClick={() => setSidebarTab(id)}
              >
                <Icon size={15} />
              </button>
            ))}
          </div>

          <div className="sidebar-content scroller">
            {sidebarTab === "projects" && (
              <div className="sidebar-section">
                {!activeRepo ? (
                  <div className="empty-card">
                    <p>
                      Store multiple LaTeX papers in one GitHub repository with
                      instant commit &amp; background sync.
                    </p>
                    <button
                      type="button"
                      className="tb-btn tb-btn-primary"
                      onClick={() => setActiveModal("github-setup")}
                    >
                      <GitBranch size={14} />
                      <span>Connect GitHub Repo</span>
                    </button>
                  </div>
                ) : (
                  <>
                    <div className="repo-header-card">
                      <div>
                        <strong>
                          {activeRepo.owner}/{activeRepo.repoName}
                        </strong>
                        <p>
                          Branch: <code>{activeRepo.branch}</code>
                        </p>
                      </div>
                      <div className="repo-actions-row">
                        <button
                          type="button"
                          className="icon-btn"
                          title="Sync with GitHub (Ctrl+Shift+G)"
                          disabled={gitBusy}
                          onClick={() => void handleSyncRepo()}
                        >
                          <RefreshCw size={13} />
                        </button>
                        {activeProject && (
                          <>
                            <button
                              type="button"
                              className="icon-btn"
                              title="Commit with Custom Message (Ctrl+Alt+S)"
                              onClick={() => setActiveModal("custom-commit")}
                            >
                              <Save size={13} />
                            </button>
                            <button
                              type="button"
                              className="icon-btn"
                              title="Project Commit History (Ctrl+Alt+H)"
                              onClick={() => void handleOpenHistory()}
                            >
                              <History size={13} />
                            </button>
                          </>
                        )}
                      </div>
                    </div>

                    <label
                      className="checkbox-row"
                      style={{ fontSize: "11.5px", padding: "2px 4px" }}
                      title="When enabled, Save & Commit (Ctrl+S) compiles and commits projects/<slug>/main.pdf alongside main.tex"
                    >
                      <input
                        type="checkbox"
                        checked={activeRepo.includePdfsInCommits}
                        onChange={(e) => {
                          const updated: GitRepoConnection = {
                            ...activeRepo,
                            includePdfsInCommits: e.target.checked,
                          };
                          setActiveRepo(updated);
                          localStorage.setItem(
                            REPO_STORAGE_KEY,
                            JSON.stringify(updated)
                          );
                        }}
                      />
                      <span>Include compiled PDF (main.pdf) in commits</span>
                    </label>

                    <div className="inline-add-row">
                      <input
                        type="text"
                        placeholder="New project name..."
                        value={newProjectName}
                        onChange={(e) => setNewProjectName(e.target.value)}
                        onKeyDown={(e) => {
                          if (e.key === "Enter") void handleCreateProject();
                        }}
                      />
                      <button
                        type="button"
                        className="icon-btn"
                        disabled={gitBusy || !newProjectName.trim()}
                        onClick={() => void handleCreateProject()}
                        title="Create Project"
                      >
                        <Plus size={14} />
                      </button>
                    </div>

                    <ul className="outline-list">
                      {repoProjects.map((proj) => (
                        <li key={proj.slug}>
                          <button
                            type="button"
                            className={`outline-item ${activeProject?.slug === proj.slug ? "active-project" : ""}`}
                            onClick={() => void openRepoProject(activeRepo, proj)}
                          >
                            <span className="outline-title">{proj.displayName}</span>
                            <span className="outline-line">{proj.slug}</span>
                          </button>
                        </li>
                      ))}
                    </ul>

                    <button
                      type="button"
                      className="tb-btn"
                      onClick={() => setActiveModal("github-setup")}
                    >
                      Switch Repository...
                    </button>
                  </>
                )}
              </div>
            )}

            {sidebarTab === "outline" &&
              (outline.length === 0 ? (
                <p className="sidebar-empty">
                  No sections or <code>expl3</code> macros yet.
                </p>
              ) : (
                <ul className="outline-list">
                  {outline.map((item) => (
                    <li key={item.id}>
                      <button
                        type="button"
                        className={`outline-item outline-${item.kind}`}
                        onClick={() => {
                          jumpToLine(item.line);
                          void handleForwardSync(item.line);
                        }}
                      >
                        <span className="outline-title">{item.title}</span>
                        <span className="outline-line">L{item.line}</span>
                      </button>
                    </li>
                  ))}
                </ul>
              ))}

            {sidebarTab === "packages" && (
              <div className="template-list">
                {CTAN_PACKAGES.map((pkg) => (
                  <button
                    key={pkg.name}
                    type="button"
                    className="template-card"
                    onClick={() => {
                      insertInPreamble(pkg.snippet);
                      setStatusMessage(`Added \\usepackage{${pkg.name}}`);
                    }}
                  >
                    <div className="template-card-header">
                      <strong>{pkg.name}</strong>
                      <span className="template-badge">{pkg.category}</span>
                    </div>
                    <p>{pkg.summary}</p>
                  </button>
                ))}
              </div>
            )}

            {sidebarTab === "snippets" && (
              <div className="template-list">
                {CODE_SNIPPETS.map((sn) => (
                  <button
                    key={sn.id}
                    type="button"
                    className="template-card"
                    onClick={() => insertAtCaret(sn.code)}
                  >
                    <div className="template-card-header">
                      <strong>{sn.title}</strong>
                      <span className="template-badge">{sn.category}</span>
                    </div>
                    <p>
                      <code>{sn.code.split("\n")[0]}</code>
                    </p>
                  </button>
                ))}
              </div>
            )}

            {sidebarTab === "fonts" && (
              <div className="sidebar-section">
                <div className="repo-header-card">
                  <div>
                    <strong>Command Aliases</strong>
                    <p>Force \emph&#123;...&#125; to render as \textit</p>
                  </div>
                  <button
                    type="button"
                    className={`tb-btn ${isEmphAliased ? "tb-btn-active-green" : ""}`}
                    onClick={toggleEmphAlias}
                  >
                    {isEmphAliased ? "Active" : "Add"}
                  </button>
                </div>

                <div className="repo-header-card">
                  <div>
                    <strong>Editor Theme</strong>
                    <p>
                      {EDITOR_THEME_OPTIONS.find((t) => t.id === editorTheme)
                        ?.label ?? "Studio Dark"}
                    </p>
                  </div>
                  <select
                    aria-label="Sidebar editor theme selector"
                    className="theme-select"
                    value={editorTheme}
                    onChange={(e) =>
                      handleSelectEditorTheme(e.target.value as EditorThemeId)
                    }
                  >
                    {EDITOR_THEME_OPTIONS.map((t) => (
                      <option key={t.id} value={t.id}>
                        {t.label}
                      </option>
                    ))}
                  </select>
                </div>

                <div className="repo-header-card">
                  <div>
                    <strong>Editor Font Size</strong>
                    <p>{editorFontSize} px</p>
                  </div>
                  <div className="repo-actions-row">
                    <button
                      type="button"
                      className="icon-btn"
                      onClick={() =>
                        setEditorFontSize((s) => Math.max(10, s - 1))
                      }
                    >
                      A-
                    </button>
                    <button
                      type="button"
                      className="icon-btn"
                      onClick={() =>
                        setEditorFontSize((s) => Math.min(24, s + 1))
                      }
                    >
                      A+
                    </button>
                  </div>
                </div>

                <div className="sidebar-subhead">
                  <span>Custom Fonts ({managedFonts.length})</span>
                  <button
                    type="button"
                    className="icon-btn"
                    onClick={() => void handleImportFont()}
                  >
                    + Import
                  </button>
                </div>
                {managedFonts.map((font) => (
                  <div key={font.id} className="item-card">
                    <div>
                      <strong>{font.display_name}</strong>
                      <p>{font.file_name}</p>
                    </div>
                    <div className="repo-actions-row">
                      <button
                        type="button"
                        className="icon-btn"
                        title="Apply as Main Font (fontspec)"
                        onClick={() =>
                          insertInPreamble(
                            `\\usepackage{fontspec}\n\\setmainfont{${font.file_name}}`
                          )
                        }
                      >
                        Use
                      </button>
                      <button
                        type="button"
                        className="icon-btn"
                        title="Remove Font"
                        onClick={async () => {
                          await invoke("remove_font", {
                            fileName: font.file_name,
                          });
                          setManagedFonts((prev) =>
                            prev.filter((f) => f.id !== font.id)
                          );
                        }}
                      >
                        <Trash2 size={12} />
                      </button>
                    </div>
                  </div>
                ))}

                <div className="sidebar-subhead">
                  <span>CTAN Font Presets</span>
                </div>
                {CTAN_FONT_PRESETS.map((preset) => (
                  <button
                    key={preset.name}
                    type="button"
                    className="template-card"
                    onClick={() => insertInPreamble(preset.snippet)}
                  >
                    <strong>{preset.name}</strong>
                    <p>
                      <code>{preset.snippet.split("\n")[0]}</code>
                    </p>
                  </button>
                ))}
              </div>
            )}

            {sidebarTab === "templates" && (
              <div className="template-list">
                {STARTER_TEMPLATES.map((tpl) => (
                  <button
                    key={tpl.id}
                    type="button"
                    className="template-card"
                    onClick={() => {
                      setActiveProject(null);
                      setSource(tpl.content);
                      setCurrentFilePath(null);
                      setIsDirty(false);
                      setStatusMessage(`Loaded template: ${tpl.name}`);
                    }}
                  >
                    <div className="template-card-header">
                      <strong>{tpl.name}</strong>
                      <span className="template-badge">{tpl.category}</span>
                    </div>
                    <p>{tpl.subtitle}</p>
                  </button>
                ))}
              </div>
            )}
          </div>
          </aside>
        )}

        <main className="split-workspace">
          <div className={`panes-row ${pdfPreviewOpen ? "" : "panes-row-single"}`}>
            <section className="editor-pane">
              <div className="pane-header">
                <div className="toolbar-group" style={{ gap: 6 }}>
                  <button
                    type="button"
                    className={`tb-btn ${activeEditorTarget === "tex" ? "tb-btn-primary" : ""}`}
                    onClick={() => setActiveEditorTarget("tex")}
                    title={`Edit ${fileLabel}`}
                  >
                    <FileCode2 size={13} />
                    <span>{fileLabel}</span>
                  </button>
                  <button
                    type="button"
                    className={`tb-btn ${activeEditorTarget === "bib" ? "tb-btn-primary" : ""}`}
                    onClick={() => setActiveEditorTarget("bib")}
                    title={`Edit ${bibFileLabel}`}
                  >
                    <BookOpen size={13} />
                    <span>
                      {bibFileLabel} ({bibEntries.length})
                    </span>
                  </button>
                  {isDirty && (
                    <span className="pane-title" style={{ opacity: 0.75 }}>
                      • Modified
                    </span>
                  )}
                </div>
                <div className="pane-actions">
                  <button
                    type="button"
                    className={`pane-chip-btn ${
                      editorBarMode === "find" || editorBarMode === "findAndReplace"
                        ? "is-active"
                        : ""
                    }`}
                    title="Find & Replace in Editor (Ctrl+F / Ctrl+H)"
                    onClick={() =>
                      editorBarMode === "find" || editorBarMode === "findAndReplace"
                        ? setEditorBarMode(null)
                        : openFindBar(false)
                    }
                  >
                    <Search size={11} aria-hidden="true" />
                    <span>
                      {(editorBarMode === "find" ||
                        editorBarMode === "findAndReplace") &&
                      findResult.matches.length > 0
                        ? `Find (${findResult.matches.length})`
                        : "Find"}
                    </span>
                  </button>

                  {activeEditorTarget === "tex" && (
                    <button
                      type="button"
                      className={`pane-chip-btn ${
                        editorBarMode === "spellCheck"
                          ? "is-active"
                          : spellEnabled && spellingIssues.length > 0
                            ? "is-warn"
                            : ""
                      }`}
                      title="English (UK) Prose Spell Checker — click to inspect suggestions & custom dictionary"
                      onClick={() =>
                        editorBarMode === "spellCheck"
                          ? setEditorBarMode(null)
                          : openSpellCheckerBar()
                      }
                    >
                      <SpellCheck size={11} aria-hidden="true" />
                      <span>
                        {!spellEnabled
                          ? "EN-GB Off"
                          : spellingIssues.length > 0
                            ? `EN-GB • ${spellingIssues.length}`
                            : "EN-GB ✓"}
                      </span>
                    </button>
                  )}

                  <span className="hint-chip">Ln {cursorLine}</span>
                </div>
              </div>

              <EditorFindSpellBar
                mode={editorBarMode}
                bufferLabel={
                  activeEditorTarget === "bib"
                    ? bibFileLabel
                    : (fileLabel ?? "Untitled.tex")
                }
                findQuery={findQuery}
                replaceQuery={replaceQuery}
                findOptions={findOptions}
                findMatches={findResult.matches}
                activeFindIndex={activeFindIndex}
                findError={findResult.error}
                findStatus={findStatus}
                focusFindSeq={focusFindSeq}
                onChangeMode={(m) => {
                  setFindStatus(null);
                  if (m === "spellCheck") {
                    openSpellCheckerBar();
                  } else {
                    setEditorBarMode(m);
                  }
                }}
                onChangeFindQuery={(q) => {
                  setFindStatus(null);
                  setFindQuery(q);
                }}
                onChangeReplaceQuery={setReplaceQuery}
                onChangeFindOptions={(opts) => {
                  setFindStatus(null);
                  setFindOptions(opts);
                }}
                onFindNext={handleFindNext}
                onFindPrev={handleFindPrev}
                onReplaceCurrent={handleReplaceCurrent}
                onReplaceAll={handleReplaceAll}
                spellEnabled={spellEnabled}
                spellLanguage={spellLanguage}
                spellingIssues={spellingIssues}
                activeSpellingIndex={activeSpellingIndex}
                learnedWords={learnedWords}
                ignoredWords={ignoredWords}
                onToggleSpellEnabled={handleToggleSpellEnabled}
                onChangeSpellLanguage={handleChangeSpellLanguage}
                onSpellNext={handleSpellNext}
                onSpellPrev={handleSpellPrev}
                onFocusSpellingIssue={(issue) =>
                  focusEditorRange(issue.from, issue.to)
                }
                onApplySpellingFix={handleApplySpellingFix}
                onReplaceAllSpellingWord={handleReplaceAllSpellingWord}
                onIgnoreWord={handleIgnoreWord}
                onUnignoreWord={handleUnignoreWord}
                onLearnWord={handleLearnWord}
                onUnlearnWord={handleUnlearnWord}
              />

              <LaTeXEditor
                value={activeEditorTarget === "bib" ? bibContent : source}
                onChange={(next) => {
                  if (activeEditorTarget === "bib") {
                    setBibContent(next);
                  } else {
                    setSource(next);
                  }
                  setIsDirty(true);
                }}
                diagnostics={activeEditorTarget === "bib" ? [] : diagnostics}
                theme={editorTheme}
                fontSize={editorFontSize}
                jumpRequest={jumpRequest}
                insertRequest={insertRequest}
                replaceRequest={replaceRequest}
                focusRangeRequest={focusRangeRequest}
                findMatches={
                  editorBarMode === "find" || editorBarMode === "findAndReplace"
                    ? findResult.matches
                    : []
                }
                activeFindIndex={
                  editorBarMode === "find" || editorBarMode === "findAndReplace"
                    ? activeFindIndex
                    : null
                }
                spellingIssues={
                  activeEditorTarget === "tex" && spellEnabled
                    ? spellingIssues
                    : []
                }
                activeSpellingRange={
                  activeEditorTarget === "tex" &&
                  editorBarMode === "spellCheck" &&
                  activeSpellingIndex != null &&
                  spellingIssues[activeSpellingIndex]
                    ? {
                        from: spellingIssues[activeSpellingIndex].from,
                        to: spellingIssues[activeSpellingIndex].to,
                      }
                    : null
                }
                onCursorLineChange={setCursorLine}
                onSelectionChange={(selText, offset) => {
                  editorSelectionRef.current = { text: selText, offset };
                }}
                onOpenFindBar={openFindBar}
                onFindNext={handleFindNext}
                onFindPrev={handleFindPrev}
                onApplySpellingFix={handleApplySpellingFix}
                onReplaceAllSpellingWord={handleReplaceAllSpellingWord}
                onIgnoreSpellingWord={handleIgnoreWord}
                onLearnSpellingWord={handleLearnWord}
                onPasteImage={(payload) => setPastedClipboardImage(payload)}
              />
            </section>

            {pdfPreviewOpen && (
              <section className="preview-pane-wrap">
                <PdfPreview
                  pdfBytes={pdfBytes}
                  pdfRevision={pdfRevision}
                  isCompiling={isCompiling}
                  fastDraftMode={fastDraftMode}
                  zoom={pdfZoom}
                  highlightBox={highlightBox}
                  autoSyncCursor={autoSyncPdfToCursor}
                  onToggleAutoSyncCursor={() => handleToggleAutoSyncPdfToCursor()}
                  onBackwardSync={handleBackwardSync}
                />
              </section>
            )}
          </div>

          {drawerOpen && (
            <section className="console-drawer">
              <div className="drawer-header">
                <div className="drawer-tabs">
                  <button
                    type="button"
                    className={drawerTab === "diagnostics" ? "active" : ""}
                    onClick={() => setDrawerTab("diagnostics")}
                  >
                    Diagnostics ({diagnostics.length})
                  </button>
                  <button
                    type="button"
                    className={drawerTab === "suggestions" ? "active" : ""}
                    onClick={() => setDrawerTab("suggestions")}
                  >
                    <Lightbulb size={12} /> Context Suggestions
                  </button>
                  <button
                    type="button"
                    className={drawerTab === "log" ? "active" : ""}
                    onClick={() => setDrawerTab("log")}
                  >
                    Full TeX Transcript
                  </button>
                </div>
                <button
                  type="button"
                  className="icon-btn"
                  onClick={() => setDrawerOpen(false)}
                >
                  Hide
                </button>
              </div>
              <div className="drawer-body scroller">
                {drawerTab === "diagnostics" &&
                  (diagnostics.length === 0 ? (
                    <p className="sidebar-empty">No errors or warnings.</p>
                  ) : (
                    <ul className="diag-list">
                      {diagnostics.map((d, idx) => {
                        const friendly = demystifyError(d);
                        return (
                          <li key={`${d.line ?? 0}-${idx}`}>
                            <div className={`diag-card diag-${d.severity}`}>
                              <button
                                type="button"
                                className="diag-row-plain"
                                onClick={() => {
                                  if (d.line != null) jumpToLine(d.line);
                                }}
                              >
                                {d.severity === "error" ? (
                                  <AlertCircle size={14} />
                                ) : (
                                  <AlertTriangle size={14} />
                                )}
                                <span className="diag-line">
                                  {d.line != null ? `Line ${d.line}` : "Build"}
                                </span>
                                <span className="diag-msg">{d.message}</span>
                              </button>
                              {friendly && (
                                <div className="demystifier-row">
                                  <span>
                                    <strong>{friendly.title}:</strong>{" "}
                                    {friendly.explanation}
                                  </span>
                                  {friendly.fixPackage && (
                                    <button
                                      type="button"
                                      className="icon-btn"
                                      onClick={() =>
                                        insertInPreamble(friendly.fixPackage!)
                                      }
                                    >
                                      {friendly.fixLabel}
                                    </button>
                                  )}
                                </div>
                              )}
                            </div>
                          </li>
                        );
                      })}
                    </ul>
                  ))}

                {drawerTab === "suggestions" && (
                  <div className="card-list">
                    {suggestions.map((s) => (
                      <div key={s.title} className="item-card">
                        <div>
                          <strong>{s.title}</strong>
                          <p>{s.detail}</p>
                        </div>
                        <button
                          type="button"
                          className="tb-btn"
                          onClick={() => insertAtCaret(s.snippet)}
                        >
                          Insert
                        </button>
                      </div>
                    ))}
                  </div>
                )}

                {drawerTab === "log" && (
                  <pre className="tex-log">
                    {logOutput || "No TeX transcript available yet."}
                  </pre>
                )}
              </div>
            </section>
          )}
        </main>
      </div>

      <footer className="status-bar">
        <div className="status-left">
          <button
            type="button"
            className="status-chip"
            onClick={() => setDrawerOpen((v) => !v)}
          >
            <Terminal size={13} />
            <span>
              {errorCount} Errors • {warningCount} Warnings
            </span>
          </button>
          <span className="status-text">{statusMessage}</span>
        </div>
        <div className="status-right">
          <span>
            {stats.proseWords} words
            {stats.abstractWords > 0 ? ` (Abstract: ${stats.abstractWords})` : ""}
          </span>
          {lastDurationMs != null && (
            <span>{(lastDurationMs / 1000).toFixed(2)}s</span>
          )}
          <span title={engineInfo?.path ?? "Embedded Tectonic"}>
            {engineInfo?.available ? "Tectonic" : "Checking..."}
          </span>
          <div className="status-zoom-controls">
            <button
              type="button"
              className="status-zoom-btn"
              aria-label="Zoom out PDF"
              onClick={() =>
                setPdfZoom((z) => Math.max(0.5, Number((z - 0.15).toFixed(2))))
              }
            >
              −
            </button>
            <button
              type="button"
              className="status-zoom-label"
              title="Reset PDF zoom"
              onClick={() => setPdfZoom(1.15)}
            >
              {Math.round(pdfZoom * 100)}%
            </button>
            <button
              type="button"
              className="status-zoom-btn"
              aria-label="Zoom in PDF"
              onClick={() =>
                setPdfZoom((z) => Math.min(2.5, Number((z + 0.15).toFixed(2))))
              }
            >
              +
            </button>
          </div>
        </div>
      </footer>

      {activeModal === "wizard" && (
        <PaperWizardModal
          onClose={() => setActiveModal(null)}
          onApply={(doc) => {
            setActiveProject(null);
            setSource(doc);
            setCurrentFilePath(null);
            setIsDirty(true);
            setStatusMessage("Generated new academic paper from wizard.");
          }}
        />
      )}

      {activeModal === "citations" && (
        <CitationPickerModal
          bibContent={bibContent}
          onUpdateBib={(next) => {
            setBibContent(next);
            setIsDirty(true);
          }}
          onInsertCitation={(citeTex) => {
            setActiveEditorTarget("tex");
            insertAtCaret(citeTex);
          }}
          onOpenRawBibInEditor={() => setActiveEditorTarget("bib")}
          onClose={() => setActiveModal(null)}
        />
      )}

      {activeModal === "visual" && (
        <VisualToolsModal
          documentPath={currentFilePath}
          onInsertSnippet={insertAtCaret}
          onClose={() => setActiveModal(null)}
        />
      )}

      {pastedClipboardImage && (
        <ClipboardFigurePopover
          image={pastedClipboardImage}
          documentPath={currentFilePath}
          onInsertSnippet={(snippet) => {
            insertInPreamble("\\usepackage{graphicx}");
            insertAtCaret(snippet);
            setStatusMessage("Inserted clipboard figure at cursor.");
          }}
          onClose={() => setPastedClipboardImage(null)}
        />
      )}

      {activeModal === "preflight" && (
        <PreflightExportModal
          source={source}
          bibContent={bibContent}
          documentPath={currentFilePath}
          onClose={() => setActiveModal(null)}
        />
      )}

      {activeModal === "github-setup" && (
        <GitHubSetupModal
          ghCliAvailable={ghCliAvailable}
          onConnect={handleConnectRepo}
          onClose={() => setActiveModal(null)}
        />
      )}

      {activeModal === "custom-commit" && activeRepo && activeProject && (
        <CustomCommitModal
          projectName={activeProject.displayName}
          defaultPush={activeRepo.autoPushOnSave}
          onCommit={(msg, push) => handleSaveAndCommitProject(msg, push)}
          onClose={() => setActiveModal(null)}
        />
      )}

      {activeModal === "history" && activeProject && (
        <ProjectHistoryModal
          projectName={activeProject.displayName}
          commits={commitHistory}
          onRestore={handleRestoreCommit}
          onClose={() => setActiveModal(null)}
        />
      )}
    </div>
  );
}
