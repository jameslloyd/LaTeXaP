import nspell, { type NSpellInstance } from "nspell";
import type { SpellCheckLanguageId, SpellingIssue } from "../types";

const EXCLUDED_ENVIRONMENTS = [
  // Math environments
  "equation",
  "equation\\*",
  "align",
  "align\\*",
  "gather",
  "gather\\*",
  "multline",
  "multline\\*",
  "flalign",
  "flalign\\*",
  "alignat",
  "alignat\\*",
  "eqnarray",
  "eqnarray\\*",
  "displaymath",
  "math",
  "split",
  "aligned",
  "gathered",
  "alignedat",
  "cases",
  "dcases",
  "dcases\\*",
  "rcases",
  "rcases\\*",
  "matrix",
  "pmatrix",
  "bmatrix",
  "Bmatrix",
  "vmatrix",
  "Vmatrix",
  "smallmatrix",
  "empheq",
  // Code, verbatim & scripting environments
  "lstlisting",
  "minted",
  "verbatim",
  "verbatim\\*",
  "Verbatim",
  "BVerbatim",
  "LVerbatim",
  "SaveVerbatim",
  "alltt",
  "comment",
  "rawhtml",
  "luacode",
  "luacode\\*",
  "pycode",
  "pysub",
  "pyverbatim",
  "pyblock",
  "pyconsole",
  "python",
  "sageblock",
  "sagesilent",
  "asy",
  "gnuplot",
  // Graphics, diagrams, plots & chemistry
  "tikzpicture",
  "pgfpicture",
  "axis",
  "semilogxaxis",
  "semilogyaxis",
  "loglogaxis",
  "polaraxis",
  "groupplot",
  "smithchart",
  "ternaryaxis",
  "circuitikz",
  "chemfig",
  "forest",
  "tikzcd",
  "picture",
  "pspicture",
  // Bibliography & embedded data
  "thebibliography",
  "bibtex",
  "filecontents",
  "filecontents\\*",
];

const ONE_SPEC_ARG_ENVIRONMENTS = new Set<string>([
  "tabular",
  "array",
  "longtable",
  "supertabular",
  "xtabular",
  "tabu",
  "minipage",
  "subfigure",
  "subtable",
  "varwidth",
  "multicols",
  "multicols*",
  "thebibliography",
  "spacing",
]);

const TWO_SPEC_ARG_ENVIRONMENTS = new Set<string>([
  "tabular*",
  "tabularx",
  "tabulary",
  "wrapfigure",
  "wraptable",
  "list",
]);

const PROSE_OPTIONAL_BRACKET_COMMANDS = new Set<string>([
  "title",
  "subtitle",
  "part",
  "chapter",
  "section",
  "subsection",
  "subsubsection",
  "paragraph",
  "subparagraph",
  "caption",
  "subcaption",
  "frametitle",
  "framesubtitle",
  "item",
  "institute",
]);

const PREAMBLE_PROSE_COMMANDS = new Set<string>([
  "title",
  "subtitle",
  "shorttitle",
  "thanks",
  "keywords",
  "date",
  "institute",
  "institution",
  "department",
  "lhead",
  "chead",
  "rhead",
  "lfoot",
  "cfoot",
  "rfoot",
  "fancyhead",
  "fancyfoot",
]);

const NON_PROSE_ENV_BRACKET_FLAGS = new Set<string>([
  "t",
  "b",
  "c",
  "s",
  "l",
  "r",
  "h",
  "p",
  "H",
  "ht",
  "hb",
  "hp",
  "tb",
  "tp",
  "bp",
  "htb",
  "htp",
  "hbp",
  "tbp",
  "htbp",
  "!h",
  "!t",
  "!b",
  "!p",
  "!ht",
  "!hb",
  "!htb",
  "!htbp",
  "h!",
  "t!",
  "b!",
  "ht!",
  "htb!",
  "htbp!",
  "fragile",
  "plain",
  "shrink",
  "squeeze",
  "allowframebreaks",
  "standout",
  "noframenumbering",
]);

