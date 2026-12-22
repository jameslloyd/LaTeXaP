//! Complete 13-template LaTeXaP Starter Catalog, Paper Setup Wizard, CTAN Package Browser,
//! CTAN Font Presets, and LaTeX3 (`expl3` + `xparse`) Snippet Library.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TemplateCategory {
    LaTeX3Core,
    AcademicPapers,
    StemAndTheses,
}

impl TemplateCategory {
    pub const ALL: [TemplateCategory; 3] = [
        Self::LaTeX3Core,
        Self::AcademicPapers,
        Self::StemAndTheses,
    ];

    pub const fn label(self) -> &'static str {
        match self {
            Self::LaTeX3Core => "LaTeX3 Core",
            Self::AcademicPapers => "Academic Papers",
            Self::StemAndTheses => "STEM & Theses",
        }
    }
}

#[derive(Debug, Clone)]
pub struct StarterTemplate {
    pub id: &'static str,
    pub name: &'static str,
    pub subtitle: &'static str,
    pub category: TemplateCategory,
    pub source: &'static str,
    pub default_bib: &'static str,
}

pub const DEFAULT_REFERENCES_BIB: &str = r#"@article{knuth1984literate,
  author = {Donald E. Knuth},
  title = {Literate Programming},
  journal = {The Computer Journal},
  year = {1984},
  volume = {27},
  number = {2},
  pages = {97--111},
  doi = {10.1093/comjnl/27.2.97},
}

@article{nesterov1983method,
  author = {Yurii Nesterov},
  title = {A Method for Solving the Convex Programming Problem with Convergence Rate $O(1/k^2)$},
  journal = {Doklady AN USSR},
  year = {1983},
  volume = {269},
  pages = {543--547},
}

@book{lamport1994latex,
  author = {Leslie Lamport},
  title = {LaTeX: A Document Preparation System},
  publisher = {Addison-Wesley},
  year = {1994},
  edition = {2nd},
}

@inproceedings{vaswani2017attention,
  author = {Ashish Vaswani and Noam Shazeer and Niki Parmar and Jakob Uszkoreit and Llion Jones and Aidan N. Gomez and Lukasz Kaiser and Illia Polosukhin},
  title = {Attention Is All You Need},
  booktitle = {Advances in Neural Information Processing Systems},
  year = {2017},
  volume = {30},
}
"#;

