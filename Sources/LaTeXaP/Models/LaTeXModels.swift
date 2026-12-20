import Foundation

public enum DiagnosticSeverity: String, Codable, Sendable, CaseIterable {
    case error = "Error"
    case warning = "Warning"
    case info = "Info"
}

public struct LaTeXDiagnostic: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let line: Int?
    public let severity: DiagnosticSeverity
    public let message: String
    public let rawLine: String

    public init(id: UUID = UUID(), line: Int?, severity: DiagnosticSeverity, message: String, rawLine: String = "") {
        self.id = id
        self.line = line
        self.severity = severity
        self.message = message
        self.rawLine = rawLine
    }
}

public enum CompilationState: Equatable, Sendable {
    case idle
    case compiling(status: String)
    case success(durationMs: Int, pageCount: Int)
    case failed(errorCount: Int)
}

public struct DocumentOutlineItem: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let title: String
    public let level: Int // 1 = section, 2 = subsection, 3 = subsubsection, 4 = expl3 function
    public let line: Int
    public let badge: String
    public let relativeFile: String?

    public init(
        title: String,
        level: Int,
        line: Int,
        badge: String,
        relativeFile: String? = nil
    ) {
        self.title = title
        self.level = level
        self.line = line
        self.badge = badge
        self.relativeFile = relativeFile
    }
}

public enum OutlineParser {
    private static let sectionRegex = try? NSRegularExpression(
        pattern: #"\\(part|chapter|section|subsection|subsubsection)\*?\{([^}]+)\}"#
    )
    private static let cmdRegex = try? NSRegularExpression(
        pattern: #"\\(NewDocumentCommand|ProvideDocumentCommand|DeclareDocumentCommand|NewExpandableDocumentCommand|cs_new(?:_protected)?:\w+)\s*\{?(\\[a-zA-Z0-9_:@]+)\}?"#
    )
    private static let envRegex = try? NSRegularExpression(
        pattern: #"\\(NewDocumentEnvironment|DeclareDocumentEnvironment)\s*\{([^}]+)\}"#
    )
    private static let includeDirectiveRegex = try? NSRegularExpression(
        pattern: #"\\(?:input|include|subfile)\s*\{([^{}]+)\}"#
    )

