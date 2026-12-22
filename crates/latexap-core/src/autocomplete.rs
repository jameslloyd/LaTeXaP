//! Context-aware real-time auto-completion engine for `expl3`, `xparse`, standard LaTeX,
//! environments (`\begin{...}...\end{...}`), `\usepackage` CTAN catalog, `\cite` BibTeX keys,
//! `\ref` labels, custom fonts, and dynamically defined document macros.

use crate::academic::BibEntry;
use crate::linter::strip_comment_fast;
use crate::templates::CTAN_PACKAGES;
use rustc_hash::FxHashSet;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CompletionCandidate {
    pub label: String,
    pub detail: String,
    pub insert_text: String,
    ///Byte offset in full editor buffer where replacement starts.
    pub replace_start: usize,
    /// Byte offset in full editor buffer where replacement ends (usually `cursor_byte`).
    pub replace_end: usize,
    /// Optional cursor offset relative to `replace_start` after insertion (e.g. inside `{|}` or `\begin{env}\n  |\n\end{env}`).
    pub cursor_offset_in_insert: Option<usize>,
}

const BUILTIN_ENVIRONMENTS: &[(&str, &str)] = &[
    ("document", "Main document body"),
    ("abstract", "Paper abstract summary"),
    ("equation", "Numbered display equation"),
    ("equation*", "Unnumbered display equation"),
    ("align", "Multi-line aligned equations"),
    ("align*", "Unnumbered aligned equations"),
    ("gather", "Centered equation group"),
    ("pmatrix", "Parenthesized matrix ( ... )"),
    ("bmatrix", "Bracketed matrix [ ... ]"),
    ("vmatrix", "Determinant matrix | ... |"),
    ("cases", "Piecewise function definition"),
    ("itemize", "Bulleted list"),
    ("enumerate", "Numbered list"),
    ("description", "Labeled definition list"),
    ("figure", "Floating figure container"),
    ("subfigure", "Side-by-side subfigure panel"),
    ("table", "Floating table container"),
    ("tabular", "Columnar table grid"),
    ("tikzpicture", "TikZ vector drawing canvas"),
    ("axis", "PGFPlots coordinate axis"),
    ("theorem", "Numbered theorem statement"),
    ("lemma", "Supporting lemma statement"),
    ("proposition", "Mathematical proposition"),
    ("definition", "Formal definition block"),
    ("proof", "Mathematical proof with QED"),
    ("frame", "Beamer presentation slide"),
    ("lstlisting", "Syntax-highlighted source listing"),
];

