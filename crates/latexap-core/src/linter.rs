//! Fast static `expl3` linter, document outline extractor, region-aware context suggestions,
//! and Plain-English Error Demystifier with 1-Click Auto-Fix mutations.

use crate::templates::insert_in_preamble;
use once_cell::sync::Lazy;
use regex::Regex;
use serde::{Deserialize, Serialize};

static EXPL3_VAR_RE: Lazy<Regex> = Lazy::new(|| {
    Regex::new(
        r"\\(tl|str|clist|seq|prop|int|fp|dim|skip|muskip|box|coffin|bool|regex)_new:N\s*\{?(\\[a-zA-Z0-9_@]+)\}?",
    )
    .unwrap()
});

static EXPL3_CS_RE: Lazy<Regex> = Lazy::new(|| {
    Regex::new(
        r"\\cs_(?:new|set)(?:_protected|_nopar)*:\w+\s*\{?(\\[a-zA-Z0-9_@]+):([a-zA-Z]*)\}?\s*([#0-9\s]*)",
    )
    .unwrap()
});

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Expl3LintWarning {
    pub line: usize,
    pub code: &'static str,
    pub message: String,
}

/// Fast single-pass static analyzer for LaTeX3 (`\ExplSyntaxOn ... \ExplSyntaxOff`) blocks.
pub fn lint_expl3(source: &str) -> Vec<Expl3LintWarning> {
    if !source.contains("\\ExplSyntaxOn") {
        return Vec::new();
    }

    let mut warnings = Vec::new();
    let mut in_expl3 = false;
    let mut expl3_open_line = 0usize;

    for (idx, raw_line) in source.lines().enumerate() {
        let line_no = idx + 1;
        let line = strip_comment_fast(raw_line).trim();
        if line.is_empty() {
            continue;
        }

        if line.contains("\\ExplSyntaxOn") {
            in_expl3 = true;
            expl3_open_line = line_no;
        }
        if line.contains("\\ExplSyntaxOff") {
            in_expl3 = false;
        }

        if !in_expl3 {
            continue;
        }

        // 1. Variable naming convention (`\l_module_name_tl`, `\g_...`, `\c_...`)
        for caps in EXPL3_VAR_RE.captures_iter(line) {
            let var_type = &caps[1];
            let var_name = &caps[2];
            let has_scope = var_name.starts_with("\\l_")
                || var_name.starts_with("\\g_")
                || var_name.starts_with("\\c_")
                || var_name.starts_with("\\l__")
                || var_name.starts_with("\\g__")
                || var_name.starts_with("\\c__");
            let expected_suffix = format!("_{var_type}");
            if !has_scope || !var_name.ends_with(&expected_suffix) {
                warnings.push(Expl3LintWarning {
                    line: line_no,
                    code: "EXPL3-VAR",
                    message: format!(
                        "`{var_name}` should start with `\\l_`, `\\g_`, or `\\c_` and end with `{expected_suffix}`."
                    ),
                });
            }
        }

        // 2. Function signature arity vs parameter list (`:Npn` -> 3 args -> `#1 #2 #3`)
        for caps in EXPL3_CS_RE.captures_iter(line) {
            let fn_name = &caps[1];
            let sig = &caps[2];
            let params_str = &caps[3];
            if !params_str.contains('#') && !sig.is_empty() && !line.contains('{') {
                // Multi-line parameter declaration; skip false positive
                continue;
            }
            let max_param = params_str
                .as_bytes()
                .windows(2)
                .filter(|w| w[0] == b'#' && (b'1'..=b'9').contains(&w[1]))
                .map(|w| (w[1] - b'0') as usize)
                .max()
                .unwrap_or(0);
            if params_str.contains('#') && max_param != sig.len() {
                warnings.push(Expl3LintWarning {
                    line: line_no,
                    code: "EXPL3-ARITY",
                    message: format!(
                        "`{fn_name}:{sig}` declares {} signature arg(s), but parameter list highest token is `#{max_param}`.",
                        sig.len()
                    ),
                });
            }
        }
    }

    if in_expl3 && expl3_open_line > 0 {
        warnings.push(Expl3LintWarning {
            line: expl3_open_line,
            code: "EXPL3-UNCLOSED",
            message: "`\\ExplSyntaxOn` block is never closed by `\\ExplSyntaxOff`.".to_string(),
        });
    }

    warnings
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OutlineItemKind {
    Part,
    Chapter,
    Section,
    Subsection,
    Subsubsection,
    BeamerFrame,
    Expl3Block,
    MacroDef,
    Label,
}

impl OutlineItemKind {
    pub const fn indent(self) -> u8 {
        match self {
            Self::Part | Self::Chapter => 0,
            Self::Section | Self::BeamerFrame | Self::Expl3Block => 0,
            Self::Subsection | Self::MacroDef => 1,
            Self::Subsubsection | Self::Label => 2,
        }
    }

    pub const fn badge(self) -> &'static str {
        match self {
            Self::Part => "PT",
            Self::Chapter => "CH",
            Self::Section => "§",
            Self::Subsection => "§§",
            Self::Subsubsection => "§§§",
            Self::BeamerFrame => "SL",
            Self::Expl3Block => "L3",
            Self::MacroDef => "ƒ",
            Self::Label => "#",
        }
    }
}

