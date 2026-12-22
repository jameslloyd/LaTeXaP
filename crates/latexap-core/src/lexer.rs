//! Ultra-fast single-pass byte-slice LaTeX3 (`expl3` + `xparse`) & BibTeX syntax highlighter
//! with NEON SIMD `xxh3_64` per-line caching and bounded matching-bracket lookup.

use crate::themes::{EditorColorPalette, Rgba};
use rustc_hash::FxHashMap;
use serde::{Deserialize, Serialize};
use std::ops::Range;
use xxhash_rust::xxh3::xxh3_64;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum SyntaxMode {
    LaTeX3,
    BibTeX,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum TokenKind {
    Plain,
    Comment,
    Math,
    StandardCommand,
    Expl3Command,
    EnvCommand,
    EnvArgument,
    MacroParam,
}

impl TokenKind {
    #[inline]
    pub const fn color(self, p: &EditorColorPalette) -> Rgba {
        match self {
            Self::Plain => p.base_text,
            Self::Comment => p.comment,
            Self::Math => p.math,
            Self::StandardCommand => p.command,
            Self::Expl3Command => p.expl3,
            Self::EnvCommand => p.env_cmd,
            Self::EnvArgument => p.env_arg,
            Self::MacroParam => p.param,
        }
    }

    #[inline]
    pub const fn is_bold(self) -> bool {
        matches!(
            self,
            Self::Expl3Command | Self::EnvCommand | Self::MacroParam
        )
    }

    #[inline]
    pub const fn is_italic(self) -> bool {
        matches!(self, Self::Comment)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HighlightSpan {
    pub range: Range<usize>,
    pub kind: TokenKind,
}

/// Frame-to-frame line token cache keyed by `(xxh3_64(line_bytes), SyntaxMode)`.
/// Editing 1 line in a 5,000-line paper re-lexes ONLY that 1 line!
#[derive(Default)]
pub struct LineHighlightCache {
    entries: FxHashMap<(u64, SyntaxMode), Vec<HighlightSpan>>,
}

impl LineHighlightCache {
    pub fn new() -> Self {
        Self {
            entries: FxHashMap::default(),
        }
    }

    pub fn lex_line(&mut self, line: &str, mode: SyntaxMode) -> &[HighlightSpan] {
        if self.entries.len() > 16_384 {
            self.entries.clear();
        }
        let key = (xxh3_64(line.as_bytes()), mode);
        self.entries.entry(key).or_insert_with(|| match mode {
            SyntaxMode::LaTeX3 => tokenize_latex3_line(line),
            SyntaxMode::BibTeX => tokenize_bibtex_line(line),
        })
    }

    pub fn clear(&mut self) {
        self.entries.clear();
    }
}

const XPARSE_AND_EXPL3_KEYWORDS: &[&str] = &[
    "ExplSyntaxOn",
    "ExplSyntaxOff",
    "NewDocumentCommand",
    "ProvideDocumentCommand",
    "DeclareDocumentCommand",
    "RenewDocumentCommand",
    "NewExpandableDocumentCommand",
    "DeclareExpandableDocumentCommand",
    "NewDocumentEnvironment",
    "DeclareDocumentEnvironment",
    "RenewDocumentEnvironment",
    "ProvideDocumentEnvironment",
    "IfBooleanTF",
    "IfBooleanT",
    "IfBooleanF",
    "IfNoValueTF",
    "IfNoValueT",
    "IfNoValueF",
    "IfValueTF",
    "IfValueT",
    "IfValueF",
    "ProcessedArgument",
    "SplitArgument",
    "SplitList",
    "TrimSpaces",
];

const ENV_AND_STRUCTURAL_COMMANDS: &[&str] = &[
    "begin",
    "end",
    "documentclass",
    "usepackage",
    "RequirePackage",
    "part",
    "chapter",
    "section",
    "subsection",
    "subsubsection",
    "include",
    "input",
    "addbibresource",
    "bibliography",
];

/// Single-pass O(N) byte-slice DFA tokenizer for LaTeX3 (`expl3` + `xparse`).
pub fn tokenize_latex3_line(line: &str) -> Vec<HighlightSpan> {
    let bytes = line.as_bytes();
    let len = bytes.len();
    if len == 0 {
        return Vec::new();
    }

    let mut spans: Vec<HighlightSpan> = Vec::with_capacity(8);
    let mut plain_start: Option<usize> = None;
    let mut i = 0usize;

    let flush_plain = |spans: &mut Vec<HighlightSpan>, plain_start: &mut Option<usize>, end: usize| {
        if let Some(s) = plain_start.take() {
            if s < end {
                spans.push(HighlightSpan {
                    range: s..end,
                    kind: TokenKind::Plain,
                });
            }
        }
    };

    while i < len {
        let b = bytes[i];

        // 1. Comment `%` (unescaped) overrides rest of line
        if b == b'%' {
            flush_plain(&mut spans, &mut plain_start, i);
            spans.push(HighlightSpan {
                range: i..len,
                kind: TokenKind::Comment,
            });
            return spans;
        }

        // 2. Macro parameters `#1`..`#9` or `##1`..`##9`
        if b == b'#' {
            let mut j = i + 1;
            if j < len && bytes[j] == b'#' {
                j += 1;
            }
            if j < len && (b'1'..=b'9').contains(&bytes[j]) {
                flush_plain(&mut spans, &mut plain_start, i);
                spans.push(HighlightSpan {
                    range: i..j + 1,
                    kind: TokenKind::MacroParam,
                });
                i = j + 1;
                continue;
            }
        }

        // 3. Inline math `$...$` or `$$...$$`
        if b == b'$' {
            flush_plain(&mut spans, &mut plain_start, i);
            let is_double = i + 1 < len && bytes[i + 1] == b'$';
            let delim_len = if is_double { 2 } else { 1 };
            let mut j = i + delim_len;
            while j < len {
                if bytes[j] == b'\\' {
                    j = (j + 2).min(len);
                    continue;
                }
                if bytes[j] == b'%' {
                    break;
                }
                if bytes[j] == b'$' {
                    if is_double && j + 1 < len && bytes[j + 1] == b'$' {
                        j += 2;
                        break;
                    } else if !is_double {
                        j += 1;
                        break;
                    }
                }
                j += 1;
            }
            spans.push(HighlightSpan {
                range: i..j,
                kind: TokenKind::Math,
            });
            i = j;
            continue;
        }

        // 4. Backslash commands: `\( ... \)` math, expl3, environments, or standard commands
        if b == b'\\' {
            if i + 1 >= len {
                if plain_start.is_none() {
                    plain_start = Some(i);
                }
                i += 1;
                continue;
            }

            let next = bytes[i + 1];
            // Inline `\( ... \)` math on same line
            if next == b'(' {
                flush_plain(&mut spans, &mut plain_start, i);
                let mut j = i + 2;
                while j < len {
                    if bytes[j] == b'\\' && j + 1 < len && bytes[j + 1] == b')' {
                        j += 2;
                        break;
                    }
                    if bytes[j] == b'%' && !is_escaped(bytes, j) {
                        break;
                    }
                    j += 1;
                }
                spans.push(HighlightSpan {
                    range: i..j,
                    kind: TokenKind::Math,
                });
                i = j;
                continue;
            }

            // Escaped single symbol (`\%`, `\&`, `\_`, `\{`, `\}`, `\\`, `\[`, `\]`)
            if !(next.is_ascii_alphabetic() || next == b'@' || next == b'_') {
                flush_plain(&mut spans, &mut plain_start, i);
                let kind = if next == b'[' || next == b']' {
                    TokenKind::Math
                } else {
                    TokenKind::StandardCommand
                };
                spans.push(HighlightSpan {
                    range: i..i + 2,
                    kind,
                });
                i += 2;
                continue;
            }

            flush_plain(&mut spans, &mut plain_start, i);

            // Scan potential command + expl3 `_` and `:signature`
            let mut j = i + 1;
            let mut has_underscore = false;
            let mut has_colon = false;
            while j < len {
                let c = bytes[j];
                if c.is_ascii_alphanumeric() || c == b'@' {
                    j += 1;
                } else if c == b'_' {
                    // Treat `_` as part of an expl3 identifier only if followed by identifier char or `:`
                    // OR if we already saw an underscore (e.g. `\l_tmpa_tl`, `\cs_new:Npn`)
                    if has_underscore
                        || (j + 1 < len
                            && (bytes[j + 1].is_ascii_alphabetic()
                                || bytes[j + 1] == b'_'
                                || bytes[j + 1] == b':'))
                    {
                        has_underscore = true;
                        j += 1;
                    } else {
                        break;
                    }
                } else if c == b':' && has_underscore && !has_colon {
                    has_colon = true;
                    j += 1;
                } else {
                    break;
                }
            }

            if !has_underscore && j < len && bytes[j] == b'*' {
                j += 1;
            }

            let cmd_name = &line[i + 1..j];
            let base_name = cmd_name.trim_end_matches('*');

            if has_underscore || XPARSE_AND_EXPL3_KEYWORDS.contains(&base_name) {
                spans.push(HighlightSpan {
                    range: i..j,
                    kind: TokenKind::Expl3Command,
                });
                i = j;
                continue;
            }

            if ENV_AND_STRUCTURAL_COMMANDS.contains(&base_name) {
                spans.push(HighlightSpan {
                    range: i..j,
                    kind: TokenKind::EnvCommand,
                });
                i = j;
                // Optional `[...]` before `{arg}`
                let mut k = i;
                while k < len && (bytes[k] == b' ' || bytes[k] == b'\t') {
                    k += 1;
                }
                if k < len && bytes[k] == b'[' {
                    if let Some(close_opt) = find_uncommented_byte(bytes, k + 1, b']') {
                        spans.push(HighlightSpan {
                            range: i..close_opt + 1,
                            kind: TokenKind::Plain,
                        });
                        i = close_opt + 1;
                        k = i;
                        while k < len && (bytes[k] == b' ' || bytes[k] == b'\t') {
                            k += 1;
                        }
                    }
                }
                if k < len && bytes[k] == b'{' {
                    if k > i {
                        spans.push(HighlightSpan {
                            range: i..k + 1,
                            kind: TokenKind::Plain,
                        });
                    } else {
                        spans.push(HighlightSpan {
                            range: k..k + 1,
                            kind: TokenKind::Plain,
                        });
                    }
                    let arg_start = k + 1;
                    if let Some(close_brace) = find_uncommented_byte(bytes, arg_start, b'}') {
                        if arg_start < close_brace {
                            spans.push(HighlightSpan {
                                range: arg_start..close_brace,
                                kind: TokenKind::EnvArgument,
                            });
                        }
                        spans.push(HighlightSpan {
                            range: close_brace..close_brace + 1,
                            kind: TokenKind::Plain,
                        });
                        i = close_brace + 1;
                        continue;
                    } else {
                        if arg_start < len {
                            spans.push(HighlightSpan {
                                range: arg_start..len,
                                kind: TokenKind::EnvArgument,
                            });
                        }
                        return spans;
                    }
                }
                continue;
            }

            spans.push(HighlightSpan {
                range: i..j,
                kind: TokenKind::StandardCommand,
            });
            i = j;
            continue;
        }

        if plain_start.is_none() {
            plain_start = Some(i);
        }
        i += 1;
    }

    flush_plain(&mut spans, &mut plain_start, len);
    spans
}

/// Single-pass O(N) byte-slice BibTeX syntax highlighter.
pub fn tokenize_bibtex_line(line: &str) -> Vec<HighlightSpan> {
    let bytes = line.as_bytes();
    let len = bytes.len();
    if len == 0 {
        return Vec::new();
    }

    let trimmed = line.trim_start();
    let lead_ws = len - trimmed.len();

    if trimmed.starts_with('%') {
        return vec![HighlightSpan {
            range: 0..len,
            kind: TokenKind::Comment,
        }];
    }

    // `@article{knuth1984,`
    if trimmed.starts_with('@') {
        let mut spans = Vec::with_capacity(4);
        if lead_ws > 0 {
            spans.push(HighlightSpan {
                range: 0..lead_ws,
                kind: TokenKind::Plain,
            });
        }
        if let Some(brace_rel) = trimmed.find('{') {
            let brace_pos = lead_ws + brace_rel;
            spans.push(HighlightSpan {
                range: lead_ws..brace_pos,
                kind: TokenKind::Expl3Command,
            });
            spans.push(HighlightSpan {
                range: brace_pos..brace_pos + 1,
                kind: TokenKind::Plain,
            });
            let after = brace_pos + 1;
            let key_end = bytes[after..]
                .iter()
                .position(|&b| b == b',' || b == b'}')
                .map(|p| after + p)
                .unwrap_or(len);
            if after < key_end {
                spans.push(HighlightSpan {
                    range: after..key_end,
                    kind: TokenKind::EnvArgument,
                });
            }
            if key_end < len {
                spans.push(HighlightSpan {
                    range: key_end..len,
                    kind: TokenKind::Plain,
                });
            }
            return spans;
        }
        spans.push(HighlightSpan {
            range: lead_ws..len,
            kind: TokenKind::Expl3Command,
        });
        return spans;
    }

    // `  author = {Donald E. Knuth},`
    if let Some(eq_pos) = line.find('=') {
        let field = line[lead_ws..eq_pos].trim();
        if !field.is_empty()
            && field
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        {
            let mut spans = Vec::with_capacity(4);
            if lead_ws > 0 {
                spans.push(HighlightSpan {
                    range: 0..lead_ws,
                    kind: TokenKind::Plain,
                });
            }
            spans.push(HighlightSpan {
                range: lead_ws..eq_pos,
                kind: TokenKind::StandardCommand,
            });
            spans.push(HighlightSpan {
                range: eq_pos..eq_pos + 1,
                kind: TokenKind::Plain,
            });
            if eq_pos + 1 < len {
                spans.push(HighlightSpan {
                    range: eq_pos + 1..len,
                    kind: TokenKind::Math,
                });
            }
            return spans;
        }
    }

    vec![HighlightSpan {
        range: 0..len,
        kind: TokenKind::Plain,
    }]
}

#[inline]
fn is_escaped(bytes: &[u8], idx: usize) -> bool {
    let mut bs = 0usize;
    let mut j = idx;
    while j > 0 && bytes[j - 1] == b'\\' {
        bs += 1;
        j -= 1;
    }
    bs % 2 == 1
}

#[inline]
fn find_uncommented_byte(bytes: &[u8], start: usize, target: u8) -> Option<usize> {
    let mut i = start;
    while i < bytes.len() {
        if bytes[i] == b'%' && !is_escaped(bytes, i) {
            return None;
        }
        if bytes[i] == target && !is_escaped(bytes, i) {
            return Some(i);
        }
        i += 1;
    }
    None
}

/// Bounded (`±6,000` bytes) matching bracket finder skipping escaped delimiters and `%` comments.
/// Returns `(open_byte_idx, close_byte_idx)` if `cursor_byte` is adjacent to `{`, `}`, `[`, `]`, `(`, `)`.
pub fn find_matching_bracket(source: &str, cursor_byte: usize) -> Option<(usize, usize)> {
    let bytes = source.as_bytes();
    if bytes.is_empty() {
        return None;
    }

    let check_indices = [
        cursor_byte.min(bytes.len().saturating_sub(1)),
        cursor_byte.saturating_sub(1),
    ];

    let mut anchor = None;
    for &idx in &check_indices {
        if idx < bytes.len()
            && matches!(bytes[idx], b'{' | b'}' | b'[' | b']' | b'(' | b')')
            && !is_escaped(bytes, idx)
        {
            anchor = Some(idx);
            break;
        }
    }
    let anchor_idx = anchor?;
    let ch = bytes[anchor_idx];

    let (open_ch, close_ch, forward) = match ch {
        b'{' => (b'{', b'}', true),
        b'[' => (b'[', b']', true),
        b'(' => (b'(', b')', true),
        b'}' => (b'{', b'}', false),
        b']' => (b'[', b']', false),
        b')' => (b'(', b')', false),
        _ => return None,
    };

    const MAX_SCAN: usize = 6_000;
    let mut depth = 1i32;

    if forward {
        let limit = (anchor_idx + MAX_SCAN).min(bytes.len());
        let mut i = anchor_idx + 1;
        let mut in_comment = false;
        while i < limit {
            let b = bytes[i];
            if b == b'\n' {
                in_comment = false;
            } else if !in_comment && b == b'%' && !is_escaped(bytes, i) {
                in_comment = true;
            } else if !in_comment && !is_escaped(bytes, i) {
                if b == open_ch {
                    depth += 1;
                } else if b == close_ch {
                    depth -= 1;
                    if depth == 0 {
                        return Some((anchor_idx, i));
                    }
                }
            }
            i += 1;
        }
    } else {
        let min_idx = anchor_idx.saturating_sub(MAX_SCAN);
        let mut i = anchor_idx;
        while i > min_idx {
            i -= 1;
            let b = bytes[i];
            if (b == open_ch || b == close_ch) && !is_escaped(bytes, i) && !is_in_tex_comment(bytes, i) {
                if b == close_ch {
                    depth += 1;
                } else {
                    depth -= 1;
                    if depth == 0 {
                        return Some((i, anchor_idx));
                    }
                }
            }
        }
    }

    None
}

fn is_in_tex_comment(bytes: &[u8], pos: usize) -> bool {
    let mut line_start = pos;
    while line_start > 0 && bytes[line_start - 1] != b'\n' {
        line_start -= 1;
    }
    for idx in line_start..pos {
        if bytes[idx] == b'%' && !is_escaped(bytes, idx) {
            return true;
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn highlights_expl3_environments_math_params_and_comments() {
        let line = r"\cs_new_protected:Npn \latexap_add:nn #1 #2 { $x + #1$ } % fast!";
        let spans = tokenize_latex3_line(line);
        assert!(spans.iter().any(|s| s.kind == TokenKind::Expl3Command && &line[s.range.clone()] == r"\cs_new_protected:Npn"));
        assert!(spans.iter().any(|s| s.kind == TokenKind::Expl3Command && &line[s.range.clone()] == r"\latexap_add:nn"));
        assert!(spans.iter().any(|s| s.kind == TokenKind::MacroParam && &line[s.range.clone()] == "#1"));
        assert!(spans.iter().any(|s| s.kind == TokenKind::Math && &line[s.range.clone()] == "$x + #1$"));
        assert!(spans.iter().any(|s| s.kind == TokenKind::Comment && line[s.range.clone()].starts_with("% fast!")));

        let env_line = r"\begin{tikzpicture}";
        let env_spans = tokenize_latex3_line(env_line);
        assert!(env_spans.iter().any(|s| s.kind == TokenKind::EnvCommand && &env_line[s.range.clone()] == r"\begin"));
        assert!(env_spans.iter().any(|s| s.kind == TokenKind::EnvArgument && &env_line[s.range.clone()] == "tikzpicture"));
    }

    #[test]
    fn matching_bracket_skips_comments_and_escaped_braces() {
        let src = "\\NewDocumentCommand{\\foo}{m}{\n  \\textbf{\\{hello\\}} % ignore }\n}";
        let open_pos = src.rfind("{\n").unwrap();
        let close_pos = src.len() - 1;
        assert_eq!(find_matching_bracket(src, open_pos), Some((open_pos, close_pos)));
        assert_eq!(find_matching_bracket(src, close_pos), Some((open_pos, close_pos)));
    }
}