const BUILTIN_COMMANDS: &[(&str, &str, &str)] = &[
    // LaTeX3 expl3 & xparse
    (r"\ExplSyntaxOn", "Enter LaTeX3 programming syntax", "\\ExplSyntaxOn\n|\n\\ExplSyntaxOff"),
    (r"\ExplSyntaxOff", "Exit LaTeX3 programming syntax", r"\ExplSyntaxOff"),
    (r"\NewDocumentCommand", "xparse public document command", r"\NewDocumentCommand{\|}{ m }{  }"),
    (r"\NewExpandableDocumentCommand", "xparse expandable command", r"\NewExpandableDocumentCommand{\|}{ m }{  }"),
    (r"\ProvideDocumentCommand", "xparse conditional command", r"\ProvideDocumentCommand{\|}{ m }{  }"),
    (r"\DeclareDocumentCommand", "xparse overwrite/define command", r"\DeclareDocumentCommand{\|}{ m }{  }"),
    (r"\NewDocumentEnvironment", "xparse document environment", r"\NewDocumentEnvironment{|}{ m }{  }{  }"),
    (r"\IfBooleanTF", "xparse star (*) branch", r"\IfBooleanTF {#1} { | } {  }"),
    (r"\IfValueTF", "xparse optional value branch", r"\IfValueTF {#1} { | } {  }"),
    (r"\IfNoValueTF", "xparse missing optional branch", r"\IfNoValueTF {#1} { | } {  }"),
    (r"\cs_new_protected:Npn", "expl3 protected function", "\\cs_new_protected:Npn \\module_func:n #1\n  {\n    |\n  }"),
    (r"\cs_new:Npn", "expl3 expandable function", "\\cs_new:Npn \\module_func:n #1\n  {\n    |\n  }"),
    (r"\cs_generate_variant:Nn", "expl3 variant generator", r"\cs_generate_variant:Nn \| { V }"),
    (r"\tl_new:N", "expl3 token-list variable", r"\tl_new:N \l_module_|_tl"),
    (r"\tl_set:Nn", "expl3 set token list", r"\tl_set:Nn \l_tmpa_tl { | }"),
    (r"\tl_use:N", "expl3 output token list", r"\tl_use:N \l_tmpa_tl"),
    (r"\int_new:N", "expl3 integer register", r"\int_new:N \l_module_|_int"),
    (r"\int_eval:n", "expl3 integer arithmetic", r"\int_eval:n { | }"),
    (r"\int_compare:nNnTF", "expl3 integer comparison", r"\int_compare:nNnTF { | } = { 0 } {  } {  }"),
    (r"\fp_new:N", "expl3 floating-point variable", r"\fp_new:N \l_module_|_fp"),
    (r"\fp_eval:n", "expl3 IEEE-754 decimal evaluation", r"\fp_eval:n { round(|, 4) }"),
    (r"\seq_new:N", "expl3 sequence variable", r"\seq_new:N \l_module_|_seq"),
    (r"\seq_set_from_clist:Nn", "expl3 populate sequence from comma list", r"\seq_set_from_clist:Nn \l_tmpa_seq { | }"),
    (r"\seq_map_inline:Nn", "expl3 iterate sequence inline", r"\seq_map_inline:Nn \l_tmpa_seq { | }"),
    (r"\clist_new:N", "expl3 comma-list variable", r"\clist_new:N \l_module_|_clist"),
    (r"\clist_use:Nn", "expl3 join comma list with separator", r"\clist_use:Nn \l_tmpa_clist { ,~ }"),
    (r"\bool_new:N", "expl3 boolean variable", r"\bool_new:N \l_module_|_bool"),
    (r"\bool_if:NTF", "expl3 boolean branch", r"\bool_if:NTF \l_tmpa_bool { | } {  }"),
    (r"\prop_new:N", "expl3 key-value property list", r"\prop_new:N \l_module_|_prop"),
    (r"\keys_define:nn", "l3keys key-value schema", "\\keys_define:nn { | }\n  {\n    key .tl_set:N = \\l_tmpa_tl,\n  }"),
    (r"\keys_set:nn", "l3keys parse key-value options", r"\keys_set:nn { | } { #1 }"),
    (r"\group_begin:", "expl3 open local scope", "\\group_begin:\n  |\n\\group_end:"),
    // Document Structure & Academic
    (r"\documentclass", "Document class declaration", r"\documentclass[11pt,a4paper]{|}"),
    (r"\usepackage", "Load CTAN package", r"\usepackage{|}"),
    (r"\section", "Top-level section heading", r"\section{|}"),
    (r"\subsection", "Second-level section heading", r"\subsection{|}"),
    (r"\subsubsection", "Third-level section heading", r"\subsubsection{|}"),
    (r"\chapter", "Book/thesis chapter heading", r"\chapter{|}"),
    (r"\label", "Cross-reference anchor label", r"\label{|}"),
    (r"\ref", "Cross-reference number", r"\ref{|}"),
    (r"\eqref", "Parenthesized equation reference", r"\eqref{|}"),
    (r"\cref", "Clever type-prefixed reference", r"\cref{|}"),
    (r"\cite", "Standard citation", r"\cite{|}"),
    (r"\parencite", "Parenthetical citation (Author, Year)", r"\parencite{|}"),
    (r"\textcite", "Narrative citation Author (Year)", r"\textcite{|}"),
    (r"\autocite", "Style-automatic citation", r"\autocite{|}"),
    (r"\footcite", "Footnote citation", r"\footcite{|}"),
    (r"\includegraphics", "Embed figure image", r"\includegraphics[width=0.75\textwidth]{figures/|}"),
    (r"\caption", "Figure or table caption", r"\caption{|}"),
    (r"\textbf", "Bold text", r"\textbf{|}"),
    (r"\emph", "Emphasized / italic text", r"\emph{|}"),
    (r"\texttt", "Monospace code text", r"\texttt{|}"),
    (r"\qty", "siunitx quantity + unit", r"\qty{|}{m/s}"),
    (r"\unit", "siunitx standalone unit", r"\unit{|}"),
    (r"\ce", "mhchem chemical formula", r"\ce{|}"),
    // Math
    (r"\frac", "Fraction a/b", r"\frac{|}{}"),
    (r"\dfrac", "Display-size fraction", r"\dfrac{|}{}"),
    (r"\sqrt", "Square root", r"\sqrt{|}"),
    (r"\sum", "Summation operator", r"\sum_{i=1}^{|} "),
    (r"\int", "Integral operator", r"\int_{0}^{|} "),
    (r"\prod", "Product operator", r"\prod_{i=1}^{|} "),
    (r"\lim", "Limit operator", r"\lim_{n \to \infty} "),
    (r"\mathbb", r"Blackboard bold (\mathbb{R})", r"\mathbb{|}"),
    (r"\mathcal", r"Calligraphic math (\mathcal{O})", r"\mathcal{|}"),
    (r"\mathrm", "Upright math operator/symbol", r"\mathrm{|}"),
    (r"\norm", "Norm delimiter", r"\lVert | \rVert"),
    (r"\alpha", "Greek letter alpha", r"\alpha"),
    (r"\beta", "Greek letter beta", r"\beta"),
    (r"\gamma", "Greek letter gamma", r"\gamma"),
    (r"\delta", "Greek letter delta", r"\delta"),
    (r"\varepsilon", "Greek letter varepsilon", r"\varepsilon"),
    (r"\theta", "Greek letter theta", r"\theta"),
    (r"\lambda", "Greek letter lambda", r"\lambda"),
    (r"\sigma", "Greek letter sigma", r"\sigma"),
    (r"\omega", "Greek letter omega", r"\omega"),
    (r"\nabla", "Gradient nabla operator", r"\nabla"),
    (r"\partial", "Partial derivative symbol", r"\partial"),
    (r"\infty", "Infinity symbol", r"\infty"),
];

