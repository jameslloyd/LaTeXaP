//! Complete Academic Authoring Suite:
//! - Balanced-brace BibTeX parser, formatter, collision-safe key generator & SSRF-safe DOI / arXiv / ISBN / CrossRef client
//! - Fast single-pass prose & abstract word counter + Rubric Targets
//! - 8-point Academic Pre-Flight Checklist
//! - Visual Table (`booktabs`), Chart (`pgfplots`), Matrix, and Relative Figure (`figures/` + `subcaption`) generators
//! - Submission `.zip` Bundle Exporter (comment stripping + blind-review anonymization)

use crate::linter::{ strip_comment_fast, AutoFixAction };
use crate::templates::escape_latex_text;
use once_cell::sync::Lazy;
use regex::Regex;
use rustc_hash::{FxHashMap, FxHashSet};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Duration;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipWriter};

static CITE_RE: Lazy<Regex> = Lazy::new(|| {
    Regex::new(r"\\(?:cite|citep|citet|parencite|textcite|autocite|footcite|nocite)\*?(?:\[[^\]]*\])*\{([^}]+)\}").unwrap()
});
static REF_RE: Lazy<Regex> = Lazy::new(|| {
    Regex::new(r"\\(?:ref|eqref|cref|Cref|autoref|pageref)\{([^}]+)\}").unwrap()
});
static LABEL_RE: Lazy<Regex> = Lazy::new(|| Regex::new(r"\\label\{([^}]+)\}").unwrap());
static FIG_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"\\includegraphics(?:\[[^\]]*\])?\{([^}]+)\}").unwrap());
static BIBITEM_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"\\bibitem(?:\[[^\]]*\])?\{([^}]+)\}").unwrap());
static AUTHOR_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"\\author(?:\[[^\]]*\])?\{[^}]*\}").unwrap());

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BibEntry {
    pub entry_type: String,
    pub key: String,
    pub title: String,
    pub author: String,
    pub year: String,
    pub venue: String,
    pub doi: String,
    pub extra_fields: Vec<(String, String)>,
}

impl Default for BibEntry {
    fn default() -> Self {
        Self {
            entry_type: "article".to_string(),
            key: String::new(),
            title: String::new(),
            author: String::new(),
            year: "2026".to_string(),
            venue: String::new(),
            doi: String::new(),
            extra_fields: Vec::new(),
        }
    }
}

impl BibEntry {
    pub fn to_bibtex(&self) -> String {
        let etype = if self.entry_type.trim().is_empty() {
            "article"
        } else {
            self.entry_type.trim()
        };
        let venue_field = if etype.eq_ignore_ascii_case("inproceedings")
            || etype.eq_ignore_ascii_case("incollection")
        {
            "booktitle"
        } else if etype.eq_ignore_ascii_case("book") {
            "publisher"
        } else {
            "journal"
        };

        let mut out = format!("@{etype}{{{},\n", self.key.trim());
        if !self.author.trim().is_empty() {
            out.push_str(&format!("  author = {{{}}},\n", self.author.trim()));
        }
        if !self.title.trim().is_empty() {
            out.push_str(&format!("  title = {{{}}},\n", self.title.trim()));
        }
        if !self.venue.trim().is_empty() {
            out.push_str(&format!("  {venue_field} = {{{}}},\n", self.venue.trim()));
        }
        if !self.year.trim().is_empty() {
            out.push_str(&format!("  year = {{{}}},\n", self.year.trim()));
        }
        if !self.doi.trim().is_empty() {
            out.push_str(&format!("  doi = {{{}}},\n", self.doi.trim()));
        }
        for (k, v) in &self.extra_fields {
            if !k.trim().is_empty() && !v.trim().is_empty() {
                out.push_str(&format!("  {} = {{{}}},\n", k.trim(), v.trim()));
            }
        }
        out.push_str("}\n");
        out
    }
}

pub fn format_bib_entries(entries: &[BibEntry]) -> String {
    let mut out = String::with_capacity(entries.len() * 220);
    for (idx, e) in entries.iter().enumerate() {
        if idx > 0 {
            out.push('\n');
        }
        out.push_str(&e.to_bibtex());
    }
    out
}

/// Generates a collision-safe `<firstAuthorFamilyLower><year><firstTitleWord>` BibTeX key.
pub fn generate_citation_key(
    author: &str,
    year: &str,
    title: &str,
    existing_keys: &FxHashSet<String>,
) -> String {
    let first_author = author.split(" and ").next().unwrap_or(author).trim();
    let family = if let Some((last, _)) = first_author.split_once(',') {
        last.trim()
    } else {
        first_author.split_whitespace().last().unwrap_or("ref")
    };
    let clean_author: String = family
        .chars()
        .filter(|c| c.is_ascii_alphabetic())
        .flat_map(char::to_lowercase)
        .collect();
    let clean_year: String = year.chars().filter(|c| c.is_ascii_digit()).take(4).collect();
    let title_word: String = title
        .split_whitespace()
        .map(|w| {
            w.chars()
                .filter(|c| c.is_ascii_alphabetic())
                .flat_map(char::to_lowercase)
                .collect::<String>()
        })
        .find(|w| {
            w.len() >= 4
                && !matches!(
                    w.as_str(),
                    "with" | "from" | "that" | "this" | "into" | "over" | "under" | "some"
                )
        })
        .unwrap_or_else(|| "paper".to_string());

    let base = format!(
        "{}{}{}",
        if clean_author.is_empty() { "author" } else { &clean_author },
        if clean_year.is_empty() { "2026" } else { &clean_year },
        title_word
    );

    if !existing_keys.contains(&base) {
        return base;
    }
    for suffix in 2..1000 {
        let candidate = format!("{base}{suffix}");
        if !existing_keys.contains(&candidate) {
            return candidate;
        }
    }
    base
}

