import type {
  BibEntry,
  ContextSuggestion,
  DemystifiedError,
  LaTeXDiagnostic,
  PreflightFinding,
} from "../types";

export function parseBibEntries(bibText: string): BibEntry[] {
  const entries: BibEntry[] = [];
  const entryRe = /@(\w+)\s*\{\s*([^,\s]+)\s*,([\s\S]*?)\n\}/g;
  let m: RegExpExecArray | null;
  while ((m = entryRe.exec(bibText)) !== null) {
    const entryType = m[1].toLowerCase();
    const key = m[2].trim();
    const body = m[3];
    const readField = (name: string) => {
      const re = new RegExp(`${name}\\s*=\\s*(?:\\{([^}]*)\\}|"([^"]*)")`, "i");
      const fm = re.exec(body);
      return (fm?.[1] ?? fm?.[2] ?? "").replace(/\s+/g, " ").trim();
    };
    entries.push({
      key,
      entryType,
      title: readField("title") || key,
      author: readField("author") || "Unknown Author",
      year: readField("year") || "n.d.",
      venue: readField("journal") || readField("booktitle") || undefined,
      doi: readField("doi") || undefined,
    });
  }
  return entries;
}

export function formatBibEntry(entry: BibEntry): string {
  const venueField = entry.entryType === "inproceedings" ? "booktitle" : "journal";
  const lines = [
    `@${entry.entryType || "article"}{${entry.key},`,
    `  author = {${entry.author}},`,
    `  title = {${entry.title}},`,
    `  year = {${entry.year}},`,
  ];
  if (entry.venue) {
    lines.push(`  ${venueField} = {${entry.venue}},`);
  }
  if (entry.doi) {
    lines.push(`  doi = {${entry.doi}},`);
  }
  lines.push(`}`);
  return lines.join("\n");
}

export function uniqueBibKey(base: string, existingKeys: Set<string>): string {
  const cleanBase = base.replace(/[^a-zA-Z0-9_:-]/g, "") || "ref";
  if (!existingKeys.has(cleanBase)) return cleanBase;
  let suffix = 2;
  while (existingKeys.has(`${cleanBase}${suffix}`)) {
    suffix += 1;
  }
  return `${cleanBase}${suffix}`;
}

export function upsertBibEntry(
  bibText: string,
  entry: BibEntry,
  originalKey?: string
): { updatedBib: string; finalKey: string } {
  const entries = parseBibEntries(bibText);
  const otherKeys = new Set(
    entries.map((e) => e.key).filter((k) => k !== originalKey)
  );
  const desiredKey = entry.key.replace(/[^a-zA-Z0-9_:-]/g, "") || "ref";
  const finalKey = otherKeys.has(desiredKey)
    ? uniqueBibKey(desiredKey, otherKeys)
    : desiredKey;
  const updatedEntry: BibEntry = { ...entry, key: finalKey };

  if (originalKey) {
    const idx = entries.findIndex((e) => e.key === originalKey);
    if (idx !== -1) {
      entries[idx] = updatedEntry;
    } else {
      entries.push(updatedEntry);
    }
  } else {
    const idx = entries.findIndex((e) => e.key === finalKey);
    if (idx !== -1) {
      entries[idx] = updatedEntry;
    } else {
      entries.push(updatedEntry);
    }
  }

  const joined = entries.map((e) => formatBibEntry(e)).join("\n\n");
  return { updatedBib: joined ? `${joined}\n` : "", finalKey };
}

export function deleteBibEntry(bibText: string, key: string): string {
  const entries = parseBibEntries(bibText).filter((e) => e.key !== key);
  const joined = entries.map((e) => formatBibEntry(e)).join("\n\n");
  return joined ? `${joined}\n` : "";
}

export function duplicateBibEntry(
  bibText: string,
  key: string
): { updatedBib: string; duplicated: BibEntry | null } {
  const entries = parseBibEntries(bibText);
  const idx = entries.findIndex((e) => e.key === key);
  if (idx === -1) return { updatedBib: bibText, duplicated: null };
  const existingKeys = new Set(entries.map((e) => e.key));
  const nextKey = uniqueBibKey(entries[idx].key, existingKeys);
  const copy: BibEntry = { ...entries[idx], key: nextKey };
  entries.splice(idx + 1, 0, copy);
  const joined = entries.map((e) => formatBibEntry(e)).join("\n\n");
  return { updatedBib: joined ? `${joined}\n` : "", duplicated: copy };
}