pub fn compute_completions(
    source: &str,
    cursor_byte: usize,
    bib_entries: &[BibEntry],
    custom_font_files: &[String],
    max_results: usize,
) -> Vec<CompletionCandidate> {
    if cursor_byte == 0 || cursor_byte > source.len() || !source.is_char_boundary(cursor_byte) {
        return Vec::new();
    }

    let line_start = source[..cursor_byte]
        .rfind('\n')
        .map(|p| p + 1)
        .unwrap_or(0);
    let line_prefix = &source[line_start..cursor_byte];

    // Do not trigger inside unescaped `%` comments
    if strip_comment_fast(line_prefix).len() < line_prefix.len() {
        return Vec::new();
    }

    let lookback_start = line_prefix.len().saturating_sub(180);
    let mut window = &line_prefix[lookback_start..];
    while !line_prefix.is_char_boundary(lookback_start + (line_prefix.len() - lookback_start - window.len())) {
        break;
    }
    window = line_prefix;

    // 1. Check braced command contexts (`\begin{...`, `\usepackage{...`, `\cite{...`, `\ref{...`, `\setmainfont{...`)
    if let Some((cmd, arg_prefix, arg_start_in_line)) = extract_enclosing_braced_trigger(window) {
        let replace_start = line_start + arg_start_in_line;
        let query = arg_prefix.to_lowercase();

        match cmd {
            "usepackage" | "RequirePackage" => {
                return CTAN_PACKAGES
                    .iter()
                    .filter(|p| p.name.to_lowercase().starts_with(&query))
                    .take(max_results)
                    .map(|p| CompletionCandidate {
                        label: p.name.to_string(),
                        detail: format!("{} — {}", p.category, p.summary),
                        insert_text: p.name.to_string(),
                        replace_start,
                        replace_end: cursor_byte,
                        cursor_offset_in_insert: None,
                    })
                    .collect();
            }
            "cite" | "citep" | "citet" | "parencite" | "textcite" | "autocite" | "footcite" => {
                // Support comma-separated multi-cites `\cite{knuth84, vas|`
                let (item_prefix, item_offset) = match arg_prefix.rfind(',') {
                    Some(c) => {
                        let tail = &arg_prefix[c + 1..];
                        let trimmed = tail.trim_start();
                        let ws = tail.len() - trimmed.len();
                        (trimmed, c + 1 + ws)
                    }
                    None => (arg_prefix, 0),
                };
                let q = item_prefix.to_lowercase();
                let item_replace_start = replace_start + item_offset;
                return bib_entries
                    .iter()
                    .filter(|e| {
                        e.key.to_lowercase().contains(&q) || e.title.to_lowercase().contains(&q)
                    })
                    .take(max_results)
                    .map(|e| CompletionCandidate {
                        label: e.key.clone(),
                        detail: format!("{} ({}) — {}", e.author, e.year, e.title),
                        insert_text: e.key.clone(),
                        replace_start: item_replace_start,
                        replace_end: cursor_byte,
                        cursor_offset_in_insert: None,
                    })
                    .collect();
            }
            "ref" | "eqref" | "cref" | "Cref" | "autoref" | "pageref" => {
                let labels = scan_document_labels(source);
                return labels
                    .into_iter()
                    .filter(|(lbl, _)| lbl.to_lowercase().contains(&query))
                    .take(max_results)
                    .map(|(lbl, line_no)| CompletionCandidate {
                        label: lbl.clone(),
                        detail: format!("Label on line {line_no}"),
                        insert_text: lbl,
                        replace_start,
                        replace_end: cursor_byte,
                        cursor_offset_in_insert: None,
                    })
                    .collect();
            }
            "setmainfont" | "setsansfont" | "setmonofont" => {
                return custom_font_files
                    .iter()
                    .filter(|f| f.to_lowercase().contains(&query))
                    .take(max_results)
                    .map(|f| CompletionCandidate {
                        label: f.clone(),
                        detail: "Managed Custom Font".to_string(),
                        insert_text: f.clone(),
                        replace_start,
                        replace_end: cursor_byte,
                        cursor_offset_in_insert: None,
                    })
                    .collect();
            }
            "begin" => {
                let indent: String = line_prefix
                    .chars()
                    .take_while(|c| *c == ' ' || *c == '\t')
                    .collect();
                let has_closing_brace = source[cursor_byte..].starts_with('}');
                let replace_end = if has_closing_brace {
                    cursor_byte + 1
                } else {
                    cursor_byte
                };
                return BUILTIN_ENVIRONMENTS
                    .iter()
                    .filter(|(env, _)| env.starts_with(&query))
                    .take(max_results)
                    .map(|(env, desc)| {
                        let body_indent = format!("{indent}  ");
                        let expansion = format!("{env}}}\n{body_indent}\n{indent}\\end{{{env}}}");
                        let cursor_off = env.len() + 2 + body_indent.len();
                        CompletionCandidate {
                            label: (*env).to_string(),
                            detail: format!("Environment — {desc}"),
                            insert_text: expansion,
                            replace_start,
                            replace_end,
                            cursor_offset_in_insert: Some(cursor_off),
                        }
                    })
                    .collect();
            }
            "end" => {
                return BUILTIN_ENVIRONMENTS
                    .iter()
                    .filter(|(env, _)| env.starts_with(&query))
                    .take(max_results)
                    .map(|(env, desc)| CompletionCandidate {
                        label: (*env).to_string(),
                        detail: (*desc).to_string(),
                        insert_text: (*env).to_string(),
                        replace_start,
                        replace_end: cursor_byte,
                        cursor_offset_in_insert: None,
                    })
                    .collect();
            }
            _ => {}
        }
    }

    // 2. Backslash command trigger (`\cs_new...`, `\NewDoc...`, `\alp...`)
    if let Some(bs_rel) = window.rfind('\\') {
        let token = &window[bs_rel..];
        if token.len() >= 2
            && token[1..]
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b':' || b == b'@')
        {
            let replace_start = line_start + bs_rel;
            let q_lower = token.to_lowercase();
            let mut results = Vec::with_capacity(max_results);
            let mut seen = FxHashSet::default();

            // Dynamic user macros defined in the current document first
            for user_macro in scan_user_macros(source) {
                if user_macro.to_lowercase().starts_with(&q_lower) && user_macro != token {
                    seen.insert(user_macro.clone());
                    results.push(CompletionCandidate {
                        label: user_macro.clone(),
                        detail: "Document Macro".to_string(),
                        insert_text: user_macro,
                        replace_start,
                        replace_end: cursor_byte,
                        cursor_offset_in_insert: None,
                    });
                    if results.len() >= max_results {
                        return results;
                    }
                }
            }

            for &(cmd, desc, template) in BUILTIN_COMMANDS {
                if cmd.to_lowercase().starts_with(&q_lower) && !seen.contains(cmd) {
                    let (insert_text, cursor_off) = match template.find('|') {
                        Some(marker) => {
                            let mut s = String::with_capacity(template.len());
                            s.push_str(&template[..marker]);
                            s.push_str(&template[marker + 1..]);
                            (s, Some(marker))
                        }
                        None => (template.to_string(), None),
                    };
                    results.push(CompletionCandidate {
                        label: cmd.to_string(),
                        detail: desc.to_string(),
                        insert_text,
                        replace_start,
                        replace_end: cursor_byte,
                        cursor_offset_in_insert: cursor_off,
                    });
                    if results.len() >= max_results {
                        break;
                    }
                }
            }
            return results;
        }
    }

    Vec::new()
}

