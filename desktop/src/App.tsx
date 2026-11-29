import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import { open, save } from "@tauri-apps/plugin-dialog";
import {
  AlertCircle,
  AlertTriangle,
  Crosshair,
  Download,
  FileCode2,
  FilePlus2,
  FolderOpen,
  ListTree,
  Moon,
  Play,
  Save,
  Sun,
  Terminal,
  Zap,
} from "lucide-react";
import { LaTeXEditor } from "./components/LaTeXEditor";
import { PdfPreview } from "./components/PdfPreview";
import { STARTER_TEMPLATES } from "./templates";
import { parseDocumentOutline } from "./utils/outline";
import type {
  CompileResult,
  EngineInfo,
  LaTeXDiagnostic,
  SyncTeXBox,
  SyncTeXIndex,
} from "./types";

const isTauriRuntime = () =>
  typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

export default function App() {
  const [source, setSource] = useState<string>(STARTER_TEMPLATES[1].content);
  const [currentFilePath, setCurrentFilePath] = useState<string | null>(null);
  const [isDirty, setIsDirty] = useState<boolean>(false);

  const [sidebarTab, setSidebarTab] = useState<"outline" | "templates">("outline");
  const [editorTheme, setEditorTheme] = useState<"light" | "dark">("dark");
  const [autoCompile, setAutoCompile] = useState<boolean>(true);
  const [drawerOpen, setDrawerOpen] = useState<boolean>(false);
  const [drawerTab, setDrawerTab] = useState<"diagnostics" | "log">("diagnostics");

  const [engineInfo, setEngineInfo] = useState<EngineInfo | null>(null);
  const [isCompiling, setIsCompiling] = useState<boolean>(false);
  const [pdfBase64, setPdfBase64] = useState<string | null>(null);
  const [diagnostics, setDiagnostics] = useState<LaTeXDiagnostic[]>([]);
  const [logOutput, setLogOutput] = useState<string>("");
  const [synctex, setSynctex] = useState<SyncTeXIndex>({ boxes: [] });
  const [lastDurationMs, setLastDurationMs] = useState<number | null>(null);
  const [statusMessage, setStatusMessage] = useState<string>("Ready");

  const [cursorLine, setCursorLine] = useState<number>(1);
  const [jumpRequest, setJumpRequest] = useState<{ line: number; seq: number } | null>(
    null
  );
  const [highlightBox, setHighlightBox] = useState<SyncTeXBox | null>(null);

  const compileTimerRef = useRef<number | null>(null);
  const highlightTimerRef = useRef<number | null>(null);

  const outline = useMemo(() => parseDocumentOutline(source), [source]);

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

  const compileNow = useCallback(
    async (textOverride?: string) => {
      if (!isTauriRuntime()) {
        setStatusMessage("Browser preview mode — run inside Tauri to compile with Tectonic.");
        return;
      }
      setIsCompiling(true);
      setStatusMessage("Compiling with Tectonic...");
      try {
        const res = await invoke<CompileResult>("compile_latex", {
          source: textOverride ?? source,
          documentPath: currentFilePath,
        });
        setDiagnostics(res.diagnostics);
        setLogOutput(res.log_output);
        setLastDurationMs(res.duration_ms);
        if (res.success && res.pdf_base64) {
          setPdfBase64(res.pdf_base64);
          setSynctex(res.synctex);
          setStatusMessage(`Compiled cleanly in ${(res.duration_ms / 1000).toFixed(2)}s`);
        } else {
          setDrawerOpen(true);
          setDrawerTab("diagnostics");
          setStatusMessage(
            `Build failed (${res.diagnostics.filter((d) => d.severity === "error").length} error(s))`
          );
        }
      } catch (err) {
        setStatusMessage(
          err instanceof Error ? err.message : "Compilation failed."
        );
      } finally {
        setIsCompiling(false);
      }
    },
    [source, currentFilePath]
  );

  // Detect engine & trigger initial compile on launch
  useEffect(() => {
    if (!isTauriRuntime()) return;
    void invoke<EngineInfo>("get_engine_info").then((info) => {
      setEngineInfo(info);
      if (info.available) {
        void compileNow(STARTER_TEMPLATES[1].content);
      } else {
        setStatusMessage("Tectonic engine not found on PATH or bundled resources.");
      }
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Debounced Auto-Compile
  useEffect(() => {
    if (!autoCompile || !isTauriRuntime()) return;
    if (compileTimerRef.current) {
      window.clearTimeout(compileTimerRef.current);
    }
    compileTimerRef.current = window.setTimeout(() => {
      void compileNow();
    }, 900);
    return () => {
      if (compileTimerRef.current) {
        window.clearTimeout(compileTimerRef.current);
      }
    };
  }, [source, autoCompile, compileNow]);

  const handleOpenFile = useCallback(async () => {
    if (!isTauriRuntime()) return;
    const selected = await open({
      multiple: false,
      filters: [{ name: "LaTeX Document", extensions: ["tex"] }],
    });
    if (typeof selected === "string") {
      const content = await invoke<string>("read_text_file", { path: selected });
      setSource(content);
      setCurrentFilePath(selected);
      setIsDirty(false);
      setStatusMessage(`Opened ${selected}`);
    }
  }, []);

  const handleSaveFile = useCallback(
    async (forceSaveAs = false) => {
      if (!isTauriRuntime()) return;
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
      setCurrentFilePath(targetPath);
      setIsDirty(false);
      setStatusMessage(`Saved ${targetPath}`);
    },
    [currentFilePath, source]
  );

  const handleExportPdf = useCallback(async () => {
    if (!isTauriRuntime() || !pdfBase64) return;
    const chosen = await save({
      defaultPath: "document.pdf",
      filters: [{ name: "PDF Document", extensions: ["pdf"] }],
    });
    if (!chosen) return;
    await invoke("export_pdf_bytes", { path: chosen, pdfBase64 });
    setStatusMessage(`Exported PDF to ${chosen}`);
  }, [pdfBase64]);

  const handleForwardSync = useCallback(
    async (lineOverride?: number) => {
      if (!isTauriRuntime() || synctex.boxes.length === 0) return;
      const box = await invoke<SyncTeXBox | null>("synctex_forward", {
        index: synctex,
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
    [synctex, cursorLine]
  );

  const handleBackwardSync = useCallback(
    async (page: number, xPt: number, yPt: number) => {
      if (!isTauriRuntime() || synctex.boxes.length === 0) return;
      const line = await invoke<number | null>("synctex_backward", {
        index: synctex,
        page,
        x: xPt,
        y: yPt,
      });
      if (line != null) {
        jumpToLine(line);
        setStatusMessage(`SyncTeX: Jumped to line ${line}`);
      }
    },
    [synctex, jumpToLine]
  );

  // Global cross-platform keyboard shortcuts (Ctrl on Windows/Linux, Cmd on macOS)
  useEffect(() => {
    function onKeyDown(e: KeyboardEvent) {
      const mod = e.ctrlKey || e.metaKey;
      if (!mod) return;
      const key = e.key.toLowerCase();
      if (key === "s") {
        e.preventDefault();
        void handleSaveFile(e.shiftKey);
      } else if (key === "o") {
        e.preventDefault();
        void handleOpenFile();
      } else if (key === "b") {
        e.preventDefault();
        void compileNow();
      } else if (key === "j" && e.shiftKey) {
        e.preventDefault();
        void handleForwardSync();
      }
    }
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [handleSaveFile, handleOpenFile, compileNow, handleForwardSync]);

  const fileLabel = currentFilePath
    ? currentFilePath.split(/[\\/]/).pop()
    : "Untitled.tex";

  return (
    <div className="app-shell">
      <header className="top-toolbar">
        <div className="toolbar-group">
          <div className="brand-pill">
            <span className="brand-mark">TeX</span>
            <span className="brand-name">LaTeXaP</span>
            <span className="brand-ver">v0.3.4</span>
          </div>

          <button
            type="button"
            className="tb-btn"
            title="New Blank Document"
            onClick={() => {
              setSource(STARTER_TEMPLATES[0].content);
              setCurrentFilePath(null);
              setIsDirty(false);
            }}
          >
            <FilePlus2 size={15} />
            <span>New</span>
          </button>
          <button
            type="button"
            className="tb-btn"
            title="Open .tex File (Ctrl+O)"
            onClick={() => void handleOpenFile()}
          >
            <FolderOpen size={15} />
            <span>Open</span>
          </button>
          <button
            type="button"
            className="tb-btn"
            title="Save .tex File (Ctrl+S)"
            onClick={() => void handleSaveFile(false)}
          >
            <Save size={15} />
            <span>Save{isDirty ? "*" : ""}</span>
          </button>
        </div>

        <div className="toolbar-group">
          <button
            type="button"
            className={`tb-btn ${autoCompile ? "tb-btn-active-green" : ""}`}
            onClick={() => setAutoCompile((v) => !v)}
            title="Automatically compile PDF as you type"
          >
            <Zap size={14} />
            <span>Auto-Compile: {autoCompile ? "ON" : "OFF"}</span>
          </button>

          <button
            type="button"
            className="tb-btn tb-btn-primary"
            disabled={isCompiling}
            onClick={() => void compileNow()}
            title="Compile Now (Ctrl+B)"
          >
            <Play size={14} />
            <span>{isCompiling ? "Compiling..." : "Compile"}</span>
          </button>

          <button
            type="button"
            className="tb-btn"
            disabled={synctex.boxes.length === 0}
            onClick={() => void handleForwardSync()}
            title="Forward SyncTeX: Jump PDF to current line (Ctrl+Shift+J)"
          >
            <Crosshair size={14} />
            <span>Sync PDF</span>
          </button>

          <button
            type="button"
            className="tb-btn"
            disabled={!pdfBase64}
            onClick={() => void handleExportPdf()}
            title="Export compiled PDF"
          >
            <Download size={14} />
            <span>Export PDF</span>
          </button>
        </div>
      </header>

      <div className="workspace-body">
        <aside className="sidebar">
          <div className="sidebar-tabs" role="tablist">
            <button
              type="button"
              role="tab"
              aria-selected={sidebarTab === "outline"}
              className={`sidebar-tab ${sidebarTab === "outline" ? "active" : ""}`}
              onClick={() => setSidebarTab("outline")}
            >
              <ListTree size={14} />
              <span>Outline</span>
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={sidebarTab === "templates"}
              className={`sidebar-tab ${sidebarTab === "templates" ? "active" : ""}`}
              onClick={() => setSidebarTab("templates")}
            >
              <FileCode2 size={14} />
              <span>Templates</span>
            </button>
          </div>

          <div className="sidebar-content scroller">
            {sidebarTab === "outline" ? (
              outline.length === 0 ? (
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
              )
            ) : (
              <div className="template-list">
                {STARTER_TEMPLATES.map((tpl) => (
                  <button
                    key={tpl.id}
                    type="button"
                    className="template-card"
                    onClick={() => {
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

        <main className="split-workspace">
          <div className="panes-row">
            <section className="editor-pane">
              <div className="pane-header">
                <span className="pane-title">
                  {fileLabel}
                  {isDirty ? " • Modified" : ""}
                </span>
                <div className="pane-actions">
                  <div className="theme-segment" role="group" aria-label="Editing pane theme">
                    <button
                      type="button"
                      className={editorTheme === "light" ? "active" : ""}
                      onClick={() => setEditorTheme("light")}
                    >
                      <Sun size={13} />
                      <span>Light</span>
                    </button>
                    <button
                      type="button"
                      className={editorTheme === "dark" ? "active" : ""}
                      onClick={() => setEditorTheme("dark")}
                    >
                      <Moon size={13} />
                      <span>Dark</span>
                    </button>
                  </div>
                </div>
              </div>

              <LaTeXEditor
                value={source}
                onChange={(next) => {
                  setSource(next);
                  setIsDirty(true);
                }}
                diagnostics={diagnostics}
                theme={editorTheme}
                jumpRequest={jumpRequest}
                onCursorLineChange={setCursorLine}
              />
            </section>

            <section className="preview-pane-wrap">
              <PdfPreview
                pdfBase64={pdfBase64}
                isCompiling={isCompiling}
                highlightBox={highlightBox}
                onBackwardSync={handleBackwardSync}
              />
            </section>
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
                {drawerTab === "diagnostics" ? (
                  diagnostics.length === 0 ? (
                    <p className="sidebar-empty">No errors or warnings.</p>
                  ) : (
                    <ul className="diag-list">
                      {diagnostics.map((d, idx) => (
                        <li key={`${d.line ?? 0}-${idx}`}>
                          <button
                            type="button"
                            className={`diag-row diag-${d.severity}`}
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
                        </li>
                      ))}
                    </ul>
                  )
                ) : (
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
          <span>Ln {cursorLine}</span>
          {lastDurationMs != null && (
            <span>{(lastDurationMs / 1000).toFixed(2)}s</span>
          )}
          <span>
            Engine: {engineInfo?.available ? "Tectonic Ready" : "Checking..."}
          </span>
        </div>
      </footer>
    </div>
  );
}