export function parseCrossRefResponse(payload: unknown): BibEntry[] {
  const obj = payload as { message?: { items?: unknown[]; DOI?: string } };
  const rawItems: Record<string, unknown>[] = Array.isArray(obj?.message?.items)
    ? (obj.message.items as Record<string, unknown>[])
    : obj?.message?.DOI
      ? [obj.message as Record<string, unknown>]
      : [];

  return rawItems.slice(0, 8).map((item, idx) => {
    const titles = item.title as string[] | undefined;
    const title = titles?.[0]?.trim() || "Untitled Work";
    const authors = item.author as Array<{ family?: string; given?: string }> | undefined;
    const authorStr =
      authors && authors.length > 0
        ? authors
            .slice(0, 4)
            .map((a) => [a.family, a.given].filter(Boolean).join(", "))
            .join(" and ")
        : "Unknown Author";
    const firstFamily = (authors?.[0]?.family || "ref")
      .toLowerCase()
      .replace(/[^a-z0-9]/g, "");
    const issued = item.issued as { "date-parts"?: number[][] } | undefined;
    const year = String(issued?.["date-parts"]?.[0]?.[0] ?? "2026");
    const container = item["container-title"] as string[] | undefined;
    const doi = typeof item.DOI === "string" ? item.DOI : undefined;
    const firstWord = title
      .toLowerCase()
      .replace(/[^a-z0-9\s]/g, "")
      .split(/\s+/)[0] || `work${idx}`;

    return {
      key: `${firstFamily}${year}${firstWord}`,
      entryType: "article",
      title,
      author: authorStr,
      year,
      venue: container?.[0],
      doi,
    };
  });
}

export function formatCitation(
  key: string,
  command: "cite" | "parencite" | "textcite" | "autocite" | "footcite",
  locator?: string
): string {
  const cleanLoc = locator?.trim();
  return cleanLoc ? `\\${command}[${cleanLoc}]{${key}}` : `\\${command}{${key}}`;
}

export function demystifyError(diag: LaTeXDiagnostic): DemystifiedError | null {
  const m = diag.message.toLowerCase();
  if (m.includes("undefined control sequence")) {
    return {
      title: "Unknown LaTeX Command",
      explanation:
        "A macro name is misspelled or requires a missing \\usepackage{...} in the preamble (e.g., amsmath, graphicx, booktabs).",
      fixLabel: "Add amsmath & graphicx",
      fixPackage: "\\usepackage{amsmath,amssymb,graphicx}",
    };
  }
  if (m.includes("missing $ inserted")) {
    return {
      title: "Math Symbol Outside Math Mode",
      explanation:
        "Underscores (_), carets (^), or math commands were used in plain text. Wrap math in $...$ or escape literal underscores as \\_.",
    };
  }
  if (m.includes("file") && m.includes("not found")) {
    return {
      title: "Missing Referenced File or Image",
      explanation:
        "Check that the figure or \\input{} file exists inside your project's relative figures/ folder.",
    };
  }
  if (m.includes("missing \\begin{document}")) {
    return {
      title: "Text Found Before \\begin{document}",
      explanation:
        "Only declarations and \\usepackage commands belong in the preamble before \\begin{document}.",
    };
  }
  if (m.includes("undefined") && m.includes("citation")) {
    return {
      title: "Unresolved Citation Key",
      explanation:
        "The \\cite{...} key does not match any entry in references.bib. Open the Citation Picker to add it.",
    };
  }
  return null;
}

