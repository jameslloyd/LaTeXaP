import { useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import { open, save } from "@tauri-apps/plugin-dialog";
import {
  AlertCircle,
  AlertTriangle,
  BookOpen,
  CheckCircle2,
  Copy,
  Edit3,
  GitBranch,
  History,
  ImagePlus,
  Info,
  PackageCheck,
  Plus,
  Search,
  Sparkles,
  Table2,
  Trash2,
  X,
} from "lucide-react";
import {
  generateWizardDocument,
  type PaperWizardConfig,
} from "../templates";
import {
  deleteBibEntry,
  duplicateBibEntry,
  formatCitation,
  generateBooktabsTable,
  generatePGFPlotsChart,
  parseBibEntries,
  parseCrossRefResponse,
  runPreflightChecklist,
  uniqueBibKey,
  upsertBibEntry,
} from "../utils/academic";
import type {
  BibEntry,
  ExportBundleResult,
  GitCommitRecord,
  GitRepoConnection,
} from "../types";

function ModalFrame({
  title,
  icon,
  onClose,
  children,
}: {
  title: string;
  icon: React.ReactNode;
  onClose: () => void;
  children: React.ReactNode;
}) {
  return (
    <div
      className="modal-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label={title}
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="modal-card">
        <div className="modal-header">
          <div className="modal-title-row">
            {icon}
            <h3>{title}</h3>
          </div>
          <button
            type="button"
            className="icon-btn"
            aria-label="Close modal"
            onClick={onClose}
          >
            <X size={14} />
          </button>
        </div>
        <div className="modal-body scroller">{children}</div>
      </div>
    </div>
  );
}

// 1. Academic Paper Setup Wizard
export function PaperWizardModal({
  onClose,
  onApply,
}: {
  onClose: () => void;
  onApply: (doc: string) => void;
}) {
  const [cfg, setCfg] = useState<PaperWizardConfig>({
    title: "",
    author: "",
    institution: "",
    paperSize: "letterpaper",
    fontSizePt: 11,
    twoColumn: false,
    doubleSpacing: false,
    blindReview: false,
    bibStyle: "ieee",
    aliasEmphToTextit: false,
  });

  return (
    <ModalFrame
      title="Academic Paper Setup Wizard"
      icon={<Sparkles size={16} />}
      onClose={onClose}
    >
      <div className="form-grid">
        <label>
          <span>Paper Title</span>
          <input
            type="text"
            placeholder="Untitled Document"
            value={cfg.title}
            onChange={(e) => setCfg({ ...cfg, title: e.target.value })}
          />
        </label>
        <label>
          <span>Author(s)</span>
          <input
            type="text"
            placeholder="Jane Doe"
            value={cfg.author}
            onChange={(e) => setCfg({ ...cfg, author: e.target.value })}
          />
        </label>
        <label>
          <span>Institution / Venue</span>
          <input
            type="text"
            placeholder="Department of Computer Science"
            value={cfg.institution}
            onChange={(e) => setCfg({ ...cfg, institution: e.target.value })}
          />
        </label>

        <div className="form-row-2">
          <label>
            <span>Paper Size</span>
            <select
              value={cfg.paperSize}
              onChange={(e) =>
                setCfg({
                  ...cfg,
                  paperSize: e.target.value as PaperWizardConfig["paperSize"],
                })
              }
            >
              <option value="letterpaper">US Letter</option>
              <option value="a4paper">A4</option>
            </select>
          </label>
          <label>
            <span>Base Font Size</span>
            <select
              value={cfg.fontSizePt}
              onChange={(e) =>
                setCfg({
                  ...cfg,
                  fontSizePt: Number(e.target.value) as 10 | 11 | 12,
                })
              }
            >
              <option value={10}>10 pt</option>
              <option value={11}>11 pt</option>
              <option value={12}>12 pt</option>
            </select>
          </label>
        </div>

        <label>
          <span>Bibliography Style (BibLaTeX)</span>
          <select
            value={cfg.bibStyle}
            onChange={(e) =>
              setCfg({
                ...cfg,
                bibStyle: e.target.value as PaperWizardConfig["bibStyle"],
              })
            }
          >
            <option value="none">None</option>
            <option value="ieee">IEEE</option>
            <option value="apa">APA 7th</option>
            <option value="acm">ACM</option>
            <option value="mla">MLA</option>
            <option value="chicago-authordate">Chicago</option>
            <option value="nature">Nature</option>
          </select>
        </label>

        <div className="checkbox-group">
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={cfg.twoColumn}
              onChange={(e) => setCfg({ ...cfg, twoColumn: e.target.checked })}
            />
            <span>Two-Column Layout</span>
          </label>
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={cfg.doubleSpacing}
              onChange={(e) =>
                setCfg({ ...cfg, doubleSpacing: e.target.checked })
              }
            />
            <span>Double Spacing (setspace)</span>
          </label>
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={cfg.blindReview}
              onChange={(e) =>
                setCfg({ ...cfg, blindReview: e.target.checked })
              }
            />
            <span>Anonymized Blind Review (lineno)</span>
          </label>
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={cfg.aliasEmphToTextit}
              onChange={(e) =>
                setCfg({ ...cfg, aliasEmphToTextit: e.target.checked })
              }
            />
            <span>Alias \emph to \textit (\let\emph\textit)</span>
          </label>
        </div>
      </div>

      <div className="modal-footer">
        <button type="button" className="tb-btn" onClick={onClose}>
          Cancel
        </button>
        <button
          type="button"
          className="tb-btn tb-btn-primary"
          onClick={() => {
            onApply(generateWizardDocument(cfg));
            onClose();
          }}
        >
          Generate Paper
        </button>
      </div>
    </ModalFrame>
  );
}

// 2. Smart Citations & CrossRef Picker
export function CitationPickerModal({
  bibContent,
  onUpdateBib,
  onInsertCitation,
  onOpenRawBibInEditor,
  onClose,
}: {
  bibContent: string;
  onUpdateBib: (nextBib: string) => void;
  onInsertCitation: (tex: string) => void;
  onOpenRawBibInEditor?: () => void;
  onClose: () => void;
}) {
  const [query, setQuery] = useState("");
  const [searching, setSearching] = useState(false);
  const [results, setResults] = useState<BibEntry[]>([]);
  const [searchError, setSearchError] = useState<string | null>(null);
  const [citeCmd, setCiteCmd] = useState<
    "cite" | "parencite" | "textcite" | "autocite" | "footcite"
  >("cite");
  const [locator, setLocator] = useState("");

  // Structured Entry Editor State
  const [showEntryForm, setShowEntryForm] = useState(false);
  const [editingOriginalKey, setEditingOriginalKey] = useState<string | null>(
    null
  );
  const [formType, setFormType] = useState("article");
  const [formKey, setFormKey] = useState("");
  const [formTitle, setFormTitle] = useState("");
  const [formAuthor, setFormAuthor] = useState("");
  const [formYear, setFormYear] = useState(String(new Date().getFullYear()));
  const [formVenue, setFormVenue] = useState("");
  const [formDoi, setFormDoi] = useState("");

  const existingEntries = parseBibEntries(bibContent);

  async function runSearch() {
    if (!query.trim()) return;
    setSearching(true);
    setSearchError(null);
    try {
      const payload = await invoke("search_crossref", { query });
      setResults(parseCrossRefResponse(payload));
    } catch (err) {
      setSearchError(err instanceof Error ? err.message : "CrossRef search failed.");
    } finally {
      setSearching(false);
    }
  }

  function addEntryToBib(entry: BibEntry) {
    const { updatedBib } = upsertBibEntry(bibContent, entry);
    onUpdateBib(updatedBib);
  }

  function openNewEntryForm() {
    setEditingOriginalKey(null);
    setFormType("article");
    setFormKey("");
    setFormTitle("");
    setFormAuthor("");
    setFormYear(String(new Date().getFullYear()));
    setFormVenue("");
    setFormDoi("");
    setShowEntryForm(true);
  }

  function openEditEntryForm(entry: BibEntry) {
    setEditingOriginalKey(entry.key);
    setFormType(entry.entryType || "article");
    setFormKey(entry.key);
    setFormTitle(entry.title);
    setFormAuthor(entry.author);
    setFormYear(entry.year);
    setFormVenue(entry.venue ?? "");
    setFormDoi(entry.doi ?? "");
    setShowEntryForm(true);
  }

  function generateAutoKey(): string {
    const family =
      formAuthor
        .split(/\s+and\s+/i)[0]
        ?.trim()
        .split(/\s+/)
        .pop()
        ?.toLowerCase()
        .replace(/[^a-z0-9]/g, "") || "ref";
    const yr = formYear.trim().replace(/[^0-9]/g, "") || "2026";
    const word =
      formTitle
        .toLowerCase()
        .replace(/[^a-z0-9\s]/g, "")
        .split(/\s+/)
        .find((w) => w.length >= 4) || "paper";
    const otherKeys = new Set(
      existingEntries
        .map((e) => e.key)
        .filter((k) => k !== editingOriginalKey)
    );
    return uniqueBibKey(`${family}${yr}${word}`, otherKeys);
  }

  function handleSaveEntryForm() {
    if (!formTitle.trim()) return;
    const keyToUse = formKey.trim() || generateAutoKey();
    const entry: BibEntry = {
      key: keyToUse,
      entryType: formType,
      title: formTitle.trim(),
      author: formAuthor.trim() || "Unknown Author",
      year: formYear.trim() || "n.d.",
      venue: formVenue.trim() || undefined,
      doi: formDoi.trim() || undefined,
    };
    const { updatedBib } = upsertBibEntry(
      bibContent,
      entry,
      editingOriginalKey ?? undefined
    );
    onUpdateBib(updatedBib);
    setShowEntryForm(false);
    setEditingOriginalKey(null);
  }

  return (
    <ModalFrame
      title="Smart Citations & references.bib Manager"
      icon={<BookOpen size={16} />}
      onClose={onClose}
    >
      <div className="form-grid">
        <div className="search-row">
          <input
            type="text"
            placeholder="Search CrossRef by title, author, or DOI (e.g. 10.1145/...)"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter") void runSearch();
            }}
          />
          <button
            type="button"
            className="tb-btn tb-btn-primary"
            disabled={searching}
            onClick={() => void runSearch()}
          >
            <Search size={14} />
            <span>{searching ? "Searching..." : "Search"}</span>
          </button>
        </div>

        <div className="form-row-2">
          <label>
            <span>Citation Command</span>
            <select
              value={citeCmd}
              onChange={(e) =>
                setCiteCmd(
                  e.target.value as
                    | "cite"
                    | "parencite"
                    | "textcite"
                    | "autocite"
                    | "footcite"
                )
              }
            >
              <option value="cite">\cite</option>
              <option value="parencite">\parencite</option>
              <option value="textcite">\textcite</option>
              <option value="autocite">\autocite</option>
              <option value="footcite">\footcite</option>
            </select>
          </label>
          <label>
            <span>Page Locator (optional)</span>
            <input
              type="text"
              placeholder="e.g. p. 42"
              value={locator}
              onChange={(e) => setLocator(e.target.value)}
            />
          </label>
        </div>

        {searchError && <p className="error-text">{searchError}</p>}

        {results.length > 0 && (
          <div className="section-block">
            <h4>CrossRef Results</h4>
            <div className="card-list">
              {results.map((r) => (
                <div key={r.key} className="item-card">
                  <div>
                    <strong>{r.title}</strong>
                    <p>
                      {r.author} ({r.year}) {r.venue ? `• ${r.venue}` : ""}
                    </p>
                  </div>
                  <div className="card-actions">
                    <button
                      type="button"
                      className="tb-btn"
                      onClick={() => addEntryToBib(r)}
                    >
                      + Add to .bib
                    </button>
                    <button
                      type="button"
                      className="tb-btn tb-btn-primary"
                      onClick={() => {
                        addEntryToBib(r);
                        onInsertCitation(formatCitation(r.key, citeCmd, locator));
                        onClose();
                      }}
                    >
                      Cite
                    </button>
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}

        <div className="section-block">
          <div className="sidebar-subhead">
            <h4>Managed references.bib ({existingEntries.length} entries)</h4>
            <div className="card-actions">
              <button
                type="button"
                className="tb-btn tb-btn-primary"
                onClick={openNewEntryForm}
              >
                <Plus size={13} />
                <span>New Entry</span>
              </button>
              {onOpenRawBibInEditor && (
                <button
                  type="button"
                  className="tb-btn"
                  onClick={() => {
                    onOpenRawBibInEditor();
                    onClose();
                  }}
                >
                  Open .bib in Main Editor
                </button>
              )}
            </div>
          </div>

          {showEntryForm && (
            <div className="item-card" style={{ flexDirection: "column", alignItems: "stretch", gap: 10 }}>
              <div className="sidebar-subhead">
                <strong>
                  {editingOriginalKey
                    ? `Edit Entry (${editingOriginalKey})`
                    : "New Bibliography Entry"}
                </strong>
                <button
                  type="button"
                  className="icon-btn"
                  onClick={() => setShowEntryForm(false)}
                >
                  <X size={13} />
                </button>
              </div>
              <div className="form-row-2">
                <label>
                  <span>Entry Type</span>
                  <select
                    value={formType}
                    onChange={(e) => setFormType(e.target.value)}
                  >
                    <option value="article">@article</option>
                    <option value="inproceedings">@inproceedings</option>
                    <option value="book">@book</option>
                    <option value="incollection">@incollection</option>
                    <option value="techreport">@techreport</option>
                    <option value="phdthesis">@phdthesis</option>
                    <option value="mastersthesis">@mastersthesis</option>
                    <option value="misc">@misc</option>
                  </select>
                </label>
                <label>
                  <span>Citation Key</span>
                  <div className="search-row">
                    <input
                      type="text"
                      placeholder="e.g. smith2026paper"
                      value={formKey}
                      onChange={(e) => setFormKey(e.target.value)}
                    />
                    <button
                      type="button"
                      className="tb-btn"
                      onClick={() => setFormKey(generateAutoKey())}
                    >
                      Auto
                    </button>
                  </div>
                </label>
              </div>
              <label>
                <span>Title</span>
                <input
                  type="text"
                  placeholder="Paper or book title"
                  value={formTitle}
                  onChange={(e) => setFormTitle(e.target.value)}
                />
              </label>
              <label>
                <span>Author(s)</span>
                <input
                  type="text"
                  placeholder="Jane Doe and John Smith"
                  value={formAuthor}
                  onChange={(e) => setFormAuthor(e.target.value)}
                />
              </label>
              <div className="form-row-2">
                <label>
                  <span>Journal / Venue / Publisher</span>
                  <input
                    type="text"
                    placeholder="Journal or conference name"
                    value={formVenue}
                    onChange={(e) => setFormVenue(e.target.value)}
                  />
                </label>
                <label>
                  <span>Year</span>
                  <input
                    type="text"
                    placeholder="2026"
                    value={formYear}
                    onChange={(e) => setFormYear(e.target.value)}
                  />
                </label>
              </div>
              <label>
                <span>DOI (optional)</span>
                <input
                  type="text"
                  placeholder="10.1145/..."
                  value={formDoi}
                  onChange={(e) => setFormDoi(e.target.value)}
                />
              </label>
              <div className="card-actions" style={{ justifyContent: "flex-end" }}>
                <button
                  type="button"
                  className="tb-btn"
                  onClick={() => setShowEntryForm(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className="tb-btn tb-btn-primary"
                  disabled={!formTitle.trim()}
                  onClick={handleSaveEntryForm}
                >
                  {editingOriginalKey ? "Save Changes" : "Add Entry"}
                </button>
              </div>
            </div>
          )}

          {existingEntries.length > 0 && (
            <div className="card-list">
              {existingEntries.map((entry) => (
                <div key={entry.key} className="item-card">
                  <div>
                    <strong>{entry.title}</strong>
                    <p>
                      <code>{entry.key}</code> • {entry.author} ({entry.year})
                    </p>
                  </div>
                  <div className="card-actions">
                    <button
                      type="button"
                      className="icon-btn"
                      title={`Edit ${entry.key}`}
                      onClick={() => openEditEntryForm(entry)}
                    >
                      <Edit3 size={13} />
                    </button>
                    <button
                      type="button"
                      className="icon-btn"
                      title={`Duplicate ${entry.key}`}
                      onClick={() => {
                        const { updatedBib } = duplicateBibEntry(
                          bibContent,
                          entry.key
                        );
                        onUpdateBib(updatedBib);
                      }}
                    >
                      <Copy size={13} />
                    </button>
                    <button
                      type="button"
                      className="icon-btn"
                      title={`Delete ${entry.key}`}
                      onClick={() => {
                        onUpdateBib(deleteBibEntry(bibContent, entry.key));
                      }}
                    >
                      <Trash2 size={13} />
                    </button>
                    <button
                      type="button"
                      className="tb-btn tb-btn-primary"
                      onClick={() => {
                        onInsertCitation(formatCitation(entry.key, citeCmd, locator));
                        onClose();
                      }}
                    >
                      Insert
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}
          <textarea
            className="bib-textarea scroller"
            rows={6}
            placeholder="Paste or edit raw BibTeX entries here..."
            value={bibContent}
            onChange={(e) => onUpdateBib(e.target.value)}
          />
        </div>
      </div>
    </ModalFrame>
  );
}

// 3. Visual Tools (Booktabs Grid, pgfplots Chart & Figure Assistant)
export function VisualToolsModal({
  documentPath,
  onInsertSnippet,
  onClose,
}: {
  documentPath: string | null;
  onInsertSnippet: (tex: string) => void;
  onClose: () => void;
}) {
  const [tab, setTab] = useState<"table" | "chart" | "figure">("table");
  const [grid, setGrid] = useState<string[][]>([
    ["Method", "Accuracy", "Latency"],
    ["Baseline", "88.4\\%", "14 ms"],
    ["LaTeXaP", "94.7\\%", "9 ms"],
  ]);
  const [caption, setCaption] = useState("Experimental comparison.");
  const [label, setLabel] = useState("tab:results");

  const [csv, setCsv] = useState("1, 0.72\n2, 0.84\n3, 0.91\n4, 0.95");
  const [chartType, setChartType] = useState<"line" | "bar" | "scatter">("line");
  const [chartTitle, setChartTitle] = useState("Validation Accuracy");
  const [xLabel, setXLabel] = useState("Epoch");
  const [yLabel, setYLabel] = useState("Accuracy");

  const [figCaption, setFigCaption] = useState("System overview.");
  const [figWidth, setFigWidth] = useState("0.75");
  const [figStatus, setFigStatus] = useState<string | null>(null);

  async function handleImportFigure() {
    const selected = await open({
      multiple: false,
      filters: [{ name: "Images", extensions: ["png", "jpg", "jpeg", "pdf"] }],
    });
    if (typeof selected !== "string") return;
    try {
      const relPath = await invoke<string>("import_figure", {
        sourcePath: selected,
        documentPath,
      });
      const snippet = [
        "\\begin{figure}[htbp]",
        "  \\centering",
        `  \\includegraphics[width=${figWidth}\\textwidth]{${relPath}}`,
        `  \\caption{${figCaption}}`,
        `  \\label{fig:${relPath.replace(/[^a-zA-Z0-9]/g, "-")}}`,
        "\\end{figure}",
      ].join("\n");
      onInsertSnippet(snippet);
      onClose();
    } catch (err) {
      setFigStatus(err instanceof Error ? err.message : "Failed to import figure.");
    }
  }

  return (
    <ModalFrame
      title="Visual Tables, Charts & Figure Assistant"
      icon={<Table2 size={16} />}
      onClose={onClose}
    >
      <div className="modal-tabs">
        <button
          type="button"
          className={tab === "table" ? "active" : ""}
          onClick={() => setTab("table")}
        >
          Booktabs Grid
        </button>
        <button
          type="button"
          className={tab === "chart" ? "active" : ""}
          onClick={() => setTab("chart")}
        >
          CSV → pgfplots
        </button>
        <button
          type="button"
          className={tab === "figure" ? "active" : ""}
          onClick={() => setTab("figure")}
        >
          Figure Assistant
        </button>
      </div>

      {tab === "table" && (
        <div className="form-grid">
          <div className="grid-editor">
            {grid.map((row, rIdx) => (
              <div key={rIdx} className="grid-row">
                {row.map((cell, cIdx) => (
                  <input
                    key={cIdx}
                    value={cell}
                    onChange={(e) => {
                      const next = grid.map((r) => [...r]);
                      next[rIdx][cIdx] = e.target.value;
                      setGrid(next);
                    }}
                  />
                ))}
              </div>
            ))}
          </div>
          <div className="form-row-2">
            <button
              type="button"
              className="tb-btn"
              onClick={() => setGrid([...grid, Array(grid[0].length).fill("")])}
            >
              + Add Row
            </button>
            <button
              type="button"
              className="tb-btn"
              onClick={() => setGrid(grid.map((r) => [...r, ""]))}
            >
              + Add Column
            </button>
          </div>
          <div className="form-row-2">
            <label>
              <span>Caption</span>
              <input value={caption} onChange={(e) => setCaption(e.target.value)} />
            </label>
            <label>
              <span>Label</span>
              <input value={label} onChange={(e) => setLabel(e.target.value)} />
            </label>
          </div>
          <div className="modal-footer">
            <button
              type="button"
              className="tb-btn tb-btn-primary"
              onClick={() => {
                const aligns = grid[0].map((_, idx) => (idx === 0 ? "l" : "c")) as (
                  | "l"
                  | "c"
                  | "r"
                )[];
                onInsertSnippet(generateBooktabsTable(grid, aligns, caption, label));
                onClose();
              }}
            >
              Insert Booktabs Table
            </button>
          </div>
        </div>
      )}

      {tab === "chart" && (
        <div className="form-grid">
          <div className="form-row-2">
            <label>
              <span>Chart Type</span>
              <select
                value={chartType}
                onChange={(e) =>
                  setChartType(e.target.value as "line" | "bar" | "scatter")
                }
              >
                <option value="line">Line Plot</option>
                <option value="bar">Bar Chart</option>
                <option value="scatter">Scatter Plot</option>
              </select>
            </label>
            <label>
              <span>Chart Title</span>
              <input
                value={chartTitle}
                onChange={(e) => setChartTitle(e.target.value)}
              />
            </label>
          </div>
          <div className="form-row-2">
            <label>
              <span>X-Axis Label</span>
              <input value={xLabel} onChange={(e) => setXLabel(e.target.value)} />
            </label>
            <label>
              <span>Y-Axis Label</span>
              <input value={yLabel} onChange={(e) => setYLabel(e.target.value)} />
            </label>
          </div>
          <label>
            <span>CSV Data (x, y per line)</span>
            <textarea
              className="bib-textarea"
              rows={5}
              value={csv}
              onChange={(e) => setCsv(e.target.value)}
            />
          </label>
          <div className="modal-footer">
            <button
              type="button"
              className="tb-btn tb-btn-primary"
              onClick={() => {
                onInsertSnippet(
                  generatePGFPlotsChart(csv, chartType, chartTitle, xLabel, yLabel)
                );
                onClose();
              }}
            >
              Insert pgfplots Chart
            </button>
          </div>
        </div>
      )}

      {tab === "figure" && (
        <div className="form-grid">
          <p className="sidebar-empty">
            Imports a PNG, JPEG, or PDF figure into your project&apos;s relative{" "}
            <code>figures/</code> directory and inserts a clean{" "}
            <code>\begin&#123;figure&#125;</code> block.
          </p>
          <div className="form-row-2">
            <label>
              <span>Caption</span>
              <input
                value={figCaption}
                onChange={(e) => setFigCaption(e.target.value)}
              />
            </label>
            <label>
              <span>Width (\textwidth)</span>
              <input
                value={figWidth}
                onChange={(e) => setFigWidth(e.target.value)}
              />
            </label>
          </div>
          {figStatus && <p className="error-text">{figStatus}</p>}
          <div className="modal-footer">
            <button
              type="button"
              className="tb-btn tb-btn-primary"
              onClick={() => void handleImportFigure()}
            >
              <ImagePlus size={14} />
              <span>Choose Image &amp; Insert</span>
            </button>
          </div>
        </div>
      )}
    </ModalFrame>
  );
}

// 4. Pre-Flight Checklist & Submission Bundle .zip Export
export function PreflightExportModal({
  source,
  bibContent,
  documentPath,
  onClose,
}: {
  source: string;
  bibContent: string;
  documentPath: string | null;
  onClose: () => void;
}) {
  const findings = runPreflightChecklist(source, bibContent);
  const [stripComments, setStripComments] = useState(true);
  const [anonymize, setAnonymize] = useState(false);
  const [exportRes, setExportRes] = useState<ExportBundleResult | null>(null);
  const [exportErr, setExportErr] = useState<string | null>(null);

  async function handleExportZip() {
    const dest = await save({
      defaultPath: "submission-bundle.zip",
      filters: [{ name: "ZIP Archive", extensions: ["zip"] }],
    });
    if (!dest) return;
    setExportErr(null);
    try {
      const res = await invoke<ExportBundleResult>("export_submission_bundle", {
        source,
        bibContent,
        mainFileName: "main.tex",
        destinationZip: dest,
        documentPath,
        stripComments,
        anonymize,
      });
      setExportRes(res);
    } catch (err) {
      setExportErr(err instanceof Error ? err.message : "Export failed.");
    }
  }

  return (
    <ModalFrame
      title="Pre-Flight Checklist & Submission Bundle (.zip)"
      icon={<PackageCheck size={16} />}
      onClose={onClose}
    >
      <div className="form-grid">
        <h4>Pre-Flight Audit ({findings.length} finding{findings.length === 1 ? "" : "s"})</h4>
        {findings.length === 0 ? (
          <div className="item-card">
            <span className="ok-row">
              <CheckCircle2 size={15} /> All citations, labels, and figure paths look clean!
            </span>
          </div>
        ) : (
          <div className="card-list">
            {findings.map((f) => (
              <div key={f.id} className={`item-card diag-${f.severity}`}>
                <div>
                  <strong className="finding-head">
                    {f.severity === "error" ? (
                      <AlertCircle size={13} />
                    ) : f.severity === "warning" ? (
                      <AlertTriangle size={13} />
                    ) : (
                      <Info size={13} />
                    )}{" "}
                    {f.title}
                  </strong>
                  <p>{f.detail}</p>
                </div>
              </div>
            ))}
          </div>
        )}

        <div className="checkbox-group">
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={stripComments}
              onChange={(e) => setStripComments(e.target.checked)}
            />
            <span>Strip % comments from exported .tex</span>
          </label>
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={anonymize}
              onChange={(e) => setAnonymize(e.target.checked)}
            />
            <span>Anonymize author &amp; enable \linenumbers for blind review</span>
          </label>
        </div>

        {exportErr && <p className="error-text">{exportErr}</p>}
        {exportRes && (
          <div className="item-card">
            <div>
              <strong>Exported {exportRes.included_files.length} file(s)</strong>
              <p>{exportRes.zip_path}</p>
            </div>
          </div>
        )}

        <div className="modal-footer">
          <button type="button" className="tb-btn" onClick={onClose}>
            Close
          </button>
          <button
            type="button"
            className="tb-btn tb-btn-primary"
            onClick={() => void handleExportZip()}
          >
            Export Submission .zip
          </button>
        </div>
      </div>
    </ModalFrame>
  );
}

// 5. GitHub Repository Setup Modal
export function GitHubSetupModal({
  ghCliAvailable,
  onConnect,
  onClose,
}: {
  ghCliAvailable: boolean;
  onConnect: (args: {
    remoteUrl: string;
    branch: string;
    authMethod: GitRepoConnection["authMethod"];
    token: string;
    autoPushOnSave: boolean;
    includePdfsInCommits: boolean;
  }) => Promise<void>;
  onClose: () => void;
}) {
  const [remoteUrl, setRemoteUrl] = useState("");
  const [branch, setBranch] = useState("main");
  const [authMethod, setAuthMethod] = useState<GitRepoConnection["authMethod"]>(
    ghCliAvailable ? "ghCLI" : "personalAccessToken"
  );
  const [token, setToken] = useState("");
  const [autoPushOnSave, setAutoPushOnSave] = useState(true);
  const [includePdfsInCommits, setIncludePdfsInCommits] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    setBusy(true);
    setError(null);
    try {
      await onConnect({
        remoteUrl,
        branch,
        authMethod,
        token,
        autoPushOnSave,
        includePdfsInCommits,
      });
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  }

  return (
    <ModalFrame
      title="Connect GitHub Multi-Project Repository"
      icon={<GitBranch size={16} />}
      onClose={onClose}
    >
      <div className="form-grid">
        <label>
          <span>GitHub Repository (owner/repo, HTTPS, or SSH)</span>
          <input
            type="text"
            placeholder="jameslloyd/latex-papers"
            value={remoteUrl}
            onChange={(e) => setRemoteUrl(e.target.value)}
          />
        </label>
        <div className="form-row-2">
          <label>
            <span>Branch</span>
            <input value={branch} onChange={(e) => setBranch(e.target.value)} />
          </label>
          <label>
            <span>Authentication</span>
            <select
              value={authMethod}
              onChange={(e) =>
                setAuthMethod(e.target.value as GitRepoConnection["authMethod"])
              }
            >
              <option value="ghCLI">
                GitHub CLI (gh){ghCliAvailable ? " — Detected" : ""}
              </option>
              <option value="personalAccessToken">
                Personal Access Token (Credential Manager)
              </option>
              <option value="sshKey">SSH Key (~/.ssh)</option>
            </select>
          </label>
        </div>
        {authMethod === "personalAccessToken" && (
          <label>
            <span>GitHub Personal Access Token (stored in OS Credential Manager)</span>
            <input
              type="password"
              placeholder="ghp_..."
              value={token}
              onChange={(e) => setToken(e.target.value)}
            />
          </label>
        )}
        <div className="checkbox-group">
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={autoPushOnSave}
              onChange={(e) => setAutoPushOnSave(e.target.checked)}
            />
            <span>Auto-push to GitHub on Save &amp; Commit (Ctrl+S)</span>
          </label>
          <label className="checkbox-row">
            <input
              type="checkbox"
              checked={includePdfsInCommits}
              onChange={(e) => setIncludePdfsInCommits(e.target.checked)}
            />
            <span>Include compiled PDFs (main.pdf) in commits</span>
          </label>
        </div>
        {error && <p className="error-text">{error}</p>}
        <div className="modal-footer">
          <button type="button" className="tb-btn" onClick={onClose}>
            Cancel
          </button>
          <button
            type="button"
            className="tb-btn tb-btn-primary"
            disabled={busy || !remoteUrl.trim()}
            onClick={() => void submit()}
          >
            {busy ? "Cloning / Connecting..." : "Connect Repository"}
          </button>
        </div>
      </div>
    </ModalFrame>
  );
}

// 6. Custom Commit Modal (Ctrl+Alt+S)
export function CustomCommitModal({
  projectName,
  defaultPush,
  onCommit,
  onClose,
}: {
  projectName: string;
  defaultPush: boolean;
  onCommit: (message: string, push: boolean) => Promise<void>;
  onClose: () => void;
}) {
  const now = new Date();
  const pad = (n: number) => String(n).padStart(2, "0");
  const defaultMsg = `Update ${projectName} — ${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ${pad(now.getHours())}:${pad(now.getMinutes())}`;
  const [message, setMessage] = useState(defaultMsg);
  const [push, setPush] = useState(defaultPush);
  const [busy, setBusy] = useState(false);

  return (
    <ModalFrame
      title={`Save & Commit — ${projectName}`}
      icon={<GitBranch size={16} />}
      onClose={onClose}
    >
      <div className="form-grid">
        <label>
          <span>Commit Message</span>
          <input value={message} onChange={(e) => setMessage(e.target.value)} />
        </label>
        <label className="checkbox-row">
          <input
            type="checkbox"
            checked={push}
            onChange={(e) => setPush(e.target.checked)}
          />
          <span>Push to GitHub immediately</span>
        </label>
        <div className="modal-footer">
          <button type="button" className="tb-btn" onClick={onClose}>
            Cancel
          </button>
          <button
            type="button"
            className="tb-btn tb-btn-primary"
            disabled={busy}
            onClick={async () => {
              setBusy(true);
              await onCommit(message, push);
              setBusy(false);
              onClose();
            }}
          >
            {busy ? "Committing..." : push ? "Commit & Push" : "Commit Locally"}
          </button>
        </div>
      </div>
    </ModalFrame>
  );
}

// 7. Project History & Restore Modal (Ctrl+Alt+H)
export function ProjectHistoryModal({
  projectName,
  commits,
  onRestore,
  onClose,
}: {
  projectName: string;
  commits: GitCommitRecord[];
  onRestore: (sha: string) => Promise<void>;
  onClose: () => void;
}) {
  return (
    <ModalFrame
      title={`Commit History — ${projectName}`}
      icon={<History size={16} />}
      onClose={onClose}
    >
      {commits.length === 0 ? (
        <p className="sidebar-empty">No commits recorded for this project yet.</p>
      ) : (
        <div className="card-list">
          {commits.map((c) => (
            <div key={c.id} className="item-card">
              <div>
                <strong>{c.message}</strong>
                <p>
                  <code>{c.shortHash}</code> • {c.authorName} • {c.date}
                </p>
              </div>
              <button
                type="button"
                className="tb-btn"
                onClick={async () => {
                  await onRestore(c.id);
                  onClose();
                }}
              >
                Restore
              </button>
            </div>
          ))}
        </div>
      )}
    </ModalFrame>
  );
}

// 8. Cursor-Anchored Clipboard Figure Assistant Popover
export function ClipboardFigurePopover({
  image,
  documentPath,
  onInsertSnippet,
  onClose,
}: {
  image: {
    dataUrl: string;
    base64: string;
    fileName: string;
    anchor: { x: number; y: number };
  };
  documentPath: string | null;
  onInsertSnippet: (tex: string) => void;
  onClose: () => void;
}) {
  const [fileName, setFileName] = useState(image.fileName);
  const [caption, setCaption] = useState("Pasted figure.");
  const [label, setLabel] = useState(() => {
    const stem = image.fileName.replace(/\.[^.]+$/, "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
    return `fig:${stem || "figure"}`;
  });
  const [widthFrac, setWidthFrac] = useState(0.75);
  const [placement, setPlacement] = useState("htbp");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const safeName = (fileName.trim() || "pasted-figure.png").replace(/[^a-zA-Z0-9._-]/g, "_");
  const relPath = `figures/${safeName.includes(".") ? safeName : `${safeName}.png`}`;
  const previewSnippet = [
    `\\begin{figure}[${placement}]`,
    "  \\centering",
    `  \\includegraphics[width=${widthFrac.toFixed(2)}\\textwidth]{${relPath}}`,
    `  \\caption{${caption.trim() || "Figure caption."}}`,
    `  \\label{${label.trim() || "fig:figure"}}`,
    "\\end{figure}",
  ].join("\n");

  const popWidth = 440;
  const popHeight = 430;
  const left = Math.min(Math.max(12, image.anchor.x), Math.max(12, window.innerWidth - popWidth - 16));
  const top = Math.min(Math.max(52, image.anchor.y + 6), Math.max(52, window.innerHeight - popHeight - 16));

  async function handleInsert() {
    setSaving(true);
    setError(null);
    try {
      const savedRelPath = await invoke<string>("save_clipboard_figure", {
        base64Data: image.base64,
        fileName: safeName,
        documentPath,
      });
      const finalSnippet = [
        `\\begin{figure}[${placement}]`,
        "  \\centering",
        `  \\includegraphics[width=${widthFrac.toFixed(2)}\\textwidth]{${savedRelPath}}`,
        `  \\caption{${caption.trim() || "Figure caption."}}`,
        `  \\label{${label.trim() || "fig:figure"}}`,
        "\\end{figure}",
      ].join("\n");
      onInsertSnippet(finalSnippet);
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setSaving(false);
    }
  }

  return (
    <div
      className="popover-backdrop"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        className="clipboard-figure-popover"
        role="dialog"
        aria-label="Figure Assistant (From Clipboard)"
        style={{ left: `${left}px`, top: `${top}px`, width: `${popWidth}px` }}
      >
        <div className="modal-header">
          <div className="modal-title-row">
            <ImagePlus size={15} />
            <h3>Figure Assistant</h3>
            <span className="template-badge">From Clipboard</span>
          </div>
          <button type="button" className="icon-btn" aria-label="Close" onClick={onClose}>
            <X size={14} />
          </button>
        </div>

        <div className="modal-body scroller">
          <div className="form-grid">
            <div className="clipboard-preview-row">
              <img src={image.dataUrl} alt="Clipboard figure preview" className="clipboard-thumb" />
              <div className="clipboard-meta">
                <label>
                  <span>File Name (saved in figures/)</span>
                  <input
                    type="text"
                    value={fileName}
                    onChange={(e) => {
                      const val = e.target.value;
                      setFileName(val);
                      const stem = val.replace(/\.[^.]+$/, "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
                      if (stem) setLabel(`fig:${stem}`);
                    }}
                  />
                </label>
              </div>
            </div>

            <div className="form-row-2">
              <label>
                <span>Width ({Math.round(widthFrac * 100)}% \textwidth)</span>
                <input
                  type="range"
                  min={0.25}
                  max={1.0}
                  step={0.05}
                  value={widthFrac}
                  onChange={(e) => setWidthFrac(Number(e.target.value))}
                />
              </label>
              <label>
                <span>Placement</span>
                <select value={placement} onChange={(e) => setPlacement(e.target.value)}>
                  <option value="htbp">Here [htbp]</option>
                  <option value="t">Top [t]</option>
                  <option value="b">Bottom [b]</option>
                  <option value="p">Page [p]</option>
                </select>
              </label>
            </div>

            <div className="form-row-2">
              <label>
                <span>Caption</span>
                <input
                  type="text"
                  autoFocus
                  value={caption}
                  onChange={(e) => setCaption(e.target.value)}
                />
              </label>
              <label>
                <span>Label</span>
                <input type="text" value={label} onChange={(e) => setLabel(e.target.value)} />
              </label>
            </div>

            <pre className="tex-log">{previewSnippet}</pre>
            {error && <p className="error-text">{error}</p>}
          </div>

          <div className="modal-footer">
            <button type="button" className="tb-btn" onClick={onClose}>
              Cancel
            </button>
            <button
              type="button"
              className="tb-btn tb-btn-primary"
              disabled={saving}
              onClick={() => void handleInsert()}
            >
              {saving ? "Saving..." : "Insert Figure"}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
