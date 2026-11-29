import type { StarterTemplate } from "./types";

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
Welcome to \\Badge{LaTeXaP Desktop} powered by an embedded \\textbf{Tectonic} engine with live PDF preview and bidirectional \\textbf{SyncTeX}.

\\section{Mathematical Typesetting}
Using our custom \\texttt{expl3} command:
\\[
  \\BaselSum{1}{\\infty} = \\frac{\\pi^2}{6}
\\]

\\subsection{Try Bidirectional SyncTeX}
Hold \\texttt{Ctrl} (or \\texttt{\\textbackslash cmd} on macOS) and click any line in the PDF preview to jump straight to its source line in the editor.

\\end{document}
`,
  },
  {
    id: "academic-article",
    name: "Academic Research Article",
    subtitle: "Two-column IEEE-style layout with abstract & equations",
    category: "Academic",
    content: `\\documentclass[10pt,twocolumn]{article}
\\usepackage[margin=0.8in]{geometry}
\\usepackage{amsmath,amssymb,booktabs}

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
Let $f: \\mathbb{R}^n \\to \\mathbb{R}$ be a smooth objective function. We minimize:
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
];