const NON_PROSE_COMMAND_ARG_COUNTS: Record<string, number> = {
  // Citations & cross-references
  cite: 1,
  Cite: 1,
  parencite: 1,
  Parencite: 1,
  textcite: 1,
  Textcite: 1,
  autocite: 1,
  Autocite: 1,
  footcite: 1,
  footcitetext: 1,
  citep: 1,
  citet: 1,
  citealp: 1,
  citealt: 1,
  citeauthor: 1,
  citeyear: 1,
  citeyearpar: 1,
  nocite: 1,
  smartcite: 1,
  supercite: 1,
  footfullcite: 1,
  fullcite: 1,
  volcite: 2,
  pvolcite: 2,
  tvolcite: 2,
  avolcite: 2,
  cites: 1,
  parencites: 1,
  textcites: 1,
  autocites: 1,
  ref: 1,
  eqref: 1,
  cref: 1,
  Cref: 1,
  cpageref: 1,
  crefrange: 2,
  Crefrange: 2,
  autoref: 1,
  nameref: 1,
  pageref: 1,
  vref: 1,
  vpageref: 1,
  hyperref: 1,
  label: 1,
  bibitem: 1,

  // Document structure, packages, files & graphics
  documentclass: 1,
  LoadClass: 1,
  LoadClassWithOptions: 1,
  ProvidesClass: 1,
  ProvidesPackage: 1,
  ProvidesFile: 1,
  usepackage: 1,
  RequirePackage: 1,
  RequirePackageWithOptions: 1,
  PassOptionsToPackage: 2,
  PassOptionsToClass: 2,
  DeclareOption: 2,
  ExecuteOptions: 1,
  input: 1,
  include: 1,
  includeonly: 1,
  subfile: 1,
  subimport: 2,
  includegraphics: 1,
  graphicspath: 1,
  DeclareGraphicsExtensions: 1,
  DeclareGraphicsRule: 4,
  addbibresource: 1,
  bibliography: 1,
  bibliographystyle: 1,
  citestyle: 1,
  bibstyle: 1,
  usetikzlibrary: 1,
  usepgfplotslibrary: 1,
  tcbuselibrary: 1,
  usetheme: 1,
  usecolortheme: 1,
  usefonttheme: 1,
  useinnertheme: 1,
  useoutertheme: 1,

  // Inline code, URLs, paths, emails, chemistry & SI units
  texttt: 1,
  mathtt: 1,
  url: 1,
  nolinkurl: 1,
  path: 1,
  email: 1,
  mailto: 1,
  href: 1,
  ce: 1,
  ch: 1,
  chemfig: 1,
  si: 1,
  unit: 1,
  num: 1,
  ang: 1,
  numlist: 1,
  sisetup: 1,
  SI: 2,
  qty: 2,
  numrange: 2,
  angrange: 2,
  qtylist: 2,
  SIlist: 2,
  qtyrange: 3,
  SIrange: 3,
  pyth: 1,
  py: 1,
  pyc: 1,
  pys: 1,
  pyv: 1,
  lstinline: 1,
  mintinline: 2,
  UseVerb: 1,

  // Colors (`xcolor` / `color`)
  color: 1,
  pagecolor: 1,
  textcolor: 1,
  colorbox: 1,
  fcolorbox: 2,
  colorlet: 2,
  definecolor: 3,
  providecolor: 3,
  xdefinecolor: 3,

  // Fonts, styles, lengths, spacing & counters
  setmainfont: 1,
  setsansfont: 1,
  setmonofont: 1,
  setmathfont: 1,
  fontspec: 1,
  newfontfamily: 2,
  fontencoding: 1,
  fontfamily: 1,
  fontseries: 1,
  fontshape: 1,
  fontsize: 2,
  usefont: 4,
  linespread: 1,
  pagestyle: 1,
  thispagestyle: 1,
  pagenumbering: 1,
  theoremstyle: 1,
  newtheorem: 1,
  vspace: 1,
  hspace: 1,
  kern: 1,
  mkern: 1,
  mskip: 1,
  vskip: 1,
  hskip: 1,
  newlength: 1,
  setlength: 2,
  addtolength: 2,
  settowidth: 2,
  settoheight: 2,
  settodepth: 2,
  newcounter: 1,
  setcounter: 2,
  addtocounter: 2,
  stepcounter: 1,
  refstepcounter: 1,
  numberwithin: 2,
  counterwithin: 2,
  counterwithout: 2,
  arabic: 1,
  roman: 1,
  Roman: 1,
  alph: 1,
  Alph: 1,
  fnsymbol: 1,
  value: 1,

  // Tables, boxes & layout specifiers
  cline: 1,
  cmidrule: 1,
  specialrule: 3,
  addlinespace: 1,
  captionof: 1,
  multicolumn: 2,
  multirow: 2,
  parbox: 1,
  raisebox: 1,
  scalebox: 1,
  rotatebox: 1,
  resizebox: 2,

  // Package key-value configuration blocks & language selectors
  pgfplotsset: 1,
  tikzset: 1,
  hypersetup: 1,
  captionsetup: 1,
  geometry: 1,
  newgeometry: 1,
  lstset: 1,
  lstdefinestyle: 2,
  tcbset: 1,
  fvset: 1,
  fancyhf: 1,
  selectlanguage: 1,
  setdefaultlanguage: 1,
  setotherlanguage: 1,
  foreignlanguage: 2,

  // Macro & LaTeX3 declarations
  newcommand: 2,
  renewcommand: 2,
  providecommand: 2,
  DeclareRobustCommand: 2,
  DeclareMathOperator: 2,
  DeclarePairedDelimiter: 3,
  NewDocumentCommand: 3,
  RenewDocumentCommand: 3,
  ProvideDocumentCommand: 3,
  DeclareDocumentCommand: 3,
  NewExpandableDocumentCommand: 3,
  RenewExpandableDocumentCommand: 3,
  ProvideExpandableDocumentCommand: 3,
  DeclareExpandableDocumentCommand: 3,
  NewDocumentEnvironment: 4,
  RenewDocumentEnvironment: 4,
  ProvideDocumentEnvironment: 4,
  DeclareDocumentEnvironment: 4,
  "keys_define:nn": 2,
  "keys_set:nn": 2,
};

