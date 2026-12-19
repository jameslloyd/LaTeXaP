export type DiagnosticSeverity = "error" | "warning";

export type EditorThemeId =
  | "studioLight"
  | "solarizedLight"
  | "sepiaPaper"
  | "studioDark"
  | "dracula"
  | "monokai"
  | "nord"
  | "solarizedDark";

export interface EditorThemeOption {
  id: EditorThemeId;
  label: string;
  isLight: boolean;
  swatchBg: string;
  swatchAccent: string;
}

export const EDITOR_THEME_OPTIONS: EditorThemeOption[] = [
  {
    id: "studioLight",
    label: "Studio Light",
    isLight: true,
    swatchBg: "#ffffff",
    swatchAccent: "#6b21bd",
  },
  {
    id: "solarizedLight",
    label: "Solarized Light",
    isLight: true,
    swatchBg: "#fdf6e3",
    swatchAccent: "#268bd2",
  },
  {
    id: "sepiaPaper",
    label: "Sepia Paper",
    isLight: true,
    swatchBg: "#faf4e8",
    swatchAccent: "#7a2e0e",
  },
  {
    id: "studioDark",
    label: "Studio Dark",
    isLight: false,
    swatchBg: "#131722",
    swatchAccent: "#4db6ac",
  },
  {
    id: "dracula",
    label: "Dracula",
    isLight: false,
    swatchBg: "#282a36",
    swatchAccent: "#ff79c6",
  },
  {
    id: "monokai",
    label: "Monokai Pro",
    isLight: false,
    swatchBg: "#272822",
    swatchAccent: "#a6e22e",
  },
  {
    id: "nord",
    label: "Nord",
    isLight: false,
    swatchBg: "#2e3440",
    swatchAccent: "#88c0d0",
  },
  {
    id: "solarizedDark",
    label: "Solarized Dark",
    isLight: false,
    swatchBg: "#002b36",
    swatchAccent: "#2aa198",
  },
];

export interface LaTeXDiagnostic {
  severity: DiagnosticSeverity;
  line: number | null;
  message: string;
}

export interface SyncTeXBox {
  page: number;
  line: number;
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface SyncTeXIndex {
  boxes: SyncTeXBox[];
}

export interface CompileResult {
  success: boolean;
  cancelled: boolean;
  pdf_revision: number;
  has_pdf: boolean;
  has_synctex: boolean;
  fast_pass: boolean;
  log_output: string;
  diagnostics: LaTeXDiagnostic[];
  duration_ms: number;
  engine_path: string | null;
}

export interface EngineInfo {
  available: boolean;
  path: string | null;
  platform: string;
}

export interface StarterTemplate {
  id: string;
  name: string;
  subtitle: string;
  category: string;
  content: string;
}

export interface OutlineItem {
  id: string;
  title: string;
  kind: "section" | "subsection" | "subsubsection" | "macro";
  line: number;
}

export interface CTANPackage {
  name: string;
  category: string;
  summary: string;
  snippet: string;
}

export interface CodeSnippet {
  id: string;
  title: string;
  category: string;
  code: string;
}

export interface ManagedFont {
  id: string;
  display_name: string;
  file_name: string;
  path: string;
  size_bytes: number;
}

export interface BibEntry {
  key: string;
  entryType: string;
  title: string;
  author: string;
  year: string;
  venue?: string;
  doi?: string;
}

export interface PreflightFinding {
  id: string;
  severity: "error" | "warning" | "info";
  title: string;
  detail: string;
  line?: number;
}

export interface DemystifiedError {
  title: string;
  explanation: string;
  fixLabel?: string;
  fixPackage?: string;
}

export interface ContextSuggestion {
  title: string;
  detail: string;
  snippet: string;
}

export interface RubricTargets {
  targetProseWords: number;
  maxPageCount: number;
  maxAbstractWords: number;
}

export interface AcademicProjectDescriptor {
  id: string;
  slug: string;
  displayName: string;
  relativePath: string;
  mainTexFile: string;
  bibFile: string;
  updatedAt: string;
}

export interface GitHubWorkspaceManifest {
  schemaVersion: number;
  repoFullName: string;
  defaultBranch: string;
  projects: AcademicProjectDescriptor[];
}

export interface GitRepoConnection {
  id: string;
  owner: string;
  repoName: string;
  remoteUrl: string;
  branch: string;
  authMethod: "personalAccessToken" | "sshKey" | "ghCLI";
  localFolderName: string;
  autoPushOnSave: boolean;
  includePdfsInCommits: boolean;
}

export interface GitSyncStatus {
  state: "idle" | "offlinePendingPush" | "conflict" | "failed";
  ahead: number;
  behind: number;
  conflictedFiles: string[];
  message?: string | null;
}

export interface GitCommitRecord {
  id: string;
  shortHash: string;
  message: string;
  authorName: string;
  date: string;
}

export interface ConnectRepoResponse {
  connection: GitRepoConnection;
  repoPath: string;
  manifest: GitHubWorkspaceManifest;
  syncStatus: GitSyncStatus;
}

export interface ProjectFilesPayload {
  mainTex: string;
  bibContent: string;
  projectDir: string;
  mainTexPath: string;
}

export interface CommitSyncResponse {
  committed: boolean;
  syncStatus: GitSyncStatus;
  manifest: GitHubWorkspaceManifest;
  reloadedMainTex: string | null;
  reloadedBibContent: string | null;
  rebasedRemoteUpdates: boolean;
}

export interface ReleaseUpdateInfo {
  current_version: string;
  latest_version: string;
  update_available: boolean;
  release_url: string;
  windows_installer_url: string | null;
  release_notes: string;
}

export interface ExportBundleResult {
  zip_path: string;
  included_files: string[];
  warnings: string[];
}

export type SpellCheckLanguageId = "en_GB";

export interface SpellCheckLanguageOption {
  id: SpellCheckLanguageId;
  displayName: string;
  shortBadge: string;
}

export const SPELLCHECK_LANGUAGES: SpellCheckLanguageOption[] = [
  {
    id: "en_GB",
    displayName: "English (UK)",
    shortBadge: "EN-GB",
  },
];

export type EditorBarMode = "find" | "findAndReplace" | "spellCheck" | null;

export interface EditorFindOptions {
  caseSensitive: boolean;
  wholeWord: boolean;
  useRegex: boolean;
}

export interface EditorFindMatch {
  index: number;
  line: number;
  from: number;
  to: number;
  matchedText: string;
}

export interface EditorReplacementItem {
  from: number;
  to: number;
  insert: string;
}

export interface SpellingIssue {
  id: string;
  word: string;
  line: number;
  from: number;
  to: number;
  suggestions: string[];
  language: SpellCheckLanguageId;
}