#[derive(Debug, Clone)]
pub struct OutlineItem {
    pub line: usize,
    pub kind: OutlineItemKind,
    pub title: String,
}

/// Extracts document structure outline in a single O(N) line pass without regex overhead.
pub fn extract_outline(source: &str) -> Vec<OutlineItem> {
    let mut items = Vec::with_capacity(32);

    for (idx, raw_line) in source.lines().enumerate() {
        let line_no = idx + 1;
        let line = strip_comment_fast(raw_line).trim();
        if line.is_empty() || !line.contains('\\') {
            continue;
        }

        for (prefix, kind) in [
            ("\\part", OutlineItemKind::Part),
            ("\\chapter", OutlineItemKind::Chapter),
            ("\\subsubsection", OutlineItemKind::Subsubsection),
            ("\\subsection", OutlineItemKind::Subsection),
            ("\\section", OutlineItemKind::Section),
        ] {
            if let Some(pos) = line.find(prefix) {
                let after = &line[pos + prefix.len()..];
                if after.starts_with('*') || after.starts_with('{') || after.starts_with('[') {
                    if let Some(arg) = extract_first_braced_arg(after) {
                        items.push(OutlineItem {
                            line: line_no,
                            kind,
                            title: clean_outline_title(arg),
                        });
                        break;
                    }
                }
            }
        }

        if let Some(pos) = line.find("\\begin{frame}") {
            let after = &line[pos + "\\begin{frame}".len()..];
            let title = extract_first_braced_arg(after)
                .map(clean_outline_title)
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("Slide (line {line_no})"));
            items.push(OutlineItem {
                line: line_no,
                kind: OutlineItemKind::BeamerFrame,
                title,
            });
        } else if line.contains("\\ExplSyntaxOn") {
            items.push(OutlineItem {
                line: line_no,
                kind: OutlineItemKind::Expl3Block,
                title: "ExplSyntaxOn Block".to_string(),
            });
        } else if let Some(pos) = line
            .find("\\NewDocumentCommand")
            .or_else(|| line.find("\\NewExpandableDocumentCommand"))
        {
            if let Some(arg) = extract_first_braced_arg(&line[pos..]) {
                items.push(OutlineItem {
                    line: line_no,
                    kind: OutlineItemKind::MacroDef,
                    title: arg.trim().to_string(),
                });
            }
        }

        if let Some(pos) = line.find("\\label{") {
            if let Some(arg) = extract_first_braced_arg(&line[pos + 6..]) {
                items.push(OutlineItem {
                    line: line_no,
                    kind: OutlineItemKind::Label,
                    title: arg.trim().to_string(),
                });
            }
        }
    }

    items
}

#[derive(Debug, Clone)]
pub struct ContextSuggestion {
    pub region_label: &'static str,
    pub title: &'static str,
    pub summary: &'static str,
    pub insert_snippet: &'static str,
    pub insert_in_preamble: bool,
}