export function runPreflightChecklist(
  source: string,
  bibText: string
): PreflightFinding[] {
  const findings: PreflightFinding[] = [];
  const bibKeys = new Set(parseBibEntries(bibText).map((e) => e.key));

  // 1. Check citations against references.bib
  const citeRe = /\\(?:cite|parencite|textcite|autocite|footcite)(?:\[[^\]]*\])*\{([^}]+)\}/g;
  const citedKeys = new Set<string>();
  let cm: RegExpExecArray | null;
  while ((cm = citeRe.exec(source)) !== null) {
    for (const rawKey of cm[1].split(",")) {
      const k = rawKey.trim();
      if (!k) continue;
      citedKeys.add(k);
      if (bibKeys.size > 0 && !bibKeys.has(k)) {
        findings.push({
          id: `missing-cite-${k}`,
          severity: "error",
          title: `Unresolved citation: ${k}`,
          detail: `Key '${k}' is cited in the manuscript but missing from references.bib.`,
        });
      }
    }
  }

  for (const key of bibKeys) {
    if (!citedKeys.has(key)) {
      findings.push({
        id: `uncited-${key}`,
        severity: "info",
        title: `Uncited bibliography entry: ${key}`,
        detail: `'${key}' is in references.bib but not referenced in the document.`,
      });
    }
  }

  // 2. Check \ref{} against \label{}
  const labels = new Set<string>();
  for (const lm of source.matchAll(/\\label\{([^}]+)\}/g)) {
    labels.add(lm[1].trim());
  }
  for (const rm of source.matchAll(/\\(?:ref|eqref|cref|Cref)\{([^}]+)\}/g)) {
    const key = rm[1].trim();
    if (!labels.has(key)) {
      findings.push({
        id: `missing-ref-${key}`,
        severity: "warning",
        title: `Unresolved cross-reference: ${key}`,
        detail: `No matching \\label{${key}} was found in this document.`,
      });
    }
  }

  // 3. Check absolute figure paths
  for (const fm of source.matchAll(/\\includegraphics(?:\[[^\]]*\])?\{([^}]+)\}/g)) {
    const path = fm[1].trim();
    if (path.startsWith("/") || /^[A-Za-z]:[\\/]/.test(path) || path.includes("..")) {
      findings.push({
        id: `abs-fig-${path}`,
        severity: "warning",
        title: `Non-portable figure path`,
        detail: `'${path}' should be a relative path under figures/ so it compiles on any machine.`,
      });
    }
  }

  // 4. Straight quotes hygiene
  if (/(^|\s)"[^"]+"/.test(source)) {
    findings.push({
      id: "straight-quotes",
      severity: "info",
      title: "Straight double quotes detected",
      detail: "Prefer LaTeX typographic quotes (``text'') or \\enquote{text}.",
    });
  }

  return findings;
}

export function generateBooktabsTable(
  grid: string[][],
  alignments: ("l" | "c" | "r")[],
  caption: string,
  label: string
): string {
  const cols = alignments.join("");
  const header = grid[0]
    .map((cell) => `\\textbf{${cell.trim() || "Col"}}`)
    .join(" & ");
  const bodyRows = grid
    .slice(1)
    .map((row) => `    ${row.map((c) => c.trim()).join(" & ")} \\\\`)
    .join("\n");

  return [
    "\\begin{table}[htbp]",
    "  \\centering",
    `  \\begin{tabular}{${cols}}`,
    "    \\toprule",
    `    ${header} \\\\`,
    "    \\midrule",
    bodyRows,
    "    \\bottomrule",
    "  \\end{tabular}",
    `  \\caption{${caption.trim() || "Data summary."}}`,
    `  \\label{${label.trim() || "tab:summary"}}`,
    "\\end{table}",
  ].join("\n");
}

export function generatePGFPlotsChart(
  csvText: string,
  chartType: "line" | "bar" | "scatter",
  title: string,
  xLabel: string,
  yLabel: string
): string {
  const rows = csvText
    .split(/\r?\n/)
    .map((r) => r.trim())
    .filter(Boolean)
    .map((r) => r.split(",").map((c) => c.trim()));
  const coords = rows
    .filter((r) => r.length >= 2 && !Number.isNaN(Number(r[0])) && !Number.isNaN(Number(r[1])))
    .map((r) => `(${r[0]},${r[1]})`)
    .join(" ");

  const axisOpt = chartType === "bar" ? "ybar, " : "";
  const plotOpt =
    chartType === "scatter"
      ? "[only marks, mark=*]"
      : chartType === "bar"
        ? "[fill=blue!40]"
        : "[thick, mark=*]";

  return [
    "\\begin{figure}[htbp]",
    "  \\centering",
    "  \\begin{tikzpicture}",
    `    \\begin{axis}[${axisOpt}width=0.82\\textwidth, height=5.5cm, grid=major, title={${title}}, xlabel={${xLabel}}, ylabel={${yLabel}}]`,
    `      \\addplot${plotOpt} coordinates { ${coords || "(1,2) (2,4) (3,6)"} };`,
    "    \\end{axis}",
    "  \\end{tikzpicture}",
    `  \\caption{${title || "Generated plot."}}`,
    "\\end{figure}",
  ].join("\n");
}

