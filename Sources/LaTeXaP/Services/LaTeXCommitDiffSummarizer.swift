import Foundation

public enum LaTeXCommitDiffSummarizer {
    public static let maxPromptDiffCharacters = 2_600
    public static let maxDiffLineLength = 220

    private static let sectionCommandRegex = try? NSRegularExpression(
        pattern: #"\\(?:part|chapter|section|subsection|subsubsection)\*?\{([^}\n]{1,90})\}"#
    )
    private static let titleCommandRegex = try? NSRegularExpression(
        pattern: #"\\title(?:\[[^\]]*\])?\{([^}\n]{1,90})\}"#
    )
    private static let bibEntryRegex = try? NSRegularExpression(
        pattern: #"@[A-Za-z]+\s*\{\s*([^,\s}]+)\s*,"#
    )
    private static let citeCommandRegex = try? NSRegularExpression(
        pattern: #"\\(?:cite[a-zA-Z]*|parencite|textcite|autocite|footcite)\*?(?:\[[^\]]*\])*\{([^}\n]+)\}"#
    )
    private static let includeGraphicsRegex = try? NSRegularExpression(
        pattern: #"\\includegraphics(?:\[[^\]]*\])?\{([^}\n]+)\}"#
    )
    private static let hunkHeaderRegex = try? NSRegularExpression(
        pattern: #"^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@"#
    )
    private static let mathEnvRegex = try? NSRegularExpression(
        pattern: #"\\(?:begin|end)\{(?:equation|align|gather|multline|theorem|lemma|proposition|proof)\*?\}"#
    )
    private static let tableEnvRegex = try? NSRegularExpression(
        pattern: #"\\(?:begin|end)\{(?:table|tabular|tabularx|longtable)\*?\}"#
    )

    public static func summarize(
        rawDiff: ProjectGitDiffRaw,
        currentSourceText: String
    ) -> LaTeXCommitDiffSummary {
        let sectionIndex = indexSectionsByLine(in: currentSourceText)

        var touchedSections: [String] = []
        var seenSections = Set<String>()
        func recordSection(_ title: String) {
            let cleaned = stripSimpleLaTeXFormatting(title)
            guard !cleaned.isEmpty, seenSections.insert(cleaned).inserted else { return }
            touchedSections.append(cleaned)
        }

        var addedBibKeys: [String] = []
        var seenBibKeys = Set<String>()
        var citedKeysAdded: [String] = []
        var seenCitedKeys = Set<String>()
        var addedFigures: [String] = []
        var seenFigures = Set<String>()
        var modifiedTablesCount = 0
        var modifiedMathBlocksCount = 0
        var addedLineCount = 0
        var removedLineCount = 0
        var modifiedAbstract = false
        var modifiedTitleOrPreamble = false

        // Inspect added figure files directly from status
        for file in rawDiff.changedFiles {
            let lower = file.fileName.lowercased()
            if (lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".svg") ||
                (lower.hasSuffix(".pdf") && file.relativePath.contains("/figures/"))),
               seenFigures.insert(file.fileName).inserted {
                addedFigures.append(file.fileName)
            }
        }

        var clippedDiffLines: [String] = []
        var currentClippedChars = 0
        var activeFilePath = ""

        let allDiffText = buildCombinedDiffText(from: rawDiff)
        let lines = allDiffText.components(separatedBy: .newlines)

