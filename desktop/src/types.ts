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