fn extract_enclosing_braced_trigger(line_prefix: &str) -> Option<(&str, &str, usize)> {
    let open_brace = line_prefix.rfind('{')?;
    let arg_prefix = &line_prefix[open_brace + 1..];
    if arg_prefix.contains('}') {
        return None;
    }
    let before = &line_prefix[..open_brace];
    // Strip optional `[...]` if present (e.g. `\usepackage[utf8]{...` or `\parencite[p.~4]{...`)
    let cmd_end_slice = if before.ends_with(']') {
        let open_bracket = before.rfind('[')?;
        &before[..open_bracket]
    } else {
        before
    };
    let bs = cmd_end_slice.rfind('\\')?;
    let cmd = &cmd_end_slice[bs + 1..];
    if cmd.is_empty() || !cmd.bytes().all(|b| b.is_ascii_alphabetic()) {
        return None;
    }
    Some((cmd, arg_prefix, open_brace + 1))
}

fn scan_document_labels(source: &str) -> Vec<(String, usize)> {
    let mut out = Vec::new();
    for (idx, raw) in source.lines().enumerate() {
        let line = strip_comment_fast(raw);
        let mut from = 0usize;
        while let Some(rel) = line[from..].find("\\label{") {
            let start = from + rel + 7;
            if let Some(end_rel) = line[start..].find('}') {
                let lbl = line[start..start + end_rel].trim();
                if !lbl.is_empty() {
                    out.push((lbl.to_string(), idx + 1));
                }
                from = start + end_rel + 1;
            } else {
                break;
            }
        }
    }
    out
}

