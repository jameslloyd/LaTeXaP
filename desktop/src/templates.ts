import type { CodeSnippet, CTANPackage, StarterTemplate } from "./types";

export const STARTER_TEMPLATES: StarterTemplate[] = [
  {
    id: "minimal-blank",
    name: "Minimal Blank Document",
    subtitle: "Clean article starter ready for instant compilation",
    category: "Core",
    content: `\\documentclass{article}
\\usepackage{graphicx}

\\title{Untitled Document}
\\author{Author}
\\date{\\today}

\\begin{document}

\\maketitle

\\section{Introduction}

Start writing your document here.

\\end{document}
`,
  },
  {
    id: "latex3-studio",
    name: "LaTeX3 (expl3 + xparse) Studio",
    subtitle: "Demonstrates ExplSyntaxOn, NewDocumentCommand & math",
    category: "LaTeX3",
    content: `\\documentclass[11pt]{article}
\\usepackage[margin=1in]{geometry}
\\usepackage{amsmath,amssymb}
\\usepackage{xcolor}

\\ExplSyntaxOn
\\NewDocumentCommand{\\Badge}{ O{blue!15} m }
  {
    \\colorbox{#1}{\\textbf{\\textsf{#2}}}
  }
\\cs_new:Npn \\latexap_sum_formula:nn #1 #2
  {
    \\sum_{k=#1}^{#2} \\frac{1}{k^2}
  }
\\NewDocumentCommand{\\BaselSum}{ m m }
  {
    \\latexap_sum_formula:nn {#1} {#2}
  }
\\ExplSyntaxOff

\\title{LaTeXaP — Modern \\LaTeX3 Studio}
\\author{Windows \\& Cross-Platform Edition}
\\date{\\today}

\\begin{document}
\\maketitle

\\section{Overview}
Welcome to \\Badge{LaTeXaP Desktop} powered by an embedded \\textbf{Tectonic} engine with live PDF preview, GitHub Multi-Project Storage, and bidirectional \\textbf{SyncTeX}.

\\section{Mathematical Typesetting}
Using our custom \\texttt{expl3} command:
\\[
  \\BaselSum{1}{\\infty} = \\frac{\\pi^2}{6}
\\]

\\subsection{Try Bidirectional SyncTeX}
Hold \\texttt{Ctrl} (or \\texttt{Cmd} on macOS) and click any line in the PDF preview to jump straight to its source line in the editor.

\\end{document}
`,
  },
  {
    id: "ieee-conference",
    name: "IEEE Conference Paper",
    subtitle: "Two-column technical manuscript with abstract & booktabs",
    category: "Academic",
    content: `\\documentclass[10pt,twocolumn]{article}
\\usepackage[margin=0.8in]{geometry}
\\usepackage{amsmath,amssymb,booktabs,graphicx}

\\title{Efficient Typesetting Workflows for Modern Research}
\\author{Jane Doe \\\\ Department of Computer Science}
\\date{\\today}

\\begin{document}
\\maketitle

\\begin{abstract}
We present a streamlined authoring workflow combining real-time \\LaTeX3 compilation, structured diagnostics, and bidirectional SyncTeX navigation.
\\end{abstract}

\\section{Introduction}
Reproducible academic manuscripts benefit from fast feedback loops and clean version control.

\\section{Methodology}
Let $f: \\mathbb{R}^n \\to \\mathbb{R}$ be a smooth objective function:
\\begin{equation}
  \\theta^* = \\arg\\min_{\\theta} \\mathcal{L}(\\theta) + \\lambda \\|\\theta\\|_2^2
\\end{equation}

\\section{Results}
\\begin{table}[h]
  \\centering
  \\begin{tabular}{lcc}
    \\toprule
    Engine & Cold Start & Incremental \\\\
    \\midrule
    Tectonic & 1.8 s & 0.35 s \\\\
    Legacy TeX & 4.2 s & 1.10 s \\\\
    \\bottomrule
  \\end{tabular}
  \\caption{Representative compilation timings.}
\\end{table}

\\section{Conclusion}
Embedded Tectonic removes local TeX distribution friction across Windows and macOS.

\\end{document}
`,
  },
  {
    id: "apa7-student",
    name: "APA 7th Ed. Student Paper",
    subtitle: "Double-spaced 1-inch margins with title block & references",
    category: "Academic",
    content: `\\documentclass[12pt]{article}
\\usepackage[margin=1in]{geometry}
\\usepackage{setspace}
\\usepackage{csquotes}
\\usepackage[style=apa,backend=biber]{biblatex}
\\addbibresource{references.bib}

\\title{Psychological Perspectives on Reproducible Writing}
\\author{Student Name \\\\ Department of Psychology, University}
\\date{\\today}

\\begin{document}
\\maketitle
\\doublespacing

\\begin{abstract}
Write a concise 150--250 word summary of your study, methods, and key findings.
\\end{abstract}

\\section{Introduction}
Introduce your research question and contextualize prior literature.

\\section{Method}
Describe participants, materials, and analytic procedures.

\\section{Discussion}
Interpret findings, limitations, and future directions.

\\printbibliography
\\end{document}
`,
  },
  {
    id: "stem-lab",
    name: "STEM Lab Report",
    subtitle: "SI units (siunitx), equations, and experimental error tables",
    category: "Academic",
    content: `\\documentclass[11pt]{article}
\\usepackage[margin=1in]{geometry}
\\usepackage{amsmath,amssymb,siunitx,booktabs,graphicx}

\\title{Lab Report: Measurement of Gravitational Acceleration}
\\author{Lab Partner A \\& Lab Partner B}
\\date{\\today}

\\begin{document}
\\maketitle

\\section{Objective}
Determine local gravitational acceleration $g$ using a simple pendulum of length $L = \\qty{1.00}{\\meter}$.

\\section{Theory}
For small angles, the period $T$ obeys:
\\begin{equation}
  T = 2\\pi \\sqrt{\\frac{L}{g}} \\implies g = \\frac{4\\pi^2 L}{T^2}
\\end{equation}

\\section{Experimental Data}
\\begin{table}[h]
  \\centering
  \\begin{tabular}{S[table-format=1.2] S[table-format=1.3]}
    \\toprule
    {Length (\\unit{\\meter})} & {Period (\\unit{\\second})} \\\\
    \\midrule
    0.50 & 1.421 \\\\
    1.00 & 2.008 \\\\
    \\bottomrule
  \\end{tabular}
  \\caption{Pendulum timing trials.}
\\end{table}

\\end{document}
`,
  },
  {
    id: "beamer-slides",
    name: "Beamer Presentation Slides",
    subtitle: "Clean academic talk deck with Madrid theme & math blocks",
    category: "Slides",
    content: `\\documentclass{beamer}
\\usetheme{Madrid}
\\usecolortheme{default}

\\title{Modern \\LaTeX3 Research Workflows}
\\author{Speaker Name}
\\institute{University Department}
\\date{\\today}

\\begin{document}

\\frame{\\titlepage}

\\begin{frame}{Motivation}
  \\begin{itemize}
    \\item Instant compilation with embedded Tectonic
    \\item Bidirectional SyncTeX navigation
    \\item Built-in GitHub Multi-Project Storage
  \\end{itemize}
\\end{frame}

\\begin{frame}{Key Theorem}
  \\begin{block}{Gaussian Integral}
    \\[
      \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
    \\]
  \\end{block}
\\end{frame}

\\end{document}
`,
  },
];