        for line in lines {
            if line.hasPrefix("diff --git ") {
                activeFilePath = line
            } else if line.hasPrefix("+++ b/") {
                activeFilePath = String(line.dropFirst(6))
            }

            // Skip noisy metadata or compiled PDF diffs
            if isIgnoredMetadataOrBinaryPath(activeFilePath) {
                continue
            }

            if let hunkLine = parseNewHunkStartLine(line),
               activeFilePath.lowercased().hasSuffix(".tex"),
               let nearestSection = nearestSectionTitle(forLine: hunkLine, in: sectionIndex) {
                recordSection(nearestSection)
            }

            let isAddedLine = line.hasPrefix("+") && !line.hasPrefix("+++")
            let isRemovedLine = line.hasPrefix("-") && !line.hasPrefix("---")

            if isAddedLine {
                addedLineCount += 1
                let content = String(line.dropFirst())
                extractSignals(
                    from: content,
                    isAddition: true,
                    recordSection: recordSection,
                    addedBibKeys: &addedBibKeys,
                    seenBibKeys: &seenBibKeys,
                    citedKeysAdded: &citedKeysAdded,
                    seenCitedKeys: &seenCitedKeys,
                    addedFigures: &addedFigures,
                    seenFigures: &seenFigures,
                    modifiedTablesCount: &modifiedTablesCount,
                    modifiedMathBlocksCount: &modifiedMathBlocksCount,
                    modifiedAbstract: &modifiedAbstract,
                    modifiedTitleOrPreamble: &modifiedTitleOrPreamble
                )
            } else if isRemovedLine {
                removedLineCount += 1
                let content = String(line.dropFirst())
                var dummyBib: [String] = []
                var dummySeenBib = Set<String>()
                var dummyCite: [String] = []
                var dummySeenCite = Set<String>()
                var dummyFig: [String] = []
                var dummySeenFig = Set<String>()
                extractSignals(
                    from: content,
                    isAddition: false,
                    recordSection: recordSection,
                    addedBibKeys: &dummyBib,
                    seenBibKeys: &dummySeenBib,
                    citedKeysAdded: &dummyCite,
                    seenCitedKeys: &dummySeenCite,
                    addedFigures: &dummyFig,
                    seenFigures: &dummySeenFig,
                    modifiedTablesCount: &modifiedTablesCount,
                    modifiedMathBlocksCount: &modifiedMathBlocksCount,
                    modifiedAbstract: &modifiedAbstract,
                    modifiedTitleOrPreamble: &modifiedTitleOrPreamble
                )
            }

            // Build token-efficient diff snippet for the small LLM
            if currentClippedChars < maxPromptDiffCharacters,
               shouldIncludeLineInPromptDiff(line) {
                let clipped = clipSingleLine(line, maxLength: maxDiffLineLength)
                if currentClippedChars + clipped.count + 1 <= maxPromptDiffCharacters {
                    clippedDiffLines.append(clipped)
                    currentClippedChars += clipped.count + 1
                }
            }
        }

        if modifiedAbstract && seenSections.insert("Abstract").inserted {
            touchedSections.insert("Abstract", at: 0)
        }

        let badges = buildSemanticBadges(
            touchedSections: touchedSections,
            addedBibKeys: addedBibKeys,
            citedKeysAdded: citedKeysAdded,
            addedFigures: addedFigures,
            modifiedTablesCount: modifiedTablesCount,
            modifiedMathBlocksCount: modifiedMathBlocksCount,
            modifiedTitleOrPreamble: modifiedTitleOrPreamble
        )

        let heuristic = buildHeuristicSuggestion(
            projectName: rawDiff.projectDisplayName,
            changedFiles: rawDiff.changedFiles,
            touchedSections: touchedSections,
            addedBibKeys: addedBibKeys,
            citedKeysAdded: citedKeysAdded,
            addedFigures: addedFigures,
            modifiedTablesCount: modifiedTablesCount,
            modifiedMathBlocksCount: modifiedMathBlocksCount,
            modifiedTitleOrPreamble: modifiedTitleOrPreamble,
            addedLineCount: addedLineCount,
            removedLineCount: removedLineCount
        )

        let promptContext = buildLLMPromptContext(
            projectName: rawDiff.projectDisplayName,
            changedFiles: rawDiff.changedFiles,
            touchedSections: touchedSections,
            addedBibKeys: addedBibKeys,
            citedKeysAdded: citedKeysAdded,
            addedFigures: addedFigures,
            modifiedTablesCount: modifiedTablesCount,
            modifiedMathBlocksCount: modifiedMathBlocksCount,
            addedLineCount: addedLineCount,
            removedLineCount: removedLineCount,
            clippedDiff: clippedDiffLines.joined(separator: "\n")
        )

