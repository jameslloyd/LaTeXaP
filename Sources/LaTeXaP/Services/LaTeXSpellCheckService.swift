import AppKit
import Foundation

public enum LaTeXSpellCheckService {
    private static let spellCheckerLock = NSLock()
    private static let guessCacheLock = NSLock()
    private static var cachedGuessesByLangWord: [String: [String]] = [:]
    private static var cachedSystemLearnedByWord: [String: Bool] = [:]
    private static var cachedResolvedLangByCode: [String: String] = [:]

    // Precompiled static regular expressions (compiled once per process instead of per keystroke/scan)
    private static let ukWordScanRegex = try? NSRegularExpression(pattern: #"\b[A-Za-z]{3,}\b"#)
    private static let commentMaskRegex = try? NSRegularExpression(pattern: #"(?<!\\)%.*$"#, options: [.anchorsMatchLines])
    private static let expl3BlockRegex = try? NSRegularExpression(pattern: #"\\ExplSyntaxOn[\s\S]*?(?:\\ExplSyntaxOff|$)"#)
    private static let makeatletterBlockRegex = try? NSRegularExpression(pattern: #"\\makeatletter[\s\S]*?(?:\\makeatother|$)"#)
    private static let excludedEnvironmentsRegex: NSRegularExpression? = {
        let envGroup = excludedEnvironments.joined(separator: "|")
        return try? NSRegularExpression(pattern: #"\\begin\{("# + envGroup + #")\}[\s\S]*?\\end\{\1\}"#)
    }()
    private static let displayDollarMathRegex = try? NSRegularExpression(pattern: #"\$\$[\s\S]*?\$\$"#)
    private static let displayBracketMathRegex = try? NSRegularExpression(pattern: #"\\\[[\s\S]*?\\\]"#)
    private static let inlineParenMathRegex = try? NSRegularExpression(pattern: #"\\\([\s\S]*?\\\)"#)
    private static let inlineDollarMathRegex = try? NSRegularExpression(pattern: #"(?<!\\)\$[^$\n]+(?<!\\)\$"#)
    private static let verbMaskRegex = try? NSRegularExpression(pattern: #"\\verb\*?([^a-zA-Z\s])[^\n]*?\1"#)
    private static let lstinlineMaskRegex = try? NSRegularExpression(pattern: #"\\lstinline\*?(?:\s*\[[^\]]*\])?\s*([^a-zA-Z\s{])[^\n]*?\1"#)
    private static let mintinlineMaskRegex = try? NSRegularExpression(pattern: #"\\mintinline\*?(?:\s*\[[^\]]*\])?\s*\{[^{}]*\}\s*([^a-zA-Z\s{])[^\n]*?\1"#)
    private static let urlMaskRegex = try? NSRegularExpression(pattern: #"https?://[^\s}\]]+"#)
    private static let emailMaskRegex = try? NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#)
    private static let accentedWordMidRegex = try? NSRegularExpression(
        pattern: #"[A-Za-z]+\\(?:['"`^~=.][A-Za-z]?|['"`^~=.]\{[A-Za-z]+\}|[uvHckbdrt](?:\{[A-Za-z]+\}|\s+[A-Za-z])|(?:ae|AE|oe|OE|aa|AA|ss|o|O|l|L)\b(?:\{\})?)[A-Za-z]*"#
    )
    private static let accentedWordStartRegex = try? NSRegularExpression(
        pattern: #"\\(?:['"`^~=.]\{?[A-Za-z]\}?|[uvHckbdrt]\{[A-Za-z]+\}|(?:ae|AE|oe|OE|aa|AA|ss|o|O|l|L)(?:\{\}|\s+))[A-Za-z]+"#
    )
    private static let letAliasMaskRegex = try? NSRegularExpression(pattern: #"\\let\s*\\[a-zA-Z@_*]+(?:\s*=)?\s*\\[a-zA-Z@_*]+"#)
    private static let macroParamMaskRegex = try? NSRegularExpression(pattern: #"#{1,2}[1-9]"#)
    private static let lineBreakCmdMaskRegex = try? NSRegularExpression(pattern: #"\\\\\*?(?:\s*\[[^\]]*\])?"#)
    private static let escapeCharMaskRegex = try? NSRegularExpression(pattern: #"\\[,;:! /@#$%&_~^{}\-]"#)
    private static let punctuationLigatureMaskRegex = try? NSRegularExpression(pattern: #"``|''|---|--|~"#, options: [])
    private static let excludedEnvironments: [String] = [
        // Math environments
        "equation", "equation\\*",
        "align", "align\\*",
        "gather", "gather\\*",
        "multline", "multline\\*",
        "flalign", "flalign\\*",
        "alignat", "alignat\\*",
        "eqnarray", "eqnarray\\*",
        "displaymath", "math",
        "split", "aligned", "gathered", "alignedat",
        "cases", "dcases", "dcases\\*", "rcases", "rcases\\*",
        "matrix", "pmatrix", "bmatrix", "Bmatrix", "vmatrix", "Vmatrix", "smallmatrix",
        "empheq",
        // Code, verbatim & scripting environments
        "lstlisting", "minted",
        "verbatim", "verbatim\\*", "Verbatim", "BVerbatim", "LVerbatim", "SaveVerbatim",
        "alltt", "comment", "rawhtml",
        "luacode", "luacode\\*",
        "pycode", "pysub", "pyverbatim", "pyblock", "pyconsole", "python",
        "sageblock", "sagesilent", "asy", "gnuplot",
        // Graphics, diagrams, plots & chemistry
        "tikzpicture", "pgfpicture",
        "axis", "semilogxaxis", "semilogyaxis", "loglogaxis", "polaraxis",
        "groupplot", "smithchart", "ternaryaxis",
        "circuitikz", "chemfig", "forest", "tikzcd", "picture", "pspicture",
        // Bibliography & embedded data
        "thebibliography", "bibtex",
        "filecontents", "filecontents\\*"
    ]

    /// Environments whose opening `\begin{env}` takes 1 mandatory non-prose specification `{...}` argument
    /// (e.g. `\begin{tabular}[t]{@{}lcc@{}}`, `\begin{minipage}[b]{0.48\textwidth}`, `\begin{multicols}{2}`).
    private static let oneSpecArgEnvironments: Set<String> = [
        "tabular", "array", "longtable", "supertabular", "xtabular", "tabu",
        "minipage", "subfigure", "subtable", "varwidth",
        "multicols", "multicols*", "thebibliography", "spacing"
    ]

    /// Environments whose opening `\begin{env}` takes 2 mandatory non-prose specification `{...}{...}` arguments
    /// (e.g. `\begin{tabularx}{\textwidth}{@{}lXr@{}}`, `\begin{wrapfigure}{r}{0.4\textwidth}`).
    private static let twoSpecArgEnvironments: Set<String> = [
        "tabular*", "tabularx", "tabulary",
        "wrapfigure", "wraptable", "list"
    ]

    /// Commands whose optional `[...]` argument contains free-text prose (e.g. short TOC/header titles, captions, or list terms)
    /// rather than technical flags, so the free text inside `[...]` should be spellchecked.
    private static let proseOptionalBracketCommands: Set<String> = [
        "title", "subtitle",
        "part", "chapter", "section", "subsection", "subsubsection", "paragraph", "subparagraph",
        "caption", "subcaption",
        "frametitle", "framesubtitle",
        "item", "institute"
    ]

    /// Preamble commands (before `\begin{document}`) whose brace argument(s) contain free-text prose that MUST be spellchecked.
    private static let preambleProseCommands: Set<String> = [
        "title", "subtitle", "shorttitle",
        "thanks", "keywords", "date",
        "institute", "institution", "department",
        "lhead", "chead", "rhead", "lfoot", "cfoot", "rfoot",
        "fancyhead", "fancyfoot"
    ]

    /// Known float/box/frame placement or technical option tokens inside `\begin{env}[...]` that are NOT prose titles.
    private static let nonProseEnvironmentBracketFlags: Set<String> = [
        "t", "b", "c", "s", "l", "r", "h", "p", "H",
        "ht", "hb", "hp", "tb", "tp", "bp", "htb", "htp", "hbp", "tbp", "htbp",
        "!h", "!t", "!b", "!p", "!ht", "!hb", "!htb", "!htbp", "h!", "t!", "b!", "ht!", "htb!", "htbp!",
        "fragile", "plain", "shrink", "squeeze", "allowframebreaks", "standout", "noframenumbering", " math"
    ]

    /// Commands whose non-prose mandatory argument count should be masked (while any subsequent prose `{...}`
    /// argument remains unmasked for spellchecking, e.g. `\textcolor{gray}{Prose}`, `\href{url}{Prose}`,
    /// `\multicolumn{2}{|c|}{Prose}`, `\fcolorbox{red}{gray!10}{Prose}`).
    private static let nonProseCommandArgCounts: [String: Int] = [
        // Citations & cross-references (1 key/list arg)
        "cite": 1, "Cite": 1, "parencite": 1, "Parencite": 1,
        "textcite": 1, "Textcite": 1, "autocite": 1, "Autocite": 1,
        "footcite": 1, "footcitetext": 1, "citep": 1, "citet": 1,
        "citealp": 1, "citealt": 1, "citeauthor": 1, "citeyear": 1, "citeyearpar": 1,
        "nocite": 1, "smartcite": 1, "supercite": 1, "footfullcite": 1, "fullcite": 1,
        "volcite": 2, "pvolcite": 2, "tvolcite": 2, "avolcite": 2,
        "cites": 1, "parencites": 1, "textcites": 1, "autocites": 1,
        "ref": 1, "eqref": 1, "cref": 1, "Cref": 1, "cpageref": 1,
        "crefrange": 2, "Crefrange": 2,
        "autoref": 1, "nameref": 1, "pageref": 1, "vref": 1, "vpageref": 1,
        "hyperref": 1, "label": 1, "bibitem": 1,

        // Document structure, packages, files & graphics
        "documentclass": 1, "LoadClass": 1, "LoadClassWithOptions": 1,
        "ProvidesClass": 1, "ProvidesPackage": 1, "ProvidesFile": 1,
        "usepackage": 1, "RequirePackage": 1, "RequirePackageWithOptions": 1,
        "PassOptionsToPackage": 2, "PassOptionsToClass": 2,
        "DeclareOption": 2, "ExecuteOptions": 1,
        "input": 1, "include": 1, "includeonly": 1, "subfile": 1, "subimport": 2,
        "includegraphics": 1, "graphicspath": 1,
        "DeclareGraphicsExtensions": 1, "DeclareGraphicsRule": 4,
        "addbibresource": 1, "bibliography": 1, "bibliographystyle": 1,
        "citestyle": 1, "bibstyle": 1,
        "usetikzlibrary": 1, "usepgfplotslibrary": 1, "tcbuselibrary": 1,
        "usetheme": 1, "usecolortheme": 1, "usefonttheme": 1,
        "useinnertheme": 1, "useoutertheme": 1,

        // Inline code, URLs, paths, emails, chemistry & SI units
        "texttt": 1, "mathtt": 1,
        "url": 1, "nolinkurl": 1, "path": 1, "email": 1, "mailto": 1,
        "href": 1, // 1st arg is URL, 2nd arg is clickable link prose (kept unmasked!)
        "ce": 1, "ch": 1, "chemfig": 1,
        "si": 1, "unit": 1, "num": 1, "ang": 1, "numlist": 1, "sisetup": 1,
        "SI": 2, "qty": 2, "numrange": 2, "angrange": 2, "qtylist": 2, "SIlist": 2,
        "qtyrange": 3, "SIrange": 3,
        "pyth": 1, "py": 1, "pyc": 1, "pys": 1, "pyv": 1,
        "lstinline": 1, "mintinline": 2, "UseVerb": 1,

        // Colors (`xcolor` / `color`) — masks color names/models while keeping text args unmasked
        "color": 1, "pagecolor": 1,
        "textcolor": 1,  // \textcolor{gray}{Prose} -> masks {gray}, checks {Prose}
        "colorbox": 1,   // \colorbox{blue!10}{Prose} -> masks {blue!10}, checks {Prose}
        "fcolorbox": 2,  // \fcolorbox{red}{gray!10}{Prose} -> masks both colors, checks {Prose}
        "colorlet": 2,
        "definecolor": 3, "providecolor": 3, "xdefinecolor": 3,

        // Fonts, encodings, styles, lengths, spacing & counters
        "setmainfont": 1, "setsansfont": 1, "setmonofont": 1, "setmathfont": 1,
        "fontspec": 1, "newfontfamily": 2,
        "fontencoding": 1, "fontfamily": 1, "fontseries": 1, "fontshape": 1,
        "fontsize": 2, "usefont": 4, "linespread": 1,
        "pagestyle": 1, "thispagestyle": 1, "pagenumbering": 1,
        "theoremstyle": 1, "newtheorem": 1,
        "vspace": 1, "hspace": 1, "kern": 1, "mkern": 1, "mskip": 1, "vskip": 1, "hskip": 1,
        "newlength": 1, "setlength": 2, "addtolength": 2,
        "settowidth": 2, "settoheight": 2, "settodepth": 2,
        "newcounter": 1, "setcounter": 2, "addtocounter": 2,
        "stepcounter": 1, "refstepcounter": 1,
        "numberwithin": 2, "counterwithin": 2, "counterwithout": 2,
        "arabic": 1, "roman": 1, "Roman": 1, "alph": 1, "Alph": 1, "fnsymbol": 1, "value": 1,

        // Tables, boxes & layout specifiers
        "cline": 1, "cmidrule": 1, "specialrule": 3, "addlinespace": 1,
        "captionof": 1,   // \captionof{figure}{Free text caption} -> masks {figure}, checks {Free text caption}
        "multicolumn": 2, // \multicolumn{2}{|c|}{Header Prose} -> masks {2}{|c|}, checks {Header Prose}
        "multirow": 2,    // \multirow{2}{*}{Cell Prose} -> masks {2}{*}, checks {Cell Prose}
        "parbox": 1,      // \parbox[t]{4cm}{Prose} -> masks {4cm}, checks {Prose}
        "raisebox": 1,    // \raisebox{2pt}{Prose} -> masks {2pt}, checks {Prose}
        "scalebox": 1,    // \scalebox{0.8}{Prose} -> masks {0.8}, checks {Prose}
        "rotatebox": 1,   // \rotatebox{90}{Prose} -> masks {90}, checks {Prose}
        "resizebox": 2,   // \resizebox{0.9\textwidth}{!}{Prose} -> masks dims, checks {Prose}

        // Package key-value configuration blocks & language selectors
        "pgfplotsset": 1, "tikzset": 1, "hypersetup": 1, "captionsetup": 1,
        "geometry": 1, "newgeometry": 1, "lstset": 1, "lstdefinestyle": 2,
        "tcbset": 1, "fvset": 1, "fancyhf": 1,
        "selectlanguage": 1, "setdefaultlanguage": 1, "setotherlanguage": 1,
        "foreignlanguage": 2, // Non-English span should not be checked against UK English

        // Macro & LaTeX3 (xparse / expl3) declarations
        "newcommand": 2, "renewcommand": 2, "providecommand": 2, "DeclareRobustCommand": 2,
        "DeclareMathOperator": 2, "DeclarePairedDelimiter": 3,
        "NewDocumentCommand": 3, "RenewDocumentCommand": 3,
        "ProvideDocumentCommand": 3, "DeclareDocumentCommand": 3,
        "NewExpandableDocumentCommand": 3, "RenewExpandableDocumentCommand": 3,
        "ProvideExpandableDocumentCommand": 3, "DeclareExpandableDocumentCommand": 3,
        "NewDocumentEnvironment": 4, "RenewDocumentEnvironment": 4,
        "ProvideDocumentEnvironment": 4, "DeclareDocumentEnvironment": 4,
        "keys_define:nn": 2, "keys_set:nn": 2
    ]

    /// Standard LaTeX engines, document classes, CTAN package names, and TeX ecosystem keywords
    /// that are valid when referenced in technical or academic prose.
    public static let builtInTechnicalAllowlist: Set<String> = [
        // Engines, distributions & formats
        "latex", "latex2e", "latex3", "latexap", "tex", "xetex", "xelatex",
        "luatex", "lualatex", "pdftex", "pdflatex", "bibtex", "biblatex",
        "biber", "synctex", "tikz", "pgf", "pgfplots", "ctan", "tectonic",
        "miktex", "texlive", "mactex", "overleaf", "kpathsea", "web2c",
        "expl3", "xparse", "l3kernel", "l3packages", "l3keys", "l3keys2e",
        "l3int", "l3fp", "l3seq", "l3clist", "l3tl", "l3prop", "l3box", "l3coffins",
        // Common classes & packages
        "acmart", "ieeetran", "apa7", "beamer", "memoir", "koma",
        "fontspec", "unicode-math", "booktabs", "longtable", "tabularx", "tabulary", "multirow",
        "amsmath", "amssymb", "amsthm", "amsfonts", "mathtools", "bm", "empheq",
        "siunitx", "mhchem", "chemfig", "circuitikz",
        "cleveref", "hyperref", "nameref", "varioref", "url",
        "subcaption", "subfigure", "caption", "float", "wrapfig",
        "graphicx", "xcolor", "colortbl", "tikzcd", "forest",
        "geometry", "fancyhdr", "titlesec", "setspace", "enumitem", "multicol",
        "microtype", "csquotes", "babel", "polyglossia", "lineno",
        "listings", "minted", "fancyvrb", "verbatim", "pythontex", "pythonhighlight", "pyluatex",
        "algorithm2e", "algorithmicx", "algpseudocode", "tcolorbox",
        "natbib", "cite", "authoryear",
        "libertinus", "ebgaramond", "lmodern", "tgpagella", "tgtermes", "tgheros", "fira", "plex",
        // Scholarly identifiers & file formats
        "arxiv", "crossref", "orcid", "isbn", "issn", "doi", "utf", "pdf", "eps", "svg", "png", "jpg"
    ]

    /// Explicit US → UK English orthography dictionary for British English (`en_GB`).
    /// Note: Words where British English shares the stem (e.g., `humorous`, `defensive`) are intentionally excluded.
    public static let usToUkOrthographyMap: [String: String] = [
        // -our vs -or
        "color": "colour", "colors": "colours", "colored": "coloured", "coloring": "colouring",
        "colorful": "colourful", "colorless": "colourless",
        "behavior": "behaviour", "behaviors": "behaviours", "behavioral": "behavioural",
        "favor": "favour", "favors": "favours", "favored": "favoured", "favoring": "favouring",
        "favorable": "favourable", "favorably": "favourably", "favorite": "favourite", "favorites": "favourites",
        "honor": "honour", "honors": "honours", "honored": "honoured", "honoring": "honouring",
        "honorable": "honourable", "honorably": "honourably",
        "labor": "labour", "labors": "labours", "labored": "laboured", "laboring": "labouring",
        "neighbor": "neighbour", "neighbors": "neighbours", "neighboring": "neighbouring", "neighborhood": "neighbourhood",
        "neighborhoods": "neighbourhoods",
        "rumor": "rumour", "rumors": "rumours", "rumored": "rumoured",
        "humor": "humour", "humors": "humours", "humored": "humoured",
        "vapor": "vapour", "vapors": "vapours",
        "flavor": "flavour", "flavors": "flavours", "flavored": "flavoured", "flavoring": "flavouring",
        "harbor": "harbour", "harbors": "harbours", "harbored": "harboured", "harboring": "harbouring",
        "vigor": "vigour",
        "endeavor": "endeavour", "endeavors": "endeavours", "endeavored": "endeavoured", "endeavoring": "endeavouring",
        "odor": "odour", "odors": "odours", "odorless": "odourless",
        "tumor": "tumour", "tumors": "tumours",
        "armor": "armour", "armored": "armoured",
        "candor": "candour", "splendor": "splendour", "rigor": "rigour", "rigors": "rigours",

        // -re vs -er
        "center": "centre", "centers": "centres", "centered": "centred", "centering": "centring",
        "theater": "theatre", "theaters": "theatres",
        "meter": "metre", "meters": "metres", "kilometer": "kilometre", "kilometers": "kilometres",
        "centimeter": "centimetre", "centimeters": "centimetres", "millimeter": "millimetre", "millimeters": "millimetres",
        "liter": "litre", "liters": "litres", "milliliter": "millilitre", "milliliters": "millilitres",
        "fiber": "fibre", "fibers": "fibres",
        "caliber": "calibre", "somber": "sombre", "specter": "spectre", "luster": "lustre",
        "maneuver": "manoeuvre", "maneuvers": "manoeuvres", "maneuvered": "manoeuvred", "maneuvering": "manoeuvring",

        // -yse vs -yze
        "analyze": "analyse", "analyzes": "analyses", "analyzed": "analysed", "analyzing": "analysing",
        "analyzer": "analyser", "analyzers": "analysers",
        "paralyze": "paralyse", "paralyzes": "paralyses", "paralyzed": "paralysed", "paralyzing": "paralysing",
        "catalyze": "catalyse", "catalyzes": "catalyses", "catalyzed": "catalysed", "catalyzing": "catalysing",

        // -ce vs -se
        "defense": "defence", "defenses": "defences",
        "offense": "offence", "offenses": "offences",
        "pretense": "pretence", "pretenses": "pretences",

        // -ogue vs -og
        "catalog": "catalogue", "catalogs": "catalogues", "cataloged": "catalogued", "cataloging": "cataloguing",
        "dialog": "dialogue", "dialogs": "dialogues",
        "monolog": "monologue", "monologs": "monologues",
        "analog": "analogue", "analogs": "analogues",
        "prolog": "prologue", "epilog": "epilogue",

        // Doubled L & single-L UK forms
        "modeling": "modelling", "modeled": "modelled", "modeler": "modeller", "modelers": "modellers",
        "traveling": "travelling", "traveled": "travelled", "traveler": "traveller", "travelers": "travellers",
        "labeling": "labelling", "labeled": "labelled",
        "canceling": "cancelling", "canceled": "cancelled",
        "signaling": "signalling", "signaled": "signalled",
        "leveling": "levelling", "leveled": "levelled",
        "counseling": "counselling", "counseled": "counselled", "counselor": "counsellor", "counselors": "counsellors",
        "marveled": "marvelled", "marveling": "marvelling", "marvelous": "marvellous",
        "fueled": "fuelled", "fueling": "fuelling",
        "equaled": "equalled", "equaling": "equalling",
        "fulfill": "fulfil", "fulfills": "fulfils", "fulfillment": "fulfilment",
        "enroll": "enrol", "enrolls": "enrols", "enrollment": "enrolment", "enrollments": "enrolments",
        "skillful": "skilful", "willful": "wilful", "instill": "instil", "distill": "distil",

        // Distinct UK lexical spellings
        "gray": "grey", "grays": "greys", "grayish": "greyish",
        "artifact": "artefact", "artifacts": "artefacts",
        "aluminum": "aluminium",
        "skeptic": "sceptic", "skeptics": "sceptics", "skeptical": "sceptical", "skepticism": "scepticism",
        "jewelry": "jewellery",
        "acknowledgment": "acknowledgement", "acknowledgments": "acknowledgements",
        "aging": "ageing",
        "plow": "plough", "plows": "ploughs", "plowed": "ploughed", "plowing": "ploughing",
        "programed": "programmed", "programing": "programming",
        "checkered": "chequered",
        "encyclopedia": "encyclopaedia",
        "anemia": "anaemia", "anesthesia": "anaesthesia", "pediatric": "paediatric", "pediatrics": "paediatrics"
    ]

    /// Reverse UK→US orthography map derived once from `usToUkOrthographyMap` for `en_US` American English mode.
    private static let ukToUsOrthographyMap: [String: String] = {
        var reversed: [String: String] = [:]
        reversed.reserveCapacity(usToUkOrthographyMap.count)
        for key in usToUkOrthographyMap.keys.sorted() {
            if let ukVal = usToUkOrthographyMap[key], reversed[ukVal] == nil {
                reversed[ukVal] = key
            }
        }
        return reversed
    }()

    private static let magicSpellCheckRegex = try? NSRegularExpression(
        pattern: #"^\s*%\s*!tex\s+spellcheck\s*=\s*([A-Za-z0-9_\-]+)"#,
        options: [.caseInsensitive]
    )

    public enum MagicSpellCheckDirective: Equatable, Sendable {
        case language(SpellCheckLanguage)
        case disabled
    }

    /// Detects `% !TEX spellcheck = <lang|none>` within the leading 25 lines of a LaTeX source file.
    public static func detectMagicDirective(in source: String) -> MagicSpellCheckDirective? {
        guard source.contains("%"), let regex = magicSpellCheckRegex else { return nil }
        var lineCount = 0
        var lineStart = source.startIndex
        while lineStart < source.endIndex && lineCount < 25 {
            let lineEnd = source[lineStart...].firstIndex(of: "\n") ?? source.endIndex
            let line = String(source[lineStart..<lineEnd])
            lineCount += 1
            if line.contains("%") && (line.contains("!") || line.contains("spellcheck") || line.contains("SPELLCHECK")) {
                let nsLine = line as NSString
                if let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)),
                   match.numberOfRanges >= 2 {
                    let token = nsLine.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    let lowered = token.lowercased()
                    if lowered == "none" || lowered == "off" || lowered == "false" || lowered == "disable" || lowered == "disabled" {
                        return .disabled
                    }
                    if let resolved = SpellCheckLanguage.resolveMagicDirectiveToken(token) {
                        return .language(resolved)
                    }
                }
            }
            if lineEnd == source.endIndex { break }
            lineStart = source.index(after: lineEnd)
        }
        return nil
    }

    public static func scan(
        source: String,
        language: SpellCheckLanguage = .ukEnglish,
        ignoredWords: Set<String> = [],
        learnedWords: Set<String> = [],
        maxIssues: Int = 250
    ) -> [SpellingIssue] {
        guard !source.isEmpty else { return [] }

        let masked = maskedProseString(from: source)
        let nsSource = source as NSString
        let totalLength = nsSource.length
        guard totalLength > 0 else { return [] }

        let lineStarts = computeLineStartOffsets(nsSource)
        let normalizedAllowed = builtInTechnicalAllowlist
            .union(ignoredWords.map { $0.lowercased() })
            .union(learnedWords.map { $0.lowercased() })

        let resolvedLanguage = resolveAvailableCheckerLanguage(for: language)

        var issuesByLocation: [Int: SpellingIssue] = [:]
        var searchStart = 0

        // 1. Primary pass: macOS NSSpellChecker pinned explicitly to the selected dictionary (`en_GB`, `en_US`, `de_DE`, etc.)
        //    Fast-collects misspelled ranges under `spellCheckerLock`, while serving expensive
        //    `AppleSpell` XPC `guesses(...)` calls from `cachedGuessesByLangWord` in O(1) RAM!
        while searchStart < totalLength && issuesByLocation.count < maxIssues {
            let misspelledRange: NSRange = {
                spellCheckerLock.lock()
                defer { spellCheckerLock.unlock() }
                return NSSpellChecker.shared.checkSpelling(
                    of: masked,
                    startingAt: searchStart,
                    language: resolvedLanguage,
                    wrap: false,
                    inSpellDocumentWithTag: 0,
                    wordCount: nil
                )
            }()
            guard misspelledRange.location != NSNotFound, misspelledRange.length > 0 else {
                break
            }
            let nextStart = misspelledRange.location + misspelledRange.length
            guard nextStart > searchStart else { break }
            searchStart = nextStart

            guard misspelledRange.location + misspelledRange.length <= totalLength else {
                break
            }

            let word = nsSource.substring(with: misspelledRange)
            let lowered = word.lowercased()
            if word.count <= 1 ||
               normalizedAllowed.contains(lowered) ||
               word.rangeOfCharacter(from: .decimalDigits) != nil ||
               word.contains("_") {
                continue
            }

            // Respect system-learned words unless it violates explicit dialect orthography (US word in UK mode, or UK word in US mode)
            let isExplicitDialectMismatch =
                (language.prefersBritishOrthography && usToUkOrthographyMap[lowered] != nil) ||
                (language.prefersAmericanOrthography && ukToUsOrthographyMap[lowered] != nil)
            if !isExplicitDialectMismatch && isSystemLearnedWordCached(word) {
                continue
            }

            let rawGuesses = cachedOrFetchGuesses(
                word: word,
                wordRange: misspelledRange,
                inMaskedText: masked,
                resolvedLanguage: resolvedLanguage
            )

            let rankedSuggestions = prioritizeSuggestions(
                for: word,
                rawGuesses: rawGuesses,
                language: language
            )

            let lineNumber = lineNumberForUTF16Offset(misspelledRange.location, lineStarts: lineStarts)
            issuesByLocation[misspelledRange.location] = SpellingIssue(
                id: "\(misspelledRange.location)-\(misspelledRange.length)-\(word)",
                word: word,
                line: lineNumber,
                nsRange: misspelledRange,
                suggestions: Array(rankedSuggestions.prefix(5)),
                language: language
            )
        }

        // 2. Deterministic dialect orthography pass:
        //    - British/Australian mode (`en_GB`, `en_AU`) catches US-only spellings (`color` → `colour`)
        //    - American mode (`en_US`) catches UK-only spellings (`colour` → `color`)
        let activeDialectMap: [String: String]? = {
            if language.prefersBritishOrthography {
                return usToUkOrthographyMap
            } else if language.prefersAmericanOrthography {
                return ukToUsOrthographyMap
            }
            return nil
        }()

        if let dialectMap = activeDialectMap,
           issuesByLocation.count < maxIssues,
           let wordRegex = ukWordScanRegex {
            let fullRange = NSRange(location: 0, length: (masked as NSString).length)
            wordRegex.enumerateMatches(in: masked, options: [], range: fullRange) { match, _, stop in
                guard let range = match?.range,
                      range.location != NSNotFound,
                      range.location + range.length <= totalLength else { return }
                if issuesByLocation[range.location] != nil {
                    return
                }
                let word = nsSource.substring(with: range)
                let lowered = word.lowercased()
                guard !normalizedAllowed.contains(lowered),
                      let targetBase = dialectMap[lowered] else {
                    return
                }

                let casedReplacement = matchCase(of: word, onto: targetBase)
                let lineNumber = lineNumberForUTF16Offset(range.location, lineStarts: lineStarts)
                issuesByLocation[range.location] = SpellingIssue(
                    id: "\(range.location)-\(range.length)-\(word)",
                    word: word,
                    line: lineNumber,
                    nsRange: range,
                    suggestions: [casedReplacement],
                    language: language
                )
                if issuesByLocation.count >= maxIssues {
                    stop.pointee = true
                }
            }
        }

        return issuesByLocation.values.sorted { $0.nsRange.location < $1.nsRange.location }
    }

    /// Ranks dialect-preferred orthographic suggestions first (`color` → `colour` in UK mode, `colour` → `color` in US mode).
    public static func prioritizeSuggestions(
        for word: String,
        rawGuesses: [String],
        language: SpellCheckLanguage = .ukEnglish
    ) -> [String] {
        guard language.prefersBritishOrthography || language.prefersAmericanOrthography else {
            return rawGuesses
        }

        var ordered: [String] = []
        let lowered = word.lowercased()

        if language.prefersBritishOrthography {
            if let ukEquivalent = usToUkOrthographyMap[lowered] {
                ordered.append(matchCase(of: word, onto: ukEquivalent))
            } else if let iseCandidate = iseVariantIfApplicable(for: lowered) {
                ordered.append(matchCase(of: word, onto: iseCandidate))
            }
        } else if language.prefersAmericanOrthography {
            if let usEquivalent = ukToUsOrthographyMap[lowered] {
                ordered.append(matchCase(of: word, onto: usEquivalent))
            } else if let izeCandidate = izeVariantIfApplicable(for: lowered) {
                ordered.append(matchCase(of: word, onto: izeCandidate))
            }
        }

        for guess in rawGuesses {
            if !ordered.contains(where: { $0.caseInsensitiveCompare(guess) == .orderedSame }) {
                ordered.append(guess)
            }
        }
        return ordered
    }

    /// Applies the capitalisation pattern of `original` onto `replacement` (`Color` → `Colour`, `COLOR` → `COLOUR`).
    public static func matchCase(of original: String, onto replacement: String) -> String {
        guard !original.isEmpty, !replacement.isEmpty else { return replacement }
        if original == original.uppercased() && original != original.lowercased() {
            return replacement.uppercased()
        }
        if let firstOrig = original.first,
           firstOrig.isUppercase,
           original.dropFirst() == original.dropFirst().lowercased() {
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        }
        return replacement
    }

    /// Produces a string of identical UTF-16 length where non-prose regions (preamble, comments,
    /// math, expl3/makeatletter blocks, verbatim/code environments, LaTeX commands, non-prose
    /// command/environment arguments, accented TeX words, and TeX punctuation ligatures)
    /// are replaced 1-for-1 with spaces so `NSRange` offsets remain exact.
    public static func maskedProseString(from source: String) -> String {
        let nsSource = source as NSString
        let length = nsSource.length
        guard length > 0 else { return source }

        var codeUnits = [UInt16](repeating: 0, count: length)
        nsSource.getCharacters(&codeUnits, range: NSRange(location: 0, length: length))

        let newline: UInt16 = 0x000A
        let space: UInt16 = 0x0020

        func maskRange(_ range: NSRange) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            let start = max(0, range.location)
            let end = min(length, range.location + range.length)
            guard start < end else { return }
            for idx in start..<end where codeUnits[idx] != newline {
                codeUnits[idx] = space
            }
        }

        func maskRegex(_ regex: NSRegularExpression?) {
            guard let regex else { return }
            for match in regex.matches(in: source, range: NSRange(location: 0, length: length)) {
                maskRange(match.range)
            }
        }

        // 1. Mask trailing scratch text after \end{document}, % comments, and programming blocks first
        //    so commented-out preamble lines (e.g. `%\title{old draft}`) are never treated as active prose.
        let endDocRange = nsSource.range(of: "\\end{document}")
        if endDocRange.location != NSNotFound {
            maskRange(NSRange(location: endDocRange.location, length: length - endDocRange.location))
        }

        // 2. Mask % comments
        maskRegex(commentMaskRegex)

        // 3. Mask \ExplSyntaxOn ... \ExplSyntaxOff and \makeatletter ... \makeatother blocks
        maskRegex(expl3BlockRegex)
        maskRegex(makeatletterBlockRegex)

        // 4. Mask non-prose preamble declarations before \begin{document} while preserving free-text
        //    prose controls in the preamble (`\title{...}`, `\subtitle{...}`, `\thanks{...}`, `\keywords{...}`,
        //    `\begin{abstract}...\end{abstract}`, running headers/footers, etc.).
        let beginDocRange = nsSource.range(of: "\\begin{document}")
        if beginDocRange.location != NSNotFound {
            maskPreamblePreservingProseControls(
                codeUnits: &codeUnits,
                preambleLength: beginDocRange.location,
                beginDocEnd: beginDocRange.location + beginDocRange.length
            )
        }

        // 5. Mask math, code, verbatim, chemistry, and TikZ/PGF environments
        maskRegex(excludedEnvironmentsRegex)

        // 5b. Mask display & inline math + delimited verbatim/inline-listing spans
        maskRegex(displayDollarMathRegex)
        maskRegex(displayBracketMathRegex)
        maskRegex(inlineParenMathRegex)
        maskRegex(inlineDollarMathRegex)
        maskRegex(verbMaskRegex)
        maskRegex(lstinlineMaskRegex)
        maskRegex(mintinlineMaskRegex)

        // 6. Mask URLs and email addresses (e.g. inside \author blocks)
        maskRegex(urlMaskRegex)
        maskRegex(emailMaskRegex)

        // 7. Mask TeX-accented words (e.g. Schr\"{o}dinger, Erd\H{o}s, na\"{i}ve, fa\c{c}ade, Poincar\'{e}, \ae, \oe, \ss)
        // before command stripping so accent macros do not slice a single word into false-positive fragments.
        maskRegex(accentedWordMidRegex)
        maskRegex(accentedWordStartRegex)

        // 8. Mask \let\cmdA\cmdB and \def/\edef/\gdef/\xdef macro definitions
        maskRegex(letAliasMaskRegex)

        // 9. Brace- & bracket-balanced pass over all LaTeX commands and \begin{...} / \end{...} headers:
        //    - Masks every \command token (expl3 `:`, `_`, `@`, `*`) and attached `[...]` option blocks (even with nested `{...}`).
        //    - Masks environment spec arguments (e.g. `\begin{tabular}{@{}lcc@{}}`, `\begin{minipage}[t]{0.48\textwidth}`).
        //    - Masks exact non-prose mandatory `{...}` argument counts per `nonProseCommandArgCounts` while leaving
        //      prose arguments (e.g. `\section{Prose}`, `\textbf{Prose}`, `\textcolor{gray}{Prose}`, `\multicolumn{2}{c}{Prose}`) intact.
        maskBalancedLaTeXCommands(codeUnits: &codeUnits, length: length)

        // 10. Mask macro parameter tokens (#1, ##1), non-letter TeX spacing/escapes (\\, \\[4pt], \,, \;, \&, \_),
        //     LaTeX smart quotes (`` and ''), non-breaking ties (~), and dashes (--- / --).
        maskRegex(macroParamMaskRegex)
        maskRegex(lineBreakCmdMaskRegex)
        maskRegex(escapeCharMaskRegex)
        maskRegex(punctuationLigatureMaskRegex)

        return String(utf16CodeUnits: codeUnits, count: length)
    }

    // MARK: - Balanced LaTeX Command & Argument Scanner

    private static func maskBalancedLaTeXCommands(
        codeUnits: inout [UInt16],
        length: Int
    ) {
        let backslash: UInt16 = 0x005C // \
        let star: UInt16 = 0x002A      // *
        let lBracket: UInt16 = 0x005B  // [
        let rBracket: UInt16 = 0x005D  // ]
        let lBrace: UInt16 = 0x007B    // {
        let rBrace: UInt16 = 0x007D    // }
        let lParen: UInt16 = 0x0028    // (
        let rParen: UInt16 = 0x0029    // )
        let newline: UInt16 = 0x000A
        let space: UInt16 = 0x0020

        func maskSpan(_ start: Int, _ end: Int) {
            let lo = max(0, start)
            let hi = min(length, end)
            guard lo < hi else { return }
            for idx in lo..<hi where codeUnits[idx] != newline {
                codeUnits[idx] = space
            }
        }

        func isCommandChar(_ u: UInt16) -> Bool {
            (u >= 0x41 && u <= 0x5A) || // A-Z
            (u >= 0x61 && u <= 0x7A) || // a-z
            u == 0x40 ||                // @
            u == 0x5F ||                // _
            u == 0x3A                   // :
        }

        func isInlineWhitespace(_ u: UInt16) -> Bool {
            u == 0x20 || u == 0x09
        }

        func skipWhitespace(from idx: Int, allowSingleNewline: Bool) -> Int {
            var p = idx
            var sawNewline = false
            while p < length {
                let u = codeUnits[p]
                if isInlineWhitespace(u) || u == 0x0D {
                    p += 1
                } else if u == newline && allowSingleNewline && !sawNewline {
                    sawNewline = true
                    p += 1
                } else {
                    break
                }
            }
            return p
        }

        /// Scans a balanced `[...]` group (handling nested `{...}` inside `[...]`, e.g. `[color={teal!75!black}]`).
        func scanBalancedBrackets(from openIdx: Int) -> Int? {
            guard openIdx < length, codeUnits[openIdx] == lBracket else { return nil }
            var p = openIdx + 1
            var bracketDepth = 1
            var braceDepth = 0
            while p < length {
                let u = codeUnits[p]
                if u == backslash {
                    if p + 1 < length && codeUnits[p + 1] != newline {
                        p += 2
                        continue
                    }
                }
                if u == lBrace {
                    braceDepth += 1
                } else if u == rBrace {
                    braceDepth = max(0, braceDepth - 1)
                } else if braceDepth == 0 {
                    if u == lBracket {
                        bracketDepth += 1
                    } else if u == rBracket {
                        bracketDepth -= 1
                        if bracketDepth == 0 {
                            return p + 1
                        }
                    }
                }
                p += 1
            }
            return nil
        }

        /// Scans a balanced `{...}` group. If unclosed while the user is mid-typing, falls back to end-of-line
        /// so an unclosed `{` never masks the remainder of the manuscript.
        func scanBalancedBraces(from openIdx: Int) -> (end: Int, text: String) {
            var p = openIdx + 1
            var depth = 1
            var firstLineEnd: Int? = nil
            while p < length {
                let u = codeUnits[p]
                if u == newline && firstLineEnd == nil {
                    firstLineEnd = p
                }
                if u == backslash {
                    if p + 1 < length && codeUnits[p + 1] != newline {
                        p += 2
                        continue
                    }
                }
                if u == lBrace {
                    depth += 1
                } else if u == rBrace {
                    depth -= 1
                    if depth == 0 {
                        let innerLen = max(0, p - (openIdx + 1))
                        let inner = innerLen > 0
                            ? String(utf16CodeUnits: Array(codeUnits[(openIdx + 1)..<p]), count: innerLen)
                            : ""
                        return (p + 1, inner)
                    }
                }
                p += 1
            }
            let fallbackEnd = firstLineEnd ?? length
            return (fallbackEnd, "")
        }

        /// Masks a `[...]` bracket span, preserving any `title={...}`, `subtitle={...}`, or `caption={...}`
        /// free-text prose values embedded inside key-value option lists.
        func maskOptionBracketPreservingProseKeys(openIdx: Int, closeEndIdx: Int) {
            // Check for `title={...}`, `subtitle={...}`, or `caption={...}` inside `[openIdx+1 ..< closeEndIdx-1]`
            let innerLen = max(0, (closeEndIdx - 1) - (openIdx + 1))
            guard innerLen > 0 else {
                maskSpan(openIdx, closeEndIdx)
                return
            }
            let slice = String(
                utf16CodeUnits: Array(codeUnits[(openIdx + 1)..<(closeEndIdx - 1)]),
                count: innerLen
            )
            guard let keyRegex = try? NSRegularExpression(
                pattern: #"(?:^|[,\s])(?:title|subtitle|caption)\s*=\s*\{"#
            ) else {
                maskSpan(openIdx, closeEndIdx)
                return
            }
            let matches = keyRegex.matches(in: slice, range: NSRange(location: 0, length: (slice as NSString).length))
            guard !matches.isEmpty else {
                maskSpan(openIdx, closeEndIdx)
                return
            }

            var keptRanges: [(Int, Int)] = []
            for m in matches {
                let braceOpenInDoc = (openIdx + 1) + NSMaxRange(m.range) - 1
                if braceOpenInDoc < closeEndIdx && codeUnits[braceOpenInDoc] == lBrace {
                    let (afterBrace, _) = scanBalancedBraces(from: braceOpenInDoc)
                    if afterBrace <= closeEndIdx && afterBrace > braceOpenInDoc + 2 {
                        keptRanges.append((braceOpenInDoc + 1, afterBrace - 1))
                    }
                }
            }
            guard !keptRanges.isEmpty else {
                maskSpan(openIdx, closeEndIdx)
                return
            }

            var pos = openIdx
            for (keepStart, keepEnd) in keptRanges {
                if pos < keepStart {
                    maskSpan(pos, keepStart)
                }
                pos = max(pos, keepEnd)
            }
            if pos < closeEndIdx {
                maskSpan(pos, closeEndIdx)
            }
        }

        /// Consumes any sequence of `[...]` optional arguments attached at `startIdx`.
        /// Returns `(nextCursor, hasEmbeddedUnmaskedProse)`.
        func consumeAttachedOptionalBrackets(
            from startIdx: Int,
            treatWholeBracketAsProse: Bool = false
        ) -> (cursor: Int, hadUnmaskedProse: Bool) {
            var cursor = startIdx
            var hadProse = false
            while true {
                let ws = skipWhitespace(from: cursor, allowSingleNewline: false)
                guard ws < length, codeUnits[ws] == lBracket,
                      let afterBracket = scanBalancedBrackets(from: ws) else {
                    break
                }
                if treatWholeBracketAsProse {
                    // Only mask `[` and `]`, leaving inner free text (and any nested \commands) for the main loop
                    maskSpan(ws, ws + 1)
                    maskSpan(afterBracket - 1, afterBracket)
                    hadProse = true
                } else {
                    let beforeSnapshot = Array(codeUnits[ws..<afterBracket])
                    maskOptionBracketPreservingProseKeys(openIdx: ws, closeEndIdx: afterBracket)
                    // Check if any non-space characters were intentionally preserved inside `title={...}` / `caption={...}`
                    for idx in ws..<afterBracket where codeUnits[idx] != space && codeUnits[idx] != newline && beforeSnapshot[idx - ws] == codeUnits[idx] {
                        hadProse = true
                        break
                    }
                }
                cursor = afterBracket
            }
            return (cursor, hadProse)
        }

        var i = 0
        while i < length {
            guard codeUnits[i] == backslash else {
                i += 1
                continue
            }
            // Skip `\\` line-break sequences (handled in step 10)
            if i + 1 < length && codeUnits[i + 1] == backslash {
                i += 2
                continue
            }
            guard i + 1 < length, isCommandChar(codeUnits[i + 1]) else {
                i += 1
                continue
            }

            let cmdStart = i
            var cmdEnd = i + 1
            while cmdEnd < length && isCommandChar(codeUnits[cmdEnd]) {
                cmdEnd += 1
            }
            let cmdName = String(
                utf16CodeUnits: Array(codeUnits[(cmdStart + 1)..<cmdEnd]),
                count: cmdEnd - (cmdStart + 1)
            )
            if cmdEnd < length && codeUnits[cmdEnd] == star {
                cmdEnd += 1
            }

            // Mask the `\command` (and optional `*`) token itself
            maskSpan(cmdStart, cmdEnd)
            var cursor = cmdEnd

            // Special handling for `\cmidrule(lr){2-4}` parenthesised trim specifier
            if cmdName == "cmidrule" {
                let ws = skipWhitespace(from: cursor, allowSingleNewline: false)
                if ws < length && codeUnits[ws] == lParen {
                    var p = ws + 1
                    while p < length && codeUnits[p] != rParen && codeUnits[p] != newline {
                        p += 1
                    }
                    if p < length && codeUnits[p] == rParen {
                        maskSpan(ws, p + 1)
                        cursor = p + 1
                    }
                }
            }

            // Mask attached `[...]` optional arguments (preserving prose on `\title[...]`, `\section[...]`, `\caption[...]`, etc.)
            let isProseBracketCmd = proseOptionalBracketCommands.contains(cmdName)
            let optOutcome = consumeAttachedOptionalBrackets(
                from: cursor,
                treatWholeBracketAsProse: isProseBracketCmd
            )
            let afterInitialBrackets = optOutcome.cursor

            // Handle `\begin{env}` and `\end{env}` + environment specification arguments
            if cmdName == "begin" || cmdName == "end" {
                let ws = skipWhitespace(from: afterInitialBrackets, allowSingleNewline: false)
                if ws < length && codeUnits[ws] == lBrace {
                    let (afterEnv, envNameRaw) = scanBalancedBraces(from: ws)
                    maskSpan(ws, afterEnv)
                    cursor = afterEnv
                    let envName = envNameRaw.trimmingCharacters(in: .whitespacesAndNewlines)

                    if cmdName == "begin" {
                        let extraArgs = twoSpecArgEnvironments.contains(envName)
                            ? 2
                            : (oneSpecArgEnvironments.contains(envName) ? 1 : 0)

                        if extraArgs == 0 {
                            // Check if `\begin{theorem}[Main Theorem Title]` has a free-text heading in `[...]`
                            let bws = skipWhitespace(from: cursor, allowSingleNewline: false)
                            if bws < length, codeUnits[bws] == lBracket,
                               let afterB = scanBalancedBrackets(from: bws) {
                                let innerLen = max(0, (afterB - 1) - (bws + 1))
                                let rawOpt = innerLen > 0
                                    ? String(utf16CodeUnits: Array(codeUnits[(bws + 1)..<(afterB - 1)]), count: innerLen)
                                        .trimmingCharacters(in: .whitespacesAndNewlines)
                                    : ""
                                let isTechnicalOpt = rawOpt.isEmpty ||
                                    rawOpt.contains("=") ||
                                    nonProseEnvironmentBracketFlags.contains(rawOpt) ||
                                    rawOpt.split(separator: ",").allSatisfy {
                                        nonProseEnvironmentBracketFlags.contains($0.trimmingCharacters(in: .whitespaces))
                                    }
                                if isTechnicalOpt {
                                    maskOptionBracketPreservingProseKeys(openIdx: bws, closeEndIdx: afterB)
                                    i = afterEnv
                                    continue
                                } else {
                                    // Free-text theorem/callout optional title: mask only `[` and `]` so prose is spellchecked!
                                    maskSpan(bws, bws + 1)
                                    maskSpan(afterB - 1, afterB)
                                    i = afterEnv
                                    continue
                                }
                            }
                        } else {
                            cursor = consumeAttachedOptionalBrackets(from: cursor).cursor
                            for _ in 0..<extraArgs {
                                cursor = consumeAttachedOptionalBrackets(from: cursor).cursor
                                let argWS = skipWhitespace(from: cursor, allowSingleNewline: true)
                                guard argWS < length, codeUnits[argWS] == lBrace else { break }
                                let (afterArg, _) = scanBalancedBraces(from: argWS)
                                maskSpan(argWS, afterArg)
                                cursor = afterArg
                            }
                            cursor = consumeAttachedOptionalBrackets(from: cursor).cursor
                        }
                    }
                }
                i = max(cursor, cmdEnd)
                continue
            }

            // Handle `\def\foo...{body}` TeX primitives
            if cmdName == "def" || cmdName == "edef" || cmdName == "gdef" || cmdName == "xdef" {
                var p = skipWhitespace(from: afterInitialBrackets, allowSingleNewline: false)
                while p < length && codeUnits[p] != lBrace && codeUnits[p] != newline {
                    p += 1
                }
                if p < length && codeUnits[p] == lBrace {
                    let (afterBody, _) = scanBalancedBraces(from: p)
                    maskSpan(afterInitialBrackets, afterBody)
                    i = afterBody
                    continue
                }
            }

            // Mask configured non-prose mandatory `{...}` (or bare `\cmd` 1st-arg) arguments
            if let argCount = nonProseCommandArgCounts[cmdName], argCount > 0 {
                cursor = afterInitialBrackets
                for argIdx in 0..<argCount {
                    cursor = consumeAttachedOptionalBrackets(from: cursor).cursor
                    let argWS = skipWhitespace(from: cursor, allowSingleNewline: true)
                    guard argWS < length else { break }

                    if codeUnits[argWS] == lBrace {
                        let (afterBrace, _) = scanBalancedBraces(from: argWS)
                        maskSpan(argWS, afterBrace)
                        cursor = afterBrace
                    } else if argIdx == 0 && codeUnits[argWS] == backslash &&
                              argWS + 1 < length && isCommandChar(codeUnits[argWS + 1]) {
                        // Supports `\newcommand\mycmd[1]{...}`, `\setlength\parindent{0pt}`, `\newfontfamily\myfont{...}`
                        var bareEnd = argWS + 1
                        while bareEnd < length && isCommandChar(codeUnits[bareEnd]) {
                            bareEnd += 1
                        }
                        maskSpan(argWS, bareEnd)
                        cursor = bareEnd
                    } else {
                        break
                    }
                }
                cursor = consumeAttachedOptionalBrackets(from: cursor).cursor
                // For `\newtheorem{thm}{Theorm}[chapter]`, also mask any trailing `[within-counter]` after the display title `{...}`
                if cmdName == "newtheorem" {
                    let titleWS = skipWhitespace(from: cursor, allowSingleNewline: true)
                    if titleWS < length && codeUnits[titleWS] == lBrace {
                        let (afterTitle, _) = scanBalancedBraces(from: titleWS)
                        _ = consumeAttachedOptionalBrackets(from: afterTitle)
                    }
                }
                i = max(cursor, cmdEnd)
                continue
            }

            // For prose commands (e.g. `\title`, `\section`, `\textbf`, `\RenderCard`), if `[...]` had unmasked prose
            // (`\section[Short \textbf{Titl}]{Full}` or `title={...}`), advance from `cmdEnd` so nested `\commands` inside `[...]` get masked too!
            if optOutcome.hadUnmaskedProse {
                i = cmdEnd
            } else {
                i = max(afterInitialBrackets, cmdEnd)
            }
        }
    }

    /// Masks non-prose preamble declarations before `\begin{document}` while preserving free-text prose controls
    /// such as `\title{...}`, `\subtitle{...}`, `\thanks{...}`, `\keywords{...}`, `\begin{abstract}...\end{abstract}`,
    /// `\newtheorem{id}{Heading}`, and running headers/footers so they are spellchecked just like body prose.
    private static func maskPreamblePreservingProseControls(
        codeUnits: inout [UInt16],
        preambleLength: Int,
        beginDocEnd: Int
    ) {
        let backslash: UInt16 = 0x005C
        let star: UInt16 = 0x002A
        let lBracket: UInt16 = 0x005B
        let rBracket: UInt16 = 0x005D
        let lBrace: UInt16 = 0x007B
        let rBrace: UInt16 = 0x007D
        let newline: UInt16 = 0x000A
        let space: UInt16 = 0x0020

        func isCmdChar(_ u: UInt16) -> Bool {
            (u >= 0x41 && u <= 0x5A) || (u >= 0x61 && u <= 0x7A) || u == 0x40 || u == 0x5F || u == 0x3A
        }

        func skipWS(_ idx: Int) -> Int {
            var p = idx
            var sawNL = false
            while p < preambleLength {
                let u = codeUnits[p]
                if u == 0x20 || u == 0x09 || u == 0x0D {
                    p += 1
                } else if u == newline && !sawNL {
                    sawNL = true
                    p += 1
                } else {
                    break
                }
            }
            return p
        }

        func scanBrackets(_ openIdx: Int) -> Int? {
            guard openIdx < preambleLength, codeUnits[openIdx] == lBracket else { return nil }
            var p = openIdx + 1
            var bDepth = 1
            var cDepth = 0
            while p < preambleLength {
                let u = codeUnits[p]
                if u == backslash && p + 1 < preambleLength && codeUnits[p + 1] != newline {
                    p += 2
                    continue
                }
                if u == lBrace { cDepth += 1 }
                else if u == rBrace { cDepth = max(0, cDepth - 1) }
                else if cDepth == 0 {
                    if u == lBracket { bDepth += 1 }
                    else if u == rBracket {
                        bDepth -= 1
                        if bDepth == 0 { return p + 1 }
                    }
                }
                p += 1
            }
            return nil
        }

        func scanBraces(_ openIdx: Int) -> (end: Int, text: String) {
            var p = openIdx + 1
            var depth = 1
            var firstNL: Int? = nil
            while p < preambleLength {
                let u = codeUnits[p]
                if u == newline && firstNL == nil { firstNL = p }
                if u == backslash && p + 1 < preambleLength && codeUnits[p + 1] != newline {
                    p += 2
                    continue
                }
                if u == lBrace { depth += 1 }
                else if u == rBrace {
                    depth -= 1
                    if depth == 0 {
                        let innerLen = max(0, p - (openIdx + 1))
                        let inner = innerLen > 0
                            ? String(utf16CodeUnits: Array(codeUnits[(openIdx + 1)..<p]), count: innerLen)
                            : ""
                        return (p + 1, inner)
                    }
                }
                p += 1
            }
            return (firstNL ?? preambleLength, "")
        }

        var keepMask = [Bool](repeating: false, count: beginDocEnd)
        func markKeep(_ start: Int, _ end: Int) {
            let lo = max(0, start)
            let hi = min(preambleLength, end)
            guard lo < hi else { return }
            for idx in lo..<hi {
                keepMask[idx] = true
            }
        }

        var i = 0
        while i < preambleLength {
            guard codeUnits[i] == backslash, i + 1 < preambleLength else {
                i += 1
                continue
            }
            if codeUnits[i + 1] == backslash {
                i += 2
                continue
            }
            guard isCmdChar(codeUnits[i + 1]) else {
                i += 1
                continue
            }

            let cmdStart = i
            var cmdEnd = i + 1
            while cmdEnd < preambleLength && isCmdChar(codeUnits[cmdEnd]) {
                cmdEnd += 1
            }
            let cmdName = String(
                utf16CodeUnits: Array(codeUnits[(cmdStart + 1)..<cmdEnd]),
                count: cmdEnd - (cmdStart + 1)
            )
            if cmdEnd < preambleLength && codeUnits[cmdEnd] == star {
                cmdEnd += 1
            }

            // Skip macro definitions in preamble (`\newcommand{\titlehelper}{...}`, `\def\foo{...}`) so prose controls inside macro bodies stay masked!
            if nonProseCommandArgCounts[cmdName] != nil && cmdName != "newtheorem" {
                var c = cmdEnd
                let argCount = nonProseCommandArgCounts[cmdName] ?? 0
                for argIdx in 0..<argCount {
                    while true {
                        let ws = skipWS(c)
                        guard ws < preambleLength, codeUnits[ws] == lBracket, let ab = scanBrackets(ws) else { break }
                        c = ab
                    }
                    let ws = skipWS(c)
                    guard ws < preambleLength else { break }
                    if codeUnits[ws] == lBrace {
                        c = scanBraces(ws).end
                    } else if argIdx == 0 && codeUnits[ws] == backslash && ws + 1 < preambleLength && isCmdChar(codeUnits[ws + 1]) {
                        var be = ws + 1
                        while be < preambleLength && isCmdChar(codeUnits[be]) { be += 1 }
                        c = be
                    } else {
                        break
                    }
                }
                i = max(c, cmdEnd)
                continue
            }

            // Keep `\begin{abstract} ... \end{abstract}` in preamble (e.g. `acmart` manuscripts)
            if cmdName == "begin" {
                let ws = skipWS(cmdEnd)
                if ws < preambleLength && codeUnits[ws] == lBrace {
                    let (afterEnv, envRaw) = scanBraces(ws)
                    let envName = envRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if envName == "abstract" {
                        let preSlice = String(utf16CodeUnits: Array(codeUnits[afterEnv..<preambleLength]), count: preambleLength - afterEnv) as NSString
                        let closeRel = preSlice.range(of: "\\end{abstract}")
                        if closeRel.location != NSNotFound {
                            let absCloseStart = afterEnv + closeRel.location
                            markKeep(afterEnv, absCloseStart)
                            i = absCloseStart + closeRel.length
                            continue
                        }
                    }
                }
            }

            // Keep printed theorem heading in `\newtheorem{thm}[shared]{Theorem Heading}[within]`
            if cmdName == "newtheorem" {
                var c = cmdEnd
                let ws1 = skipWS(c)
                if ws1 < preambleLength && codeUnits[ws1] == lBrace {
                    c = scanBraces(ws1).end
                    let wsOpt = skipWS(c)
                    if wsOpt < preambleLength, codeUnits[wsOpt] == lBracket, let ab = scanBrackets(wsOpt) {
                        c = ab
                    }
                    let ws2 = skipWS(c)
                    if ws2 < preambleLength && codeUnits[ws2] == lBrace {
                        let (afterHeading, _) = scanBraces(ws2)
                        let keepEnd = (afterHeading > ws2 && codeUnits[afterHeading - 1] == rBrace)
                            ? afterHeading - 1
                            : afterHeading
                        if keepEnd > ws2 + 1 {
                            markKeep(ws2 + 1, keepEnd)
                        }
                        i = afterHeading
                        continue
                    }
                }
            }

            // Keep preamble free-text prose controls (`\title[short]{Full Title}`, `\subtitle{...}`, `\thanks{...}`, `\keywords{...}`, etc.)
            if preambleProseCommands.contains(cmdName) {
                var c = cmdEnd
                let keepOptBracket = proseOptionalBracketCommands.contains(cmdName)
                while true {
                    let ws = skipWS(c)
                    guard ws < preambleLength, codeUnits[ws] == lBracket, let ab = scanBrackets(ws) else { break }
                    if keepOptBracket && ab > ws + 2 {
                        markKeep(ws + 1, ab - 1)
                    }
                    c = ab
                }
                let braceWS = skipWS(c)
                if braceWS < preambleLength && codeUnits[braceWS] == lBrace {
                    let (afterBrace, _) = scanBraces(braceWS)
                    let keepEnd = (afterBrace > braceWS && codeUnits[afterBrace - 1] == rBrace)
                        ? afterBrace - 1
                        : afterBrace
                    if keepEnd > braceWS + 1 {
                        // Keep the `{...}` contents; nested `\thanks{...}` or `\textbf{...}` inside `\title{...}`
                        // are preserved here and then cleaned of LaTeX command tokens in Step 9!
                        markKeep(braceWS + 1, keepEnd)
                    }
                    i = afterBrace
                    continue
                }
            }

            i = cmdEnd
        }

        for idx in 0..<beginDocEnd where !keepMask[idx] && codeUnits[idx] != newline {
            codeUnits[idx] = space
        }
    }

    private static func isSystemLearnedWordCached(_ word: String) -> Bool {
        guessCacheLock.lock()
        if let cached = cachedSystemLearnedByWord[word] {
            guessCacheLock.unlock()
            return cached
        }
        guessCacheLock.unlock()

        spellCheckerLock.lock()
        let learned = NSSpellChecker.shared.hasLearnedWord(word)
        spellCheckerLock.unlock()

        guessCacheLock.lock()
        if cachedSystemLearnedByWord.count > 4_096 {
            cachedSystemLearnedByWord.removeAll(keepingCapacity: true)
        }
        cachedSystemLearnedByWord[word] = learned
        guessCacheLock.unlock()
        return learned
    }

    private static func cachedOrFetchGuesses(
        word: String,
        wordRange: NSRange,
        inMaskedText masked: String,
        resolvedLanguage: String
    ) -> [String] {
        let key = "\(resolvedLanguage):\(word)"
        guessCacheLock.lock()
        if let cached = cachedGuessesByLangWord[key] {
            guessCacheLock.unlock()
            return cached
        }
        guessCacheLock.unlock()

        spellCheckerLock.lock()
        let raw = NSSpellChecker.shared.guesses(
            forWordRange: wordRange,
            in: masked,
            language: resolvedLanguage,
            inSpellDocumentWithTag: 0
        ) ?? []
        spellCheckerLock.unlock()

        guessCacheLock.lock()
        if cachedGuessesByLangWord.count > 4_096 {
            cachedGuessesByLangWord.removeAll(keepingCapacity: true)
        }
        cachedGuessesByLangWord[key] = raw
        guessCacheLock.unlock()
        return raw
    }

    private static func resolveAvailableCheckerLanguage(
        for language: SpellCheckLanguage
    ) -> String {
        let preferred = language.nsSpellCheckerCode
        guessCacheLock.lock()
        if let cached = cachedResolvedLangByCode[preferred] {
            guessCacheLock.unlock()
            return cached
        }
        guessCacheLock.unlock()

        spellCheckerLock.lock()
        let available = NSSpellChecker.shared.availableLanguages
        spellCheckerLock.unlock()

        let resolved: String
        if available.contains(preferred) {
            resolved = preferred
        } else {
            let hyphenVariant = preferred.replacingOccurrences(of: "_", with: "-")
            let baseLang = preferred.split(separator: "_").first.map(String.init) ?? preferred
            if available.contains(hyphenVariant) {
                resolved = hyphenVariant
            } else if let match = available.first(where: { $0.lowercased() == preferred.lowercased() || $0.lowercased() == hyphenVariant.lowercased() }) {
                resolved = match
            } else if baseLang != "en", let baseMatch = available.first(where: { $0.lowercased() == baseLang.lowercased() || $0.lowercased().hasPrefix(baseLang.lowercased() + "_") || $0.lowercased().hasPrefix(baseLang.lowercased() + "-") }) {
                resolved = baseMatch
            } else {
                resolved = preferred
            }
        }

        guessCacheLock.lock()
        cachedResolvedLangByCode[preferred] = resolved
        guessCacheLock.unlock()
        return resolved
    }

    private static func izeVariantIfApplicable(for lowered: String) -> String? {
        guard lowered.count >= 6 else { return nil }
        let suffixes: [(uk: String, us: String)] = [
            ("isations", "izations"),
            ("isation", "ization"),
            ("ising", "izing"),
            ("ised", "ized"),
            ("ises", "izes"),
            ("ise", "ize")
        ]
        let exceptions: Set<String> = [
            "advise", "advises", "advised", "advising",
            "arise", "arises", "arising",
            "chastise", "compromise", "comprise", "comprises", "comprised", "comprising",
            "demise", "despise", "devise", "devises", "devised", "devising",
            "disguise", "enterprise", "enterprises", "excise", "exercise", "exercises", "exercised", "exercising",
            "franchise", "improvise", "incise", "merchandise", "otherwise", "paradise",
            "premise", "premises", "promise", "promises", "promised", "promising",
            "raise", "raises", "raised", "raising", "praise", "praises", "praised", "praising",
            "revise", "revises", "revised", "revising",
            "rise", "rises", "rising", "supervise", "supervises", "supervised", "supervising",
            "surmise", "surprise", "surprises", "surprised", "surprising",
            "televise", "treatise", "wise"
        ]
        if exceptions.contains(lowered) { return nil }
        for pair in suffixes where lowered.hasSuffix(pair.uk) {
            let stem = String(lowered.dropLast(pair.uk.count))
            if stem.count >= 3 {
                return stem + pair.us
            }
        }
        return nil
    }

    private static func iseVariantIfApplicable(for lowered: String) -> String? {
        guard lowered.count >= 6 else { return nil }
        let suffixes: [(us: String, uk: String)] = [
            ("izations", "isations"),
            ("ization", "isation"),
            ("izing", "ising"),
            ("ized", "ised"),
            ("izes", "ises"),
            ("ize", "ise")
        ]
        let exceptions: Set<String> = ["size", "sizes", "sized", "sizing", "prize", "prizes", "prized", "seize", "seizes", "seized", "seizing", "capsize"]
        if exceptions.contains(lowered) { return nil }
        for pair in suffixes where lowered.hasSuffix(pair.us) {
            let stem = String(lowered.dropLast(pair.us.count))
            if stem.count >= 3 {
                return stem + pair.uk
            }
        }
        return nil
    }

    private static func computeLineStartOffsets(_ nsSource: NSString) -> [Int] {
        var starts = [0]
        let len = nsSource.length
        for idx in 0..<len where nsSource.character(at: idx) == 0x000A {
            starts.append(idx + 1)
        }
        return starts
    }

    private static func lineNumberForUTF16Offset(_ offset: Int, lineStarts: [Int]) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if lineStarts[mid] <= offset {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return max(1, high + 1)
    }
}