export const CTAN_PACKAGES: CTANPackage[] = [
  { name: "amsmath", category: "Math", summary: "Aligned equations, matrices & math operators", snippet: "\\usepackage{amsmath,amssymb}" },
  { name: "geometry", category: "Layout", summary: "Clean page margins and paper sizes", snippet: "\\usepackage[margin=1in]{geometry}" },
  { name: "graphicx", category: "Figures", summary: "Insert PNG/JPG/PDF figures via \\includegraphics", snippet: "\\usepackage{graphicx}" },
  { name: "booktabs", category: "Tables", summary: "Publication-quality \\toprule / \\midrule / \\bottomrule", snippet: "\\usepackage{booktabs}" },
  { name: "biblatex", category: "Citations", summary: "Modern bibliography styles (APA, IEEE, ACM)", snippet: "\\usepackage[style=ieee,backend=biber]{biblatex}\n\\addbibresource{references.bib}" },
  { name: "siunitx", category: "STEM", summary: "SI units (\\qty, \\unit) and decimal table alignment", snippet: "\\usepackage{siunitx}" },
  { name: "pgfplots", category: "Charts", summary: "Publication vector charts & plots from CSV data", snippet: "\\usepackage{pgfplots}\n\\pgfplotsset{compat=1.18}" },
  { name: "subcaption", category: "Figures", summary: "Side-by-side subfigures with independent labels", snippet: "\\usepackage{subcaption}" },
  { name: "hyperref", category: "Navigation", summary: "Clickable links, URLs, and PDF bookmarks", snippet: "\\usepackage[hidelinks]{hyperref}" },
  { name: "cleveref", category: "Navigation", summary: "Smart cross-references (\\cref{fig:1})", snippet: "\\usepackage{cleveref}" },
  { name: "setspace", category: "Typography", summary: "Double-spacing and 1.5x line spacing", snippet: "\\usepackage{setspace}\n\\doublespacing" },
  { name: "lineno", category: "Review", summary: "Line numbers for peer/blind review manuscripts", snippet: "\\usepackage{lineno}\n\\linenumbers" },
  { name: "fontspec", category: "Fonts", summary: "Use TrueType/OpenType system & custom fonts", snippet: "\\usepackage{fontspec}" },
  { name: "mhchem", category: "STEM", summary: "Chemical formulas and reaction arrows (\\ce{H2O})", snippet: "\\usepackage[version=4]{mhchem}" },
];