export function computeDocumentStats(source: string): {
  proseWords: number;
  abstractWords: number;
} {
  const cleanProse = (text: string) =>
    text
      .replace(/(^|[^\\])%.*/gm, "$1")
      .replace(/\\begin\{[^}]+\}|\\end\{[^}]+\}/g, " ")
      .replace(/\\[a-zA-Z@]+(?:\[[^\]]*\])?/g, " ")
      .replace(/[{}[\]$\\]/g, " ")
      .trim();

  const bodyMatch = /\\begin\{document\}([\s\S]*?)\\end\{document\}/.exec(source);
  const body = bodyMatch ? bodyMatch[1] : source;
  const proseClean = cleanProse(body);
  const proseWords = proseClean ? proseClean.split(/\s+/).length : 0;

  const absMatch = /\\begin\{abstract\}([\s\S]*?)\\end\{abstract\}/.exec(source);
  const absClean = absMatch ? cleanProse(absMatch[1]) : "";
  const abstractWords = absClean ? absClean.split(/\s+/).length : 0;

  return { proseWords, abstractWords };
}

export function getContextSuggestions(
  source: string,
  cursorLine: number
): ContextSuggestion[] {
  const lines = source.split(/\r?\n/);
  const upToCursor = lines.slice(0, cursorLine).join("\n");

  if (!source.trim()) {
    return [
      {
        title: "Start a Minimal Article",
        detail: "Insert a ready-to-compile article skeleton.",
        snippet:
          "\\documentclass{article}\n\\begin{document}\nHello \\LaTeX!\n\\end{document}\n",
      },
    ];
  }

  if (!upToCursor.includes("\\begin{document}")) {
    return [
      {
        title: "Add Math & Tables Packages",
        detail: "Include amsmath, amssymb, and booktabs in your preamble.",
        snippet: "\\usepackage{amsmath,amssymb,booktabs}",
      },
      {
        title: "Alias \\emph to \\textit",
        detail: "Force \\emph{...} to render cleanly as italic text.",
        snippet: "\\let\\emph\\textit",
      },
      {
        title: "Add BibLaTeX References",
        detail: "Enable references.bib with IEEE citation formatting.",
        snippet:
          "\\usepackage[style=ieee,backend=biber]{biblatex}\n\\addbibresource{references.bib}",
      },
    ];
  }

  const lastExplOn = upToCursor.lastIndexOf("\\ExplSyntaxOn");
  const lastExplOff = upToCursor.lastIndexOf("\\ExplSyntaxOff");
  if (lastExplOn > lastExplOff) {
    return [
      {
        title: "Define xparse Document Command",
        detail: "Create a modern user-facing command with optional + mandatory args.",
        snippet:
          "\\NewDocumentCommand{\\MyCmd}{ O{opt} m }\n  {\n    #1:~#2\n  }",
      },
      {
        title: "Define expl3 Helper Function",
        detail: "Declare an internal LaTeX3 function with signature.",
        snippet: "\\cs_new:Npn \\my_helper:nn #1 #2 { #1 + #2 }",
      },
    ];
  }

  return [
    {
      title: "Insert Section",
      detail: "Add a new numbered section heading.",
      snippet: "\\section{New Section}\n",
    },
    {
      title: "Insert Numbered Equation",
      detail: "Add a labeled equation environment.",
      snippet: "\\begin{equation}\n  y = mx + b\n  \\label{eq:linear}\n\\end{equation}",
    },
    {
      title: "Insert Citation",
      detail: "Cite an entry from references.bib.",
      snippet: "\\cite{key}",
    },
  ];
}