/// Balanced-brace BibTeX parser supporting nested `{...}`, `"..."`, and bare numeric values.
pub fn parse_bibtex(bib: &str) -> Vec<BibEntry> {
    let bytes = bib.as_bytes();
    let len = bytes.len();
    let mut entries = Vec::new();
    let mut i = 0usize;

    while i < len {
        if bytes[i] == b'%' {
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            continue;
        }
        if bytes[i] != b'@' {
            i += 1;
            continue;
        }

        let type_start = i + 1;
        let mut j = type_start;
        while j < len && bytes[j].is_ascii_alphabetic() {
            j += 1;
        }
        let entry_type = bib[type_start..j].trim().to_lowercase();
        while j < len && bytes[j].is_ascii_whitespace() {
            j += 1;
        }
        if j >= len || bytes[j] != b'{' {
            i = j + 1;
            continue;
        }

        // Find matching outer `}` of `@type{ ... }`
        let body_start = j + 1;
        let mut depth = 1i32;
        let mut k = body_start;
        while k < len && depth > 0 {
            if bytes[k] == b'\\' {
                k = (k + 2).min(len);
                continue;
            }
            if bytes[k] == b'{' {
                depth += 1;
            } else if bytes[k] == b'}' {
                depth -= 1;
                if depth == 0 {
                    break;
                }
            }
            k += 1;
        }

        if !matches!(entry_type.as_str(), "" | "comment" | "string" | "preamble") && k <= len {
            let body = &bib[body_start..k];
            if let Some(comma_pos) = body.find(',') {
                let key = body[..comma_pos].trim().to_string();
                if !key.is_empty() {
                    let fields = parse_bibtex_fields(&body[comma_pos + 1..]);
                    let mut entry = BibEntry {
                        entry_type,
                        key,
                        title: String::new(),
                        author: String::new(),
                        year: String::new(),
                        venue: String::new(),
                        doi: String::new(),
                        extra_fields: Vec::new(),
                    };
                    for (fk, fv) in fields {
                        match fk.as_str() {
                            "title" => entry.title = fv,
                            "author" => entry.author = fv,
                            "year" => entry.year = fv,
                            "journal" | "booktitle" | "publisher" => {
                                if entry.venue.is_empty() {
                                    entry.venue = fv;
                                } else {
                                    entry.extra_fields.push((fk, fv));
                                }
                            }
                            "doi" => entry.doi = fv,
                            _ => entry.extra_fields.push((fk, fv)),
                        }
                    }
                    entries.push(entry);
                }
            }
        }

        i = (k + 1).min(len);
    }

    entries
}

fn parse_bibtex_fields(s: &str) -> Vec<(String, String)> {
    let bytes = s.as_bytes();
    let len = bytes.len();
    let mut fields = Vec::new();
    let mut i = 0usize;

    while i < len {
        while i < len && (bytes[i].is_ascii_whitespace() || bytes[i] == b',') {
            i += 1;
        }
        if i >= len {
            break;
        }
        let name_start = i;
        while i < len && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_' || bytes[i] == b'-')
        {
            i += 1;
        }
        let name = s[name_start..i].trim().to_lowercase();
        while i < len && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if name.is_empty() || i >= len || bytes[i] != b'=' {
            while i < len && bytes[i] != b',' {
                i += 1;
            }
            continue;
        }
        i += 1; // skip `=`
        while i < len && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if i >= len {
            break;
        }

        let val = if bytes[i] == b'{' {
            let start = i + 1;
            let mut depth = 1i32;
            i += 1;
            while i < len && depth > 0 {
                if bytes[i] == b'\\' {
                    i = (i + 2).min(len);
                    continue;
                }
                if bytes[i] == b'{' {
                    depth += 1;
                } else if bytes[i] == b'}' {
                    depth -= 1;
                    if depth == 0 {
                        break;
                    }
                }
                i += 1;
            }
            let extracted = s[start..i].trim().to_string();
            i = (i + 1).min(len);
            extracted
        } else if bytes[i] == b'"' {
            let start = i + 1;
            i += 1;
            while i < len {
                if bytes[i] == b'\\' {
                    i = (i + 2).min(len);
                    continue;
                }
                if bytes[i] == b'"' {
                    break;
                }
                i += 1;
            }
            let extracted = s[start..i].trim().to_string();
            i = (i + 1).min(len);
            extracted
        } else {
            let start = i;
            while i < len && bytes[i] != b',' && bytes[i] != b'\n' {
                i += 1;
            }
            s[start..i].trim().to_string()
        };

        fields.push((name, val));
    }

    fields
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum CitationCommandKind {
    Cite,
    Parencite,
    Textcite,
    Autocite,
    Footcite,
}

impl CitationCommandKind {
    pub const ALL: [CitationCommandKind; 5] = [
        Self::Cite,
        Self::Parencite,
        Self::Textcite,
        Self::Autocite,
        Self::Footcite,
    ];

    pub const fn command(self) -> &'static str {
        match self {
            Self::Cite => "\\cite",
            Self::Parencite => "\\parencite",
            Self::Textcite => "\\textcite",
            Self::Autocite => "\\autocite",
            Self::Footcite => "\\footcite",
        }
    }

    pub fn format_citation(self, key: &str, page_locator: &str) -> String {
        let loc = page_locator.trim();
        if loc.is_empty() {
            format!("{}{{{}}}", self.command(), key.trim())
        } else {
            format!("{}[{}]{{{}}}", self.command(), loc, key.trim())
        }
    }
}