        return LaTeXCommitDiffSummary(
            projectName: rawDiff.projectDisplayName,
            changedFiles: rawDiff.changedFiles,
            touchedSections: touchedSections,
            addedBibKeys: addedBibKeys,
            citedKeysAdded: citedKeysAdded,
            addedFigures: addedFigures,
            modifiedTablesCount: modifiedTablesCount,
            modifiedMathBlocksCount: modifiedMathBlocksCount,
            addedLineCount: addedLineCount,
            removedLineCount: removedLineCount,
            semanticBadges: badges,
            promptContext: promptContext,
            heuristicSuggestion: heuristic
        )
    }

    // MARK: - Private Helpers

    private static func buildCombinedDiffText(from rawDiff: ProjectGitDiffRaw) -> String {
        var chunks: [String] = []
        if !rawDiff.unifiedDiff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            chunks.append(rawDiff.unifiedDiff)
        }
        for path in rawDiff.untrackedExcerpts.keys.sorted() {
            guard !isIgnoredMetadataOrBinaryPath(path),
                  let excerpt = rawDiff.untrackedExcerpts[path],
                  !excerpt.isEmpty else { continue }
            let addedLines = excerpt
                .components(separatedBy: .newlines)
                .prefix(40)
                .map { "+\($0)" }
                .joined(separator: "\n")
            chunks.append("--- /dev/null\n+++ b/\(path)\n@@ -0,0 +1 @@\n\(addedLines)")
        }
        return chunks.joined(separator: "\n")
    }

    private static func isIgnoredMetadataOrBinaryPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        if lower.contains(".latexap-workspace.json") || lower.contains(".latexap-project.json") {
            return true
        }
        if lower.hasSuffix(".pdf") && !lower.contains("/figures/") {
            return true
        }
        return false
    }

    private static func shouldIncludeLineInPromptDiff(_ line: String) -> Bool {
        if line.hasPrefix("index ") || line.hasPrefix("new file mode") || line.hasPrefix("deleted file mode") {
            return false
        }
        if line.hasPrefix("Binary files ") {
            return false
        }
        return !line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func clipSingleLine(_ line: String, maxLength: Int) -> String {
        guard line.count > maxLength else { return line }
        let prefix = String(line.prefix(maxLength - 3))
        return "\(prefix)..."
    }

    private static func indexSectionsByLine(in source: String) -> [(line: Int, title: String)] {
        guard !source.isEmpty else { return [] }
        let lines = source.components(separatedBy: .newlines)
        var result: [(Int, String)] = []
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }
            if let title = firstCapture(of: sectionCommandRegex, in: line) {
                result.append((idx + 1, title))
            }
        }
        return result
    }

    private static func nearestSectionTitle(forLine line: Int, in index: [(line: Int, title: String)]) -> String? {
        var matched: String?
        for entry in index where entry.line <= line + 2 {
            matched = entry.title
        }
        return matched
    }

    private static func parseNewHunkStartLine(_ line: String) -> Int? {
        guard line.hasPrefix("@@"),
              let val = firstCapture(of: hunkHeaderRegex, in: line) else {
            return nil
        }
        return Int(val)
    }

    private static func extractSignals(
        from content: String,
        isAddition: Bool,
        recordSection: (String) -> Void,
        addedBibKeys: inout [String],
        seenBibKeys: inout Set<String>,
        citedKeysAdded: inout [String],
        seenCitedKeys: inout Set<String>,
        addedFigures: inout [String],
        seenFigures: inout Set<String>,
        modifiedTablesCount: inout Int,
        modifiedMathBlocksCount: inout Int,
        modifiedAbstract: inout Bool,
        modifiedTitleOrPreamble: inout Bool
    ) {
        let trimmed = content.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("%") { return }

        for sectionTitle in allCaptures(of: sectionCommandRegex, in: content) {
            recordSection(sectionTitle)
        }
        if content.contains("\\begin{abstract}") || content.contains("\\end{abstract}") {
            modifiedAbstract = true
        }
        if firstCapture(of: titleCommandRegex, in: content) != nil ||
            trimmed.hasPrefix("\\usepackage") ||
            trimmed.hasPrefix("\\documentclass") {
            modifiedTitleOrPreamble = true
        }

        if isAddition {
            for bibKey in allCaptures(of: bibEntryRegex, in: content) {
                let cleanKey = bibKey.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanKey.isEmpty, seenBibKeys.insert(cleanKey).inserted {
                    addedBibKeys.append(cleanKey)
                }
            }
            for rawCiteGroup in allCaptures(of: citeCommandRegex, in: content) {
                for key in rawCiteGroup.split(separator: ",") {
                    let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanKey.isEmpty, seenCitedKeys.insert(cleanKey).inserted {
                        citedKeysAdded.append(cleanKey)
                    }
                }
            }
            for figPath in allCaptures(of: includeGraphicsRegex, in: content) {
                let leaf = (figPath.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).lastPathComponent
                if !leaf.isEmpty, seenFigures.insert(leaf).inserted {
                    addedFigures.append(leaf)
                }
            }
        }

        if hasMatch(of: tableEnvRegex, in: content) {
            modifiedTablesCount += 1
        }
        if hasMatch(of: mathEnvRegex, in: content) {
            modifiedMathBlocksCount += 1
        }
    }

    private static func buildSemanticBadges(
        touchedSections: [String],
        addedBibKeys: [String],
        citedKeysAdded: [String],
        addedFigures: [String],
        modifiedTablesCount: Int,
        modifiedMathBlocksCount: Int,
        modifiedTitleOrPreamble: Bool
    ) -> [String] {
        var badges: [String] = []
        for sec in touchedSections.prefix(3) {
            badges.append("§ \(sec)")
        }
        if !addedBibKeys.isEmpty {
            badges.append("+\(addedBibKeys.count) BibTeX")
        } else if !citedKeysAdded.isEmpty {
            badges.append("+\(citedKeysAdded.count) Cite\(citedKeysAdded.count == 1 ? "" : "s")")
        }
        if !addedFigures.isEmpty {
            badges.append("+\(addedFigures.count) Figure\(addedFigures.count == 1 ? "" : "s")")
        }
        if modifiedTablesCount > 0 {
            badges.append("Table")
        }
        if modifiedMathBlocksCount > 0 {
            badges.append("Math")
        }
        if badges.isEmpty && modifiedTitleOrPreamble {
            badges.append("Preamble")
        }
        return badges
    }

    private static func buildHeuristicSuggestion(
        projectName: String,
        changedFiles: [GitFileChange],
        touchedSections: [String],
        addedBibKeys: [String],
        citedKeysAdded: [String],
        addedFigures: [String],
        modifiedTablesCount: Int,
        modifiedMathBlocksCount: Int,
        modifiedTitleOrPreamble: Bool,
        addedLineCount: Int,
        removedLineCount: Int
    ) -> CommitMessageSuggestion {
        let nonMetaFiles = changedFiles.filter { !isIgnoredMetadataOrBinaryPath($0.relativePath) }
        let onlyBibChanged = !nonMetaFiles.isEmpty && nonMetaFiles.allSatisfy { $0.fileName.lowercased().hasSuffix(".bib") }

        var subject: String
        if onlyBibChanged && !addedBibKeys.isEmpty {
            let previewKeys = addedBibKeys.prefix(2).joined(separator: ", ")
            let suffix = addedBibKeys.count > 2 ? " (+\(addedBibKeys.count - 2) more)" : ""
            subject = "Citations: Add \(previewKeys)\(suffix) to bibliography"
        } else if !touchedSections.isEmpty {
            let sectionPhrase: String
            if touchedSections.count == 1 {
                sectionPhrase = touchedSections[0]
            } else if touchedSections.count == 2 {
                sectionPhrase = "\(touchedSections[0]) and \(touchedSections[1])"
            } else {
                sectionPhrase = "\(touchedSections[0]), \(touchedSections[1]) (+\(touchedSections.count - 2) more)"
            }

            var extras: [String] = []
            if !addedFigures.isEmpty {
                extras.append("add \(addedFigures.count) figure\(addedFigures.count == 1 ? "" : "s")")
            }
            if !addedBibKeys.isEmpty {
                extras.append("add \(addedBibKeys.count) BibTeX entr\(addedBibKeys.count == 1 ? "y" : "ies")")
            } else if !citedKeysAdded.isEmpty {
                extras.append("cite \(citedKeysAdded.prefix(2).joined(separator: ", "))")
            } else if modifiedMathBlocksCount > 0 {
                extras.append("refine equations")
            } else if modifiedTablesCount > 0 {
                extras.append("update table")
            }

            let verb = removedLineCount == 0 && addedLineCount > 8 ? "Draft" : "Update"
            let extraSuffix = extras.isEmpty ? "" : " and \(extras[0])"
            subject = "Revisions: \(verb) \(sectionPhrase)\(extraSuffix)"
        } else if !addedFigures.isEmpty {
            let names = addedFigures.prefix(2).joined(separator: ", ")
            subject = "Figures: Add \(names)"
        } else if !addedBibKeys.isEmpty {
            let keys = addedBibKeys.prefix(2).joined(separator: ", ")
            subject = "Citations: Add BibTeX references (\(keys))"
        } else if modifiedTablesCount > 0 {
            subject = "Revisions: Update table layout in \(projectName)"
        } else if modifiedMathBlocksCount > 0 {
            subject = "Revisions: Update mathematical equations in \(projectName)"
        } else if modifiedTitleOrPreamble {
            subject = "Revisions: Update preamble and title metadata in \(projectName)"
        } else if let primary = nonMetaFiles.first ?? changedFiles.first {
            let verb = (primary.status == "A" || primary.status == "??") ? "Add" : "Update"
            subject = "Revisions: \(verb) \(primary.fileName) in \(projectName)"
        } else {
            subject = "Revisions: Update \(projectName)"
        }

        if subject.count > 72 {
            subject = String(subject.prefix(69)).trimmingCharacters(in: .whitespaces) + "..."
        }

        return CommitMessageSuggestion(
            subject: subject,
            details: nil,
            engineBadge: "LaTeX Diff Analyzer",
            isLLMGenerated: false
        )
    }

    private static func buildLLMPromptContext(
        projectName: String,
        changedFiles: [GitFileChange],
        touchedSections: [String],
        addedBibKeys: [String],
        citedKeysAdded: [String],
        addedFigures: [String],
        modifiedTablesCount: Int,
        modifiedMathBlocksCount: Int,
        addedLineCount: Int,
        removedLineCount: Int,
        clippedDiff: String
    ) -> String {
        var headerLines: [String] = [
            "Project: \(projectName)",
            "Line delta: +\(addedLineCount) / -\(removedLineCount)"
        ]
        let fileSummaries = changedFiles
            .filter { !isIgnoredMetadataOrBinaryPath($0.relativePath) }
            .prefix(8)
            .map { "\($0.statusLabel): \($0.fileName)" }
        if !fileSummaries.isEmpty {
            headerLines.append("Changed files: \(fileSummaries.joined(separator: ", "))")
        }
        if !touchedSections.isEmpty {
            headerLines.append("LaTeX sections touched: \(touchedSections.prefix(5).joined(separator: ", "))")
        }
        if !addedBibKeys.isEmpty {
            headerLines.append("New BibTeX entries: \(addedBibKeys.prefix(5).joined(separator: ", "))")
        }
        if !citedKeysAdded.isEmpty {
            headerLines.append("Citations added in prose: \(citedKeysAdded.prefix(5).joined(separator: ", "))")
        }
        if !addedFigures.isEmpty {
            headerLines.append("Figures added/updated: \(addedFigures.prefix(4).joined(separator: ", "))")
        }
        if modifiedTablesCount > 0 {
            headerLines.append("Tables modified: yes")
        }
        if modifiedMathBlocksCount > 0 {
            headerLines.append("Math equations/theorems modified: yes")
        }

        return """
        \(headerLines.joined(separator: "\n"))

        Unified diff excerpt:
        \(clippedDiff.isEmpty ? "(No text diff available)" : clippedDiff)
        """
    }

    private static func stripSimpleLaTeXFormatting(_ raw: String) -> String {
        var cleaned = raw
        if let cmdRegex = try? NSRegularExpression(pattern: #"\\[A-Za-z]+\*?\{([^}]*)\}"#) {
            let ns = cleaned as NSString
            cleaned = cmdRegex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: "$1"
            )
        }
        cleaned = cleaned.replacingOccurrences(of: "~", with: " ")
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstCapture(of regex: NSRegularExpression?, in text: String) -> String? {
        guard let regex else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1,
              match.range(at: 1).location != NSNotFound else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private static func allCaptures(of regex: NSRegularExpression?, in text: String) -> [String] {
        guard let regex else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else { return nil }
            return ns.substring(with: match.range(at: 1))
        }
    }

    private static func hasMatch(of regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex else { return false }
        let ns = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }
}