pub const STARTER_TEMPLATES: &[StarterTemplate] = &[
    StarterTemplate {
        id: "expl3-showcase",
        name: "LaTeX3 (expl3 + xparse) Showcase",
        subtitle: "Recursive l3int factorials, l3seq badge lists, l3fp harmonic tables & xparse environments",
        category: TemplateCategory::LaTeX3Core,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[11pt,a4paper]{article}
\usepackage[margin=1in]{geometry}
\usepackage{amsmath,amssymb,amsthm,mathtools}
\usepackage{booktabs}
\usepackage{xcolor}
\usepackage[colorlinks=true,linkcolor=blue!70!black,citecolor=teal!70!black,urlcolor=blue!70!black]{hyperref}
\usepackage{expl3}
\usepackage{xparse}

\definecolor{accent}{RGB}{32,96,192}
\definecolor{codebg}{RGB}{245,247,250}

\ExplSyntaxOn
% 1. Expandable recursive integer factorial using l3int
\cs_new:Npn \latexap_factorial:n #1
  {
    \int_compare:nNnTF {#1} < {2}
      { 1 }
      { \int_eval:n { (#1) * \latexap_factorial:n { \int_eval:n { #1 - 1 } } } }
  }
\NewExpandableDocumentCommand{\ExpandFactorial}{ m }
  { \latexap_factorial:n {#1} }

% 2. Comma-list to styled pill sequence using l3seq
\seq_new:N \l_latexap_items_seq
\NewDocumentCommand{\BadgeList}{ O{accent} m }
  {
    \seq_set_from_clist:Nn \l_latexap_items_seq {#2}
    \seq_map_inline:Nn \l_latexap_items_seq
      { \fcolorbox{#1}{#1!10}{\strut\footnotesize\texttt{##1}}\hspace{4pt} }
  }

% 3. High-precision floating-point row generator using l3fp
\NewDocumentCommand{\HarmonicRow}{ m }
  {
    $#1$ & $\fp_eval:n { round(1 / (#1), 5) }$ & $\fp_eval:n { round(ln(#1 + 1), 5) }$ \\
  }

% 4. Custom callout environment with xparse
\NewDocumentEnvironment{CalloutBox}{ O{Note} m }
  {
    \par\medskip\noindent
    \begin{tabular}{|p{0.94\textwidth}}
      \textbf{\textcolor{accent}{#1 — #2}}\\[2pt]
  }
  {
    \end{tabular}\par\medskip
  }
\ExplSyntaxOff

\title{\textbf{LaTeXaP — Native Rust LaTeX3 (\texttt{expl3} + \texttt{xparse}) Studio}}
\author{LaTeXaP Performance Engine}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
This showcase demonstrates programmable \LaTeX3 (\texttt{expl3} and \texttt{xparse}) compiled live in Rust with native Apple Silicon Metal GPU rendering and sub-millisecond bidirectional Sync\TeX.
\end{abstract}

\section{Programmable \texttt{expl3} Macros \& Sequences}
Active engine capabilities: \BadgeList{expl3,xparse,Tectonic 0.17,CoreGraphics Metal,SyncTeX}

Using expandable \texttt{l3int} recursion directly inside math mode:
\begin{align}
  5! &= \ExpandFactorial{5}, &
  7! &= \ExpandFactorial{7}, &
  10! &= \ExpandFactorial{10}.
\end{align}

\begin{CalloutBox}[SyncTeX Tip]{Bidirectional Navigation}
Hold \textbf{Command} (\texttt{Cmd-Click}) or double-click anywhere on the rendered PDF preview to jump directly to the corresponding source line, or toggle \textbf{Follow Cursor} (\texttt{Opt+Cmd+J}) for live tracking.
\end{CalloutBox}

\section{Floating-Point Scientific Table (\texttt{l3fp})}
\begin{table}[htbp]
  \centering
  \caption{Values computed at compile time via \texttt{\textbackslash fp\_eval:n}.}
  \label{tab:harmonic}
  \begin{tabular}{@{}ccc@{}}
    \toprule
    \textbf{Index $n$} & \textbf{Reciprocal $1/n$} & \textbf{Logarithmic $\ln(n+1)$} \\
    \midrule
    \HarmonicRow{1}
    \HarmonicRow{2}
    \HarmonicRow{4}
    \HarmonicRow{8}
    \bottomrule
  \end{tabular}
\end{table}

\section{Unitary Fourier Analysis}
Referencing Table~\ref{tab:harmonic}, the continuous unitary Fourier transform is defined by:
\begin{equation}
  \hat{f}(\xi) = \int_{-\infty}^{\infty} f(x)\, e^{-2\pi i x \xi}\, \mathrm{d}x.
\end{equation}

\end{document}
"#,
    },
    StarterTemplate {
        id: "minimal-blank",
        name: "Minimal Blank Document",
        subtitle: "Clean default article ready for fast drafting",
        category: TemplateCategory::AcademicPapers,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[11pt,a4paper]{article}
\usepackage[margin=1in]{geometry}
\usepackage{graphicx}
\usepackage{amsmath}

\title{Untitled Document}
\author{Author}
\date{\today}

\begin{document}
\maketitle

\section{Introduction}
Start writing your document here.

\end{document}
"#,
    },
    StarterTemplate {
        id: "academic-paper",
        name: "Academic Research Article",
        subtitle: "Two-column research article with theorems, expl3 math delimiters & bibliography",
        category: TemplateCategory::LaTeX3Core,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[10pt,twocolumn,a4paper]{article}
\usepackage[top=0.85in,bottom=0.9in,left=0.7in,right=0.7in,columnsep=0.28in]{geometry}
\usepackage{amsmath,amssymb,amsthm,mathtools}
\usepackage{booktabs}
\usepackage{xcolor}
\usepackage[colorlinks=true,linkcolor=blue!70!black,citecolor=teal!70!black]{hyperref}
\usepackage{expl3}
\usepackage{xparse}

\newtheorem{theorem}{Theorem}
\newtheorem{lemma}{Lemma}
\newtheorem{proposition}{Proposition}
\newtheorem{definition}{Definition}

\ExplSyntaxOn
\NewDocumentCommand{\norm}{ s m }
  { \IfBooleanTF {#1} { \left\lVert #2 \right\rVert } { \lVert #2 \rVert } }
\NewDocumentCommand{\ip}{ s m m }
  { \IfBooleanTF {#1} { \left\langle #2, #3 \right\rangle } { \langle #2, #3 \rangle } }
\NewDocumentCommand{\R}{}{\mathbb{R}}
\clist_new:N \l_paper_keywords_clist
\NewDocumentCommand{\Keywords}{ m }
  {
    \clist_set:Nn \l_paper_keywords_clist {#1}
    \noindent\textbf{Keywords:}~\clist_use:Nn \l_paper_keywords_clist { ~\textbullet~ }
  }
\ExplSyntaxOff

\title{\textbf{Accelerated First-Order Optimization via Lyapunov Potentials}}
\author{Jane Doe \\ Department of Applied Mathematics}
\date{\today}

\begin{document}
\twocolumn[
  \begin{@twocolumnfalse}
    \maketitle
    \begin{abstract}
      We present a concise potential-function proof of Nesterov's accelerated gradient method achieving optimal $\mathcal{O}(1/k^2)$ convergence on $L$-smooth convex objectives.
    \end{abstract}
    \vspace{4pt}
    \Keywords{Convex Optimization, Accelerated Gradient, Lyapunov Analysis, LaTeX3}
    \vspace{14pt}
  \end{@twocolumnfalse}
]

\section{Problem Formulation}\label{sec:problem}
Consider minimizing a continuously differentiable convex function $f : \R^d \to \R$ satisfying $L$-smoothness:
\begin{equation}\label{eq:smooth}
  \norm{\nabla f(x) - \nabla f(y)} \le L \norm{x - y}, \quad \forall x, y \in \R^d.
\end{equation}

\begin{theorem}[Accelerated Convergence]\label{thm:accel}
Let $\{x_k\}$ be generated by Nesterov's scheme~\cite{nesterov1983} with step size $\eta = 1/L$. Then for all $k \ge 1$:
\begin{equation}
  f(x_k) - f(x^\star) \le \frac{2 L \norm*{x_0 - x^\star}^2}{(k + 1)^2}.
\end{equation}
\end{theorem}

\section{Complexity Comparison}
Table~\ref{tab:rates} summarizes iteration complexity to reach $f(x_k) - f(x^\star) \le \varepsilon$.

\begin{table}[htbp]
  \centering
  \caption{Oracle complexity on $L$-smooth convex functions.}
  \label{tab:rates}
  \begin{tabular}{@{}lcc@{}}
    \toprule
    \textbf{Method} & \textbf{Rate} & \textbf{Iterations} \\
    \midrule
    Gradient Descent & $\mathcal{O}(1/k)$ & $\mathcal{O}(L / \varepsilon)$ \\
    Heavy Ball~\cite{polyak1964} & Local linear & $\mathcal{O}(\sqrt{\kappa}\log(1/\varepsilon))$ \\
    Nesterov AGD~\cite{nesterov1983} & $\mathcal{O}(1/k^2)$ & $\mathcal{O}(\sqrt{L / \varepsilon})$ \\
    \bottomrule
  \end{tabular}
\end{table}

\begin{thebibliography}{9}
\bibitem{nesterov1983}
Y.~Nesterov, ``A method for solving the convex programming problem with convergence rate $O(1/k^2)$,'' \emph{Dokl. Akad. Nauk SSSR}, vol.~269, pp.~543--547, 1983.
\bibitem{polyak1964}
B.~T. Polyak, ``Some methods of speeding up the convergence of iteration methods,'' \emph{USSR Comput. Math. Math. Phys.}, vol.~4, no.~5, pp.~1--17, 1964.
\end{thebibliography}

\end{document}
"#,
    },
    StarterTemplate {
        id: "tikz-graphics",
        name: "TikZ & PGF Vector Diagrams",
        subtitle: "Finite state automata & parametric polar rose curves rendered in vector PDF",
        category: TemplateCategory::LaTeX3Core,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[11pt,a4paper]{article}
\usepackage[margin=1in]{geometry}
\usepackage{amsmath,amssymb}
\usepackage{tikz}
\usetikzlibrary{arrows.meta,positioning,calc}
\usepackage{expl3}
\usepackage{xparse}

\title{\textbf{Vector Graphics \& Automata with TikZ and \LaTeX3}}
\author{LaTeXaP Vector Studio}
\date{\today}

\begin{document}
\maketitle

\section{Finite-State Automaton}
\begin{center}
\begin{tikzpicture}[
  >={Stealth[round]},
  node distance=2.8cm,
  state/.style={circle, draw=blue!75!black, thick, fill=blue!6, minimum size=1.05cm, font=\bfseries}
]
  \node[state] (q0) {$q_0$};
  \node[state, right=of q0] (q1) {$q_1$};
  \node[state, double, right=of q1] (q2) {$q_2$};

  \draw[->, thick] (q0) edge[bend left=22] node[above] {$\alpha$} (q1);
  \draw[->, thick] (q1) edge[bend left=22] node[below] {$\beta$} (q0);
  \draw[->, thick] (q1) -- node[above] {$\gamma$} (q2);
\end{tikzpicture}
\end{center}

\section{Parametric Polar Rose $r(\theta) = 2.2 \cos(3\theta)$}
\begin{center}
\begin{tikzpicture}[scale=1.15]
  \draw[->, gray!60] (-2.6,0) -- (2.6,0) node[right] {$x$};
  \draw[->, gray!60] (0,-2.6) -- (0,2.6) node[above] {$y$};
  \draw[thick, teal!80!black, domain=0:360, samples=280, smooth, variable=\t]
    plot ({2.2*cos(3*\t)*cos(\t)}, {2.2*cos(3*\t)*sin(\t)});
\end{tikzpicture}
\end{center}

\end{document}
"#,
    },
    StarterTemplate {
        id: "l3keys-package-demo",
        name: "LaTeX3 Key-Value Interface (l3keys)",
        subtitle: "Declarative key-value UI components built with \\keys_define:nn and xparse",
        category: TemplateCategory::LaTeX3Core,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[11pt,a4paper]{article}
\usepackage[margin=1in]{geometry}
\usepackage{xcolor}
\usepackage{expl3}
\usepackage{xparse}

\definecolor{indigo}{RGB}{57,73,171}
\definecolor{emerald}{RGB}{0,137,123}

\ExplSyntaxOn
\tl_new:N \l_card_title_tl
\tl_new:N \l_card_author_tl
\tl_new:N \l_card_color_tl
\bool_new:N \l_card_border_bool

\keys_define:nn { latexap / card }
  {
    title  .tl_set:N   = \l_card_title_tl,
    title  .initial:n  = {Untitled Card},
    author .tl_set:N   = \l_card_author_tl,
    author .initial:n  = {Anonymous},
    color  .tl_set:N   = \l_card_color_tl,
    color  .initial:n  = {indigo},
    border .bool_set:N = \l_card_border_bool,
    border .initial:n  = true,
  }

\NewDocumentCommand{\RenderCard}{ O{} +m }
  {
    \group_begin:
      \keys_set:nn { latexap / card } {#1}
      \par\medskip\noindent
      \bool_if:NTF \l_card_border_bool
        { \fcolorbox{\l_card_color_tl}{\l_card_color_tl!7} }
        { \colorbox{\l_card_color_tl!7} }
        {
          \begin{minipage}{0.94\linewidth}
            \vspace{5pt}
            \textbf{\textcolor{\l_card_color_tl}{\tl_use:N \l_card_title_tl}}
            \hfill {\footnotesize\emph{\tl_use:N \l_card_author_tl}}
            \par\smallskip #2 \vspace{5pt}
          \end{minipage}
        }
      \par\medskip
    \group_end:
  }
\ExplSyntaxOff

\title{\textbf{Declarative \texttt{l3keys} Component Architecture}}
\author{LaTeXaP Package Engineering}
\date{\today}

\begin{document}
\maketitle

\section{Key-Value Driven Document Components}
\RenderCard[title={Zero-Overhead Key Parsing}, author={l3keys module}, color=indigo]{
  Using \texttt{\textbackslash keys\_define:nn}, complex package interfaces stay clean, strongly typed, and self-documenting.
}

\RenderCard[title={Borderless Variant}, author={Design System}, color=emerald, border=false]{
  Setting \texttt{border=false} switches the underlying \texttt{expl3} boolean branch at expansion time.
}

\end{document}
"#,
    },
    StarterTemplate {
        id: "python-scientific",
        name: "Python & Scientific Computing in LaTeX3",
        subtitle: "Syntax-colored Python listings paired with numerical convergence tables",
        category: TemplateCategory::LaTeX3Core,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[11pt,a4paper]{article}
\usepackage[margin=1in]{geometry}
\usepackage{amsmath,amssymb,booktabs,xcolor,listings}
\usepackage{expl3}
\usepackage{xparse}

\definecolor{pykeyword}{RGB}{155,35,147}
\definecolor{pystring}{RGB}{196,26,22}
\definecolor{pycomment}{RGB}{93,108,121}
\definecolor{pybg}{RGB}{248,249,251}

\lstdefinestyle{pythonstyle}{
  language=Python,
  backgroundcolor=\color{pybg},
  basicstyle=\ttfamily\small,
  keywordstyle=\color{pykeyword}\bfseries,
  stringstyle=\color{pystring},
  commentstyle=\color{pycomment}\itshape,
  frame=single,
  rulecolor=\color{black!15},
  showstringspaces=false,
  columns=fullflexible
}

\NewDocumentCommand{\PyInline}{ v }{%
  \colorbox{pybg}{\texttt{\small #1}}%
}

\title{\textbf{Numerical Methods \& Python Listings in \LaTeX3}}
\author{Computational Science Lab}
\date{\today}

\begin{document}
\maketitle

\section{Quadratic Newton--Raphson Iteration}
To solve $f(x) = x^2 - 2 = 0$, the update $x_{k+1} = x_k - f(x_k)/f'(x_k)$ converges quadratically via \PyInline{newton_raphson(f, df, x0)}:

\begin{lstlisting}[style=pythonstyle]
def newton_raphson(f, df, x0: float, tol: float = 1e-12) -> float:
    """Quadratic root finder for smooth scalar equations."""
    x = x0
    for _ in range(32):
        step = f(x) / df(x)
        x -= step
        if abs(step) < tol:
            return x
    return x
\end{lstlisting}

\end{document}
"#,
    },
    StarterTemplate {
        id: "apa7-student",
        name: "APA 7th Student Paper",
        subtitle: "Double-spaced APA 7th manuscript with running head, biblatex authoryear & booktabs",
        category: TemplateCategory::AcademicPapers,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[12pt,letterpaper]{article}
\usepackage[margin=1in]{geometry}
\usepackage{setspace}
\doublespacing
\usepackage{fancyhdr}
\pagestyle{fancy}
\fancyhf{}
\lhead{\footnotesize RUNNING HEAD: COGNITIVE ERGONOMICS}
\rhead{\footnotesize \thepage}
\usepackage{amsmath,booktabs,graphicx,csquotes}
\usepackage[style=authoryear,backend=bibtex]{biblatex}
\addbibresource{references.bib}
\usepackage[colorlinks=true,allcolors=blue!65!black]{hyperref}

\title{\textbf{Cognitive Ergonomics of Real-Time Typesetting Environments}}
\author{Alex Morgan \\ Department of Psychology, State University}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
Immediate visual feedback during academic writing reduces extraneous cognitive load and improves structural revision quality. Building on literate authoring principles \parencite{knuth1984literate}, we examine latency thresholds in modern typesetting studios.
\end{abstract}

\section{Introduction}
Structured document preparation separates semantic intent from typographic layout \parencite{lamport1994latex}. When compilation latency drops below perceptual thresholds, authors iterate more frequently on mathematical clarity.

\section{Method and Results}
Table~\ref{tab:apa-results} reports mean revision cadence across compilation regimes.

\begin{table}[htbp]
  \centering
  \caption{Revision Frequency by Preview Latency Condition}
  \label{tab:apa-results}
  \begin{tabular}{@{}lccc@{}}
    \toprule
    Condition & $N$ & $M$ (edits/min) & $SD$ \\
    \midrule
    Batch Rebuild ($>2\text{ s}$) & 32 & 4.1 & 1.2 \\
    Incremental Live ($<150\text{ ms}$) & 32 & 9.4 & 1.6 \\
    \bottomrule
  \end{tabular}
\end{table}

\printbibliography

\end{document}
"#,
    },
    StarterTemplate {
        id: "ieee-conference",
        name: "IEEE Conference Paper",
        subtitle: "Two-column IEEEtran conference layout with siunitx, biblatex ieee & benchmark tables",
        category: TemplateCategory::AcademicPapers,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[conference,letterpaper]{article}
\usepackage[top=0.75in,bottom=1in,left=0.65in,right=0.65in,twocolumn,columnsep=0.24in]{geometry}
\usepackage{amsmath,amssymb,booktabs,graphicx,siunitx}
\usepackage[style=ieee,backend=bibtex]{biblatex}
\addbibresource{references.bib}
\usepackage[colorlinks=true,allcolors=blue!70!black]{hyperref}

\title{\textbf{Low-Latency Incremental Typesetting on Apple Silicon GPUs}}
\author{Jordan Lee \\ Department of Electrical Engineering and Computer Science}
\date{}

\begin{document}
\maketitle

\begin{abstract}
We present a native Rust and Metal GPU architecture for real-time \LaTeX3 document compilation and vector PDF rasterization, reducing incremental prose rebuild latency while eliminating WebView memory overhead~\cite{knuth1984literate}.
\end{abstract}

\section{Introduction}
Modern neural and systems manuscripts combine dense mathematics~\cite{vaswani2017attention} with vector schematics. Minimizing end-to-end keystroke-to-pixel latency $T_{\mathrm{total}}$ satisfies:
\begin{equation}
  T_{\mathrm{total}} = T_{\mathrm{lex}} + T_{\mathrm{tex}} + T_{\mathrm{raster}} \le \qty{120}{ms}.
\end{equation}

\section{Experimental Evaluation}
\begin{table}[htbp]
  \centering
  \caption{Memory Footprint and Frame Time Comparison}
  \label{tab:bench}
  \begin{tabular}{@{}lcc@{}}
    \toprule
    \textbf{Architecture} & \textbf{Idle RAM} & \textbf{UI Frame Time} \\
    \midrule
    WebView + JS Canvas & \qty{240}{MB} & \qty{16.7}{ms} \\
    Native Rust + Metal & \qty{28}{MB} & \qty{1.4}{ms} \\
    \bottomrule
  \end{tabular}
\end{table}

\printbibliography

\end{document}
"#,
    },
    StarterTemplate {
        id: "acm-article",
        name: "ACM Computing Article",
        subtitle: "Two-column computing research paper format with numeric citations & siunitx",
        category: TemplateCategory::AcademicPapers,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[10pt,twocolumn,letterpaper]{article}
\usepackage[top=0.85in,bottom=0.95in,left=0.7in,right=0.7in,columnsep=0.25in]{geometry}
\usepackage{amsmath,amssymb,booktabs,siunitx}
\usepackage[style=numeric,backend=bibtex]{biblatex}
\addbibresource{references.bib}
\usepackage[colorlinks=true,allcolors=teal!70!black]{hyperref}

\title{\textbf{Zero-Copy Spatial Indexing for Bidirectional Sync\TeX}}
\author{Taylor Chen \\ Systems Research Group}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
We design a memory-mapped byte-slice Sync\TeX\ parser achieving \qty{88}{\%} lower allocation overhead compared to line-allocating parsers~\cite{lamport1994latex}.
\end{abstract}

\section{Design Overview}
By indexing horizontal and vertical TeX boxes in a page-partitioned hash table and a line-ordered B-tree, forward and backward document synchronization execute in sub-millisecond time.

\printbibliography

\end{document}
"#,
    },
    StarterTemplate {
        id: "mla-essay",
        name: "MLA Humanities Essay",
        subtitle: "Double-spaced MLA humanities format with running surname header & Works Cited",
        category: TemplateCategory::AcademicPapers,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[12pt,letterpaper]{article}
\usepackage[margin=1in]{geometry}
\usepackage{setspace}
\doublespacing
\setlength{\parindent}{0.5in}
\usepackage{fancyhdr}
\pagestyle{fancy}
\fancyhf{}
\rhead{Lastname \thepage}
\renewcommand{\headrulewidth}{0pt}
\usepackage{csquotes}
\usepackage[style=authortitle,backend=bibtex]{biblatex}
\addbibresource{references.bib}

\begin{document}
\noindent Student Name\\
Professor Name\\
ENGL 301: Digital Rhetoric\\
\today

\begin{center}
  The Materiality of Algorithmic Typography
\end{center}

From movable metal type to programmable \LaTeX\ macros, the medium of composition shapes scholarly argument \autocite{knuth1984literate}. Contemporary authors increasingly treat source markup as both literature and reproducible artifact \autocite{lamport1994latex}.

\printbibliography[title={Works Cited}]

\end{document}
"#,
    },
    StarterTemplate {
        id: "stem-lab-report",
        name: "STEM Lab Report",
        subtitle: "Physics & chemistry report with siunitx uncertainties, mhchem reactions & pgfplots",
        category: TemplateCategory::StemAndTheses,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[11pt,letterpaper]{article}
\usepackage[margin=0.9in]{geometry}
\usepackage{amsmath,amssymb,booktabs,graphicx,siunitx}
\usepackage[version=4]{mhchem}
\usepackage{pgfplots}
\pgfplotsset{compat=1.18}
\usepackage[colorlinks=true,allcolors=blue!70!black]{hyperref}

\title{\textbf{Experimental Determination of Gravitational Acceleration \& Titration Kinetics}}
\author{Sam Rivera \\ PHYS 204 Laboratory}
\date{\today}

\begin{document}
\maketitle

\section{Objective \& Chemical Equilibrium}
We measure local gravitational acceleration $g = \qty{9.79(8)}{m/s^2}$ via simple pendulum periods and verify strong-acid neutralization:
\begin{equation}
  \ce{HCl(aq) + NaOH(aq) -> NaCl(aq) + H2O(l)}
\end{equation}

\section{Pendulum Period Measurements}
\begin{figure}[htbp]
  \centering
  \begin{tikzpicture}
    \begin{axis}[
      width=0.78\textwidth,
      height=0.45\textwidth,
      xlabel={Length $L$ (\unit{m})},
      ylabel={Squared Period $T^2$ (\unit{s^2})},
      grid=major
    ]
      \addplot+[thick, mark=*] coordinates {
        (0.20, 0.81)
        (0.40, 1.62)
        (0.60, 2.43)
        (0.80, 3.23)
        (1.00, 4.03)
      };
    \end{axis}
  \end{tikzpicture}
  \caption{Linear relationship $T^2 = (4\pi^2 / g) L$.}
  \label{fig:pendulum}
\end{figure}

\end{document}
"#,
    },
    StarterTemplate {
        id: "university-thesis",
        name: "University Thesis / Dissertation",
        subtitle: "Multi-chapter book class with frontmatter, TOC, theorem numbering & biblatex",
        category: TemplateCategory::StemAndTheses,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[12pt,letterpaper,oneside]{book}
\usepackage[margin=1.25in]{geometry}
\usepackage{setspace}
\onehalfspacing
\usepackage{amsmath,amssymb,amsthm,booktabs,graphicx,csquotes}
\usepackage[style=authoryear,backend=bibtex]{biblatex}
\addbibresource{references.bib}
\usepackage[colorlinks=true,allcolors=blue!65!black]{hyperref}

\newtheorem{theorem}{Theorem}[chapter]

\title{\textbf{High-Performance Symbolic and Typographic Systems}}
\author{Morgan Taylor}
\date{\today}

\begin{document}
\frontmatter
\maketitle

\chapter*{Abstract}
This dissertation investigates low-latency compiler architectures for structured scientific authoring \parencite{knuth1984literate}.

\tableofcontents

\mainmatter
\chapter{Introduction}
Reproducible mathematical communication relies on expressive macro systems \parencite{lamport1994latex}.

\chapter{Theoretical Foundations}
\begin{theorem}[Contraction Mapping]
Every contraction $T : X \to X$ on a complete metric space admits a unique fixed point $x^\star = T(x^\star)$.
\end{theorem}

\backmatter
\printbibliography

\end{document}
"#,
    },
    StarterTemplate {
        id: "beamer-slides",
        name: "Academic Beamer Presentation",
        subtitle: "16:9 widescreen Madrid theme slide deck with math blocks & agenda",
        category: TemplateCategory::StemAndTheses,
        default_bib: DEFAULT_REFERENCES_BIB,
        source: r#"\documentclass[aspectratio=169]{beamer}
\usetheme{Madrid}
\usecolortheme{default}
\usepackage{amsmath,amssymb,booktabs}

\title[LaTeXaP Rust Studio]{High-Performance Scientific Typesetting in Rust}
\author{Research Presenter}
\institute{Department of Computer Science}
\date{\today}

\begin{document}

\begin{frame}
  \titlepage
\end{frame}

\begin{frame}{Outline}
  \tableofcontents
\end{frame}

\section{Motivation}
\begin{frame}{Why Authoring Ergonomics Matter}
  \begin{itemize}
    \item Instant visual feedback keeps mathematical focus unbroken.
    \item Native GPU rendering eliminates browser runtime overhead.
    \item Bidirectional Sync\TeX\ links every equation directly to source.
  \end{itemize}
\end{frame}

\section{Core Formulation}
\begin{frame}{Key Formulation}
  \begin{block}{Scaled Dot-Product Attention}
    \begin{equation}
      \mathrm{Attention}(Q, K, V) = \mathrm{softmax}\!\left(\frac{QK^\top}{\sqrt{d_k}}\right)V
    \end{equation}
  \end{block}
\end{frame}

\end{document}
"#,
    },
];

pub fn default_template() -> &'static StarterTemplate {
    &STARTER_TEMPLATES[0]
}

pub fn blank_template() -> &'static StarterTemplate {
    STARTER_TEMPLATES
        .iter()
        .find(|t| t.id == "minimal-blank")
        .unwrap_or(&STARTER_TEMPLATES[0])
}

pub fn find_template(id: &str) -> Option<&'static StarterTemplate> {
    STARTER_TEMPLATES.iter().find(|t| t.id == id)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum BibliographyStylePreset {
    #[default]
    Apa,
    Ieee,
    Acm,
    Mla,
    Chicago,
    Nature,
}

impl BibliographyStylePreset {
    pub const ALL: [BibliographyStylePreset; 6] = [
        Self::Apa,
        Self::Ieee,
        Self::Acm,
        Self::Mla,
        Self::Chicago,
        Self::Nature,
    ];

    pub const fn display_name(self) -> &'static str {
        match self {
            Self::Apa => "APA (Author-Year)",
            Self::Ieee => "IEEE (Numeric)",
            Self::Acm => "ACM (Numeric)",
            Self::Mla => "MLA (Humanities)",
            Self::Chicago => "Chicago (Author-Date)",
            Self::Nature => "Nature (Superscript/Numeric)",
        }
    }

    pub const fn biblatex_style(self) -> &'static str {
        match self {
            Self::Apa => "authoryear",
            Self::Ieee => "ieee",
            Self::Acm => "numeric",
            Self::Mla => "authortitle",
            Self::Chicago => "authoryear",
            Self::Nature => "numeric-comp",
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaperSetupConfig {
    pub template_id: String,
    pub title: String,
    pub author: String,
    pub institution: String,
    pub course_or_venue: String,
    pub paper_size: String, // "letterpaper" | "a4paper"
    pub base_font_size_pt: u8,
    pub two_column: bool,
    pub double_spacing: bool,
    pub anonymized_blind_review: bool,
    pub bibliography_style: BibliographyStylePreset,
    pub alias_emph_to_textit: bool,
}

impl Default for PaperSetupConfig {
    fn default() -> Self {
        Self {
            template_id: "apa7-student".to_string(),
            title: "Research Paper Title".to_string(),
            author: "Jane Doe".to_string(),
            institution: "Department of Computer Science".to_string(),
            course_or_venue: "".to_string(),
            paper_size: "letterpaper".to_string(),
            base_font_size_pt: 11,
            two_column: false,
            double_spacing: false,
            anonymized_blind_review: false,
            bibliography_style: BibliographyStylePreset::Apa,
            alias_emph_to_textit: false,
        }
    }
}

pub fn escape_latex_text(raw: &str, allow_safe_inline_math: bool) -> String {
    let mut out = String::with_capacity(raw.len() + 8);
    let mut in_math = false;
    for ch in raw.chars() {
        if allow_safe_inline_math && ch == '$' {
            in_math = !in_math;
            out.push('$');
            continue;
        }
        if in_math {
            out.push(ch);
            continue;
        }
        match ch {
            '&' => out.push_str(r"\&"),
            '%' => out.push_str(r"\%"),
            '$' => out.push_str(r"\$"),
            '#' => out.push_str(r"\#"),
            '_' => out.push_str(r"\_"),
            '{' => out.push_str(r"\{"),
            '}' => out.push_str(r"\}"),
            '~' => out.push_str(r"\textasciitilde{}"),
            '^' => out.push_str(r"\textasciicircum{}"),
            '\\' => out.push_str(r"\textbackslash{}"),
            _ => out.push(ch),
        }
    }
    if in_math {
        out.push('$');
    }
    out
}

pub fn generate_wizard_document(cfg: &PaperSetupConfig) -> String {
    let tmpl = find_template(&cfg.template_id).unwrap_or_else(default_template);
    let mut doc = tmpl.source.to_string();

    let pt = cfg.base_font_size_pt.clamp(10, 12);
    let paper = if cfg.paper_size == "a4paper" {
        "a4paper"
    } else {
        "letterpaper"
    };

    // 1. Update \documentclass options for standard classes
    if let Some(dc_idx) = doc.find("\\documentclass") {
        if let Some(line_end_rel) = doc[dc_idx..].find('\n') {
            let dc_line = &doc[dc_idx..dc_idx + line_end_rel];
            if let Some(brace_open) = dc_line.find('{') {
                if let Some(brace_close) = dc_line[brace_open..].find('}') {
                    let class_name = &dc_line[brace_open + 1..brace_open + brace_close];
                    if matches!(class_name, "article" | "book" | "report") {
                        let mut opts = vec![format!("{pt}pt"), paper.to_string()];
                        if cfg.two_column {
                            opts.push("twocolumn".to_string());
                        }
                        let new_dc = format!("\\documentclass[{}]{{{class_name}}}", opts.join(","));
                        doc.replace_range(dc_idx..dc_idx + line_end_rel, &new_dc);
                    }
                }
            }
        }
    }

    // 2. Replace \title{...} and \author{...}
    let clean_title = escape_latex_text(cfg.title.trim(), true);
    if !clean_title.is_empty() {
        doc = replace_simple_command(&doc, "title", &format!("\\textbf{{{clean_title}}}"));
    }

    let author_body = if cfg.anonymized_blind_review {
        r"Anonymous Author(s) \\ Anonymous Institution".to_string()
    } else {
        let mut parts = Vec::new();
        if !cfg.author.trim().is_empty() {
            parts.push(escape_latex_text(cfg.author.trim(), false));
        }
        if !cfg.institution.trim().is_empty() {
            parts.push(escape_latex_text(cfg.institution.trim(), false));
        }
        if !cfg.course_or_venue.trim().is_empty() {
            parts.push(escape_latex_text(cfg.course_or_venue.trim(), false));
        }
        parts.join(r" \\ ")
    };
    if !author_body.is_empty() {
        doc = replace_simple_command(&doc, "author", &author_body);
    }

    // 3. Apply bibliography style preset
    if cfg.template_id != "minimal-blank" {
        doc = apply_biblatex_style(&doc, cfg.bibliography_style);
    }

    // 4. Double spacing toggle
    if cfg.double_spacing && !doc.contains("\\doublespacing") {
        doc = insert_in_preamble(&doc, "\\usepackage{setspace}\n\\doublespacing");
    }

    // 5. \let\emph\textit toggle
    if cfg.alias_emph_to_textit && !doc.contains("\\let\\emph\\textit") {
        doc = insert_in_preamble(&doc, "\\let\\emph\\textit");
    }

    // 6. Blind review line numbers
    if cfg.anonymized_blind_review && !doc.contains("\\usepackage{lineno}") {
        doc = doc.replacen(
            "\\begin{document}",
            "\\usepackage{lineno}\n\\begin{document}\n\\linenumbers",
            1,
        );
    }

    doc
}

pub fn apply_biblatex_style(source: &str, preset: BibliographyStylePreset) -> String {
    let style = preset.biblatex_style();
    let mut out = String::with_capacity(source.len() + 96);
    let mut found_biblatex = false;

    for (idx, line) in source.split('\n').enumerate() {
        if idx > 0 {
            out.push('\n');
        }
        let trimmed = line.trim_start();
        if !trimmed.starts_with('%') && trimmed.contains("{biblatex}") && trimmed.contains("\\usepackage") {
            out.push_str(&format!("\\usepackage[style={style},backend=bibtex]{{biblatex}}"));
            found_biblatex = true;
        } else {
            out.push_str(line);
        }
    }

    if !found_biblatex {
        out = insert_in_preamble(
            &out,
            &format!(
                "\\usepackage[style={style},backend=bibtex]{{biblatex}}\n\\addbibresource{{references.bib}}"
            ),
        );
    }
    out
}

pub fn insert_in_preamble(source: &str, snippet: &str) -> String {
    if let Some(idx) = source.find("\\begin{document}") {
        let mut out = String::with_capacity(source.len() + snippet.len() + 4);
        out.push_str(&source[..idx]);
        if !out.ends_with('\n') {
            out.push('\n');
        }
        out.push_str(snippet.trim());
        out.push_str("\n\n");
        out.push_str(&source[idx..]);
        out
    } else {
        format!("{}\n{source}", snippet.trim())
    }
}

fn replace_simple_command(source: &str, cmd: &str, new_inner: &str) -> String {
    let needle = format!("\\{cmd}{{");
    let Some(start) = source.find(&needle) else {
        return insert_in_preamble(source, &format!("\\{cmd}{{{new_inner}}}"));
    };
    let bytes = source.as_bytes();
    let mut depth = 1i32;
    let mut i = start + needle.len();
    while i < bytes.len() {
        if bytes[i] == b'\\' {
            i += 2;
            continue;
        }
        if bytes[i] == b'{' {
            depth += 1;
        } else if bytes[i] == b'}' {
            depth -= 1;
            if depth == 0 {
                let mut out = String::with_capacity(source.len() + new_inner.len());
                out.push_str(&source[..start + needle.len()]);
                out.push_str(new_inner);
                out.push_str(&source[i..]);
                return out;
            }
        }
        i += 1;
    }
    source.to_string()
}

#[derive(Debug, Clone)]
pub struct CtanFontPreset {
    pub id: &'static str,
    pub name: &'static str,
    pub description: &'static str,
    pub preamble_lines: &'static str,
}

pub const CTAN_FONT_PRESETS: &[CtanFontPreset] = &[
    CtanFontPreset {
        id: "libertinus",
        name: "Libertinus (Serif + Math)",
        description: "Classic academic Linux Libertine successor with full math support",
        preamble_lines: "\\usepackage{libertinus}",
    },
    CtanFontPreset {
        id: "ebgaramond",
        name: "EB Garamond",
        description: "Historical Claude Garamont humanities & book typography",
        preamble_lines: "\\usepackage{ebgaramond}",
    },
    CtanFontPreset {
        id: "fira",
        name: "Fira Sans & Mono",
        description: "Clean contemporary sans-serif ideal for slides & technical reports",
        preamble_lines: "\\usepackage[sfdefault]{fira}\n\\usepackage{FiraMono}",
    },
    CtanFontPreset {
        id: "plex",
        name: "IBM Plex Serif, Sans & Mono",
        description: "Balanced modern corporate & engineering family",
        preamble_lines: "\\usepackage{plex-serif}\n\\usepackage{plex-sans}\n\\usepackage{plex-mono}",
    },
    CtanFontPreset {
        id: "lmodern",
        name: "Latin Modern",
        description: "Enhanced vector Computer Modern default",
        preamble_lines: "\\usepackage{lmodern}",
    },
    CtanFontPreset {
        id: "tgpagella",
        name: "TeX Gyre Pagella (Palatino)",
        description: "Warm Hermann Zapf Palatino book & thesis serif",
        preamble_lines: "\\usepackage{tgpagella}",
    },
];

#[derive(Debug, Clone)]
pub struct CtanPackageEntry {
    pub name: &'static str,
    pub category: &'static str,
    pub summary: &'static str,
    pub usepackage_line: &'static str,
}

pub const CTAN_PACKAGES: &[CtanPackageEntry] = &[
    CtanPackageEntry { name: "expl3", category: "LaTeX3", summary: "LaTeX3 programming layer namespaces and data structures", usepackage_line: "\\usepackage{expl3}" },
    CtanPackageEntry { name: "xparse", category: "LaTeX3", summary: "Declarative document command & environment signatures", usepackage_line: "\\usepackage{xparse}" },
    CtanPackageEntry { name: "amsmath", category: "Math", summary: "AMS multi-line equations, matrices, and operators", usepackage_line: "\\usepackage{amsmath}" },
    CtanPackageEntry { name: "amssymb", category: "Math", summary: "Extended blackboard bold and mathematical symbols", usepackage_line: "\\usepackage{amssymb}" },
    CtanPackageEntry { name: "amsthm", category: "Math", summary: "Theorem, lemma, definition, and proof environments", usepackage_line: "\\usepackage{amsthm}" },
    CtanPackageEntry { name: "mathtools", category: "Math", summary: "Paired delimiters, enhancements to amsmath", usepackage_line: "\\usepackage{mathtools}" },
    CtanPackageEntry { name: "siunitx", category: "Science", summary: "SI quantities, units (\\qty{9.8}{m/s^2}), and aligned numeric columns", usepackage_line: "\\usepackage{siunitx}" },
    CtanPackageEntry { name: "mhchem", category: "Science", summary: "Chemical formulas and reaction equations (\\ce{H2O})", usepackage_line: "\\usepackage[version=4]{mhchem}" },
    CtanPackageEntry { name: "booktabs", category: "Tables", summary: "Publication-grade tables (\\toprule, \\midrule, \\bottomrule)", usepackage_line: "\\usepackage{booktabs}" },
    CtanPackageEntry { name: "tabularx", category: "Tables", summary: "Auto-stretching X-column width tables", usepackage_line: "\\usepackage{tabularx}" },
    CtanPackageEntry { name: "multirow", category: "Tables", summary: "Multi-row spanning cells inside tabular environments", usepackage_line: "\\usepackage{multirow}" },
    CtanPackageEntry { name: "graphicx", category: "Graphics", summary: "Include PNG, PDF, and JPG figures (\\includegraphics)", usepackage_line: "\\usepackage{graphicx}" },
    CtanPackageEntry { name: "subcaption", category: "Graphics", summary: "Side-by-side subfigure layouts and sub-captions", usepackage_line: "\\usepackage{subcaption}" },
    CtanPackageEntry { name: "tikz", category: "Graphics", summary: "Programmable vector diagrams and state machines", usepackage_line: "\\usepackage{tikz}" },
    CtanPackageEntry { name: "pgfplots", category: "Graphics", summary: "Publication-grade 2D/3D line, bar, and scatter plots", usepackage_line: "\\usepackage{pgfplots}\n\\pgfplotsset{compat=1.18}" },
    CtanPackageEntry { name: "xcolor", category: "Typography", summary: "RGB/HTML color definitions and tinted boxes", usepackage_line: "\\usepackage{xcolor}" },
    CtanPackageEntry { name: "fontspec", category: "Typography", summary: "Native OpenType/TrueType system & custom font loading in XeTeX", usepackage_line: "\\usepackage{fontspec}" },
    CtanPackageEntry { name: "geometry", category: "Layout", summary: "Page dimensions, margins, and two-column spacing", usepackage_line: "\\usepackage[margin=1in]{geometry}" },
    CtanPackageEntry { name: "setspace", category: "Layout", summary: "Single, one-half, and double line spacing", usepackage_line: "\\usepackage{setspace}" },
    CtanPackageEntry { name: "fancyhdr", category: "Layout", summary: "Custom running headers and footers", usepackage_line: "\\usepackage{fancyhdr}" },
    CtanPackageEntry { name: "lineno", category: "Academic", summary: "Margin line numbering for double-blind peer review", usepackage_line: "\\usepackage{lineno}" },
    CtanPackageEntry { name: "biblatex", category: "Citations", summary: "Modern bibliography formatting (APA, IEEE, MLA, Chicago, Nature)", usepackage_line: "\\usepackage[style=authoryear,backend=bibtex]{biblatex}" },
    CtanPackageEntry { name: "csquotes", category: "Citations", summary: "Context-sensitive quotation marks for biblatex", usepackage_line: "\\usepackage{csquotes}" },
    CtanPackageEntry { name: "hyperref", category: "Links", summary: "Clickable PDF cross-references, citations, and bookmarks", usepackage_line: "\\usepackage[colorlinks=true]{hyperref}" },
    CtanPackageEntry { name: "cleveref", category: "Links", summary: "Automatic type-aware cross-references (\\cref{sec:intro})", usepackage_line: "\\usepackage{cleveref}" },
    CtanPackageEntry { name: "listings", category: "Code", summary: "Syntax-highlighted source code blocks", usepackage_line: "\\usepackage{listings}" },
    CtanPackageEntry { name: "enumitem", category: "Layout", summary: "Customizable itemize, enumerate, and description spacing", usepackage_line: "\\usepackage{enumitem}" },
    CtanPackageEntry { name: "microtype", category: "Typography", summary: "Subtle character protrusion and font expansion", usepackage_line: "\\usepackage{microtype}" },
];

#[derive(Debug, Clone)]
pub struct CodeSnippetEntry {
    pub title: &'static str,
    pub category: &'static str,
    pub code: &'static str,
}

pub const CODE_SNIPPETS: &[CodeSnippetEntry] = &[
    CodeSnippetEntry {
        title: "expl3 Protected Function + xparse Command",
        category: "LaTeX3",
        code: "\\ExplSyntaxOn\n\\cs_new_protected:Npn \\module_greet:n #1\n  {\n    \\textbf{Hello,~#1!}\n  }\n\\NewDocumentCommand{\\Greet}{ m }{ \\module_greet:n {#1} }\n\\ExplSyntaxOff\n",
    },
    CodeSnippetEntry {
        title: "l3keys Key-Value Configuration Block",
        category: "LaTeX3",
        code: "\\ExplSyntaxOn\n\\tl_new:N \\l_my_label_tl\n\\keys_define:nn { mymodule }\n  {\n    label .tl_set:N  = \\l_my_label_tl,\n    label .initial:n = {Default},\n  }\n\\ExplSyntaxOff\n",
    },
    CodeSnippetEntry {
        title: "l3seq Comma-Separated Sequence Mapper",
        category: "LaTeX3",
        code: "\\ExplSyntaxOn\n\\seq_new:N \\l_tmpa_items_seq\n\\NewDocumentCommand{\\MapItems}{ m }\n  {\n    \\seq_set_from_clist:Nn \\l_tmpa_items_seq {#1}\n    \\seq_use:Nn \\l_tmpa_items_seq { ,~ }\n  }\n\\ExplSyntaxOff\n",
    },
    CodeSnippetEntry {
        title: "Booktabs Three-Column Table",
        category: "Academic",
        code: "\\begin{table}[htbp]\n  \\centering\n  \\caption{Summary of experimental results.}\n  \\label{tab:results}\n  \\begin{tabular}{@{}lcc@{}}\n    \\toprule\n    \\textbf{Model} & \\textbf{Metric A} & \\textbf{Metric B} \\\\\n    \\midrule\n    Baseline & 0.84 & 12.3 \\\\\n    Proposed & \\textbf{0.93} & \\textbf{6.1} \\\\\n    \\bottomrule\n  \\end{tabular}\n\\end{table}\n",
    },
    CodeSnippetEntry {
        title: "Aligned Multi-Line Equation",
        category: "Math",
        code: "\\begin{align}\n  \\mathcal{L}(\\theta) &= \\frac{1}{N} \\sum_{i=1}^{N} \\ell\\bigl(f_\\theta(x_i), y_i\\bigr) + \\lambda \\lVert \\theta \\rVert_2^2 \\label{eq:loss}\n\\end{align}\n",
    },
    CodeSnippetEntry {
        title: "TikZ Block Flow Diagram",
        category: "Graphics",
        code: "\\begin{center}\n\\begin{tikzpicture}[node distance=2.4cm, box/.style={rectangle, rounded corners=3pt, draw=blue!70!black, fill=blue!6, thick, minimum height=0.85cm, minimum width=2.0cm}]\n  \\node[box] (a) {Input}; \n  \\node[box, right of=a, xshift=0.8cm] (b) {Transform};\n  \\node[box, right of=b, xshift=0.8cm] (c) {Output};\n  \\draw[->, thick] (a) -- (b);\n  \\draw[->, thick] (b) -- (c);\n\\end{tikzpicture}\n\\end{center}\n",
    },
];