/// Smart citation lookup across DOI, arXiv ID, ISBN, or CrossRef keyword search.
pub fn smart_citation_lookup(
    query: &str,
    existing_keys: &FxHashSet<String>,
) -> Result<Vec<BibEntry>, String> {
    let q = query.trim();
    if q.is_empty() {
        return Err("Enter a DOI, arXiv ID, ISBN, or paper title/author query.".to_string());
    }

    let client = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(10))
        .user_agent("LaTeXaP-Rust/0.6.2 (https://github.com/jameslloyd/LaTeXaP)")
        .build()
        .map_err(|e| format!("HTTP client error: {e}"))?;

    // 1. DOI (`10.xxxx/...` or `https://doi.org/10.xxxx/...`)
    let maybe_doi = q
        .strip_prefix("https://doi.org/")
        .or_else(|| q.strip_prefix("http://doi.org/"))
        .or_else(|| q.strip_prefix("doi:"))
        .unwrap_or(q)
        .trim();
    if maybe_doi.starts_with("10.") && maybe_doi.contains('/') {
        let url = format!("https://doi.org/{maybe_doi}");
        let resp = client
            .get(&url)
            .header("Accept", "application/x-bibtex")
            .send()
            .map_err(|e| format!("DOI lookup failed: {e}"))?;
        if resp.status().is_success() {
            let text = resp.text().unwrap_or_default();
            let mut parsed = parse_bibtex(&text);
            for entry in &mut parsed {
                entry.key = generate_citation_key(
                    &entry.author,
                    &entry.year,
                    &entry.title,
                    existing_keys,
                );
            }
            if !parsed.is_empty() {
                return Ok(parsed);
            }
        }
    }

    // 2. arXiv (`arXiv:2305.12345`, `arxiv.org/abs/2305.12345`, or bare `2305.12345`)
    let arxiv_id = extract_arxiv_id(q);
    if let Some(aid) = arxiv_id {
        let url = format!("https://export.arxiv.org/api/query?id_list={aid}");
        let resp = client
            .get(&url)
            .send()
            .map_err(|e| format!("arXiv lookup failed: {e}"))?;
        if resp.status().is_success() {
            let xml = resp.text().unwrap_or_default();
            if let Some(entry_block) = xml.split("<entry>").nth(1) {
                let title = extract_xml_tag(entry_block, "title")
                    .unwrap_or_else(|| format!("arXiv:{aid}"))
                    .split_whitespace()
                    .collect::<Vec<_>>()
                    .join(" ");
                let authors = extract_all_xml_tags(entry_block, "name").join(" and ");
                let year = extract_xml_tag(entry_block, "published")
                    .and_then(|d| d.get(..4).map(str::to_string))
                    .unwrap_or_else(|| "2026".to_string());
                let key = generate_citation_key(&authors, &year, &title, existing_keys);
                return Ok(vec![BibEntry {
                    entry_type: "article".to_string(),
                    key,
                    title,
                    author: authors,
                    year,
                    venue: format!("arXiv preprint arXiv:{aid}"),
                    doi: String::new(),
                    extra_fields: Vec::new(),
                }]);
            }
        }
    }

    // 3. ISBN-10 / ISBN-13
    let digits_only: String = q
        .chars()
        .filter(|c| c.is_ascii_digit() || *c == 'X' || *c == 'x')
        .collect();
    if (digits_only.len() == 10 || digits_only.len() == 13)
        && q.chars()
            .all(|c| c.is_ascii_digit() || matches!(c, '-' | ' ' | 'X' | 'x' | 'I' | 'S' | 'B' | 'N' | ':'))
    {
        let bibkey = format!("ISBN:{digits_only}");
        let url = format!("https://openlibrary.org/api/books?bibkeys={bibkey}&format=json&jscmd=data");
        if let Ok(resp) = client.get(&url).send() {
            if let Ok(json) = resp.json::<serde_json::Value>() {
                if let Some(book) = json.get(&bibkey) {
                    let title = book
                        .get("title")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Book")
                        .to_string();
                    let authors = book
                        .get("authors")
                        .and_then(|v| v.as_array())
                        .map(|arr| {
                            arr.iter()
                                .filter_map(|a| a.get("name").and_then(|n| n.as_str()))
                                .collect::<Vec<_>>()
                                .join(" and ")
                        })
                        .unwrap_or_default();
                    let publisher = book
                        .get("publishers")
                        .and_then(|v| v.as_array())
                        .and_then(|a| a.first())
                        .and_then(|p| p.get("name"))
                        .and_then(|n| n.as_str())
                        .unwrap_or("")
                        .to_string();
                    let pub_date = book
                        .get("publish_date")
                        .and_then(|v| v.as_str())
                        .unwrap_or("2026");
                    let year: String = pub_date
                        .split(|c: char| !c.is_ascii_digit())
                        .find(|tok| tok.len() == 4)
                        .unwrap_or("2026")
                        .to_string();
                    let key = generate_citation_key(&authors, &year, &title, existing_keys);
                    return Ok(vec![BibEntry {
                        entry_type: "book".to_string(),
                        key,
                        title,
                        author: authors,
                        year,
                        venue: publisher,
                        doi: String::new(),
                        extra_fields: vec![("isbn".to_string(), digits_only)],
                    }]);
                }
            }
        }
    }

    // 4. CrossRef keyword / title / author search
    let resp = client
        .get("https://api.crossref.org/works")
        .query(&[("query", q), ("rows", "6")])
        .send()
        .map_err(|e| format!("CrossRef search failed: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("CrossRef returned HTTP {}", resp.status()));
    }
    let payload: serde_json::Value = resp
        .json()
        .map_err(|e| format!("Invalid CrossRef JSON: {e}"))?;

    let mut results = Vec::new();
    let mut used_keys = existing_keys.clone();
    if let Some(items) = payload
        .get("message")
        .and_then(|m| m.get("items"))
        .and_then(|i| i.as_array())
    {
        for item in items {
            let title = item
                .get("title")
                .and_then(|t| t.as_array())
                .and_then(|a| a.first())
                .and_then(|v| v.as_str())
                .unwrap_or("Untitled")
                .to_string();
            let author = item
                .get("author")
                .and_then(|a| a.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|au| {
                            let family = au.get("family").and_then(|f| f.as_str()).unwrap_or("");
                            let given = au.get("given").and_then(|g| g.as_str()).unwrap_or("");
                            if family.is_empty() {
                                None
                            } else if given.is_empty() {
                                Some(family.to_string())
                            } else {
                                Some(format!("{given} {family}"))
                            }
                        })
                        .collect::<Vec<_>>()
                        .join(" and ")
                })
                .unwrap_or_default();
            let year = item
                .get("issued")
                .or_else(|| item.get("published-print"))
                .or_else(|| item.get("published-online"))
                .and_then(|d| d.get("date-parts"))
                .and_then(|dp| dp.as_array())
                .and_then(|dp| dp.first())
                .and_then(|row| row.as_array())
                .and_then(|row| row.first())
                .and_then(|y| y.as_i64())
                .map(|y| y.to_string())
                .unwrap_or_else(|| "2026".to_string());
            let venue = item
                .get("container-title")
                .and_then(|c| c.as_array())
                .and_then(|a| a.first())
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let doi = item
                .get("DOI")
                .and_then(|d| d.as_str())
                .unwrap_or("")
                .to_string();
            let raw_type = item.get("type").and_then(|t| t.as_str()).unwrap_or("");
            let entry_type = match raw_type {
                "proceedings-article" => "inproceedings",
                "book" | "monograph" => "book",
                "book-chapter" => "incollection",
                "posted-content" => "misc",
                _ => "article",
            }
            .to_string();
            let key = generate_citation_key(&author, &year, &title, &used_keys);
            used_keys.insert(key.clone());
            results.push(BibEntry {
                entry_type,
                key,
                title,
                author,
                year,
                venue,
                doi,
                extra_fields: Vec::new(),
            });
        }
    }

    Ok(results)
}

