//! End-to-end Apple Silicon performance benchmark & `expl3` showcase compilation verification.

use latexap_core::{
    academic::{compute_academic_statistics, parse_bibtex},
    find_spell::SpellChecker,
    lexer::{LineHighlightCache, SyntaxMode},
    linter::{extract_outline, lint_expl3},
    templates::{default_template, DEFAULT_REFERENCES_BIB},
};
use latexap_engine::{CoreGraphicsPdf, TectonicCompiler};
use std::time::Instant;

#[test]
fn benchmark_end_to_end_performance_pipeline() {
    let showcase = default_template();

    // Synthesize a realistic 600-line LaTeX3 manuscript by repeating body sections
    let mut large_doc = String::with_capacity(32_000);
    let end_idx = showcase.source.rfind("\\end{document}").unwrap();
    large_doc.push_str(&showcase.source[..end_idx]);
    for i in 1..=12 {
        large_doc.push_str(&format!(
            "\n\\subsection{{Benchmark Section {i}}}\nIn this section we optimize color and behavior while evaluating $\\int_0^1 x^{{{i}}}\\,\\mathrm{{d}}x = \\frac{{1}}{{{}}}$ and \\ExpandFactorial{{6}}.\n",
            i + 1
        ));
    }
    large_doc.push_str("\\end{document}\n");
    let line_count = large_doc.lines().count();

    // 1. Cold Lexer Benchmark
    let mut cache = LineHighlightCache::new();
    let t_lex_cold = Instant::now();
    for line in large_doc.lines() {
        let _ = cache.lex_line(line, SyntaxMode::LaTeX3);
    }
    let lex_cold_us = t_lex_cold.elapsed().as_micros();

    // 2. Warm Incremental 1-Line Edit Lexer Benchmark
    let mut edited_doc = large_doc.clone();
    edited_doc.push_str("% single keystroke edit\n");
    let t_lex_warm = Instant::now();
    for line in edited_doc.lines() {
        let _ = cache.lex_line(line, SyntaxMode::LaTeX3);
    }
    let lex_warm_us = t_lex_warm.elapsed().as_micros();

    // 3. Static Analysis (BibTeX + Outline + Expl3 Linter + Word Stats + 235k-word UK Spellcheck)
    let spell = SpellChecker::new(); // warm lazy dictionary once
    let _ = spell.check_latex("Warmup.");

    let t_analysis = Instant::now();
    let bib_entries = parse_bibtex(DEFAULT_REFERENCES_BIB);
    let outline = extract_outline(&large_doc);
    let lints = lint_expl3(&large_doc);
    let stats = compute_academic_statistics(&large_doc, bib_entries.len());
    let spell_issues = spell.check_latex(&large_doc);
    let analysis_us = t_analysis.elapsed().as_micros();

    assert_eq!(bib_entries.len(), 4);
    assert!(!outline.is_empty());
    assert!(lints.is_empty(), "Showcase should have zero expl3 lint warnings");
    assert!(stats.prose_word_count > 100);
    assert!(!spell_issues.is_empty(), "Expected US->UK orthography detections");

    // 4. In-Process Tectonic Full Compile vs Single-Pass Incremental Prose Rebuild
    let compiler = TectonicCompiler::new();
    let full_res = compiler.compile(showcase.source, Some(DEFAULT_REFERENCES_BIB), None, None, None, false, false);
    assert!(
        full_res.success,
        "Showcase template failed to compile: {}",
        full_res.log_output
    );
    assert!(full_res.used_in_process);

    let prose_edited = showcase.source.replace(
        "sub-millisecond bidirectional Sync\\TeX.",
        "ultra-low-latency native Apple Silicon bidirectional Sync\\TeX.",
    );
    let fast_res = compiler.compile(&prose_edited, Some(DEFAULT_REFERENCES_BIB), None, None, None, false, false);
    assert!(fast_res.success, "Incremental compile failed: {}", fast_res.log_output);
    assert!(fast_res.fast_pass, "Expected single-pass incremental mode");

    // 5. SyncTeX Parse + Forward & Backward Lookup Benchmark
    let synctex = compiler.current_synctex();
    assert!(!synctex.is_empty());
    let t_lookup = Instant::now();
    for line_no in 1..=80 {
        if let Some(b) = synctex.forward_lookup(line_no) {
            let _ = synctex.backward_lookup(b.page, b.x + 4.0, b.y + 4.0);
        }
    }
    let lookup_160_ns = t_lookup.elapsed().as_nanos();

    // 6. Native macOS CoreGraphics 2.0x Retina PDF Rasterization Benchmark
    let pdf_bytes = compiler.latest_pdf_bytes().unwrap();
    let cg_pdf = CoreGraphicsPdf::from_arc_bytes(pdf_bytes).unwrap();
    let page_nums: Vec<u32> = (1..=cg_pdf.page_count() as u32).collect();
    let t_raster = Instant::now();
    let rendered = cg_pdf.render_pages_parallel(&page_nums, 2.0, 4096);
    let raster_us = t_raster.elapsed().as_micros();
    assert!(rendered.iter().all(|r| r.is_ok()));

    println!("\n==================== LaTeXaP-Rust Apple Silicon Benchmarks ====================");
    println!("  Manuscript Size            : {line_count} lines ({} bytes)", large_doc.len());
    println!("  Cold Single-Pass Lexer     : {lex_cold_us} µs");
    println!("  Warm 1-Line Edit Lexer     : {lex_warm_us} µs (xxh3_64 line cache)");
    println!("  Full Static Analysis+Spell : {analysis_us} µs (BibTeX + Outline + Linter + 235k UK Dict)");
    println!("  In-Process Tectonic (Full) : {} ms", full_res.duration_ms);
    println!("  In-Process Tectonic (Fast) : {} ms (PassSetting::Tex, reruns=0)", fast_res.duration_ms);
    println!("  SyncTeX Parse (.synctex.gz): {} µs ({} boxes)", synctex.parse_micros, synctex.boxes.len());
    println!("  160 SyncTeX Fwd+Bwd Queries: {} ns ({:.1} ns/query)", lookup_160_ns, lookup_160_ns as f64 / 160.0);
    println!("  CoreGraphics 2x Retina PDF : {raster_us} µs ({} page(s) via rayon)", cg_pdf.page_count());
    println!("===============================================================================\n");
}
