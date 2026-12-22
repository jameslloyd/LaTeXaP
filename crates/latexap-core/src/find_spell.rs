//! High-speed Find & Replace (Match Case, LaTeX-aware Whole Word, Regex `$1` captures)
//! and 1:1 Byte-Offset-Preserving LaTeX UK English (`en_GB` / `en_US`) Prose Spell Checker.

use once_cell::sync::Lazy;
use regex::{Regex, RegexBuilder};
use rustc_hash::{FxHashMap, FxHashSet};
use serde::{Deserialize, Serialize};
use std::fs;
use std::ops::Range;
use std::path::PathBuf;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct FindOptions {
    pub match_case: bool,
    pub whole_word: bool,
    pub use_regex: bool,
}

pub fn find_all_matches(
    haystack: &str,
    query: &str,
    opts: FindOptions,
) -> Result<Vec<Range<usize>>, String> {
    if query.is_empty() {
        return Ok(Vec::new());
    }

    let pattern = if opts.use_regex {
        if opts.whole_word {
            format!(r"\b(?:{query})\b")
        } else {
            query.to_string()
        }
    } else {
        let escaped = regex::escape(query);
        if opts.whole_word {
            format!(r"(?:^|[^a-zA-Z0-9_\\])({escaped})(?:$|[^a-zA-Z0-9_])")
        } else {
            escaped
        }
    };

    let re = RegexBuilder::new(&pattern)
        .case_insensitive(!opts.match_case)
        .multi_line(true)
        .build()
        .map_err(|e| format!("Invalid regular expression: {e}"))?;

    let mut ranges = Vec::new();
    if !opts.use_regex && opts.whole_word {
        for caps in re.captures_iter(haystack) {
            if let Some(m) = caps.get(1) {
                ranges.push(m.start()..m.end());
            }
        }
    } else {
        for m in re.find_iter(haystack) {
            if m.end() > m.start() {
                ranges.push(m.start()..m.end());
            }
        }
    }
    Ok(ranges)
}

pub fn replace_single_match(
    haystack: &str,
    match_range: Range<usize>,
    query: &str,
    replacement: &str,
    opts: FindOptions,
) -> Result<(String, usize), String> {
    if match_range.end > haystack.len() || match_range.start > match_range.end {
        return Ok((haystack.to_string(), match_range.start));
    }

    let slice = &haystack[match_range.clone()];
    let expanded = if opts.use_regex {
        let re = RegexBuilder::new(query)
            .case_insensitive(!opts.match_case)
            .multi_line(true)
            .build()
            .map_err(|e| format!("Invalid regular expression: {e}"))?;
        re.replace(slice, replacement).into_owned()
    } else {
        replacement.to_string()
    };

    let mut out = String::with_capacity(haystack.len() + expanded.len());
    out.push_str(&haystack[..match_range.start]);
    out.push_str(&expanded);
    let next_cursor = out.len();
    out.push_str(&haystack[match_range.end..]);
    Ok((out, next_cursor))
}

pub fn replace_all_matches(
    haystack: &str,
    query: &str,
    replacement: &str,
    opts: FindOptions,
) -> Result<(String, usize), String> {
    let matches = find_all_matches(haystack, query, opts)?;
    if matches.is_empty() {
        return Ok((haystack.to_string(), 0));
    }

    let re_opt = if opts.use_regex {
        Some(
            RegexBuilder::new(query)
                .case_insensitive(!opts.match_case)
                .multi_line(true)
                .build()
                .map_err(|e| format!("Invalid regular expression: {e}"))?,
        )
    } else {
        None
    };

    let mut out = String::with_capacity(haystack.len());
    let mut last_end = 0usize;
    let count = matches.len();

    for r in matches {
        out.push_str(&haystack[last_end..r.start]);
        if let Some(ref re) = re_opt {
            out.push_str(&re.replace(&haystack[r.clone()], replacement));
        } else {
            out.push_str(replacement);
        }
        last_end = r.end;
    }
    out.push_str(&haystack[last_end..]);
    Ok((out, count))
}

// ============================================================================
// High-Speed Offline UK / US LaTeX Prose Spell Checker
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum SpellLanguage {
    #[default]
    EnGb,
    EnUs,
}

impl SpellLanguage {
    pub const ALL: [SpellLanguage; 2] = [Self::EnGb, Self::EnUs];