fn extract_arxiv_id(q: &str) -> Option<String> {
    let clean = q
        .strip_prefix("arXiv:")
        .or_else(|| q.strip_prefix("arxiv:"))
        .or_else(|| q.split("arxiv.org/abs/").nth(1))
        .or_else(|| q.split("arxiv.org/pdf/").nth(1))
        .unwrap_or(q)
        .trim_end_matches(".pdf")
        .trim();
    let (left, right) = clean.split_once('.')?;
    if left.len() == 4
        && left.bytes().all(|b| b.is_ascii_digit())
        && (4..=7).contains(&right.len())
        && right
            .bytes()
            .all(|b| b.is_ascii_digit() || b == b'v')
    {
        Some(clean.to_string())
    } else {
        None
    }
}

fn extract_xml_tag(xml: &str, tag: &str) -> Option<String> {
    let open = format!("<{tag}>");
    let close = format!("</{tag}>");
    let s = xml.find(&open)? + open.len();
    let e = xml[s..].find(&close)? + s;
    Some(xml[s..e].trim().to_string())
}

fn extract_all_xml_tags(xml: &str, tag: &str) -> Vec<String> {
    let open = format!("<{tag}>");
    let close = format!("</{tag}>");
    let mut out = Vec::new();
    let mut from = 0usize;
    while let Some(rel) = xml[from..].find(&open) {
        let s = from + rel + open.len();
        if let Some(end_rel) = xml[s..].find(&close) {
            out.push(xml[s..s + end_rel].trim().to_string());
            from = s + end_rel + close.len();
        } else {
            break;
        }
    }
    out
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RubricTargets {
    pub target_prose_words: usize,
    pub max_abstract_words: usize,
    pub max_page_count: usize,
    pub student_mode_hide_expl3: bool,
}

impl Default for RubricTargets {
    fn default() -> Self {
        Self {
            target_prose_words: 4_000,
            max_abstract_words: 250,
            max_page_count: 10,
            student_mode_hide_expl3: false,
        }
    }
}

#[derive(Debug, Clone, Copy, Default)]
pub struct AcademicStatistics {
    pub prose_word_count: usize,
    pub abstract_word_count: usize,
    pub figure_count: usize,
    pub table_count: usize,
    pub reference_count: usize,
    pub expl3_symbol_count: usize,
    pub estimated_reading_minutes: usize,
}

/// Fast single-pass prose & academic metrics calculator.
pub fn compute_academic_statistics(source: &str, bib_entry_count: usize) -> AcademicStatistics {
    let mut figure_count = 0usize;
    let mut table_count = 0usize;
    let mut bibitem_count = 0usize;
    let mut expl3_symbol_count = 0usize;

    let mut in_doc = !source.contains("\\begin{document}");
    let mut in_abstract = false;
    let mut in_expl3 = false;
    let mut skip_env_depth = 0usize;

    let mut prose_words = 0usize;
    let mut abstract_words = 0usize;

    const SKIP_ENVS: &[&str] = &[
        "equation",
        "equation*",
        "align",
        "align*",
        "gather",
        "gather*",
        "multline",
        "table",
        "table*",
        "tabular",
        "tikzpicture",
        "axis",
        "lstlisting",
        "verbatim",
        "thebibliography",
    ];

    for raw_line in source.lines() {
        let line = strip_comment_fast(raw_line).trim();
        if line.is_empty() {
            continue;
        }

        if line.contains("\\ExplSyntaxOn") {
            in_expl3 = true;
        }
        if in_expl3 {
            expl3_symbol_count += line
                .split_whitespace()
                .filter(|t| t.starts_with('\\') && t.contains('_'))
                .count();
        }
        if line.contains("\\ExplSyntaxOff") {
            in_expl3 = false;
            continue;
        }
        if in_expl3 {
            continue;
        }

        if line.contains("\\begin{document}") {
            in_doc = true;
            continue;
        }
        if line.contains("\\end{document}") {
            break;
        }
        if !in_doc {
            continue;
        }

        if line.contains("\\includegraphics") {
            figure_count += 1;
        }
        if line.contains("\\begin{table") {
            table_count += 1;
        }
        if line.contains("\\bibitem") {
            bibitem_count += 1;
        }

        if line.contains("\\begin{abstract}") {
            in_abstract = true;
        }
        for env in SKIP_ENVS {
            if line.contains(&format!("\\begin{{{env}}}")) {
                skip_env_depth += 1;
            }
        }

        if skip_env_depth == 0 {
            let w = count_prose_words_in_line(line);
            prose_words += w;
            if in_abstract {
                abstract_words += w;
            }
        }

        if line.contains("\\end{abstract}") {
            in_abstract = false;
        }
        for env in SKIP_ENVS {
            if line.contains(&format!("\\end{{{env}}}")) {
                skip_env_depth = skip_env_depth.saturating_sub(1);
            }
        }
    }

    let reference_count = bib_entry_count.max(bibitem_count);
    let estimated_reading_minutes = ((prose_words + 224) / 225).max(1);

    AcademicStatistics {
        prose_word_count: prose_words,
        abstract_word_count: abstract_words,
        figure_count,
        table_count,
        reference_count,
        expl3_symbol_count,
        estimated_reading_minutes,
    }
}

fn count_prose_words_in_line(line: &str) -> usize {
    // Strip inline `$...$` math and `\cmd` names while counting prose inside `\textbf{prose}` / `\section{prose}`
    let bytes = line.as_bytes();
    let len = bytes.len();
    let mut i = 0usize;
    let mut in_math = false;
    let mut current_word_alpha = 0usize;
    let mut words = 0usize;

    while i < len {
        let b = bytes[i];
        if b == b'$' {
            if current_word_alpha >= 2 {
                words += 1;
            }
            current_word_alpha = 0;
            in_math = !in_math;
            i += 1;
            continue;
        }
        if in_math {
            i += 1;
            continue;
        }
        if b == b'\\' {
            if current_word_alpha >= 2 {
                words += 1;
            }
            current_word_alpha = 0;
            let cmd_start = i + 1;
            let mut j = cmd_start;
            while j < len && (bytes[j].is_ascii_alphabetic() || bytes[j] == b'*') {
                j += 1;
            }
            let cmd = &line[cmd_start..j];
            // Skip non-prose braced arguments like `\cite{...}`, `\ref{...}`, `\label{...}`, `\begin{...}`, `\end{...}`
            if matches!(
                cmd,
                "cite"
                    | "parencite"
                    | "textcite"
                    | "autocite"
                    | "footcite"
                    | "ref"
                    | "eqref"
                    | "cref"
                    | "label"
                    | "begin"
                    | "end"
                    | "usepackage"
                    | "includegraphics"
            ) {
                while j < len && bytes[j] == b'[' {
                    if let Some(close_b) = line[j..].find(']') {
                        j += close_b + 1;
                    } else {
                        break;
                    }
                }
                if j < len && bytes[j] == b'{' {
                    if let Some(close_br) = line[j..].find('}') {
                        j += close_br + 1;
                    }
                }
            }
            i = j.max(i + 1);
            continue;
        }

        if b.is_ascii_alphabetic() || b >= 0x80 || (current_word_alpha > 0 && (b == b'\'' || b == b'-')) {
            current_word_alpha += 1;
        } else {
            if current_word_alpha >= 2 || (current_word_alpha == 1 && bytes[i.saturating_sub(1)].is_ascii_alphabetic()) {
                words += 1;
            }
            current_word_alpha = 0;
        }
        i += 1;
    }

    if current_word_alpha >= 1 {
        words += 1;
    }
    words
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PreflightSeverity {
    Blocker,
    Warning,
    Pass,
}

#[derive(Debug, Clone)]
pub struct PreflightItem {
    pub severity: PreflightSeverity,
    pub category: &'static str,
    pub message: String,
    pub line: Option<usize>,
    pub fix: Option<AutoFixAction>,
}

#[derive(Debug, Clone)]
pub struct PreflightReport {
    pub is_submission_ready: bool,
    pub items: Vec<PreflightItem>,
}

pub fn run_academic_preflight(
    source: &str,
    bib_entries: &[BibEntry],
    compile_error_count: usize,
    overfull_hbox_lines: &[usize],
    page_count: usize,
    stats: &AcademicStatistics,
    rubric: &RubricTargets,
    document_dir: Option<&Path>,
) -> PreflightReport {
    let mut items = Vec::new();

    // 1. Compilation errors
    if compile_error_count > 0 {
        items.push(PreflightItem {
            severity: PreflightSeverity::Blocker,
            category: "Compilation",
            message: format!("{compile_error_count} TeX compilation error(s) must be resolved before submission."),
            line: None,
            fix: None,
        });
    }

    // Collect defined bib keys (from `.bib` + inline `\bibitem`) and labels
    let mut defined_bib: FxHashSet<String> = bib_entries.iter().map(|b| b.key.clone()).collect();
    let mut defined_labels: FxHashSet<String> = FxHashSet::default();
    let mut cited_keys: FxHashMap<String, usize> = FxHashMap::default();
    let mut referenced_labels: Vec<(String, usize)> = Vec::new();
    let mut figure_refs: Vec<(String, usize)> = Vec::new();
    let mut straight_quote_line: Option<usize> = None;

    for (idx, raw) in source.lines().enumerate() {
        let line_no = idx + 1;
        let line = strip_comment_fast(raw);
        for caps in BIBITEM_RE.captures_iter(line) {
            defined_bib.insert(caps[1].trim().to_string());
        }
        for caps in LABEL_RE.captures_iter(line) {
            defined_labels.insert(caps[1].trim().to_string());
        }
        for caps in CITE_RE.captures_iter(line) {
            for k in caps[1].split(',') {
                let key = k.trim();
                if !key.is_empty() && key != "*" {
                    cited_keys.entry(key.to_string()).or_insert(line_no);
                }
            }
        }
        for caps in REF_RE.captures_iter(line) {
            referenced_labels.push((caps[1].trim().to_string(), line_no));
        }
        for caps in FIG_RE.captures_iter(line) {
            figure_refs.push((caps[1].trim().to_string(), line_no));
        }
        if straight_quote_line.is_none() && line.contains(" \"") && !line.contains("\\verb") {
            straight_quote_line = Some(line_no);
        }
    }

    // 2. Unresolved citations
    for (ck, line_no) in &cited_keys {
        if !defined_bib.contains(ck) {
            items.push(PreflightItem {
                severity: PreflightSeverity::Blocker,
                category: "Citations",
                message: format!("Unresolved citation key `{ck}` not found in `references.bib` or `\\bibitem`."),
                line: Some(*line_no),
                fix: None,
            });
        }
    }

    // 3. Uncited bibliography entries
    if !cited_keys.is_empty() {
        for b in bib_entries {
            if !cited_keys.contains_key(&b.key) {
                items.push(PreflightItem {
                    severity: PreflightSeverity::Warning,
                    category: "Bibliography",
                    message: format!("BibTeX entry `{}` is defined in `references.bib` but never cited.", b.key),
                    line: None,
                    fix: None,
                });
            }
        }
    }

    // 4. Broken cross-references
    for (lbl, line_no) in referenced_labels {
        if !defined_labels.contains(&lbl) {
            items.push(PreflightItem {
                severity: PreflightSeverity::Blocker,
                category: "Cross-Refs",
                message: format!("Broken cross-reference `\\ref{{{lbl}}}` has no matching `\\label{{{lbl}}}`."),
                line: Some(line_no),
                fix: None,
            });
        }
    }

    // 5. Figures & graphicx
    if !figure_refs.is_empty() && !source.contains("{graphicx}") && !source.contains("{beamer}") {
        items.push(PreflightItem {
            severity: PreflightSeverity::Blocker,
            category: "Figures",
            message: "`\\includegraphics` is used without `\\usepackage{graphicx}`.".to_string(),
            line: Some(figure_refs[0].1),
            fix: Some(AutoFixAction::InsertPackage {
                package: "graphicx",
                options: "",
            }),
        });
    }
    for (fig_path, line_no) in figure_refs {
        if fig_path.starts_with('/') || fig_path.starts_with('~') || fig_path.contains("..") {
            items.push(PreflightItem {
                severity: PreflightSeverity::Warning,
                category: "Figures",
                message: format!("Non-portable figure path `{fig_path}`; stage inside relative `figures/`."),
                line: Some(line_no),
                fix: None,
            });
        } else if let Some(doc_dir) = document_dir {
            if resolve_figure_path(doc_dir, &fig_path).is_none() {
                items.push(PreflightItem {
                    severity: PreflightSeverity::Blocker,
                    category: "Figures",
                    message: format!("Referenced image `{fig_path}` not found on disk."),
                    line: Some(line_no),
                    fix: None,
                });
            }
        }
    }

    // 6. BibLaTeX package check
    let uses_biblatex_cmds = source.contains("\\parencite")
        || source.contains("\\textcite")
        || source.contains("\\autocite")
        || source.contains("\\printbibliography");
    if uses_biblatex_cmds && !source.contains("{biblatex}") {
        items.push(PreflightItem {
            severity: PreflightSeverity::Blocker,
            category: "BibLaTeX",
            message: "BibLaTeX commands (`\\parencite`/`\\printbibliography`) require `\\usepackage{biblatex}`.".to_string(),
            line: None,
            fix: Some(AutoFixAction::InsertPackage {
                package: "biblatex",
                options: "style=authoryear,backend=bibtex",
            }),
        });
    }

    // 7. Margin overflows
    for &line_no in overfull_hbox_lines.iter().take(5) {
        items.push(PreflightItem {
            severity: PreflightSeverity::Warning,
            category: "Typography",
            message: format!("Overfull `\\hbox` margin overflow near line {line_no}."),
            line: Some(line_no),
            fix: None,
        });
    }
    if let Some(q_line) = straight_quote_line {
        items.push(PreflightItem {
            severity: PreflightSeverity::Warning,
            category: "Typography",
            message: "Straight double quotes `\"...\"` detected; prefer ``TeX quotes'' or `\\enquote{...}`.".to_string(),
            line: Some(q_line),
            fix: None,
        });
    }

    // 8. Rubric budgets
    if rubric.target_prose_words > 0 && stats.prose_word_count > rubric.target_prose_words {
        items.push(PreflightItem {
            severity: PreflightSeverity::Warning,
            category: "Rubric Budget",
            message: format!(
                "Prose word count ({}) exceeds target budget ({}).",
                stats.prose_word_count, rubric.target_prose_words
            ),
            line: None,
            fix: None,
        });
    }
    if rubric.max_abstract_words > 0 && stats.abstract_word_count > rubric.max_abstract_words {
        items.push(PreflightItem {
            severity: PreflightSeverity::Warning,
            category: "Rubric Budget",
            message: format!(
                "Abstract word count ({}) exceeds maximum ({}).",
                stats.abstract_word_count, rubric.max_abstract_words
            ),
            line: None,
            fix: None,
        });
    }
    if rubric.max_page_count > 0 && page_count > rubric.max_page_count {
        items.push(PreflightItem {
            severity: PreflightSeverity::Warning,
            category: "Rubric Budget",
            message: format!(
                "Rendered PDF page count ({page_count}) exceeds page limit ({}).",
                rubric.max_page_count
            ),
            line: None,
            fix: None,
        });
    }

    let is_submission_ready = !items
        .iter()
        .any(|i| i.severity == PreflightSeverity::Blocker);

    if items.is_empty() {
        items.push(PreflightItem {
            severity: PreflightSeverity::Pass,
            category: "Ready",
            message: "All 8 academic pre-flight checks passed — ready for PDF or .zip submission!".to_string(),
            line: None,
            fix: None,
        });
    }

    PreflightReport {
        is_submission_ready,
        items,
    }
}

// ============================================================================
// Visual Academic Tools (Booktabs Grid/CSV, PGFPlots Chart, Matrix, Figure)
// ============================================================================

pub fn generate_booktabs_table(
    cells: &[Vec<String>],
    alignment: char, // 'l' | 'c' | 'r'
    caption: &str,
    label: &str,
) -> String {
    let rows = cells.len().clamp(1, 30);
    let cols = cells.first().map(|r| r.len()).unwrap_or(3).clamp(1, 12);
    let align_ch = if matches!(alignment, 'l' | 'c' | 'r') {
        alignment
    } else {
        'c'
    };
    let col_spec: String = std::iter::repeat(align_ch).take(cols).collect();
    let clean_label = if label.trim().starts_with("tab:") {
        label.trim().to_string()
    } else {
        format!("tab:{}", label.trim())
    };

    let mut out = String::with_capacity(512);
    out.push_str("\\begin{table}[htbp]\n  \\centering\n");
    if !caption.trim().is_empty() {
        out.push_str(&format!(
            "  \\caption{{{}}}\n",
            escape_latex_text(caption.trim(), true)
        ));
    }
    out.push_str(&format!("  \\label{{{clean_label}}}\n"));
    out.push_str(&format!("  \\begin{{tabular}}{{@{{}}{col_spec}@{{}}}}\n    \\toprule\n"));

    for (r_idx, row) in cells.iter().take(rows).enumerate() {
        out.push_str("    ");
        for c_idx in 0..cols {
            if c_idx > 0 {
                out.push_str(" & ");
            }
            let val = row.get(c_idx).map(|s| s.as_str()).unwrap_or("").trim();
            let escaped = escape_latex_text(val, true);
            if r_idx == 0 {
                out.push_str(&format!("\\textbf{{{escaped}}}"));
            } else {
                out.push_str(&escaped);
            }
        }
        out.push_str(" \\\\\n");
        if r_idx == 0 && rows > 1 {
            out.push_str("    \\midrule\n");
        }
    }

    out.push_str("    \\bottomrule\n  \\end{tabular}\n\\end{table}\n");
    out
}

pub fn parse_csv_to_grid(csv: &str) -> Vec<Vec<String>> {
    let sep = if csv.contains('\t') { '\t' } else { ',' };
    csv.lines()
        .filter(|l| !l.trim().is_empty())
        .take(30)
        .map(|l| {
            l.split(sep)
                .take(12)
                .map(|c| c.trim().trim_matches('"').to_string())
                .collect()
        })
        .collect()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PgfPlotKind {
    Line,
    Bar,
    Scatter,
}

impl PgfPlotKind {
    pub const ALL: [PgfPlotKind; 3] = [Self::Line, Self::Bar, Self::Scatter];

    pub const fn label(self) -> &'static str {
        match self {
            Self::Line => "Line Plot",
            Self::Bar => "Bar Chart",
            Self::Scatter => "Scatter Plot",
        }
    }
}

pub fn generate_pgfplots_chart(
    csv_data: &str,
    kind: PgfPlotKind,
    x_label: &str,
    y_label: &str,
    caption: &str,
    label: &str,
) -> String {
    let grid = parse_csv_to_grid(csv_data);
    if grid.is_empty() {
        return "% Empty chart data\n".to_string();
    }

    let has_header = grid[0]
        .get(1)
        .is_some_and(|v| v.parse::<f64>().is_err());
    let data_rows = if has_header { &grid[1..] } else { &grid[..] };
    let legend = if has_header {
        grid[0].get(1).cloned()
    } else {
        None
    };

    let symbolic_x = data_rows
        .first()
        .and_then(|r| r.first())
        .is_some_and(|x| x.parse::<f64>().is_err());

    let mut axis_opts = vec![
        "width=0.84\\textwidth".to_string(),
        "height=0.48\\textwidth".to_string(),
        format!("xlabel={{{}}}", escape_latex_text(x_label.trim(), true)),
        format!("ylabel={{{}}}", escape_latex_text(y_label.trim(), true)),
        "grid=major".to_string(),
    ];
    if kind == PgfPlotKind::Bar {
        axis_opts.push("ybar".to_string());
        axis_opts.push("bar width=18pt".to_string());
        axis_opts.push("enlarge x limits=0.2".to_string());
    }
    if symbolic_x {
        let cats: Vec<String> = data_rows
            .iter()
            .filter_map(|r| r.first())
            .map(|s| escape_latex_text(s, false))
            .collect();
        axis_opts.push(format!("symbolic x coords={{{}}}", cats.join(",")));
        axis_opts.push("xtick=data".to_string());
    }

    let plot_style = match kind {
        PgfPlotKind::Line => "thick, mark=*",
        PgfPlotKind::Bar => "fill=blue!45, draw=blue!80!black",
        PgfPlotKind::Scatter => "only marks, mark=*, mark size=2.5pt",
    };

    let mut coords = String::new();
    for row in data_rows {
        if let (Some(x), Some(y)) = (row.first(), row.get(1)) {
            if let Ok(yv) = y.parse::<f64>() {
                let xv = if symbolic_x {
                    escape_latex_text(x, false)
                } else {
                    x.clone()
                };
                coords.push_str(&format!("        ({xv}, {yv})\n"));
            }
        }
    }

    let clean_label = if label.trim().starts_with("fig:") {
        label.trim().to_string()
    } else {
        format!("fig:{}", label.trim())
    };

    let mut out = String::with_capacity(640);
    out.push_str("\\begin{figure}[htbp]\n  \\centering\n  \\begin{tikzpicture}\n    \\begin{axis}[\n      ");
    out.push_str(&axis_opts.join(",\n      "));
    out.push_str("\n    ]\n");
    out.push_str(&format!("      \\addplot+[{plot_style}] coordinates {{\n{coords}      }};\n"));
    if let Some(leg) = legend.filter(|s| !s.is_empty()) {
        out.push_str(&format!(
            "      \\addlegendentry{{{}}}\n",
            escape_latex_text(&leg, true)
        ));
    }
    out.push_str("    \\end{axis}\n  \\end{tikzpicture}\n");
    if !caption.trim().is_empty() {
        out.push_str(&format!(
            "  \\caption{{{}}}\n",
            escape_latex_text(caption.trim(), true)
        ));
    }
    out.push_str(&format!("  \\label{{{clean_label}}}\n\\end{{figure}}\n"));
    out
}

pub fn generate_matrix_latex(
    env: &str, // "pmatrix" | "bmatrix" | "vmatrix" | "Bmatrix"
    rows: usize,
    cols: usize,
    identity: bool,
) -> String {
    let r = rows.clamp(1, 10);
    let c = cols.clamp(1, 10);
    let mut out = format!("\\begin{{{env}}}\n");
    for i in 1..=r {
        out.push_str("  ");
        for j in 1..=c {
            if j > 1 {
                out.push_str(" & ");
            }
            if identity {
                out.push(if i == j { '1' } else { '0' });
            } else {
                out.push_str(&format!("a_{{{i}{j}}}"));
            }
        }
        if i < r {
            out.push_str(" \\\\\n");
        } else {
            out.push('\n');
        }
    }
    out.push_str(&format!("\\end{{{env}}}"));
    out
}

pub fn generate_figure_snippet(
    rel_path_1: &str,
    rel_path_2: Option<&str>,
    width_fraction: f32,
    caption: &str,
    label: &str,
) -> String {
    let w = width_fraction.clamp(0.25, 1.0);
    let clean_label = if label.trim().starts_with("fig:") {
        label.trim().to_string()
    } else {
        format!("fig:{}", label.trim())
    };

    if let Some(p2) = rel_path_2.filter(|s| !s.trim().is_empty()) {
        let sub_w = (w * 0.48).clamp(0.2, 0.49);
        format!(
            "\\begin{{figure}}[htbp]\n  \\centering\n  \\begin{{subfigure}}[b]{{{sub_w:.2}\\textwidth}}\n    \\centering\n    \\includegraphics[width=\\textwidth]{{{rel_path_1}}}\n    \\caption{{Panel A}}\n    \\label{{{clean_label}-a}}\n  \\end{{subfigure}}\n  \\hfill\n  \\begin{{subfigure}}[b]{{{sub_w:.2}\\textwidth}}\n    \\centering\n    \\includegraphics[width=\\textwidth]{{{p2}}}\n    \\caption{{Panel B}}\n    \\label{{{clean_label}-b}}\n  \\end{{subfigure}}\n  \\caption{{{}}}\n  \\label{{{clean_label}}}\n\\end{{figure}}\n",
            escape_latex_text(caption.trim(), true)
        )
    } else {
        format!(
            "\\begin{{figure}}[htbp]\n  \\centering\n  \\includegraphics[width={w:.2}\\textwidth]{{{rel_path_1}}}\n  \\caption{{{}}}\n  \\label{{{clean_label}}}\n\\end{{figure}}\n",
            escape_latex_text(caption.trim(), true)
        )
    }
}

// ============================================================================
// Submission Bundle (.zip) Export
// ============================================================================

#[derive(Debug, Clone)]
pub struct ExportBundleResult {
    pub zip_path: PathBuf,
    pub included_files: Vec<String>,
    pub warnings: Vec<String>,
}

pub fn strip_latex_comments(source: &str) -> String {
    let mut out = String::with_capacity(source.len());
    for line in source.lines() {
        let trimmed = strip_comment_fast(line);
        if trimmed.len() < line.len() && trimmed.trim().is_empty() {
            continue;
        }
        out.push_str(trimmed.trim_end());
        out.push('\n');
    }
    out
}

pub fn anonymize_latex_source(source: &str) -> String {
    let mut res = AUTHOR_RE
        .replace_all(source, r"\author{Anonymous Author(s)}")
        .into_owned();
    if !res.contains(r"\usepackage{lineno}") && res.contains(r"\begin{document}") {
        res = res.replacen(
            r"\begin{document}",
            "\\usepackage{lineno}\n\\begin{document}\n\\linenumbers",
            1,
        );
    }
    res
}

pub fn export_submission_zip(
    source: &str,
    bib_content: &str,
    main_file_name: &str,
    destination_zip: &Path,
    document_dir: Option<&Path>,
    strip_comments: bool,
    anonymize: bool,
) -> Result<ExportBundleResult, String> {
    let mut processed = source.to_string();
    if strip_comments {
        processed = strip_latex_comments(&processed);
    }
    if anonymize {
        processed = anonymize_latex_source(&processed);
    }

    let safe_main = Path::new(main_file_name)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("main.tex");

    let file =
        File::create(destination_zip).map_err(|e| format!("Failed to create zip archive: {e}"))?;
    let mut zip = ZipWriter::new(file);
    let options = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

    let mut included_files = Vec::new();
    let mut warnings = Vec::new();

    zip.start_file(safe_main, options)
        .map_err(|e| format!("Zip write error: {e}"))?;
    zip.write_all(processed.as_bytes())
        .map_err(|e| format!("Zip write error: {e}"))?;
    included_files.push(safe_main.to_string());

    if !bib_content.trim().is_empty() {
        zip.start_file("references.bib", options)
            .map_err(|e| format!("Zip write error: {e}"))?;
        zip.write_all(bib_content.as_bytes())
            .map_err(|e| format!("Zip write error: {e}"))?;
        included_files.push("references.bib".to_string());
    }

    if let Some(doc_dir) = document_dir {
        for caps in FIG_RE.captures_iter(&processed) {
            let rel = caps[1].trim().replace('\\', "/");
            if rel.starts_with('/') || rel.contains("..") || rel.contains(':') {
                warnings.push(format!("Skipped non-relative figure path: {rel}"));
                continue;
            }
            if let Some(src_path) = resolve_figure_path(doc_dir, &rel) {
                if let Ok(bytes) = fs::read(&src_path) {
                    let archive_name = src_path
                        .strip_prefix(doc_dir)
                        .ok()
                        .map(|p| p.to_string_lossy().replace('\\', "/"))
                        .unwrap_or_else(|| rel.clone());
                    if !included_files.contains(&archive_name) {
                        zip.start_file(&archive_name, options)
                            .map_err(|e| format!("Zip write error: {e}"))?;
                        zip.write_all(&bytes)
                            .map_err(|e| format!("Zip write error: {e}"))?;
                        included_files.push(archive_name);
                    }
                }
            } else {
                warnings.push(format!("Referenced figure not found: {rel}"));
            }
        }
    }

    zip.finish()
        .map_err(|e| format!("Failed to finalize zip archive: {e}"))?;

    Ok(ExportBundleResult {
        zip_path: destination_zip.to_path_buf(),
        included_files,
        warnings,
    })
}

pub fn resolve_figure_path(doc_dir: &Path, rel: &str) -> Option<PathBuf> {
    let direct = doc_dir.join(rel);
    if direct.is_file() {
        return Some(direct);
    }
    for ext in ["png", "jpg", "jpeg", "pdf", "svg", "eps"] {
        let with_ext = doc_dir.join(format!("{rel}.{ext}"));
        if with_ext.is_file() {
            return Some(with_ext);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::templates::DEFAULT_REFERENCES_BIB;

    #[test]
    fn parses_and_roundtrips_bibtex_and_generates_collision_safe_keys() {
        let entries = parse_bibtex(DEFAULT_REFERENCES_BIB);
        assert_eq!(entries.len(), 4);
        assert_eq!(entries[0].key, "knuth1984literate");

        let mut existing = FxHashSet::default();
        existing.insert("knuth1984literate".to_string());
        let next_key = generate_citation_key("Donald E. Knuth", "1984", "Literate Programming", &existing);
        assert_eq!(next_key, "knuth1984literate2");
    }

    #[test]
    fn computes_prose_stats_and_preflight_checks() {
        let entries = parse_bibtex(DEFAULT_REFERENCES_BIB);
        let doc = "\\documentclass{article}\n\\begin{document}\n\\begin{abstract}\nShort summary here.\n\\end{abstract}\n\\section{Intro}\nWe cite \\cite{missingKey1999} and \\ref{sec:missing}.\n\\end{document}";
        let stats = compute_academic_statistics(doc, entries.len());
        assert_eq!(stats.abstract_word_count, 3);
        assert!(stats.prose_word_count >= 6);

        let report = run_academic_preflight(doc, &entries, 0, &[], 1, &stats, &RubricTargets::default(), None);
        assert!(!report.is_submission_ready);
        assert!(report.items.iter().any(|i| i.category == "Citations"));
        assert!(report.items.iter().any(|i| i.category == "Cross-Refs"));
    }
}
