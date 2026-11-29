export type DiagnosticSeverity = "error" | "warning";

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
  pdf_base64: string | null;
  log_output: string;
  diagnostics: LaTeXDiagnostic[];
  synctex: SyncTeXIndex;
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