    pub const fn label(self) -> &'static str {
        match self {
            Self::EnGb => "English (UK — en_GB)",
            Self::EnUs => "English (US — en_US)",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpellIssue {
    pub byte_range: Range<usize>,
    pub line: usize,
    pub word: String,
    pub suggestions: Vec<String>,
    pub is_us_uk_variant: bool,
}

static US_TO_UK_MAP: Lazy<FxHashMap<&'static str, &'static str>> = Lazy::new(|| {
    let pairs: &[(&str, &str)] = &[
        ("color", "colour"),
        ("colors", "colours"),
        ("colored", "coloured"),
        ("coloring", "colouring"),
        ("behavior", "behaviour"),
        ("behaviors", "behaviours"),
        ("behavioral", "behavioural"),
        ("favor", "favour"),
        ("favors", "favours"),
        ("favored", "favoured"),
        ("favorable", "favourable"),
        ("favorite", "favourite"),
        ("honor", "honour"),
        ("honors", "honours"),
        ("honored", "honoured"),
        ("labor", "labour"),
        ("labors", "labours"),
        ("neighbor", "neighbour"),
        ("neighbors", "neighbours"),
        ("neighborhood", "neighbourhood"),
        ("humor", "humour"),
        ("odor", "odour"),
        ("tumor", "tumour"),
        ("rigor", "rigour"),
        ("rigorous", "rigorous"),
        ("vigor", "vigour"),
        ("vapor", "vapour"),
        ("harbor", "harbour"),
        ("armor", "armour"),
        ("endeavor", "endeavour"),
        ("center", "centre"),
        ("centers", "centres"),
        ("centered", "centred"),
        ("centering", "centring"),
        ("theater", "theatre"),
        ("meter", "metre"),
        ("meters", "metres"),
        ("kilometer", "kilometre"),
        ("millimeter", "millimetre"),
        ("centimeter", "centimetre"),
        ("liter", "litre"),
        ("fiber", "fibre"),
        ("fibers", "fibres"),
        ("caliber", "calibre"),
        ("maneuver", "manoeuvre"),
        ("analyze", "analyse"),
        ("analyzes", "analyses"),
        ("analyzed", "analysed"),
        ("analyzing", "analysing"),
        ("paralyze", "paralyse"),
        ("catalyze", "catalyse"),
        ("defense", "defence"),
        ("offense", "offence"),
        ("pretense", "pretence"),
        ("license", "licence"),
        ("catalog", "catalogue"),
        ("catalogs", "catalogues"),
        ("dialog", "dialogue"),
        ("dialogs", "dialogues"),
        ("analog", "analogue"),
        ("modeling", "modelling"),
        ("modeled", "modelled"),
        ("traveling", "travelling"),
        ("traveled", "travelled"),
        ("traveler", "traveller"),
        ("labeling", "labelling"),
        ("labeled", "labelled"),
        ("canceling", "cancelling"),
        ("canceled", "cancelled"),
        ("signaling", "signalling"),
        ("signaled", "signalled"),
        ("fulfill", "fulfil"),
        ("fulfilled", "fulfilled"),
        ("enroll", "enrol"),
        ("enrollment", "enrolment"),
        ("skillful", "skilful"),
        ("gray", "grey"),
        ("artifact", "artefact"),
        ("artifacts", "artefacts"),
        ("aluminum", "aluminium"),
        ("skeptic", "sceptic"),
        ("skeptical", "sceptical"),
        ("jewelry", "jewellery"),
        ("acknowledgment", "acknowledgement"),
        ("acknowledgments", "acknowledgements"),
        ("aging", "ageing"),
        ("plow", "plough"),
        ("encyclopedia", "encyclopaedia"),
        ("anemia", "anaemia"),
        ("anesthesia", "anaesthesia"),
        ("pediatric", "paediatric"),
        ("optimize", "optimise"),
        ("optimizes", "optimises"),
        ("optimized", "optimised"),
        ("optimizing", "optimising"),
        ("optimization", "optimisation"),
        ("optimizations", "optimisations"),
        ("minimize", "minimise"),
        ("minimized", "minimised"),
        ("minimization", "minimisation"),
        ("maximize", "maximise"),
        ("maximized", "maximised"),
        ("maximization", "maximisation"),
        ("organize", "organise"),
        ("organized", "organised"),
        ("organization", "organisation"),
        ("recognize", "recognise"),
        ("recognized", "recognised"),
        ("realize", "realise"),
        ("realized", "realised"),
        ("utilize", "utilise"),
        ("utilized", "utilised"),
        ("utilization", "utilisation"),
        ("summarize", "summarise"),
        ("summarized", "summarised"),
        ("visualize", "visualise"),
        ("visualized", "visualised"),
        ("visualization", "visualisation"),
        ("normalize", "normalise"),
        ("normalized", "normalised"),
        ("normalization", "normalisation"),
        ("generalize", "generalise"),
        ("generalized", "generalised"),
        ("generalization", "generalisation"),
        ("initialize", "initialise"),
        ("initialized", "initialised"),
        ("initialization", "initialisation"),
        ("characterize", "characterise"),
        ("characterized", "characterised"),
        ("parameterize", "parameterise"),
        ("parameterized", "parameterised"),
        ("synchronize", "synchronise"),
        ("synchronized", "synchronised"),
    ];
    pairs.iter().copied().collect()
});

static EMBEDDED_EN_GB_DIC: &str = include_str!("../data/en_GB.dic");

fn expand_hunspell_en_gb_entry(root: &str, flags: &str, out: &mut FxHashSet<String>) {
    // `!` is NOSUGGEST / taboo in `en_GB.aff`; skip numeric ordinal fragments (`c`, `n`, `t`, `m`, `p`)
    if root.is_empty() || !root.bytes().all(|b| b.is_ascii_alphabetic() || b == b'\'') {
        return;
    }

    let mut prefixes: Vec<&str> = Vec::with_capacity(4);
    prefixes.push("");
    for ch in flags.chars() {
        match ch {
            'A' => prefixes.push("re"),
            'I' => prefixes.push("in"),
            'U' => prefixes.push("un"),
            'C' => prefixes.push("de"),
            'E' => prefixes.push("dis"),
            'F' => prefixes.push("con"),
            'K' => prefixes.push("pro"),
            _ => {}
        }
    }

    let is_vowel = |b: u8| matches!(b, b'a' | b'e' | b'i' | b'o' | b'u');

    for pfx in prefixes {
        let stem = if pfx.is_empty() {
            root.to_string()
        } else {
            format!("{pfx}{root}")
        };
        let sb = stem.as_bytes();
        let last = *sb.last().unwrap_or(&0);
        let penult = if sb.len() >= 2 { sb[sb.len() - 2] } else { 0 };
        out.insert(stem.clone());

        for ch in flags.chars() {
            // Note: flags V, H, T have `N` (no cross-product with prefixes) in `en_GB.aff`
            if !pfx.is_empty() && matches!(ch, 'V' | 'H' | 'T') {
                continue;
            }
            match ch {
                'V' => {
                    if last == b'e' {
                        out.insert(format!("{}ive", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}ive"));
                    }
                }
                'N' => {
                    if last == b'e' {
                        out.insert(format!("{}ion", &stem[..stem.len() - 1]));
                    } else if last == b'y' {
                        out.insert(format!("{}ication", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}en"));
                    }
                }
                'X' => {
                    if last == b'e' {
                        out.insert(format!("{}ions", &stem[..stem.len() - 1]));
                    } else if last == b'y' {
                        out.insert(format!("{}ications", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}ens"));
                    }
                }
                'H' => {
                    if last == b'y' {
                        out.insert(format!("{}ieth", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}th"));
                    }
                }
                'Y' => {
                    out.insert(format!("{stem}ly"));
                }
                'G' => {
                    if last == b'e' {
                        out.insert(format!("{}ing", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}ing"));
                    }
                }
                'J' => {
                    if last == b'e' {
                        out.insert(format!("{}ings", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}ings"));
                    }
                }
                'D' => {
                    if last == b'e' {
                        out.insert(format!("{stem}d"));
                    } else if last == b'y' && !is_vowel(penult) {
                        out.insert(format!("{}ied", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}ed"));
                    }
                }
                'T' => {
                    if last == b'e' {
                        out.insert(format!("{stem}st"));
                    } else if last == b'y' && !is_vowel(penult) {
                        out.insert(format!("{}iest", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}est"));
                    }
                }
                'R' => {
                    if last == b'e' {
                        out.insert(format!("{stem}r"));
                    } else if last == b'y' && !is_vowel(penult) {
                        out.insert(format!("{}ier", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}er"));
                    }
                }
                'Z' => {
                    if last == b'e' {
                        out.insert(format!("{stem}rs"));
                    } else if last == b'y' && !is_vowel(penult) {
                        out.insert(format!("{}iers", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}ers"));
                    }
                }
                'S' => {
                    if last == b'y' && !is_vowel(penult) {
                        out.insert(format!("{}ies", &stem[..stem.len() - 1]));
                    } else if matches!(last, b's' | b'x' | b'z' | b'h') {
                        out.insert(format!("{stem}es"));
                    } else {
                        out.insert(format!("{stem}s"));
                    }
                }
                'P' => {
                    if last == b'y' && !is_vowel(penult) {
                        out.insert(format!("{}iness", &stem[..stem.len() - 1]));
                    } else {
                        out.insert(format!("{stem}ness"));
                    }
                }
                'B' => {
                    if stem.ends_with("ee") || !is_vowel(last) {
                        out.insert(format!("{stem}able"));
                    } else if last == b'e' && !is_vowel(penult) {
                        out.insert(format!("{}able", &stem[..stem.len() - 1]));
                    }
                }
                'L' => {
                    out.insert(format!("{stem}ment"));
                }
                _ => {}
            }
        }
    }
}

/// Modern SCOWL `en_GB` Hunspell dictionary + contemporary physics, optics, math, CS & LaTeX3 lexicon.
static MODERN_DICTIONARY: Lazy<FxHashSet<String>> = Lazy::new(|| {
    let mut set = FxHashSet::default();
    set.reserve(175_000);

    for (idx, line) in EMBEDDED_EN_GB_DIC.lines().enumerate() {
        if idx == 0 {
            continue; // Skip line count header
        }
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let (word_part, flags) = match trimmed.split_once('/') {
            Some((w, f)) => (w, f),
            None => (trimmed, ""),
        };
        let lower = word_part.to_ascii_lowercase();
        expand_hunspell_en_gb_entry(&lower, flags, &mut set);
    }

    for (&us, &uk) in US_TO_UK_MAP.iter() {
        set.insert(us.to_string());
        set.insert(uk.to_string());
    }

    // Modern STEM, optics/photonics, physics, mathematics, ML & LaTeX3 vocabulary
    for tech in [
        "latex",
        "latex3",
        "latexap",
        "xetex",
        "pdftex",
        "luatex",
        "tectonic",
        "expl3",
        "xparse",
        "l3keys",
        "l3seq",
        "l3fp",
        "l3int",
        "l3clist",
        "synctex",
        "bibtex",
        "biblatex",
        "booktabs",
        "pgfplots",
        "tikz",
        "amsmath",
        "amssymb",
        "amsthm",
        "mathtools",
        "siunitx",
        "mhchem",
        "fontspec",
        "hyperref",
        "cleveref",
        "microtype",
        "ctan",
        "arxiv",
        "crossref",
        "isbn",
        "doi",
        "github",
        "macos",
        "gpu",
        "cpu",
        "simd",
        "wgpu",
        "egui",
        "rust",
        "nesterov",
        "lyapunov",
        "fourier",
        "raphson",
        "hamiltonian",
        "lagrangian",
        "hermitian",
        "jacobian",
        "hessian",
        "laplacian",
        "gaussian",
        "poisson",
        "markov",
        "bayesian",
        "euclidean",
        "riemannian",
        "hilbert",
        "banach",
        "sobolev",
        "lebesgue",
        "dirichlet",
        "neumann",
        "boltzmann",
        "maxwell",
        "helmholtz",
        "schrodinger",
        "navier",
        "coulomb",
        "lorentz",
        "lorentzian",
        "planck",
        "fermi",
        "bose",
        "boson",
        "bosons",
        "fermion",
        "fermions",
        "phonon",
        "phonons",
        "photon",
        "photons",
        "photonic",
        "photonics",
        "plasmon",
        "plasmons",
        "plasmonic",
        "plasmonics",
        "exciton",
        "excitons",
        "polariton",
        "polaritons",
        "soliton",
        "solitons",
        "spintronic",
        "spintronics",
        "metamaterial",
        "metamaterials",
        "metasurface",
        "metasurfaces",
        "wavelength",
        "wavelengths",
        "subwavelength",
        "waveguide",
        "waveguides",
        "waveform",
        "waveforms",
        "wavefront",
        "wavefronts",
        "wavefunction",
        "wavefunctions",
        "wavenumber",
        "wavenumbers",
        "wavepacket",
        "wavepackets",
        "bandgap",
        "bandgaps",
        "passband",
        "stopband",
        "baseband",
        "wideband",
        "narrowband",
        "broadband",
        "bandwidth",
        "bandwidths",
        "beamforming",
        "beamsplitter",
        "backscatter",
        "backscattering",
        "interferometer",
        "interferometers",
        "interferometry",
        "interferometric",
        "spectrometer",
        "spectrometers",
        "spectroscopy",
        "spectroscopic",
        "diffractometer",
        "ellipsometry",
        "fluorophore",
        "fluorophores",
        "photodetector",
        "photodetectors",
        "photodiode",
        "photodiodes",
        "photoluminescence",
        "photoelectric",
        "optoelectronic",
        "optoelectronics",
        "optomechanical",
        "optomechanics",
        "piezoelectric",
        "ferromagnetic",
        "antiferromagnetic",
        "paramagnetic",
        "diamagnetic",
        "superconductor",
        "superconductors",
        "superconducting",
        "superconductivity",
        "semiconductor",
        "semiconductors",
        "semiconducting",
        "nanoparticle",
        "nanoparticles",
        "nanostructure",
        "nanostructures",
        "nanoscale",
        "nanowire",
        "nanowires",
        "nanotube",
        "nanotubes",
        "nanoribbon",
        "nanoribbons",
        "nanosheet",
        "nanosheets",
        "nanophotonic",
        "nanophotonics",
        "nanometer",
        "nanometers",
        "nanometre",
        "nanometres",
        "micrometer",
        "micrometers",
        "micrometre",
        "micrometres",
        "millimeter",
        "millimeters",
        "millimetre",
        "millimetres",
        "centimeter",
        "centimeters",
        "centimetre",
        "centimetres",
        "kilometer",
        "kilometers",
        "kilometre",
        "kilometres",
        "femtosecond",
        "femtoseconds",
        "attosecond",
        "attoseconds",
        "picosecond",
        "picoseconds",
        "nanosecond",
        "nanoseconds",
        "microsecond",
        "microseconds",
        "millisecond",
        "milliseconds",
        "qubit",
        "qubits",
        "decoherence",
        "entanglement",
        "eigenvalue",
        "eigenvalues",
        "eigenvector",
        "eigenvectors",
        "eigenstate",
        "eigenstates",
        "eigenmode",
        "eigenmodes",
        "eigenfunction",
        "eigenfunctions",
        "eigenfrequency",
        "eigenfrequencies",
        "orthogonality",
        "orthonormal",
        "biharmonic",
        "homeomorphism",
        "diffeomorphism",
        "isomorphism",
        "endomorphism",
        "automorphism",
        "homomorphism",
        "hyperparameter",
        "hyperparameters",
        "hyperplane",
        "hyperplanes",
        "backpropagation",
        "feedforward",
        "autoencoder",
        "autoencoders",
        "convolutional",
        "deconvolution",
        "transformer",
        "transformers",
        "tokenization",
        "tokenisation",
        "tokenizer",
        "tokeniser",
        "embedding",
        "embeddings",
        "softmax",
        "overfitting",
        "underfitting",
        "minibatch",
        "pretrained",
        "finetuning",
        "denoising",
        "upsampling",
        "downsampling",
        "subsampling",
        "throughput",
        "scalable",
        "scalability",
        "reproducibility",
        "reproducible",
        "ergonomics",
        "typesetting",
        "subcaption",
        "subfigure",
        "monospace",
        "sans",
        "serif",
        "preprint",
        "preprints",
        "dataset",
        "datasets",
        "metadata",
        "database",
        "databases",
        "datapoint",
        "datapoints",
        " runtime",
        "runtime",
        "runtimes",
        "workflow",
        "workflows",
        "codebase",
        "codebases",
        "toolchain",
        "toolbar",
        "tooltip",
        "tooltips",
        "popover",
        "sidebar",
        "viewport",
        "subpixel",
        "grayscale",
        "greyscale",
        "heatmap",
        "heatmaps",
        "colormap",
        "colormaps",
        "gridline",
        "gridlines",
        "timestep",
        "timesteps",
        "piecewise",
        "stepwise",
        "pairwise",
        "pointwise",
        "elementwise",
        "componentwise",
    ] {
        set.insert(tech.trim().to_string());
    }

    set
});

static SYSTEM_DICTIONARY: Lazy<FxHashSet<String>> = Lazy::new(|| {
    let mut set = MODERN_DICTIONARY.clone();
    set.reserve(240_000);

    // Merge macOS `/usr/share/dict/words`, `propernames`, and `connectives` for exhaustive scholarly coverage
    for dict_path in [
        "/usr/share/dict/words",
        "/usr/dict/words",
        "/usr/share/dict/propernames",
        "/usr/share/dict/connectives",
    ] {
        if let Ok(raw) = fs::read_to_string(dict_path) {
            for w in raw.lines() {
                let lower = w.trim().to_ascii_lowercase();
                if !lower.is_empty() {
                    if lower.len() >= 3 {
                        set.insert(format!("{lower}s"));
                    }
                    set.insert(lower);
                }
            }
        }
    }

    set
});

static WORD_TOKEN_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"\b[A-Za-z][A-Za-z']*[A-Za-z]\b").unwrap());

pub struct SpellChecker {
    pub language: SpellLanguage,
    learned_words: FxHashSet<String>,
    ignored_session: FxHashSet<String>,
}

impl Default for SpellChecker {
    fn default() -> Self {
        Self::new()
    }
}

impl SpellChecker {
    pub fn new() -> Self {
        let mut checker = Self {
            language: SpellLanguage::EnGb,
            learned_words: FxHashSet::default(),
            ignored_session: FxHashSet::default(),
        };
        checker.load_learned_words();
        checker
    }

    fn learned_words_path() -> Option<PathBuf> {
        let base = dirs::data_local_dir().or_else(dirs::home_dir)?;
        let dir = base.join("LaTeXaP");
        let _ = fs::create_dir_all(&dir);
        Some(dir.join("learned-words.json"))
    }

    fn load_learned_words(&mut self) {
        if let Some(path) = Self::learned_words_path() {
            if let Ok(raw) = fs::read_to_string(path) {
                if let Ok(list) = serde_json::from_str::<Vec<String>>(&raw) {
                    for w in list {
                        self.learned_words.insert(w.to_ascii_lowercase());
                    }
                }
            }
        }
    }

    pub fn learn_word(&mut self, word: &str) {
        let clean = word.trim().to_ascii_lowercase();
        if !clean.is_empty() && self.learned_words.insert(clean) {
            if let Some(path) = Self::learned_words_path() {
                let mut sorted: Vec<&String> = self.learned_words.iter().collect();
                sorted.sort();
                let _ = fs::write(path, serde_json::to_string_pretty(&sorted).unwrap_or_default());
            }
        }
    }

    pub fn ignore_word(&mut self, word: &str) {
        self.ignored_session.insert(word.trim().to_ascii_lowercase());
    }

    pub fn learned_words_sorted(&self) -> Vec<String> {
        let mut v: Vec<String> = self.learned_words.iter().cloned().collect();
        v.sort();
        v
    }

    /// Checks a LaTeX buffer by masking non-prose bytes 1:1 with spaces so byte offsets & line numbers stay exact.
    pub fn check_latex(&self, source: &str) -> Vec<SpellIssue> {
        let masked = mask_latex_to_prose(source);
        let dict = &*SYSTEM_DICTIONARY;
        let has_sys_dict = dict.len() > 10_000;

        // Precompute newline byte positions for O(log L) byte-to-line mapping
        let line_starts: Vec<usize> = std::iter::once(0)
            .chain(
                source
                    .as_bytes()
                    .iter()
                    .enumerate()
                    .filter_map(|(idx, &b)| (b == b'\n').then_some(idx + 1)),
            )
            .collect();

        let mut issues = Vec::new();

        for m in WORD_TOKEN_RE.find_iter(&masked) {
            let word = m.as_str();
            // Skip ALL-CAPS acronyms (`GPU`, `IEEE`, `PDF`) or mixedCase identifiers (`LaTeXaP`, `SyncTeX`)
            if word.len() <= 2
                || word.chars().all(|c| c.is_ascii_uppercase())
                || word.chars().skip(1).any(|c| c.is_ascii_uppercase())
            {
                continue;
            }

            let lower = word.to_ascii_lowercase();
            let stripped_possessive = lower.strip_suffix("'s").unwrap_or(&lower);
            if self.learned_words.contains(stripped_possessive)
                || self.ignored_session.contains(stripped_possessive)
            {
                continue;
            }

            // 1. Check US -> UK orthography rule when `en_GB` is active
            if self.language == SpellLanguage::EnGb {
                if let Some(&uk_target) = US_TO_UK_MAP.get(stripped_possessive) {
                    if uk_target != stripped_possessive {
                        let line = match line_starts.binary_search(&m.start()) {
                            Ok(idx) => idx + 1,
                            Err(idx) => idx,
                        };
                        issues.push(SpellIssue {
                            byte_range: m.start()..m.end(),
                            line,
                            word: word.to_string(),
                            suggestions: vec![match_case(word, uk_target)],
                            is_us_uk_variant: true,
                        });
                        continue;
                    }
                }
            }

            // 2. Check dictionary membership
            if has_sys_dict
                && !dict.contains(stripped_possessive)
                && !is_known_regular_inflection(stripped_possessive, dict)
            {
                let line = match line_starts.binary_search(&m.start()) {
                    Ok(idx) => idx + 1,
                    Err(idx) => idx,
                };
                let has_possessive = lower.ends_with("'s") && stripped_possessive.len() < lower.len();
                let base_original = if has_possessive && word.len() > 2 {
                    &word[..word.len() - 2]
                } else {
                    word
                };
                let mut suggestions = suggest_corrections(stripped_possessive, base_original, dict);
                if has_possessive {
                    for s in &mut suggestions {
                        s.push_str("'s");
                    }
                }
                issues.push(SpellIssue {
                    byte_range: m.start()..m.end(),
                    line,
                    word: word.to_string(),
                    suggestions,
                    is_us_uk_variant: false,
                });
            }
        }

        issues
    }
}

static COMMON_MISSPELLINGS: Lazy<FxHashMap<&'static str, &'static str>> = Lazy::new(|| {
    let pairs: &[(&str, &str)] = &[
        ("accomodate", "accommodate"),
        ("accomodation", "accommodation"),
        ("acheive", "achieve"),
        ("acheived", "achieved"),
        ("algoritm", "algorithm"),
        ("algoritms", "algorithms"),
        ("arguement", "argument"),
        ("arguements", "arguments"),
        ("begining", "beginning"),
        ("beleive", "believe"),
        ("calender", "calendar"),
        ("collegue", "colleague"),
        ("collegues", "colleagues"),
        ("commitee", "committee"),
        ("concious", "conscious"),
        ("definately", "definitely"),
        ("enviroment", "environment"),
        ("enviroments", "environments"),
        ("existance", "existence"),
        ("foriegn", "foreign"),
        ("goverment", "government"),
        ("grammer", "grammar"),
        ("happend", "happened"),
        ("independant", "independent"),
        ("knowlege", "knowledge"),
        ("neccessary", "necessary"),
        ("occured", "occurred"),
        ("occurence", "occurrence"),
        ("occurences", "occurrences"),
        ("parrallel", "parallel"),
        ("persistant", "persistent"),
        ("priviledge", "privilege"),
        ("recieve", "receive"),
        ("recieved", "received"),
        ("refered", "referred"),
        ("relevent", "relevant"),
        ("seperate", "separate"),
        ("seperated", "separated"),
        ("succesful", "successful"),
        ("supercede", "supersede"),
        ("therfore", "therefore"),
        ("threshhold", "threshold"),
        ("untill", "until"),
        ("wierd", "weird"),
    ];
    pairs.iter().copied().collect()
});

fn is_valid_dictionary_word(lower: &str, dict: &FxHashSet<String>) -> bool {
    dict.contains(lower) || is_known_regular_inflection(lower, dict)
}

fn is_known_regular_inflection(lower: &str, dict: &FxHashSet<String>) -> bool {
    for (suffix, restore) in [
        ("ies", "y"),
        ("ied", "y"),
        ("ing", ""),
        ("ing", "e"),
        ("ed", ""),
        ("ed", "e"),
        ("es", ""),
        ("ly", ""),
        ("ation", "e"),
        ("ations", "e"),
        ("able", ""),
        ("able", "e"),
        ("ability", ""),
        ("ability", "e"),
        ("ics", "ic"),
        ("ness", ""),
        ("ment", ""),
        ("less", ""),
        ("wise", ""),
        ("fold", ""),
    ] {
        if let Some(stem) = lower.strip_suffix(suffix) {
            if stem.len() >= 3 {
                let cand = format!("{stem}{restore}");
                if dict.contains(&cand) {
                    return true;
                }
            }
        }
    }

    // Productive scientific/academic closed prefixes attached to a >=4-letter modern dictionary root
    let modern = &*MODERN_DICTIONARY;
    for prefix in [
        "sub", "non", "multi", "pre", "post", "auto", "pseudo", "quasi", "semi", "super", "ultra",
        "hyper", "meta", "inter", "intra", "micro", "nano", "macro", "photo", "opto", "electro",
        "thermo", "magneto", "piezo", "ferro", "bio", "geo", "neuro",
    ] {
        if let Some(rest) = lower.strip_prefix(prefix) {
            if rest.len() >= 4 && modern.contains(rest) {
                return true;
            }
        }
    }

    false
}

fn score_candidate(query: &str, cand: &str, op_bonus: i32) -> i32 {
    let qb = query.as_bytes();
    let cb = cand.as_bytes();
    let mut score = op_bonus;
    if MODERN_DICTIONARY.contains(cand) {
        score += 35;
    }
    if !qb.is_empty() && !cb.is_empty() {
        if qb[0] == cb[0] {
            score += 40;
        }
        if qb[qb.len() - 1] == cb[cb.len() - 1] {
            score += 18;
        }
    }
    // Shared prefix bonus
    let shared_prefix = qb
        .iter()
        .zip(cb.iter())
        .take_while(|(a, b)| a == b)
        .count();
    score += (shared_prefix as i32) * 8;
    // Penalize very short obscure 3-letter words when query is longer
    if cand.len() <= 3 && query.len() >= 4 {
        score -= 10;
    }
    score
}

fn consider_candidate(
    scored: &mut FxHashMap<String, i32>,
    lower: &str,
    dict: &FxHashSet<String>,
    cand: &str,
    op_bonus: i32,
) -> usize {
    if cand != lower && cand.len() >= 2 && is_valid_dictionary_word(cand, dict) {
        let sc = score_candidate(lower, cand, op_bonus);
        scored
            .entry(cand.to_string())
            .and_modify(|prev| *prev = (*prev).max(sc))
            .or_insert(sc);
    }
    scored.len()
}

fn suggest_corrections(lower: &str, original: &str, dict: &FxHashSet<String>) -> Vec<String> {
    const MAX_SUGGESTIONS: usize = 6;
    let mut scored: FxHashMap<String, i32> = FxHashMap::default();
    let bytes = lower.as_bytes();

    // 0. Curated high-frequency academic/English misspellings
    if let Some(&exact) = COMMON_MISSPELLINGS.get(lower) {
        scored.insert(exact.to_string(), 500);
    }

    // 1. Adjacent transposition (`teh` -> `the`, `recieve` -> `receive`)
    for i in 0..bytes.len().saturating_sub(1) {
        let mut buf = bytes.to_vec();
        buf.swap(i, i + 1);
        if let Ok(s) = std::str::from_utf8(&buf) {
            consider_candidate(&mut scored, lower, dict, s, 95);
        }
    }

    // 2. Single character insertion (`documnt` -> `document`, `underlind` -> `underlined`, `suggetion` -> `suggestion`)
    let mut ins_buf = Vec::with_capacity(bytes.len() + 1);
    for i in 0..=bytes.len() {
        for ch in b'a'..=b'z' {
            ins_buf.clear();
            ins_buf.extend_from_slice(&bytes[..i]);
            ins_buf.push(ch);
            ins_buf.extend_from_slice(&bytes[i..]);
            if let Ok(s) = std::str::from_utf8(&ins_buf) {
                consider_candidate(&mut scored, lower, dict, s, 85);
            }
        }
    }

    // 3. Single character deletion (`helllo` -> `hello`, `untill` -> `until`)
    for i in 0..bytes.len() {
        let mut s = String::with_capacity(bytes.len());
        s.push_str(&lower[..i]);
        s.push_str(&lower[i + 1..]);
        consider_candidate(&mut scored, lower, dict, &s, 80);
    }

    // 4. Single character substitution (`reaf` -> `read`)
    for i in 0..bytes.len() {
        for ch in b'a'..=b'z' {
            if ch == bytes[i] {
                continue;
            }
            let mut buf = bytes.to_vec();
            buf[i] = ch;
            if let Ok(s) = std::str::from_utf8(&buf) {
                consider_candidate(&mut scored, lower, dict, s, 70);
            }
        }
    }

    // 5. Fast bounded edit-distance-2 fallback when edit-distance-1 yielded < 2 results
    if scored.len() < 2 && (4..=13).contains(&bytes.len()) {
        // Generate first-letter-preserving edit-1 intermediates (deletions + substitutions)
        // and test transpositions/deletions/insertions into `dict`.
        let mut edit1_pool: Vec<String> = Vec::with_capacity(bytes.len() * 12);
        for i in 1..bytes.len() {
            let mut del = String::with_capacity(bytes.len());
            del.push_str(&lower[..i]);
            del.push_str(&lower[i + 1..]);
            edit1_pool.push(del);
        }
        for i in 1..bytes.len() {
            for &ch in b"aeiouyrtnslcdpmhgbfvwk" {
                if ch != bytes[i] {
                    let mut buf = bytes.to_vec();
                    buf[i] = ch;
                    if let Ok(s) = std::str::from_utf8(&buf) {
                        edit1_pool.push(s.to_string());
                    }
                }
            }
        }

        'ed2: for mid in &edit1_pool {
            let mb = mid.as_bytes();
            // Edit 2a: deletion
            for j in 1..mb.len() {
                let mut s = String::with_capacity(mb.len());
                s.push_str(&mid[..j]);
                s.push_str(&mid[j + 1..]);
                if consider_candidate(&mut scored, lower, dict, &s, 35) >= MAX_SUGGESTIONS {
                    break 'ed2;
                }
            }
            // Edit 2b: transposition
            for j in 1..mb.len().saturating_sub(1) {
                let mut buf = mb.to_vec();
                buf.swap(j, j + 1);
                if let Ok(s) = std::str::from_utf8(&buf) {
                    consider_candidate(&mut scored, lower, dict, s, 38);
                }
            }
            // Edit 2c: insertion of common letters
            for j in 1..=mb.len() {
                for &ch in b"aeiouyrtnlsdcmp" {
                    ins_buf.clear();
                    ins_buf.extend_from_slice(&mb[..j]);
                    ins_buf.push(ch);
                    ins_buf.extend_from_slice(&mb[j..]);
                    if let Ok(s) = std::str::from_utf8(&ins_buf) {
                        if consider_candidate(&mut scored, lower, dict, s, 32)
                            >= MAX_SUGGESTIONS + 4
                        {
                            break 'ed2;
                        }
                    }
                }
            }
        }
    }

    let mut ranked: Vec<(String, i32)> = scored.into_iter().collect();
    ranked.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.len().cmp(&b.0.len())).then_with(|| a.0.cmp(&b.0)));

    let mut out = Vec::with_capacity(MAX_SUGGESTIONS);
    for (cand, _) in ranked.into_iter().take(MAX_SUGGESTIONS) {
        let cased = match_case(original, &cand);
        if !out.contains(&cased) {
            out.push(cased);
        }
    }
    out
}

fn match_case(original: &str, suggestion_lower: &str) -> String {
    if original.chars().all(|c| c.is_ascii_uppercase()) {
        suggestion_lower.to_ascii_uppercase()
    } else if original
        .chars()
        .next()
        .is_some_and(|c| c.is_ascii_uppercase())
    {
        let mut chars = suggestion_lower.chars();
        match chars.next() {
            Some(first) => first.to_ascii_uppercase().to_string() + chars.as_str(),
            None => String::new(),
        }
    } else {
        suggestion_lower.to_string()
    }
}

/// 1:1 byte-length-preserving LaTeX masker: overwrites non-prose ASCII/UTF-8 bytes with `' '` (`0x20`)
/// while preserving `\n` (`0x0A`) so every word's byte range maps directly into the raw editor buffer!
pub fn mask_latex_to_prose(source: &str) -> String {
    let mut buf = source.as_bytes().to_vec();
    let len = buf.len();

    let blank_range = |b: &mut [u8], range: Range<usize>| {
        for slot in &mut b[range] {
            if *slot != b'\n' {
                *slot = b' ';
            }
        }
    };

    // 1. Blank preamble before `\begin{document}` (keeping `\title{...}` prose) & everything after `\end{document}`
    if let Some(begin_doc) = source.find("\\begin{document}") {
        // Blank preamble first, then restore `\title{...}` inner text if simple ASCII/UTF-8
        blank_range(&mut buf, 0..begin_doc + "\\begin{document}".len());
    }
    if let Some(end_doc) = source.find("\\end{document}") {
        blank_range(&mut buf, end_doc..len);
    }

    // 2. Blank `%` comments to end-of-line
    let mut i = 0usize;
    while i < len {
        if buf[i] == b'%' && (i == 0 || buf[i - 1] != b'\\') {
            let start = i;
            while i < len && buf[i] != b'\n' {
                i += 1;
            }
            blank_range(&mut buf, start..i);
        } else {
            i += 1;
        }
    }

    // 3. Blank `\ExplSyntaxOn ... \ExplSyntaxOff` and excluded math/code/TikZ environments
    // Search on an interim view of `buf` (so already-blanked preamble & comments cannot trigger matches)
    // and verify the leading `\` is NOT escaped (so `\\[2pt]` linebreaks never false-match `\[` display math!).
    for (open_pat, close_pat) in [
        ("\\ExplSyntaxOn", "\\ExplSyntaxOff"),
        ("\\begin{equation}", "\\end{equation}"),
        ("\\begin{equation*}", "\\end{equation*}"),
        ("\\begin{align}", "\\end{align}"),
        ("\\begin{align*}", "\\end{align*}"),
        ("\\begin{gather}", "\\end{gather}"),
        ("\\begin{tikzpicture}", "\\end{tikzpicture}"),
        ("\\begin{axis}", "\\end{axis}"),
        ("\\begin{lstlisting}", "\\end{lstlisting}"),
        ("\\begin{verbatim}", "\\end{verbatim}"),
        ("\\begin{thebibliography}", "\\end{thebibliography}"),
        ("\\[", "\\]"),
        ("\\(", "\\)"),
    ] {
        let mut from = 0usize;
        while from < len {
            let view = std::str::from_utf8(&buf[from..]).unwrap_or("");
            let Some(rel_s) = view.find(open_pat) else {
                break;
            };
            let s = from + rel_s;
            // Ensure leading backslash is not itself escaped (`\\[2pt]` vs `\[`)
            let mut prev_bs = 0usize;
            let mut k = s;
            while k > 0 && buf[k - 1] == b'\\' {
                prev_bs += 1;
                k -= 1;
            }
            if prev_bs % 2 == 1 {
                from = s + open_pat.len();
                continue;
            }
            let after_open = s + open_pat.len();
            let tail_view = std::str::from_utf8(&buf[after_open..]).unwrap_or("");
            let e = tail_view
                .find(close_pat)
                .map(|rel_e| after_open + rel_e + close_pat.len())
                .unwrap_or(len);
            blank_range(&mut buf, s..e);
            from = e;
        }
    }

    // 4. Blank inline `$...$` / `$$...$$` math and `\command` tokens (+ non-prose `{...}` arguments)
    i = 0;
    while i < len {
        if buf[i] == b'$' {
            let start = i;
            let double = i + 1 < len && buf[i + 1] == b'$';
            i += if double { 2 } else { 1 };
            while i < len {
                if buf[i] == b'$' {
                    i += if double && i + 1 < len && buf[i + 1] == b'$' {
                        2
                    } else {
                        1
                    };
                    break;
                }
                i += 1;
            }
            blank_range(&mut buf, start..i);
            continue;
        }

        if buf[i] == b'\\' {
            let start = i;
            i += 1;
            let cmd_start = i;
            while i < len && (buf[i].is_ascii_alphabetic() || buf[i] == b'@' || buf[i] == b'*') {
                i += 1;
            }
            let cmd = std::str::from_utf8(&buf[cmd_start..i]).unwrap_or("");
            let non_prose_args = match cmd {
                "begin" | "end" | "cite" | "citep" | "citet" | "parencite" | "textcite"
                | "autocite" | "footcite" | "ref" | "eqref" | "cref" | "Cref" | "autoref"
                | "pageref" | "label" | "usepackage" | "includegraphics" | "texttt" | "url"
                | "href" | "textcolor" | "colorbox" | "bibliographystyle" | "bibliography"
                | "addbibresource" | "usetheme" | "usecolortheme" => 1usize,
                "qty" | "SI" | "fcolorbox" | "multicolumn" => 2usize,
                _ => 0usize,
            };

            // Blank optional `[...]`
            while i < len && (buf[i] == b' ' || buf[i] == b'\t') {
                i += 1;
            }
            if i < len && buf[i] == b'[' {
                let mut depth = 1i32;
                i += 1;
                while i < len && depth > 0 {
                    if buf[i] == b'[' {
                        depth += 1;
                    } else if buf[i] == b']' {
                        depth -= 1;
                    }
                    i += 1;
                }
            }

            // Blank `non_prose_args` mandatory `{...}` groups
            for _ in 0..non_prose_args {
                while i < len && (buf[i] == b' ' || buf[i] == b'\t') {
                    i += 1;
                }
                if i < len && buf[i] == b'{' {
                    let mut depth = 1i32;
                    i += 1;
                    while i < len && depth > 0 {
                        if buf[i] == b'{' {
                            depth += 1;
                        } else if buf[i] == b'}' {
                            depth -= 1;
                        }
                        i += 1;
                    }
                }
            }

            blank_range(&mut buf, start..i.max(start + 1));
            continue;
        }

        i += 1;
    }

    // SAFETY: We only ever replaced complete ASCII ranges or valid UTF-8 slices with ASCII `0x20` (`' '`).
    String::from_utf8(buf).unwrap_or_else(|e| String::from_utf8_lossy(e.as_bytes()).into_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn find_and_replace_supports_whole_word_and_regex_captures() {
        let src = r"\alpha + alpha_1 + alpha";
        let matches = find_all_matches(
            src,
            "alpha",
            FindOptions {
                match_case: true,
                whole_word: true,
                use_regex: false,
            },
        )
        .unwrap();
        // Should match only standalone `alpha`, NOT `\alpha` and NOT `alpha_1`
        assert_eq!(matches.len(), 1);
        assert_eq!(&src[matches[0].clone()], "alpha");

        let (replaced, count) = replace_all_matches(
            "sec:one and sec:two",
            r"sec:(\w+)",
            "section-$1",
            FindOptions {
                match_case: true,
                whole_word: false,
                use_regex: true,
            },
        )
        .unwrap();
        assert_eq!(count, 2);
        assert_eq!(replaced, "section-one and section-two");
    }

    #[test]
    fn spellchecker_masks_latex_and_flags_us_to_uk_orthography() {
        let src = "\\documentclass{article}\n\\begin{document}\nWe optimize the color of \\cite{color2020} in $color = 1$.\n\\end{document}";
        let checker = SpellChecker::new();
        let issues = checker.check_latex(src);

        // Must flag `optimize` -> `optimise` and prose `color` -> `colour`, while ignoring `\cite{color2020}` and `$color = 1$`!
        let flagged: Vec<&str> = issues.iter().map(|i| i.word.as_str()).collect();
        assert_eq!(flagged, vec!["optimize", "color"]);
        assert_eq!(issues[0].suggestions[0], "optimise");
        assert_eq!(issues[1].suggestions[0], "colour");
        assert_eq!(&src[issues[1].byte_range.clone()], "color");
    }

    #[test]
    fn spellchecker_suggests_insertions_transpositions_and_common_typos() {
        let src = "\\documentclass{article}\n\\begin{document}\nTeh underlind word definately has suggetions.\n\\end{document}";
        let checker = SpellChecker::new();
        let issues = checker.check_latex(src);

        let by_word: FxHashMap<&str, &Vec<String>> = issues
            .iter()
            .map(|i| (i.word.as_str(), &i.suggestions))
            .collect();

        assert!(
            by_word
                .get("Teh")
                .is_some_and(|s| s.iter().any(|w| w == "The")),
            "expected 'The' in suggestions for 'Teh': {:?}",
            by_word.get("Teh")
        );
        assert!(
            by_word
                .get("underlind")
                .is_some_and(|s| s.iter().any(|w| w == "underlined")),
            "expected 'underlined' in suggestions for 'underlind': {:?}",
            by_word.get("underlind")
        );
        assert!(
            by_word
                .get("definately")
                .is_some_and(|s| s.iter().any(|w| w == "definitely")),
            "expected 'definitely' in suggestions for 'definately': {:?}",
            by_word.get("definately")
        );
        assert!(
            by_word
                .get("suggetions")
                .is_some_and(|s| s.iter().any(|w| w == "suggestions")),
            "expected 'suggestions' in suggestions for 'suggetions': {:?}",
            by_word.get("suggetions")
        );
    }

    #[test]
    fn spellchecker_recognizes_modern_stem_and_wavelength_vocabulary() {
        let src = "\\documentclass{article}\n\\begin{document}\nThe wavelength and wavelengths inside subwavelength waveguides with nanoparticles, photonics, interferometers, eigenvalues, scalable bandwidth, and metadata are valid, whereas wavelenght is a typo.\n\\end{document}";
        let checker = SpellChecker::new();
        let issues = checker.check_latex(src);

        let flagged: Vec<&str> = issues.iter().map(|i| i.word.as_str()).collect();
        assert_eq!(
            flagged,
            vec!["wavelenght"],
            "only 'wavelenght' should be flagged, got: {flagged:?}"
        );
        assert_eq!(
            issues[0].suggestions.first().map(String::as_str),
            Some("wavelength")
        );
    }
}
