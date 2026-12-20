import Foundation

public struct DocumentStats: Equatable, Sendable {
    public let wordCount: Int
    public let charCount: Int
    public let mathCount: Int
    public let expl3SymbolCount: Int

    public init(wordCount: Int = 0, charCount: Int = 0, mathCount: Int = 0, expl3SymbolCount: Int = 0) {
        self.wordCount = wordCount
        self.charCount = charCount
        self.mathCount = mathCount
        self.expl3SymbolCount = expl3SymbolCount
    }
}

public enum Expl3Linter {
    private static let validVarSuffixes: Set<String> = [
        "tl", "str", "clist", "seq", "prop", "int", "fp", "dim", "skip",
        "muskip", "box", "coffin", "ior", "iow", "bool", "regex", "bitset", " fparray", "intarray"
    ]

    // Precompiled static regular expressions (compiled once per launch instead of every 250ms tick)
    private static let varDeclRegex = try? NSRegularExpression(
        pattern: #"\\(tl|str|clist|seq|prop|int|fp|dim|skip|muskip|box|coffin|bool|regex)_new:N\s*\{?(\\[a-zA-Z0-9_@]+)\}?"#
    )
    private static let csDefRegex = try? NSRegularExpression(
        pattern: #"\\cs_(?:new|set)(?:_protected|_nopar)?_?(?:eq)?:\w+\s*\{?(\\[a-zA-Z0-9_@]+):([a-zA-Z]*)\}?\s*([#0-9\s]*)"#
    )
    private static let trailingCommentSingleLineRegex = try? NSRegularExpression(pattern: #"(?<!\\)%.*$"#)
    private static let multilineCommentRegex = try? NSRegularExpression(pattern: #"(?<!\\)%.*$"#, options: [.anchorsMatchLines])
    private static let mathCountRegex = try? NSRegularExpression(
        pattern: #"(\$[^$\n]+\$|\\\[[\s\S]*?\\\]|\\begin\{(?:equation|align|gather)\*?\})"#
    )
    private static let expl3SymbolRegex = try? NSRegularExpression(
        pattern: #"\\[a-zA-Z@]+_[a-zA-Z0-9_@]+(?::[a-zA-Z]*)?"#
    )
    private static let simpleCommandStripRegex = try? NSRegularExpression(pattern: #"\\[a-zA-Z@_*:]+"#)
    private static let abstractEnvRegex = try? NSRegularExpression(pattern: #"\\begin\{abstract\}([\s\S]*?)\\end\{abstract\}"#)
    private static let includeGraphicsRegex = try? NSRegularExpression(pattern: #"\\includegraphics(?:\[[^\]]*\])?\{[^}]+\}"#)
    private static let tableEnvRegex = try? NSRegularExpression(pattern: #"\\begin\{table\*?\}"#)
    private static let tabularEnvRegex = try? NSRegularExpression(pattern: #"\\begin\{tabular\*?\}"#)
    private static let bibitemCountRegex = try? NSRegularExpression(pattern: #"\\bibitem(?:\[[^\]]*\])?\{[^}]+\}"#)
    private static let proseCommandStripRegex = try? NSRegularExpression(pattern: #"\\[a-zA-Z@_*]+(?::[a-zA-Z]*)?\*?"#)
    private static let proseOptionBracketStripRegex = try? NSRegularExpression(pattern: #"\[[a-zA-Z0-9_=.,:\\/\-\s]+\]"#)
    private static let proseBlockExclusionRegexes: [NSRegularExpression] = [
        #"\\ExplSyntaxOn[\s\S]*?\\ExplSyntaxOff"#,
        #"\\begin\{(?:table|table\*|tabular|tabular\*|equation|equation\*|align|align\*|gather|gather\*|multline|multline\*|thebibliography|tikzpicture|axis|lstlisting|minted|verbatim|pycode|python)\}[\s\S]*?\\end\{(?:table|table\*|tabular|tabular\*|equation|equation\*|align|align\*|gather|gather\*|multline|multline\*|thebibliography|tikzpicture|axis|lstlisting|minted|verbatim|pycode|python)\}"#,
        #"\$\$[\s\S]*?\$\$"#,
        #"\\\[[\s\S]*?\\\]"#,
        #"\\\([\s\S]*?\\\)"#,
        #"(?<!\\)\$[^$\n]+(?<!\\)\$"#,
        #"\\(?:cite|parencite|textcite|autocite|footcite|citep|citet|ref|eqref|cref|Cref|label|usepackage|includegraphics|begin|end)\*?(?:\[[^\]]*\])*\{[^{}]*\}"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    /// Runs instant static analysis on `\ExplSyntaxOn ... \ExplSyntaxOff` regions to catch
    /// LaTeX3 variable naming violations and function signature arity mismatches.
    public static func lint(source: String) -> [LaTeXDiagnostic] {
        // Fast O(1) short-circuit for standard LaTeX papers without expl3 blocks
        guard source.contains("\\ExplSyntaxOn") else { return [] }

        var diagnostics: [LaTeXDiagnostic] = []
        let lines = source.components(separatedBy: .newlines)

        var inExpl3 = false
        var expl3StartLine: Int?

        for (idx, rawLine) in lines.enumerated() {
            let lineNum = idx + 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }

            let codeOnly: String
            if rawLine.contains("%"),
               let commentRegex = trailingCommentSingleLineRegex {
                let nsRaw = rawLine as NSString
                if let match = commentRegex.firstMatch(in: rawLine, range: NSRange(location: 0, length: nsRaw.length)) {
                    codeOnly = nsRaw.substring(to: match.range.location)
                } else {
                    codeOnly = rawLine
                }
            } else {
                codeOnly = rawLine
            }

            if codeOnly.contains("\\ExplSyntaxOn") {
                inExpl3 = true
                expl3StartLine = lineNum
            }
            if codeOnly.contains("\\ExplSyntaxOff") {
                inExpl3 = false
                expl3StartLine = nil
            }

            guard inExpl3 else { continue }

            let nsLine = codeOnly as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if let match = varDeclRegex?.firstMatch(in: codeOnly, range: fullRange), match.numberOfRanges >= 3 {
                let declaredType = nsLine.substring(with: match.range(at: 1))
                let varName = nsLine.substring(with: match.range(at: 2))

                let hasScopePrefix = varName.hasPrefix("\\l_") || varName.hasPrefix("\\g_") || varName.hasPrefix("\\c_")
                let hasMatchingSuffix = varName.hasSuffix("_\(declaredType)")

                if !hasScopePrefix || !hasMatchingSuffix {
                    let expectedExample = "\\l_module_name_\(declaredType)"
                    diagnostics.append(
                        LaTeXDiagnostic(
                            line: lineNum,
                            severity: .warning,
                            message: "expl3 Lint: Variable '\(varName)' should start with \\l_, \\g_, or \\c_ and end with '_\(declaredType)' (e.g., '\(expectedExample)')."
                        )
                    )
                }
            }

            if let match = csDefRegex?.firstMatch(in: codeOnly, range: fullRange), match.numberOfRanges >= 4 {
                let funcBase = nsLine.substring(with: match.range(at: 1))
                let argSpec = nsLine.substring(with: match.range(at: 2))
                let paramPart = nsLine.substring(with: match.range(at: 3))

                let expectedCount = argSpec.count
                let paramDigits = paramPart.split(separator: "#").compactMap { Int($0.trimmingCharacters(in: .whitespaces).prefix(1)) }
                let highestParam = paramDigits.max() ?? 0

                if !paramDigits.isEmpty && highestParam != expectedCount {
                    diagnostics.append(
                        LaTeXDiagnostic(
                            line: lineNum,
                            severity: .warning,
                            message: "expl3 Lint: Function '\(funcBase):\(argSpec)' declares \(expectedCount) argument(s) in signature ':\(argSpec)', but parameter list specifies #\((1...highestParam).map(String.init).joined(separator: "#"))."
                        )
                    )
                }
            }
        }

        if inExpl3, let start = expl3StartLine {
            diagnostics.append(
                LaTeXDiagnostic(
                    line: start,
                    severity: .warning,
                    message: "expl3 Lint: Unclosed \\ExplSyntaxOn block (missing matching \\ExplSyntaxOff)."
                )
            )
        }

        return diagnostics
    }

    /// Computes live prose word count, character count, math block count, and expl3 symbol count.
    public static func computeStatistics(source: String) -> DocumentStats {
        guard !source.isEmpty else { return DocumentStats() }

        let bodySlice = extractBodySlice(from: source)
        let nsBody = bodySlice as NSString
        let mathCount = mathCountRegex?.numberOfMatches(in: bodySlice, range: NSRange(location: 0, length: nsBody.length)) ?? 0

        let expl3Count: Int
        if source.contains("_") {
            let nsFull = source as NSString
            expl3Count = expl3SymbolRegex?.numberOfMatches(in: source, range: NSRange(location: 0, length: nsFull.length)) ?? 0
        } else {
            expl3Count = 0
        }

        var stripped = stripRegex(multilineCommentRegex, from: bodySlice)
        stripped = stripRegex(simpleCommandStripRegex, from: stripped)

        return DocumentStats(
            wordCount: countAlphanumericWordsFast(in: stripped),
            charCount: source.count,
            mathCount: mathCount,
            expl3SymbolCount: expl3Count
        )
    }

    /// Computes academic writing budget metrics: prose-only body word count (excluding preamble,
    /// tables, math, code, and bibliography), abstract word count, references, figures, tables, and reading time.
    public static func computeAcademicStatistics(
        source: String,
        bibEntries: [BibEntry] = [],
        pageCount: Int = 0
    ) -> AcademicDocumentStats {
        guard !source.isEmpty else {
            return AcademicDocumentStats(referenceCount: bibEntries.count, pageCount: max(0, pageCount))
        }

        let bodySlice = extractBodySlice(from: source)
        let uncommentedBody = stripRegex(multilineCommentRegex, from: bodySlice)
        let nsBody = uncommentedBody as NSString
        let fullBodyRange = NSRange(location: 0, length: nsBody.length)

        // 2. Abstract word count
        var abstractWords = 0
        if uncommentedBody.contains("\\begin{abstract}"),
           let match = abstractEnvRegex?.firstMatch(in: uncommentedBody, range: fullBodyRange),
           match.numberOfRanges >= 2 {
            let rawAbs = nsBody.substring(with: match.range(at: 1))
            abstractWords = countProseWords(in: rawAbs)
        }

        // 3. Figures and Tables count
        let figureCount = uncommentedBody.contains("\\includegraphics")
            ? (includeGraphicsRegex?.numberOfMatches(in: uncommentedBody, range: fullBodyRange) ?? 0)
            : 0
        let tableCount: Int
        if uncommentedBody.contains("\\begin{tab") {
            let tCount = tableEnvRegex?.numberOfMatches(in: uncommentedBody, range: fullBodyRange) ?? 0
            tableCount = tCount > 0
                ? tCount
                : (tabularEnvRegex?.numberOfMatches(in: uncommentedBody, range: fullBodyRange) ?? 0)
        } else {
            tableCount = 0
        }

        // 4. Reference count
        let inlineBibCount = uncommentedBody.contains("\\bibitem")
            ? (bibitemCountRegex?.numberOfMatches(in: uncommentedBody, range: fullBodyRange) ?? 0)
            : 0
        let referenceCount = max(bibEntries.count, inlineBibCount)

        // 5. Prose-only word count
        var proseRegion = uncommentedBody
        for regex in proseBlockExclusionRegexes {
            proseRegion = stripRegex(regex, from: proseRegion)
        }
        let proseWords = countProseWords(in: proseRegion)
        let readingMinutes = proseWords == 0 ? 0 : max(1, Int(ceil(Double(proseWords) / 225.0)))

        return AcademicDocumentStats(
            proseWordCount: proseWords,
            abstractWordCount: abstractWords,
            referenceCount: referenceCount,
            figureCount: figureCount,
            tableCount: tableCount,
            pageCount: max(0, pageCount),
            estimatedReadingMinutes: readingMinutes
        )
    }

    private static func extractBodySlice(from source: String) -> String {
        guard let beginRange = source.range(of: "\\begin{document}") else {
            return source
        }
        let afterBegin = source[beginRange.upperBound...]
        if let endRange = afterBegin.range(of: "\\end{document}") {
            return String(afterBegin[..<endRange.lowerBound])
        }
        return String(afterBegin)
    }

    private static func countProseWords(in fragment: String) -> Int {
        var cleaned = stripRegex(multilineCommentRegex, from: fragment)
        cleaned = stripRegex(proseCommandStripRegex, from: cleaned)
        cleaned = stripRegex(proseOptionBracketStripRegex, from: cleaned)
        return countAlphanumericWordsFast(in: cleaned)
    }

    /// Zero-allocation single-pass scalar word counter (avoids allocating thousands of `[String]` tokens via `components(separatedBy:)`).
    private static func countAlphanumericWordsFast(in text: String) -> Int {
        var count = 0
        var tokenLen = 0
        var firstWasLetter = false

        for scalar in text.unicodeScalars {
            let isAlphaNum = CharacterSet.alphanumerics.contains(scalar)
            if isAlphaNum {
                if tokenLen == 0 {
                    firstWasLetter = CharacterSet.letters.contains(scalar)
                }
                tokenLen += 1
            } else if tokenLen > 0 {
                if tokenLen >= 2 || firstWasLetter {
                    count += 1
                }
                tokenLen = 0
                firstWasLetter = false
            }
        }
        if tokenLen > 0 && (tokenLen >= 2 || firstWasLetter) {
            count += 1
        }
        return count
    }

    private static func stripRegex(_ regex: NSRegularExpression?, from input: String) -> String {
        guard let regex else { return input }
        let ns = input as NSString
        return regex.stringByReplacingMatches(
            in: input,
            range: NSRange(location: 0, length: ns.length),
            withTemplate: " "
        )
    }
}