fn scan_user_macros(source: &str) -> Vec<String> {
    let mut seen = FxHashSet::default();
    let mut macros = Vec::new();

    for raw in source.lines() {
        let line = strip_comment_fast(raw);
        for decl in [
            "\\NewDocumentCommand{",
            "\\ProvideDocumentCommand{",
            "\\DeclareDocumentCommand{",
            "\\NewExpandableDocumentCommand{",
            "\\newcommand{",
            "\\renewcommand{",
        ] {
            if let Some(pos) = line.find(decl) {
                let start = pos + decl.len();
                if let Some(end) = line[start..].find('}') {
                    let name = line[start..start + end].trim();
                    if name.starts_with('\\') && seen.insert(name.to_string()) {
                        macros.push(name.to_string());
                    }
                }
            }
        }
        for expl_decl in [
            "\\cs_new_protected:Npn ",
            "\\cs_new:Npn ",
            "\\tl_new:N ",
            "\\seq_new:N ",
            "\\clist_new:N ",
            "\\int_new:N ",
            "\\fp_new:N ",
            "\\bool_new:N ",
        ] {
            if let Some(pos) = line.find(expl_decl) {
                let rest = line[pos + expl_decl.len()..].trim_start();
                let end = rest
                    .find(|c: char| c.is_whitespace() || c == '{' || c == '#')
                    .unwrap_or(rest.len());
                let name = &rest[..end];
                if name.starts_with('\\') && name.len() > 2 && seen.insert(name.to_string()) {
                    macros.push(name.to_string());
                }
            }
        }
    }

    macros
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn completes_expl3_commands_environments_and_packages() {
        let src = "\\usepackage{siu";
        let pkg_items = compute_completions(src, src.len(), &[], &[], 10);
        assert_eq!(pkg_items[0].label, "siunitx");

        let env_src = "  \\begin{equa";
        let env_items = compute_completions(env_src, env_src.len(), &[], &[], 10);
        assert_eq!(env_items[0].label, "equation");
        assert!(env_items[0].insert_text.contains("\\end{equation}"));

        let l3_src = "\\cs_new_p";
        let l3_items = compute_completions(l3_src, l3_src.len(), &[], &[], 10);
        assert_eq!(l3_items[0].label, r"\cs_new_protected:Npn");
    }
}