export const CODE_SNIPPETS: CodeSnippet[] = [
  {
    id: "alias-emph-textit",
    title: "Alias \\emph to \\textit",
    category: "Typography",
    code: "\\let\\emph\\textit",
  },
  {
    id: "expl3-command",
    title: "LaTeX3 NewDocumentCommand",
    category: "LaTeX3",
    code: "\\ExplSyntaxOn\n\\NewDocumentCommand{\\MyMacro}{ O{default} m }\n  {\n    \\textbf{#1}:~#2\n  }\n\\ExplSyntaxOff",
  },
  {
    id: "equation-block",
    title: "Numbered Equation",
    category: "Math",
    code: "\\begin{equation}\n  E = mc^2\n  \\label{eq:einstein}\n\\end{equation}",
  },
  {
    id: "align-block",
    title: "Aligned Multi-line Math",
    category: "Math",
    code: "\\begin{align}\n  a &= b + c \\\\\n    &= d + e\n\\end{align}",
  },
  {
    id: "booktabs-table",
    title: "Booktabs Academic Table",
    category: "Tables",
    code: "\\begin{table}[htbp]\n  \\centering\n  \\begin{tabular}{lcc}\n    \\toprule\n    Model & Accuracy & Latency \\\\\n    \\midrule\n    Baseline & 88.4\\% & 12 ms \\\\\n    Proposed & 94.1\\% & 9 ms \\\\\n    \\bottomrule\n  \\end{tabular}\n  \\caption{Benchmark comparison.}\n  \\label{tab:results}\n\\end{table}",
  },
  {
    id: "figure-single",
    title: "Centered Figure",
    category: "Figures",
    code: "\\begin{figure}[htbp]\n  \\centering\n  \\includegraphics[width=0.75\\textwidth]{figures/example.png}\n  \\caption{Figure caption.}\n  \\label{fig:example}\n\\end{figure}",
  },
];