export const BUILTIN_TECHNICAL_ALLOWLIST = new Set<string>([
  "latex",
  "latex2e",
  "latex3",
  "latexap",
  "tex",
  "xetex",
  "xelatex",
  "luatex",
  "lualatex",
  "pdftex",
  "pdflatex",
  "bibtex",
  "biblatex",
  "biber",
  "synctex",
  "tikz",
  "pgf",
  "pgfplots",
  "ctan",
  "tectonic",
  "miktex",
  "texlive",
  "mactex",
  "overleaf",
  "kpathsea",
  "web2c",
  "expl3",
  "xparse",
  "l3kernel",
  "l3packages",
  "l3keys",
  "l3keys2e",
  "l3int",
  "l3fp",
  "l3seq",
  "l3clist",
  "l3tl",
  "l3prop",
  "l3box",
  "l3coffins",
  "acmart",
  "ieeetran",
  "apa7",
  "beamer",
  "memoir",
  "koma",
  "fontspec",
  "booktabs",
  "longtable",
  "tabularx",
  "tabulary",
  "multirow",
  "amsmath",
  "amssymb",
  "amsthm",
  "amsfonts",
  "mathtools",
  "bm",
  "empheq",
  "siunitx",
  "mhchem",
  "chemfig",
  "circuitikz",
  "cleveref",
  "hyperref",
  "nameref",
  "varioref",
  "url",
  "subcaption",
  "subfigure",
  "caption",
  "float",
  "wrapfig",
  "graphicx",
  "xcolor",
  "colortbl",
  "tikzcd",
  "forest",
  "geometry",
  "fancyhdr",
  "titlesec",
  "setspace",
  "enumitem",
  "multicol",
  "microtype",
  "csquotes",
  "babel",
  "polyglossia",
  "lineno",
  "listings",
  "minted",
  "fancyvrb",
  "verbatim",
  "pythontex",
  "pythonhighlight",
  "pyluatex",
  "algorithm2e",
  "algorithmicx",
  "algpseudocode",
  "tcolorbox",
  "natbib",
  "cite",
  "authoryear",
  "libertinus",
  "ebgaramond",
  "lmodern",
  "tgpagella",
  "tgtermes",
  "tgheros",
  "fira",
  "plex",
  "arxiv",
  "crossref",
  "orcid",
  "isbn",
  "issn",
  "doi",
  "utf",
  "pdf",
  "eps",
  "svg",
  "png",
  "jpg",
]);

export const US_TO_UK_ORTHOGRAPHY_MAP: Record<string, string> = {
  color: "colour",
  colors: "colours",
  colored: "coloured",
  coloring: "colouring",
  colorful: "colourful",
  colorless: "colourless",
  behavior: "behaviour",
  behaviors: "behaviours",
  behavioral: "behavioural",
  favor: "favour",
  favors: "favours",
  favored: "favoured",
  favoring: "favouring",
  favorable: "favourable",
  favorably: "favourably",
  favorite: "favourite",
  favorites: "favourites",
  honor: "honour",
  honors: "honours",
  honored: "honoured",
  honoring: "honouring",
  honorable: "honourable",
  honorably: "honourably",
  labor: "labour",
  labors: "labours",
  labored: "laboured",
  laboring: "labouring",
  neighbor: "neighbour",
  neighbors: "neighbours",
  neighboring: "neighbouring",
  neighborhood: "neighbourhood",
  neighborhoods: "neighbourhoods",
  rumor: "rumour",
  rumors: "rumours",
  rumored: "rumoured",
  humor: "humour",
  humors: "humours",
  humored: "humoured",
  vapor: "vapour",
  vapors: "vapours",
  flavor: "flavour",
  flavors: "flavours",
  flavored: "flavoured",
  flavoring: "flavouring",
  harbor: "harbour",
  harbors: "harbours",
  harbored: "harboured",
  harboring: "harbouring",
  vigor: "vigour",
  endeavor: "endeavour",
  endeavors: "endeavours",
  endeavored: "endeavoured",
  endeavoring: "endeavouring",
  odor: "odour",
  odors: "odours",
  odorless: "odourless",
  tumor: "tumour",
  tumors: "tumours",
  armor: "armour",
  armored: "armoured",
  candor: "candour",
  splendor: "splendour",
  rigor: "rigour",
  rigors: "rigours",
  center: "centre",
  centers: "centres",
  centered: "centred",
  centering: "centring",
  theater: "theatre",
  theaters: "theatres",
  meter: "metre",
  meters: "metres",
  kilometer: "kilometre",
  kilometers: "kilometres",
  centimeter: "centimetre",
  centimeters: "centimetres",
  millimeter: "millimetre",
  millimeters: "millimetres",
  liter: "litre",
  liters: "litres",
  milliliter: "millilitre",
  milliliters: "millilitres",
  fiber: "fibre",
  fibers: "fibres",
  caliber: "calibre",
  somber: "sombre",
  specter: "spectre",
  luster: "lustre",
  maneuver: "manoeuvre",
  maneuvers: "manoeuvres",
  maneuvered: "manoeuvred",
  maneuvering: "manoeuvring",
  analyze: "analyse",
  analyzes: "analyses",
  analyzed: "analysed",
  analyzing: "analysing",
  analyzer: "analyser",
  analyzers: "analysers",
  paralyze: "paralyse",
  paralyzes: "paralyses",
  paralyzed: "paralysed",
  paralyzing: "paralysing",
  catalyze: "catalyse",
  catalyzes: "catalyses",
  catalyzed: "catalysed",
  catalyzing: "catalysing",
  defense: "defence",
  defenses: "defences",
  offense: "offence",
  offenses: "offences",
  pretense: "pretence",
  pretenses: "pretences",
  catalog: "catalogue",
  catalogs: "catalogues",
  cataloged: "catalogued",
  cataloging: "cataloguing",
  dialog: "dialogue",
  dialogs: "dialogues",
  monolog: "monologue",
  monologs: "monologues",
  analog: "analogue",
  analogs: "analogues",
  prolog: "prologue",
  epilog: "epilogue",
  modeling: "modelling",
  modeled: "modelled",
  modeler: "modeller",
  modelers: "modellers",
  traveling: "travelling",
  traveled: "travelled",
  traveler: "traveller",
  travelers: "travellers",
  labeling: "labelling",
  labeled: "labelled",
  canceling: "cancelling",
  canceled: "cancelled",
  signaling: "signalling",
  signaled: "signalled",
  leveling: "levelling",
  leveled: "levelled",
  counseling: "counselling",
  counseled: "counselled",
  counselor: "counsellor",
  counselors: "counsellors",
  marveled: "marvelled",
  marveling: "marvelling",
  marvelous: "marvellous",
  fueled: "fuelled",
  fueling: "fuelling",
  equaled: "equalled",
  equaling: "equalling",
  fulfill: "fulfil",
  fulfills: "fulfils",
  fulfillment: "fulfilment",
  enroll: "enrol",
  enrolls: "enrols",
  enrollment: "enrolment",
  enrollments: "enrolments",
  skillful: "skilful",
  willful: "wilful",
  instill: "instil",
  distill: "distil",
  gray: "grey",
  grays: "greys",
  grayish: "greyish",
  artifact: "artefact",
  artifacts: "artefacts",
  aluminum: "aluminium",
  skeptic: "sceptic",
  skeptics: "sceptics",
  skeptical: "sceptical",
  skepticism: "scepticism",
  jewelry: "jewellery",
  acknowledgment: "acknowledgement",
  acknowledgments: "acknowledgements",
  aging: "ageing",
  plow: "plough",
  plows: "ploughs",
  plowed: "ploughed",
  plowing: "ploughing",
  programed: "programmed",
  programing: "programming",
  checkered: "chequered",
  encyclopedia: "encyclopaedia",
  anemia: "anaemia",
  anesthesia: "anaesthesia",
  pediatric: "paediatric",
  pediatrics: "paediatrics",
};