    public static func extractIncludedSubfilePaths(in source: String) -> [String] {
        guard source.contains("\\"),
              (source.contains("\\input") || source.contains("\\include") || source.contains("\\subfile")),
              let regex = includeDirectiveRegex else {
            return []
        }
        var results: [String] = []
        let lines = source.components(separatedBy: .newlines)
        for lineText in lines {
            guard lineText.contains("\\") else { continue }
            let trimmed = lineText.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }
            let codeOnly = stripUnescapedLineComment(in: lineText)
            let nsLine = codeOnly as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            for match in regex.matches(in: codeOnly, range: fullRange) where match.numberOfRanges >= 2 {
                let rawArg = nsLine.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rawArg.isEmpty else { continue }
                let normalized = normalizeTeXSubfilePath(rawArg)
                if !normalized.isEmpty, !results.contains(normalized) {
                    results.append(normalized)
                }
            }
        }
        return results
    }

    public static func normalizeTeXSubfilePath(_ rawPath: String) -> String {
        var cleaned = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix("./") {
            cleaned.removeFirst(2)
        }
        guard !cleaned.isEmpty else { return "" }
        let ext = (cleaned as NSString).pathExtension
        if ext.isEmpty {
            cleaned += ".tex"
        }
        return cleaned
    }

    private static func stripUnescapedLineComment(in line: String) -> String {
        guard line.contains("%") else { return line }
        let chars = Array(line)
        var backslashRun = 0
        for i in 0..<chars.count {
            if chars[i] == "\\" {
                backslashRun += 1
            } else {
                if chars[i] == "%" && backslashRun % 2 == 0 {
                    return String(chars[0..<i])
                }
                backslashRun = 0
            }
        }
        return line
    }

    public static func parse(source: String, relativeFile: String? = nil) -> [DocumentOutlineItem] {
        guard source.contains("\\") else { return [] }
        var items: [DocumentOutlineItem] = []
        let lines = source.components(separatedBy: .newlines)

        for (index, lineText) in lines.enumerated() {
            guard lineText.contains("\\") else { continue }
            let lineNum = index + 1
            let trimmed = lineText.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }

            let nsLine = lineText as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if let match = sectionRegex?.firstMatch(in: lineText, range: fullRange), match.numberOfRanges >= 3 {
                let kind = nsLine.substring(with: match.range(at: 1))
                let title = nsLine.substring(with: match.range(at: 2))
                let level: Int
                switch kind {
                case "part", "chapter", "section": level = 1
                case "subsection": level = 2
                default: level = 3
                }
                items.append(DocumentOutlineItem(title: title, level: level, line: lineNum, badge: kind, relativeFile: relativeFile))
            } else if let match = cmdRegex?.firstMatch(in: lineText, range: fullRange), match.numberOfRanges >= 3 {
                let defType = nsLine.substring(with: match.range(at: 1))
                let cmdName = nsLine.substring(with: match.range(at: 2))
                let badge = defType.hasPrefix("cs_") ? "expl3" : "xparse"
                items.append(DocumentOutlineItem(title: cmdName, level: 2, line: lineNum, badge: badge, relativeFile: relativeFile))
            } else if let match = envRegex?.firstMatch(in: lineText, range: fullRange), match.numberOfRanges >= 3 {
                let envName = nsLine.substring(with: match.range(at: 2))
                items.append(DocumentOutlineItem(title: "\\begin{\(envName)}", level: 2, line: lineNum, badge: "env", relativeFile: relativeFile))
            }
        }
        return items
    }

    /// Parses `mainSource` and inlines outline headings from `\input{...}` / `\include{...}` subfiles in document order.
    public static func parseProject(mainSource: String, subfiles: [String: String]) -> [DocumentOutlineItem] {
        if subfiles.isEmpty {
            return parse(source: mainSource, relativeFile: nil)
        }
        guard mainSource.contains("\\") else { return [] }

        var items: [DocumentOutlineItem] = []
        var visitedSubfiles = Set<String>()
        let lines = mainSource.components(separatedBy: .newlines)

        for (index, lineText) in lines.enumerated() {
            guard lineText.contains("\\") else { continue }
            let lineNum = index + 1
            let trimmed = lineText.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }

            let nsLine = lineText as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if let match = sectionRegex?.firstMatch(in: lineText, range: fullRange), match.numberOfRanges >= 3 {
                let kind = nsLine.substring(with: match.range(at: 1))
                let title = nsLine.substring(with: match.range(at: 2))
                let level: Int
                switch kind {
                case "part", "chapter", "section": level = 1
                case "subsection": level = 2
                default: level = 3
                }
                items.append(DocumentOutlineItem(title: title, level: level, line: lineNum, badge: kind, relativeFile: nil))
            } else if let match = cmdRegex?.firstMatch(in: lineText, range: fullRange), match.numberOfRanges >= 3 {
                let defType = nsLine.substring(with: match.range(at: 1))
                let cmdName = nsLine.substring(with: match.range(at: 2))
                let badge = defType.hasPrefix("cs_") ? "expl3" : "xparse"
                items.append(DocumentOutlineItem(title: cmdName, level: 2, line: lineNum, badge: badge, relativeFile: nil))
            } else if let match = envRegex?.firstMatch(in: lineText, range: fullRange), match.numberOfRanges >= 3 {
                let envName = nsLine.substring(with: match.range(at: 2))
                items.append(DocumentOutlineItem(title: "\\begin{\(envName)}", level: 2, line: lineNum, badge: "env", relativeFile: nil))
            }

            if (lineText.contains("\\input") || lineText.contains("\\include") || lineText.contains("\\subfile")),
               let incRegex = includeDirectiveRegex {
                let codeOnly = stripUnescapedLineComment(in: lineText)
                let nsCode = codeOnly as NSString
                for match in incRegex.matches(in: codeOnly, range: NSRange(location: 0, length: nsCode.length)) where match.numberOfRanges >= 2 {
                    let rawArg = nsCode.substring(with: match.range(at: 1))
                    let relPath = normalizeTeXSubfilePath(rawArg)
                    if !relPath.isEmpty, !visitedSubfiles.contains(relPath), let subContent = subfiles[relPath] {
                        visitedSubfiles.insert(relPath)
                        items.append(contentsOf: parse(source: subContent, relativeFile: relPath))
                    }
                }
            }
        }
        return items
    }
}