/// Region-aware contextual authoring assistant based on active cursor row.
pub fn compute_context_suggestions(source: &str, cursor_line_1_based: usize) -> Vec<ContextSuggestion> {
    if source.trim().is_empty() {
        return vec![
            ContextSuggestion {
                region_label: "Empty Document — Getting Started",
                title: "Initialize Article Skeleton",
                summary: "Insert a ready-to-compile LaTeX3 article preamble and document body.",
                insert_snippet: "\\documentclass[11pt,a4paper]{article}\n\\usepackage[margin=1in]{geometry}\n\\usepackage{amsmath,booktabs}\n\\usepackage{expl3}\n\\usepackage{xparse}\n\\title{Untitled Paper}\n\\author{Author}\n\\begin{document}\n\\maketitle\n\\section{Introduction}\n\n\\end{document}\n",
                insert_in_preamble: false,
            },
        ];
    }

    let lines: Vec<&str> = source.lines().collect();
    let clamped_idx = cursor_line_1_based.saturating_sub(1).min(lines.len().saturating_sub(1));

    let mut in_expl3 = false;
    let mut seen_begin_doc = false;
    let mut env_stack: Vec<&str> = Vec::new();

    for &raw in &lines[..=clamped_idx] {
        let line = strip_comment_fast(raw);
        if line.contains("\\ExplSyntaxOn") {
            in_expl3 = true;
        }
        if line.contains("\\ExplSyntaxOff") {
            in_expl3 = false;
        }
        if line.contains("\\begin{document}") {
            seen_begin_doc = true;
        }
        if let Some(p) = line.find("\\begin{") {
            if let Some(env) = extract_first_braced_arg(&line[p + 6..]) {
                if env != "document" {
                    env_stack.push(env);
                }
            }
        }
        if let Some(p) = line.find("\\end{") {
            if let Some(env) = extract_first_braced_arg(&line[p + 4..]) {
                if let Some(pos) = env_stack.iter().rposition(|&e| e == env) {
                    env_stack.truncate(pos);
                }
            }
        }
    }

    if in_expl3 {
        return vec![
            ContextSuggestion {
                region_label: "LaTeX3 Programming Block (\\ExplSyntaxOn)",
                title: "Define Protected expl3 Function",
                summary: "Spaces are ignored inside \\ExplSyntaxOn; use `~` for explicit space tokens.",
                insert_snippet: "\\cs_new_protected:Npn \\module_action:n #1\n  {\n    \\tl_set:Nn \\l_tmpa_tl {#1}\n  }\n",
                insert_in_preamble: false,
            },
            ContextSuggestion {
                region_label: "LaTeX3 Programming Block (\\ExplSyntaxOn)",
                title: "Expose xparse Document Command",
                summary: "Bind an expl3 internal function to a public user-level document macro.",
                insert_snippet: "\\NewDocumentCommand{\\MyMacro}{ O{default} m }\n  {\n    \\module_action:n {#2}\n  }\n",
                insert_in_preamble: false,
            },
        ];
    }

    if !seen_begin_doc {
        return vec![
            ContextSuggestion {
                region_label: "Document Preamble",
                title: "Load Core Academic Packages",
                summary: "Add amsmath, booktabs, siunitx, and hyperref to the preamble.",
                insert_snippet: "\\usepackage{amsmath,amssymb,booktabs,siunitx}\n\\usepackage[colorlinks=true]{hyperref}",
                insert_in_preamble: true,
            },
            ContextSuggestion {
                region_label: "Document Preamble",
                title: "Open \\ExplSyntaxOn Macro Block",
                summary: "Start a LaTeX3 programming block for l3keys, l3seq, or l3fp helpers.",
                insert_snippet: "\\usepackage{expl3}\n\\usepackage{xparse}\n\\ExplSyntaxOn\n\n\\ExplSyntaxOff",
                insert_in_preamble: true,
            },
        ];
    }

    match env_stack.last().copied() {
        Some("equation" | "align" | "align*" | "gather") => vec![ContextSuggestion {
            region_label: "Active Mathematics Environment",
            title: "Insert 2x2 pmatrix",
            summary: "Insert a parenthesized matrix inside the active equation block.",
            insert_snippet: "\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}",
            insert_in_preamble: false,
        }],
        Some("table" | "tabular") => vec![ContextSuggestion {
            region_label: "Active Table Environment",
            title: "Insert Booktabs Rule Row",
            summary: "Add a clean \\midrule separator and formatted row.",
            insert_snippet: "\\midrule\nItem A & 1.00 & 2.00 \\\\",
            insert_in_preamble: false,
        }],
        Some("tikzpicture" | "axis") => vec![ContextSuggestion {
            region_label: "Active TikZ / PGFPlots Canvas",
            title: "Insert Styled Node & Arrow",
            summary: "Add a rounded node and directed Stealth connector.",
            insert_snippet: "\\node[draw, rounded corners=3pt, fill=blue!6] (n1) at (0,0) {Node};",
            insert_in_preamble: false,
        }],
        _ => vec![
            ContextSuggestion {
                region_label: "Document Body",
                title: "Insert Numbered Equation",
                summary: "Add a labeled display equation ready for \\eqref cross-referencing.",
                insert_snippet: "\\begin{equation}\\label{eq:model}\n  f(x) = \\int_0^x g(t)\\,\\mathrm{d}t\n\\end{equation}\n",
                insert_in_preamble: false,
            },
            ContextSuggestion {
                region_label: "Document Body",
                title: "Insert Publication Booktabs Table",
                summary: "Insert a three-column table with caption and label.",
                insert_snippet: "\\begin{table}[htbp]\n  \\centering\n  \\caption{Experimental results.}\n  \\label{tab:results}\n  \\begin{tabular}{@{}lcc@{}}\n    \\toprule\n    Method & Metric 1 & Metric 2 \\\\\n    \\midrule\n    Baseline & 0.85 & 1.20 \\\\\n    \\bottomrule\n  \\end{tabular}\n\\end{table}\n",
                insert_in_preamble: false,
            },
        ],
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AutoFixAction {
    EscapeAmpersandOnLine(usize),
    EscapeUnderscoreOnLine(usize),
    WrapLineInInlineMath(usize),
    AppendClosingBraceOnLine(usize),
    InsertPackage {
        package: &'static str,
        options: &'static str,
    },
}

impl AutoFixAction {
    pub fn button_label(&self) -> String {
        match self {
            Self::EscapeAmpersandOnLine(l) => format!(r"1-Click Fix: Escape `&` -> `\&` (Line {l})"),
            Self::EscapeUnderscoreOnLine(l) => format!(r"1-Click Fix: Escape `_` -> `\_` (Line {l})"),
            Self::WrapLineInInlineMath(l) => format!("1-Click Fix: Wrap Line {l} in `$...$`"),
            Self::AppendClosingBraceOnLine(l) => format!("1-Click Fix: Append missing `}}` (Line {l})"),
            Self::InsertPackage { package, options } => {
                if options.is_empty() {
                    format!(r"1-Click Fix: Add \usepackage{{{package}}}")
                } else {
                    format!(r"1-Click Fix: Add \usepackage[{options}]{{{package}}}")
                }
            }
        }
    }

    pub fn apply(&self, source: &str) -> String {
        match *self {
            Self::EscapeAmpersandOnLine(line_no) => mutate_line(source, line_no, |line| {
                replace_unescaped_char(line, '&', r"\&")
            }),
            Self::EscapeUnderscoreOnLine(line_no) => mutate_line(source, line_no, |line| {
                replace_unescaped_char(line, '_', r"\_")
            }),
            Self::WrapLineInInlineMath(line_no) => mutate_line(source, line_no, |line| {
                let trimmed = line.trim();
                format!("${trimmed}$")
            }),
            Self::AppendClosingBraceOnLine(line_no) => {
                mutate_line(source, line_no, |line| format!("{}}}", line.trim_end()))
            }
            Self::InsertPackage { package, options } => {
                let needle = format!("{{{package}}}");
                if source.contains(&needle) {
                    return source.to_string();
                }
                let line = if options.is_empty() {
                    format!("\\usepackage{{{package}}}")
                } else {
                    format!("\\usepackage[{options}]{{{package}}}")
                };
                insert_in_preamble(source, &line)
            }
        }
    }
}

#[derive(Debug, Clone)]
pub struct DemystifiedErrorCard {
    pub line: Option<usize>,
    pub title: &'static str,
    pub explanation: String,
    pub raw_message: String,
    pub fix: Option<AutoFixAction>,
}

/// Translates cryptic TeX/XeTeX diagnostics into student-friendly cards with 1-Click Auto-Fix actions.
pub fn demystify_diagnostic(
    line: Option<usize>,
    raw_message: &str,
    source: &str,
) -> DemystifiedErrorCard {
    let lower = raw_message.to_lowercase();
    let src_line = line
        .and_then(|l| source.lines().nth(l.saturating_sub(1)))
        .unwrap_or("");

    // Rule 1: Misplaced `&`
    if lower.contains("misplaced alignment tab character &") {
        return DemystifiedErrorCard {
            line,
            title: "Unescaped '&' character in body text",
            explanation: "In LaTeX, `&` separates table/matrix columns. Write `\\&` for a literal ampersand in prose.".to_string(),
            raw_message: raw_message.to_string(),
            fix: line.map(AutoFixAction::EscapeAmpersandOnLine),
        };
    }

    // Rule 2: Missing $ inserted
    if lower.contains("missing $ inserted") || lower.contains("extra }, or forgotten $") {
        let fix = line.map(|l| {
            if src_line.contains('_') && !src_line.contains('$') {
                AutoFixAction::EscapeUnderscoreOnLine(l)
            } else {
                AutoFixAction::WrapLineInInlineMath(l)
            }
        });
        return DemystifiedErrorCard {
            line,
            title: "Math symbol or underscore used outside $...$ math mode",
            explanation: "Subscripts (`_`), superscripts (`^`), or math macros must be inside `$...$` or escaped as `\\_`.".to_string(),
            raw_message: raw_message.to_string(),
            fix,
        };
    }

    // Rule 3: Undefined control sequence -> detect missing CTAN package
    if lower.contains("undefined control sequence") {
        let probe = format!("{raw_message} {src_line}");
        let pkg_fix = if probe.contains("\\qty") || probe.contains("\\num") || probe.contains("\\unit") {
            Some(("siunitx", ""))
        } else if probe.contains("\\includegraphics") {
            Some(("graphicx", ""))
        } else if probe.contains("\\toprule") || probe.contains("\\midrule") || probe.contains("\\bottomrule") {
            Some(("booktabs", ""))
        } else if probe.contains("\\parencite")
            || probe.contains("\\textcite")
            || probe.contains("\\autocite")
            || probe.contains("\\footcite")
            || probe.contains("\\printbibliography")
        {
            Some(("biblatex", "style=authoryear,backend=bibtex"))
        } else if probe.contains("\\mathbb") || probe.contains("\\mathfrak") {
            Some(("amssymb", ""))
        } else if probe.contains("\\text") || probe.contains("\\dfrac") || probe.contains("\\eqref") {
            Some(("amsmath", ""))
        } else if probe.contains("\\setmainfont")
            || probe.contains("\\setsansfont")
            || probe.contains("\\setmonofont")
            || probe.contains("\\newfontfamily")
        {
            Some(("fontspec", ""))
        } else if probe.contains("\\ce{") || probe.contains("\\ce ") {
            Some(("mhchem", "version=4"))
        } else if probe.contains("\\addplot") || probe.contains("\\pgfplotsset") {
            Some(("pgfplots", ""))
        } else if probe.contains("\\NewDocumentCommand") {
            Some(("xparse", ""))
        } else {
            None
        };

        return DemystifiedErrorCard {
            line,
            title: "Unknown LaTeX command (missing package or typo)",
            explanation: match pkg_fix {
                Some((pkg, _)) => format!("This command belongs to the `{pkg}` package, which isn't loaded in your preamble yet."),
                None => "Check the spelling of the backslash command on this line or load its CTAN package in the preamble.".to_string(),
            },
            raw_message: raw_message.to_string(),
            fix: pkg_fix.map(|(package, options)| AutoFixAction::InsertPackage { package, options }),
        };
    }

    // Rule 4: Undefined environment
    if lower.contains("environment") && lower.contains("undefined") {
        let probe = format!("{lower} {}", src_line.to_lowercase());
        let pkg = if probe.contains("align") || probe.contains("gather") || probe.contains("multline") {
            Some(("amsmath", ""))
        } else if probe.contains("theorem") || probe.contains("proof") || probe.contains("lemma") {
            Some(("amsthm", ""))
        } else if probe.contains("tikzpicture") {
            Some(("tikz", ""))
        } else if probe.contains("axis") {
            Some(("pgfplots", ""))
        } else if probe.contains("subfigure") {
            Some(("subcaption", ""))
        } else if probe.contains("lstlisting") {
            Some(("listings", ""))
        } else {
            None
        };
        return DemystifiedErrorCard {
            line,
            title: "Undefined LaTeX environment",
            explanation: "The `\\begin{...}` environment requires a package that has not been loaded yet.".to_string(),
            raw_message: raw_message.to_string(),
            fix: pkg.map(|(package, options)| AutoFixAction::InsertPackage { package, options }),
        };
    }

    // Rule 5: Runaway argument / missing brace
    if lower.contains("runaway argument") || lower.contains("paragraph ended before") {
        return DemystifiedErrorCard {
            line,
            title: "Unclosed curly brace '{' in command argument",
            explanation: "A command argument opened with `{` reached a blank line or end-of-file before finding its closing `}`.".to_string(),
            raw_message: raw_message.to_string(),
            fix: line.map(AutoFixAction::AppendClosingBraceOnLine),
        };
    }

    // Rule 6: Fontspec error
    if lower.contains("fontspec error") || (lower.contains("font") && lower.contains("cannot be found")) {
        let needs_pkg = !source.contains("{fontspec}");
        return DemystifiedErrorCard {
            line,
            title: "Custom or system font not found by XeTeX",
            explanation: "Import the `.ttf`/`.otf` file in Design -> Font Manager so LaTeXaP exposes it automatically to Tectonic.".to_string(),
            raw_message: raw_message.to_string(),
            fix: needs_pkg.then_some(AutoFixAction::InsertPackage {
                package: "fontspec",
                options: "",
            }),
        };
    }

    // Rule 7: Missing image/file
    if lower.contains("not found") && (lower.contains("file") || lower.contains("image")) {
        return DemystifiedErrorCard {
            line,
            title: "Referenced figure or input file not found",
            explanation: "Use Insert -> Figure Assistant to stage images into your project's relative `figures/` directory.".to_string(),
            raw_message: raw_message.to_string(),
            fix: None,
        };
    }

    // Rule 8: Overfull \hbox
    if lower.contains("overfull \\hbox") {
        return DemystifiedErrorCard {
            line,
            title: "Line extends past the right page margin",
            explanation: "Consider wrapping long URLs in `\\url{...}`, loading `\\usepackage{microtype}`, or adjusting wide table columns.".to_string(),
            raw_message: raw_message.to_string(),
            fix: (!source.contains("{microtype}")).then_some(AutoFixAction::InsertPackage {
                package: "microtype",
                options: "",
            }),
        };
    }

    DemystifiedErrorCard {
        line,
        title: "Typesetting Diagnostic",
        explanation: "Click this card to jump directly to the corresponding line in your manuscript.".to_string(),
        raw_message: raw_message.to_string(),
        fix: None,
    }
}

#[inline]
pub fn strip_comment_fast(line: &str) -> &str {
    let bytes = line.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            let mut bs = 0usize;
            let mut j = i;
            while j > 0 && bytes[j - 1] == b'\\' {
                bs += 1;
                j -= 1;
            }
            if bs % 2 == 0 {
                return &line[..i];
            }
        }
        i += 1;
    }
    line
}