let ukSpellCheckerPromise: Promise<NSpellInstance> | null = null;
let ukSpellCheckerSync: NSpellInstance | null = null;

export async function ensureUkSpellCheckerLoaded(): Promise<NSpellInstance> {
  if (ukSpellCheckerSync) return ukSpellCheckerSync;
  if (!ukSpellCheckerPromise) {
    ukSpellCheckerPromise = import("virtual:dictionary-en-gb").then((dict) => {
      const instance = nspell({ aff: dict.aff, dic: dict.dic });
      ukSpellCheckerSync = instance;
      return instance;
    });
  }
  return ukSpellCheckerPromise;
}

export function matchWordCase(original: string, replacement: string): string {
  if (!original || !replacement) return replacement;
  if (
    original === original.toUpperCase() &&
    original !== original.toLowerCase()
  ) {
    return replacement.toUpperCase();
  }
  if (
    original[0] === original[0].toUpperCase() &&
    original.slice(1) === original.slice(1).toLowerCase()
  ) {
    return replacement[0].toUpperCase() + replacement.slice(1);
  }
  return replacement;
}

function isCommandChar(ch: string): boolean {
  const c = ch.charCodeAt(0);
  return (
    (c >= 65 && c <= 90) || // A-Z
    (c >= 97 && c <= 122) || // a-z
    c === 64 || // @
    c === 95 || // _
    c === 58 // :
  );
}

/**
 * Produces an offset-identical UTF-16 string where non-prose LaTeX regions (preamble, comments,
 * math, expl3/makeatletter blocks, verbatim/code/TikZ environments, LaTeX commands, non-prose
 * command/environment arguments, accented TeX words, and TeX ligatures) are replaced 1-for-1 with spaces.
 */