export const CTAN_FONT_PRESETS = [
  { name: "Libertinus (Classic Serif)", snippet: "\\usepackage{libertinus}" },
  { name: "EB Garamond", snippet: "\\usepackage{ebgaramond}" },
  { name: "Fira Sans & Mono", snippet: "\\usepackage{FiraSans}\n\\usepackage{FiraMono}" },
  { name: "IBM Plex", snippet: "\\usepackage{plex-serif}\n\\usepackage{plex-sans}" },
  { name: "Latin Modern", snippet: "\\usepackage{lmodern}" },
  { name: "TeX Gyre Pagella (Palatino)", snippet: "\\usepackage{tgpagella}" },
];

export interface PaperWizardConfig {
  title: string;
  author: string;
  institution: string;
  paperSize: "letterpaper" | "a4paper";
  fontSizePt: 10 | 11 | 12;
  twoColumn: boolean;
  doubleSpacing: boolean;
  blindReview: boolean;
  bibStyle: "none" | "apa" | "ieee" | "acm" | "mla" | "chicago-authordate" | "nature";
  aliasEmphToTextit: boolean;
}

function escapeTeX(s: string): string {
  return s
    .replace(/\\/g, "\\textbackslash{}")
    .replace(/&/g, "\\&")
    .replace(/%/g, "\\%")
    .replace(/\$/g, "\\$")
    .replace(/#/g, "\\#")
    .replace(/_/g, "\\_");
}

export function generateWizardDocument(cfg: PaperWizardConfig): string {
  const opts = [`${cfg.fontSizePt}pt`, cfg.paperSize];
  if (cfg.twoColumn) opts.push("twocolumn");

  const lines: string[] = [
    `\\documentclass[${opts.join(",")}]{article}`,
    `\\usepackage[margin=1in]{geometry}`,
    `\\usepackage{amsmath,amssymb,graphicx,booktabs}`,
  ];

  if (cfg.doubleSpacing) lines.push(`\\usepackage{setspace}`);
  if (cfg.blindReview) lines.push(`\\usepackage{lineno}`);
  if (cfg.bibStyle !== "none") {
    lines.push(`\\usepackage{csquotes}`);
    lines.push(`\\usepackage[style=${cfg.bibStyle},backend=biber]{biblatex}`);
    lines.push(`\\addbibresource{references.bib}`);
  }
  if (cfg.aliasEmphToTextit) {
    lines.push(`\\let\\emph\\textit`);
  }

  lines.push("");
  lines.push(`\\title{${escapeTeX(cfg.title.trim() || "Untitled Document")}}`);
  if (cfg.blindReview) {
    lines.push(`\\author{Anonymous Author(s)}`);
  } else {
    const authorLine = cfg.institution.trim()
      ? `${escapeTeX(cfg.author.trim() || "Author")} \\\\ ${escapeTeX(cfg.institution.trim())}`
      : escapeTeX(cfg.author.trim() || "Author");
    lines.push(`\\author{${authorLine}}`);
  }
  lines.push(`\\date{\\today}`);
  lines.push("");
  lines.push(`\\begin{document}`);
  if (cfg.blindReview) lines.push(`\\linenumbers`);
  lines.push(`\\maketitle`);
  if (cfg.doubleSpacing) lines.push(`\\doublespacing`);
  lines.push("");
  lines.push(`\\begin{abstract}`);
  lines.push(`Summarize the motivation, methodology, and principal findings here.`);
  lines.push(`\\end{abstract}`);
  lines.push("");
  lines.push(`\\section{Introduction}`);
  lines.push(`Introduce the problem context and research objectives.`);
  lines.push("");
  lines.push(`\\section{Methodology}`);
  lines.push(`Detail the experimental or analytical setup.`);
  lines.push("");
  lines.push(`\\section{Conclusion}`);
  lines.push(`Summarize key takeaways and future work.`);
  if (cfg.bibStyle !== "none") {
    lines.push("");
    lines.push(`\\printbibliography`);
  }
  lines.push(`\\end{document}`);
  lines.push("");
  return lines.join("\n");
}