fn extract_first_braced_arg(s: &str) -> Option<&str> {
    let open = s.find('{')?;
    let bytes = s.as_bytes();
    let mut depth = 1i32;
    let mut i = open + 1;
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
                return Some(&s[open + 1..i]);
            }
        }
        i += 1;
    }
    None
}

fn clean_outline_title(raw: &str) -> String {
    raw.replace("\\textbf{", "")
        .replace("\\emph{", "")
        .replace("\\texttt{", "")
        .replace('}', "")
        .trim()
        .to_string()
}

fn mutate_line<F: FnMut(&str) -> String>(source: &str, line_1_based: usize, mut f: F) -> String {
    let mut out = String::with_capacity(source.len() + 16);
    for (idx, line) in source.split('\n').enumerate() {
        if idx > 0 {
            out.push('\n');
        }
        if idx + 1 == line_1_based {
            out.push_str(&f(line));
        } else {
            out.push_str(line);
        }
    }
    out
}

fn replace_unescaped_char(line: &str, ch: char, replacement: &str) -> String {
    let mut out = String::with_capacity(line.len() + 8);
    let mut prev_bs = false;
    for c in line.chars() {
        if c == ch && !prev_bs {
            out.push_str(replacement);
        } else {
            out.push(c);
        }
        prev_bs = c == '\\' && !prev_bs;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lints_expl3_variable_names_arity_and_unclosed_blocks() {
        let src = "\\ExplSyntaxOn\n\\tl_new:N \\badname\n\\cs_new_protected:Npn \\my_fn:nn #1 { #1 }\n";
        let warnings = lint_expl3(src);
        assert!(warnings.iter().any(|w| w.code == "EXPL3-VAR"));
        assert!(warnings.iter().any(|w| w.code == "EXPL3-ARITY"));
        assert!(warnings.iter().any(|w| w.code == "EXPL3-UNCLOSED"));
    }

    #[test]
    fn demystifies_and_autofixes_common_errors() {
        let src = "\\documentclass{article}\n\\begin{document}\nR & D costs 50\n\\end{document}";
        let card = demystify_diagnostic(Some(3), "Misplaced alignment tab character &.", src);
        let fixed = card.fix.unwrap().apply(src);
        assert!(fixed.contains(r"R \& D costs 50"));
    }
}