export function maskedProseString(source: string): string {
  if (!source) return source;
  const chars = source.split("");
  const length = chars.length;

  const maskRange = (start: number, end: number) => {
    const lo = Math.max(0, start);
    const hi = Math.min(length, end);
    for (let i = lo; i < hi; i += 1) {
      if (chars[i] !== "\n") {
        chars[i] = " ";
      }
    }
  };

  const maskRegex = (re: RegExp) => {
    let m: RegExpExecArray | null;
    while ((m = re.exec(source)) !== null) {
      if (m[0].length === 0) {
        re.lastIndex = m.index + 1;
        continue;
      }
      maskRange(m.index, m.index + m[0].length);
    }
  };

  // 1. Mask trailing scratch text after \end{document}, % comments, and programming blocks first
  const endDocIdx = source.indexOf("\\end{document}");
  if (endDocIdx !== -1) {
    maskRange(endDocIdx, length);
  }

  // 2. Mask % comments
  maskRegex(/(?<!\\)%.*$/gm);

  // 3. Mask \ExplSyntaxOn ... \ExplSyntaxOff and \makeatletter ... \makeatother blocks
  maskRegex(/\\ExplSyntaxOn[\s\S]*?(?:\\ExplSyntaxOff|$)/g);
  maskRegex(/\\makeatletter[\s\S]*?(?:\\makeatother|$)/g);

  // Helpers for balanced bracket / brace scanning
  const skipWhitespaceBounded = (
    idx: number,
    limit: number,
    allowSingleNewline: boolean
  ): number => {
    let p = idx;
    let sawNewline = false;
    while (p < limit) {
      const ch = chars[p];
      if (ch === " " || ch === "\t" || ch === "\r") {
        p += 1;
      } else if (ch === "\n" && allowSingleNewline && !sawNewline) {
        sawNewline = true;
        p += 1;
      } else {
        break;
      }
    }
    return p;
  };

  const scanBalancedBracketsBounded = (
    openIdx: number,
    limit: number
  ): number | null => {
    if (openIdx >= limit || chars[openIdx] !== "[") return null;
    let p = openIdx + 1;
    let bracketDepth = 1;
    let braceDepth = 0;
    while (p < limit) {
      const ch = chars[p];
      if (ch === "\\" && p + 1 < limit && chars[p + 1] !== "\n") {
        p += 2;
        continue;
      }
      if (ch === "{") braceDepth += 1;
      else if (ch === "}") braceDepth = Math.max(0, braceDepth - 1);
      else if (braceDepth === 0) {
        if (ch === "[") bracketDepth += 1;
        else if (ch === "]") {
          bracketDepth -= 1;
          if (bracketDepth === 0) return p + 1;
        }
      }
      p += 1;
    }
    return null;
  };

  const scanBalancedBracesBounded = (
    openIdx: number,
    limit: number
  ): { end: number; innerText: string } => {
    let p = openIdx + 1;
    let depth = 1;
    let firstLineEnd: number | null = null;
    while (p < limit) {
      const ch = chars[p];
      if (ch === "\n" && firstLineEnd === null) firstLineEnd = p;
      if (ch === "\\" && p + 1 < limit && chars[p + 1] !== "\n") {
        p += 2;
        continue;
      }
      if (ch === "{") depth += 1;
      else if (ch === "}") {
        depth -= 1;
        if (depth === 0) {
          return {
            end: p + 1,
            innerText: chars.slice(openIdx + 1, p).join(""),
          };
        }
      }
      p += 1;
    }
    return { end: firstLineEnd ?? limit, innerText: "" };
  };

  // 4. Mask non-prose preamble declarations before \begin{document} while preserving free-text
  //    prose controls (`\title{...}`, `\subtitle{...}`, `\thanks{...}`, `\keywords{...}`, `\begin{abstract}`, etc.)
  const beginDocIdx = source.indexOf("\\begin{document}");
  if (beginDocIdx !== -1) {
    const beginDocEnd = beginDocIdx + "\\begin{document}".length;
    const keepMask = new Uint8Array(beginDocEnd);
    const markKeep = (start: number, end: number) => {
      const lo = Math.max(0, start);
      const hi = Math.min(beginDocIdx, end);
      for (let k = lo; k < hi; k += 1) keepMask[k] = 1;
    };

    let pi = 0;
    while (pi < beginDocIdx) {
      if (chars[pi] !== "\\" || pi + 1 >= beginDocIdx) {
        pi += 1;
        continue;
      }
      if (chars[pi + 1] === "\\") {
        pi += 2;
        continue;
      }
      if (!isCommandChar(chars[pi + 1])) {
        pi += 1;
        continue;
      }

      const cStart = pi;
      let cEnd = pi + 1;
      while (cEnd < beginDocIdx && isCommandChar(chars[cEnd])) cEnd += 1;
      const cName = chars.slice(cStart + 1, cEnd).join("");
      if (cEnd < beginDocIdx && chars[cEnd] === "*") cEnd += 1;

      if (
        NON_PROSE_COMMAND_ARG_COUNTS[cName] !== undefined &&
        cName !== "newtheorem"
      ) {
        let c = cEnd;
        const count = NON_PROSE_COMMAND_ARG_COUNTS[cName];
        for (let a = 0; a < count; a += 1) {
          while (true) {
            const ws = skipWhitespaceBounded(c, beginDocIdx, true);
            const ab = scanBalancedBracketsBounded(ws, beginDocIdx);
            if (ab === null) break;
            c = ab;
          }
          const ws = skipWhitespaceBounded(c, beginDocIdx, true);
          if (ws >= beginDocIdx) break;
          if (chars[ws] === "{") {
            c = scanBalancedBracesBounded(ws, beginDocIdx).end;
          } else if (
            a === 0 &&
            chars[ws] === "\\" &&
            ws + 1 < beginDocIdx &&
            isCommandChar(chars[ws + 1])
          ) {
            let be = ws + 1;
            while (be < beginDocIdx && isCommandChar(chars[be])) be += 1;
            c = be;
          } else {
            break;
          }
        }
        pi = Math.max(c, cEnd);
        continue;
      }

      if (cName === "begin") {
        const ws = skipWhitespaceBounded(cEnd, beginDocIdx, true);
        if (ws < beginDocIdx && chars[ws] === "{") {
          const { end: afterEnv, innerText } = scanBalancedBracesBounded(
            ws,
            beginDocIdx
          );
          if (innerText.trim() === "abstract") {
            const preSlice = chars.slice(afterEnv, beginDocIdx).join("");
            const closeRel = preSlice.indexOf("\\end{abstract}");
            if (closeRel !== -1) {
              const absClose = afterEnv + closeRel;
              markKeep(afterEnv, absClose);
              pi = absClose + "\\end{abstract}".length;
              continue;
            }
          }
        }
      }

      if (cName === "newtheorem") {
        let c = cEnd;
        const ws1 = skipWhitespaceBounded(c, beginDocIdx, true);
        if (ws1 < beginDocIdx && chars[ws1] === "{") {
          c = scanBalancedBracesBounded(ws1, beginDocIdx).end;
          const wsOpt = skipWhitespaceBounded(c, beginDocIdx, true);
          const ab = scanBalancedBracketsBounded(wsOpt, beginDocIdx);
          if (ab !== null) c = ab;
          const ws2 = skipWhitespaceBounded(c, beginDocIdx, true);
          if (ws2 < beginDocIdx && chars[ws2] === "{") {
            const { end: afterHeading } = scanBalancedBracesBounded(
              ws2,
              beginDocIdx
            );
            const keepEnd =
              afterHeading > ws2 && chars[afterHeading - 1] === "}"
                ? afterHeading - 1
                : afterHeading;
            if (keepEnd > ws2 + 1) markKeep(ws2 + 1, keepEnd);
            pi = afterHeading;
            continue;
          }
        }
      }

      if (PREAMBLE_PROSE_COMMANDS.has(cName)) {
        let c = cEnd;
        const keepOpt = PROSE_OPTIONAL_BRACKET_COMMANDS.has(cName);
        while (true) {
          const ws = skipWhitespaceBounded(c, beginDocIdx, true);
          const ab = scanBalancedBracketsBounded(ws, beginDocIdx);
          if (ab === null) break;
          if (keepOpt && ab > ws + 2) markKeep(ws + 1, ab - 1);
          c = ab;
        }
        const bws = skipWhitespaceBounded(c, beginDocIdx, true);
        if (bws < beginDocIdx && chars[bws] === "{") {
          const { end: afterBrace } = scanBalancedBracesBounded(
            bws,
            beginDocIdx
          );
          const keepEnd =
            afterBrace > bws && chars[afterBrace - 1] === "}"
              ? afterBrace - 1
              : afterBrace;
          if (keepEnd > bws + 1) markKeep(bws + 1, keepEnd);
          pi = afterBrace;
          continue;
        }
      }

      pi = cEnd;
    }

    for (let k = 0; k < beginDocEnd; k += 1) {
      if (!keepMask[k] && chars[k] !== "\n") {
        chars[k] = " ";
      }
    }
  }

  // 5. Mask math, code, verbatim, chemistry, and TikZ/PGF environments
  const envGroup = EXCLUDED_ENVIRONMENTS.join("|");
  maskRegex(new RegExp(`\\\\begin\\{(${envGroup})\\}[\\s\\S]*?\\\\end\\{\\1\\}`, "g"));

  // 5. Mask display & inline math + delimited verbatim/inline-listing spans
  maskRegex(/\$\$[\s\S]*?\$\$/g);
  maskRegex(/\\\[[\s\S]*?\\\]/g);
  maskRegex(/\\\([\s\S]*?\\\)/g);
  maskRegex(/(?<!\\)\$[^$\n]+(?<!\\)\$/g);
  maskRegex(/\\verb\*?([^a-zA-Z\s])[^\n]*?\1/g);
  maskRegex(/\\lstinline\*?(?:\s*\[[^\]]*\])?\s*([^a-zA-Z\s{])[^\n]*?\1/g);
  maskRegex(/\\mintinline\*?(?:\s*\[[^\]]*\])?\s*\{[^{}]*\}\s*([^a-zA-Z\s{])[^\n]*?\1/g);

  // 6. Mask URLs and email addresses
  maskRegex(/https?:\/\/[^\s}\]]+/g);
  maskRegex(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g);

  // 7. Mask TeX-accented words (e.g. Schr\"{o}dinger, Erd\H{o}s, na\"{i}ve, fa\c{c}ade)
  maskRegex(
    /[A-Za-z]+\\(?:['"`^~=.][A-Za-z]?|['"`^~=.]\{[A-Za-z]+\}|[uvHckbdrt](?:\{[A-Za-z]+\}|\s+[A-Za-z])|(?:ae|AE|oe|OE|aa|AA|ss|o|O|l|L)\b(?:\{\})?)[A-Za-z]*/g
  );
  maskRegex(
    /\\(?:['"`^~=.]\{?[A-Za-z]\}?|[uvHckbdrt]\{[A-Za-z]+\}|(?:ae|AE|oe|OE|aa|AA|ss|o|O|l|L)(?:\{\}|\s+))[A-Za-z]+/g
  );

  // 8. Mask \let\cmdA\cmdB aliases
  maskRegex(/\\let\s*\\[a-zA-Z@_*]+(?:\s*=)?\s*\\[a-zA-Z@_*]+/g);

  // 9. Brace- & bracket-balanced pass over all LaTeX commands and \begin{...} / \end{...} headers
  const skipWhitespace = (idx: number, allowSingleNewline: boolean): number =>
    skipWhitespaceBounded(idx, length, allowSingleNewline);

  const scanBalancedBrackets = (openIdx: number): number | null =>
    scanBalancedBracketsBounded(openIdx, length);

  const scanBalancedBraces = (
    openIdx: number
  ): { end: number; innerText: string } =>
    scanBalancedBracesBounded(openIdx, length);

  const maskOptionBracketPreservingProseKeys = (
    openIdx: number,
    closeEndIdx: number
  ): boolean => {
    const innerLen = closeEndIdx - 1 - (openIdx + 1);
    if (innerLen <= 0) {
      maskRange(openIdx, closeEndIdx);
      return false;
    }
    const slice = chars.slice(openIdx + 1, closeEndIdx - 1).join("");
    const keyRe = /(?:^|[,\s])(?:title|subtitle|caption)\s*=\s*\{/g;
    const keptRanges: Array<[number, number]> = [];
    let km: RegExpExecArray | null;
    while ((km = keyRe.exec(slice)) !== null) {
      const braceOpenInDoc = openIdx + 1 + km.index + km[0].length - 1;
      if (braceOpenInDoc < closeEndIdx && chars[braceOpenInDoc] === "{") {
        const { end: afterBrace } = scanBalancedBraces(braceOpenInDoc);
        if (afterBrace <= closeEndIdx && afterBrace > braceOpenInDoc + 2) {
          keptRanges.push([braceOpenInDoc + 1, afterBrace - 1]);
        }
      }
    }
    if (keptRanges.length === 0) {
      maskRange(openIdx, closeEndIdx);
      return false;
    }
    let pos = openIdx;
    for (const [ks, ke] of keptRanges) {
      if (pos < ks) maskRange(pos, ks);
      pos = Math.max(pos, ke);
    }
    if (pos < closeEndIdx) maskRange(pos, closeEndIdx);
    return true;
  };

  const consumeAttachedBrackets = (
    startIdx: number,
    treatWholeBracketAsProse = false
  ): { cursor: number; hadUnmaskedProse: boolean } => {
    let cursor = startIdx;
    let hadProse = false;
    while (true) {
      const ws = skipWhitespace(cursor, false);
      if (ws >= length || chars[ws] !== "[") break;
      const afterBracket = scanBalancedBrackets(ws);
      if (afterBracket === null) break;
      if (treatWholeBracketAsProse) {
        maskRange(ws, ws + 1);
        maskRange(afterBracket - 1, afterBracket);
        hadProse = true;
      } else if (maskOptionBracketPreservingProseKeys(ws, afterBracket)) {
        hadProse = true;
      }
      cursor = afterBracket;
    }
    return { cursor, hadUnmaskedProse: hadProse };
  };

  let i = 0;
  while (i < length) {
    if (chars[i] !== "\\") {
      i += 1;
      continue;
    }
    if (i + 1 < length && chars[i + 1] === "\\") {
      i += 2;
      continue;
    }
    if (i + 1 >= length || !isCommandChar(chars[i + 1])) {
      i += 1;
      continue;
    }

    const cmdStart = i;
    let cmdEnd = i + 1;
    while (cmdEnd < length && isCommandChar(chars[cmdEnd])) {
      cmdEnd += 1;
    }
    const cmdName = chars.slice(cmdStart + 1, cmdEnd).join("");
    if (cmdEnd < length && chars[cmdEnd] === "*") {
      cmdEnd += 1;
    }

    maskRange(cmdStart, cmdEnd);
    let cursor = cmdEnd;

    if (cmdName === "cmidrule") {
      const ws = skipWhitespace(cursor, false);
      if (ws < length && chars[ws] === "(") {
        let p = ws + 1;
        while (p < length && chars[p] !== ")" && chars[p] !== "\n") {
          p += 1;
        }
        if (p < length && chars[p] === ")") {
          maskRange(ws, p + 1);
          cursor = p + 1;
        }
      }
    }

    const optOutcome = consumeAttachedBrackets(
      cursor,
      PROSE_OPTIONAL_BRACKET_COMMANDS.has(cmdName)
    );
    const afterInitialBrackets = optOutcome.cursor;

    if (cmdName === "begin" || cmdName === "end") {
      const ws = skipWhitespace(afterInitialBrackets, false);
      if (ws < length && chars[ws] === "{") {
        const { end: afterEnv, innerText } = scanBalancedBraces(ws);
        maskRange(ws, afterEnv);
        cursor = afterEnv;
        const envName = innerText.trim();

        if (cmdName === "begin") {
          const extraArgs = TWO_SPEC_ARG_ENVIRONMENTS.has(envName)
            ? 2
            : ONE_SPEC_ARG_ENVIRONMENTS.has(envName)
              ? 1
              : 0;
          if (extraArgs === 0) {
            const bws = skipWhitespace(cursor, false);
            if (bws < length && chars[bws] === "[") {
              const afterB = scanBalancedBrackets(bws);
              if (afterB !== null) {
                const rawOpt = chars
                  .slice(bws + 1, afterB - 1)
                  .join("")
                  .trim();
                const isTech =
                  !rawOpt ||
                  rawOpt.includes("=") ||
                  NON_PROSE_ENV_BRACKET_FLAGS.has(rawOpt) ||
                  rawOpt
                    .split(",")
                    .every((tok) => NON_PROSE_ENV_BRACKET_FLAGS.has(tok.trim()));
                if (isTech) {
                  maskOptionBracketPreservingProseKeys(bws, afterB);
                } else {
                  maskRange(bws, bws + 1);
                  maskRange(afterB - 1, afterB);
                }
                i = afterEnv;
                continue;
              }
            }
          } else {
            cursor = consumeAttachedBrackets(cursor).cursor;
            for (let a = 0; a < extraArgs; a += 1) {
              cursor = consumeAttachedBrackets(cursor).cursor;
              const argWS = skipWhitespace(cursor, true);
              if (argWS >= length || chars[argWS] !== "{") break;
              const { end: afterArg } = scanBalancedBraces(argWS);
              maskRange(argWS, afterArg);
              cursor = afterArg;
            }
            cursor = consumeAttachedBrackets(cursor).cursor;
          }
        }
      }
      i = Math.max(cursor, cmdEnd);
      continue;
    }

    if (
      cmdName === "def" ||
      cmdName === "edef" ||
      cmdName === "gdef" ||
      cmdName === "xdef"
    ) {
      let p = skipWhitespace(afterInitialBrackets, false);
      while (p < length && chars[p] !== "{" && chars[p] !== "\n") {
        p += 1;
      }
      if (p < length && chars[p] === "{") {
        const { end: afterBody } = scanBalancedBraces(p);
        maskRange(afterInitialBrackets, afterBody);
        i = afterBody;
        continue;
      }
    }

    const argCount = NON_PROSE_COMMAND_ARG_COUNTS[cmdName] ?? 0;
    if (argCount > 0) {
      cursor = afterInitialBrackets;
      for (let argIdx = 0; argIdx < argCount; argIdx += 1) {
        cursor = consumeAttachedBrackets(cursor).cursor;
        const argWS = skipWhitespace(cursor, true);
        if (argWS >= length) break;
        if (chars[argWS] === "{") {
          const { end: afterBrace } = scanBalancedBraces(argWS);
          maskRange(argWS, afterBrace);
          cursor = afterBrace;
        } else if (
          argIdx === 0 &&
          chars[argWS] === "\\" &&
          argWS + 1 < length &&
          isCommandChar(chars[argWS + 1])
        ) {
          let bareEnd = argWS + 1;
          while (bareEnd < length && isCommandChar(chars[bareEnd])) {
            bareEnd += 1;
          }
          maskRange(argWS, bareEnd);
          cursor = bareEnd;
        } else {
          break;
        }
      }
      cursor = consumeAttachedBrackets(cursor).cursor;
      if (cmdName === "newtheorem") {
        const titleWS = skipWhitespace(cursor, true);
        if (titleWS < length && chars[titleWS] === "{") {
          const { end: afterTitle } = scanBalancedBraces(titleWS);
          consumeAttachedBrackets(afterTitle);
        }
      }
      i = Math.max(cursor, cmdEnd);
      continue;
    }

    i = optOutcome.hadUnmaskedProse
      ? cmdEnd
      : Math.max(afterInitialBrackets, cmdEnd);
  }

  // 10. Mask macro parameters (#1, ##1), TeX non-letter escapes (\\, \\[4pt], \,, \&, \_), quotes, ties, dashes
  let finalMasked = chars.join("");
  const maskPostRegex = (re: RegExp) => {
    let m: RegExpExecArray | null;
    while ((m = re.exec(finalMasked)) !== null) {
      if (m[0].length === 0) {
        re.lastIndex = m.index + 1;
        continue;
      }
      maskRange(m.index, m.index + m[0].length);
    }
    finalMasked = chars.join("");
  };

  maskPostRegex(/#{1,2}[1-9]/g);
  maskPostRegex(/\\\\\*?(?:\s*\[[^\]]*\])?/g);
  maskPostRegex(/\\[,;:! /@#$%&_~^{}\-]/g);
  maskPostRegex(/``|''|---|--|~/g);

  return finalMasked;
}

function computeLineStarts(source: string): number[] {
  const starts = [0];
  for (let i = 0; i < source.length; i += 1) {
    if (source.charCodeAt(i) === 10) {
      starts.push(i + 1);
    }
  }
  return starts;
}

function lineForOffset(offset: number, lineStarts: number[]): number {
  let low = 0;
  let high = lineStarts.length - 1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    if (lineStarts[mid] <= offset) {
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return Math.max(1, high + 1);
}

const nspellCorrectCache = new Map<string, boolean>();
const nspellSuggestCache = new Map<string, string[]>();

function isCheckerWordCorrectCached(checker: NSpellInstance, word: string): boolean {
  const hit = nspellCorrectCache.get(word);
  if (hit !== undefined) return hit;
  const ok = checker.correct(word);
  if (nspellCorrectCache.size > 8192) nspellCorrectCache.clear();
  nspellCorrectCache.set(word, ok);
  return ok;
}

function getCheckerSuggestionsCached(checker: NSpellInstance, word: string): string[] {
  const hit = nspellSuggestCache.get(word);
  if (hit !== undefined) return hit;
  const guesses = checker.suggest(word).slice(0, 6);
  if (nspellSuggestCache.size > 4096) nspellSuggestCache.clear();
  nspellSuggestCache.set(word, guesses);
  return guesses;
}

export function scanProseSpelling(
  source: string,
  options: {
    language?: SpellCheckLanguageId;
    ignoredWords?: Iterable<string>;
    learnedWords?: Iterable<string>;
    maxIssues?: number;
  } = {}
): SpellingIssue[] {
  if (!source) return [];
  const language = options.language ?? "en_GB";
  const maxIssues = options.maxIssues ?? 250;
  const checker = ukSpellCheckerSync;

  const allowed = new Set<string>(BUILTIN_TECHNICAL_ALLOWLIST);
  if (options.ignoredWords) {
    for (const w of options.ignoredWords) allowed.add(w.toLowerCase());
  }
  if (options.learnedWords) {
    for (const w of options.learnedWords) allowed.add(w.toLowerCase());
  }

  const masked = maskedProseString(source);
  const lineStarts = computeLineStarts(source);
  const issues: SpellingIssue[] = [];

  // Match English prose words including internal apostrophes (e.g. don't, author's)
  const wordRe = /\b[A-Za-z]+(?:'[A-Za-z]+)*\b/g;
  let m: RegExpExecArray | null;

  while (issues.length < maxIssues && (m = wordRe.exec(masked)) !== null) {
    const from = m.index;
    const to = from + m[0].length;
    const word = source.slice(from, to);
    if (word.length <= 1) continue;

    const lowered = word.toLowerCase();
    if (allowed.has(lowered)) continue;

    const usToUk =
      language === "en_GB" ? US_TO_UK_ORTHOGRAPHY_MAP[lowered] : undefined;

    let isMisspelled = Boolean(usToUk);
    if (!isMisspelled && checker) {
      isMisspelled =
        !isCheckerWordCorrectCached(checker, word) &&
        !isCheckerWordCorrectCached(checker, lowered) &&
        !(
          word.endsWith("'s") &&
          (isCheckerWordCorrectCached(checker, word.slice(0, -2)) ||
            isCheckerWordCorrectCached(checker, lowered.slice(0, -2)))
        );
    }

    if (!isMisspelled) continue;

    const suggestions: string[] = [];
    if (usToUk) {
      suggestions.push(matchWordCase(word, usToUk));
    }
    if (checker && suggestions.length < 5) {
      for (const guess of getCheckerSuggestionsCached(checker, word)) {
        if (
          !suggestions.some(
            (existing) => existing.toLowerCase() === guess.toLowerCase()
          )
        ) {
          suggestions.push(guess);
        }
        if (suggestions.length >= 5) break;
      }
    }

    issues.push({
      id: `${from}-${to}-${word}`,
      word,
      line: lineForOffset(from, lineStarts),
      from,
      to,
      suggestions,
      language,
    });
  }

  return issues;
}
