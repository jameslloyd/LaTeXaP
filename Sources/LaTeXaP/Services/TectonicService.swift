import Foundation

public struct CompilationResult: Sendable {
    public let success: Bool
    public let pdfURL: URL?
    public let synctexData: SyncTeXData?
    public let diagnostics: [LaTeXDiagnostic]
    public let logOutput: String
    public let durationMs: Int
}

public actor TectonicService {
    private let workspaceDir: URL
    private var currentProcess: Process?

    public init(workspaceDirectory: URL? = nil) {
        if let workspaceDirectory {
            let base = workspaceDirectory.standardizedFileURL
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.workspaceDir = base
        } else {
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("LaTeXaPStudioBuild-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.workspaceDir = base
        }
    }

    public static func locateTectonicBinary() -> String? {
        // 1. Check embedded app bundle Resources or MacOS directory
        if let bundled = Bundle.main.path(forResource: "tectonic", ofType: nil),
           FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let sibling = execDir.appendingPathComponent("tectonic").path
            if FileManager.default.isExecutableFile(atPath: sibling) {
                return sibling
            }
        }

        // 2. Check standard macOS Homebrew / Cargo / system paths
        let candidates = [
            "/opt/homebrew/bin/tectonic",
            "/usr/local/bin/tectonic",
            "\(NSHomeDirectory())/.cargo/bin/tectonic",
            "/usr/bin/tectonic"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    public func cancelRunningCompilation() {
        if let proc = currentProcess, proc.isRunning {
            proc.terminate()
        }
        currentProcess = nil
    }

    public func compile(
        source: String,
        documentDirectory: URL? = nil,
        fontDirectories: [URL] = [],
        additionalTextFiles: [String: String] = [:],
        assetSearchDirectories: [URL] = []
    ) async -> CompilationResult {
        cancelRunningCompilation()
        let startTime = DispatchTime.now()

        guard let tectonicPath = Self.locateTectonicBinary() else {
            let diag = LaTeXDiagnostic(
                line: nil,
                severity: .error,
                message: "Tectonic engine binary not found. Install via `brew install tectonic` or bundle inside LaTeXaP.app."
            )
            return CompilationResult(
                success: false,
                pdfURL: nil,
                synctexData: nil,
                diagnostics: [diag],
                logOutput: diag.message,
                durationMs: 0
            )
        }

        let buildDir = workspaceDir
        try? FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)

        stageFontFiles(from: fontDirectories, into: buildDir)
        stageAdditionalTextFiles(additionalTextFiles, into: buildDir)
        stageFigureAssets(from: assetSearchDirectories, documentDirectory: documentDirectory, into: buildDir)

        let texFileURL = buildDir.appendingPathComponent("document.tex")
        let pdfFileURL = buildDir.appendingPathComponent("document.pdf")
        let logFileURL = buildDir.appendingPathComponent("document.log")
        let synctexURL = buildDir.appendingPathComponent("document.synctex.gz")

        // Remove stale auxiliary files (e.g. .aux/.bbl/.bcf from a previous biblatex or document class run)
        for ext in ["aux", "bbl", "bcf", "blg", "log", "out", "run.xml", "toc", "lof", "lot"] {
            try? FileManager.default.removeItem(at: buildDir.appendingPathComponent("document.\(ext)"))
        }
        do {
            try source.write(to: texFileURL, atomically: true, encoding: .utf8)
        } catch {
            let diag = LaTeXDiagnostic(
                line: nil,
                severity: .error,
                message: "Failed to write temporary TeX source: \(error.localizedDescription)"
            )
            return CompilationResult(
                success: false,
                pdfURL: nil,
                synctexData: nil,
                diagnostics: [diag],
                logOutput: diag.message,
                durationMs: 0
            )
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: tectonicPath)
        process.currentDirectoryURL = documentDirectory ?? buildDir
        var args = [
            "-X",
            "--color", "never",
            "compile",
            "--synctex",
            "--keep-logs",
            "--outdir", buildDir.path
        ]
        var seenSearchPaths = Set<String>()
        var candidateSearchDirs: [URL] = []
        if let docDir = documentDirectory {
            candidateSearchDirs.append(docDir)
        }
        candidateSearchDirs.append(contentsOf: assetSearchDirectories)
        for searchDir in candidateSearchDirs {
            if let validPath = Self.validatedNonSymlinkSearchDirectoryPath(for: searchDir),
               seenSearchPaths.insert(validPath).inserted {
                args.append("-Z")
                args.append("search-path=\(validPath)")
            }
        }
        args.append(texFileURL.path)
        process.arguments = args

        var env = ProcessInfo.processInfo.environment
        let extraPaths = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "\(extraPaths):\(env["PATH"] ?? "")"
        let path = Self.validatedSearchDirectoryPath(for: buildDir)
        if let path {
            if let existingBib = env["BIBINPUTS"], !existingBib.isEmpty {
                env["BIBINPUTS"] = "\(path):\(existingBib)"
            } else {
                env["BIBINPUTS"] = "\(path):"
            }
        }
        Self.injectFontEnvironment(fontDirectories: fontDirectories, into: &env)
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        self.currentProcess = process

        let exitCode: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { proc in
                continuation.resume(returning: proc.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }

        self.currentProcess = nil

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let stdOutStr = String(data: outData, encoding: .utf8) ?? ""
        let stdErrStr = String(data: errData, encoding: .utf8) ?? ""
        let texLogStr = (try? String(contentsOf: logFileURL, encoding: .utf8)) ?? ""

        let combinedConsole = [stdOutStr, stdErrStr, texLogStr]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n--- TeX Transcript (document.log) ---\n")

        let elapsedNs = DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds
        let durationMs = Int(elapsedNs / 1_000_000)

        let diagnostics = Self.parseDiagnostics(stderr: stdErrStr, stdout: stdOutStr, logFile: texLogStr)
        let pdfExists = exitCode == 0 && FileManager.default.fileExists(atPath: pdfFileURL.path)
        let synctexData = pdfExists ? SyncTeXParser.parse(synctexGzURL: synctexURL) : nil

        return CompilationResult(
            success: pdfExists,
            pdfURL: pdfExists ? pdfFileURL : nil,
            synctexData: synctexData,
            diagnostics: diagnostics,
            logOutput: combinedConsole,
            durationMs: durationMs
        )
    }

    private func stageAdditionalTextFiles(_ additionalTextFiles: [String: String], into buildDir: URL) {
        let fm = FileManager.default
        let allowedExtensions: Set<String> = ["bib", "sty", "cls", "tex", "bst", "cfg"]
        let reservedNames: Set<String> = ["document.tex", "document.pdf", "document.log", "document.synctex.gz"]

        // Remove stale references.bib staged in buildDir when caller didn't provide one
        if additionalTextFiles["references.bib"] == nil {
            let staleBib = buildDir.appendingPathComponent("references.bib")
            if fm.fileExists(atPath: staleBib.path) {
                try? fm.removeItem(at: staleBib)
            }
        }

        for (rawName, content) in additionalTextFiles {
            guard let validLeaf = Self.validatedTextFileLeaf(rawName, allowedExtensions: allowedExtensions),
                  !reservedNames.contains(validLeaf.lowercased()) else {
                continue
            }
            let destURL = buildDir.appendingPathComponent(validLeaf).standardizedFileURL
            try? content.write(to: destURL, atomically: true, encoding: .utf8)
        }
    }

    private func stageFigureAssets(
        from assetSearchDirectories: [URL],
        documentDirectory: URL?,
        into buildDir: URL
    ) {
        let fm = FileManager.default
        let allowedExtensions: Set<String> = ["png", "jpg", "jpeg", "pdf", "tiff", "tif", "eps", "svg"]
        let buildFiguresDir = buildDir.appendingPathComponent("figures", isDirectory: true)
        let buildFigLinkVals = try? buildFiguresDir.resourceValues(forKeys: [.isSymbolicLinkKey])
        if buildFigLinkVals?.isSymbolicLink == true {
            return
        }

        // Clean stale staged symlinks inside buildDir/figures
        if let existing = try? fm.contentsOfDirectory(
            at: buildFiguresDir,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) {
            for item in existing {
                let vals = try? item.resourceValues(forKeys: [.isSymbolicLinkKey])
                if vals?.isSymbolicLink == true {
                    try? fm.removeItem(at: item)
                }
            }
        }

        func isSafeNonSymlinkDirectory(_ url: URL, containedInside parent: URL? = nil) -> Bool {
            let std = url.standardizedFileURL
            let vals = try? std.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            guard vals?.isSymbolicLink != true, vals?.isDirectory == true else {
                return false
            }
            if let parent {
                let resolvedParent = parent.standardizedFileURL.resolvingSymlinksInPath().path
                let resolvedChild = std.resolvingSymlinksInPath().path
                let prefix = resolvedParent.hasSuffix("/") ? resolvedParent : resolvedParent + "/"
                guard resolvedChild.hasPrefix(prefix) else {
                    return false
                }
            }
            return true
        }

        var candidateDirs: [URL] = []
        for dir in assetSearchDirectories where dir.isFileURL {
            if isSafeNonSymlinkDirectory(dir) {
                candidateDirs.append(dir)
                let nested = dir.appendingPathComponent("figures", isDirectory: true)
                if fm.fileExists(atPath: nested.path), isSafeNonSymlinkDirectory(nested, containedInside: dir) {
                    candidateDirs.append(nested)
                }
            }
        }
        if let docDir = documentDirectory, docDir.isFileURL {
            let docFigures = docDir.appendingPathComponent("figures", isDirectory: true)
            if fm.fileExists(atPath: docFigures.path), isSafeNonSymlinkDirectory(docFigures, containedInside: docDir) {
                candidateDirs.append(docFigures)
            }
        }

        guard !candidateDirs.isEmpty else { return }
        try? fm.createDirectory(at: buildFiguresDir, withIntermediateDirectories: true)

        for dir in candidateDirs {
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for file in files {
                let ext = file.pathExtension.lowercased()
                guard allowedExtensions.contains(ext) else { continue }
                let linkVals = try? file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                guard linkVals?.isSymbolicLink != true, linkVals?.isRegularFile == true else { continue }

                let leaf = file.lastPathComponent
                guard !leaf.contains("/"), !leaf.contains("\\"), !leaf.contains(".."), !leaf.contains("\0") else {
                    continue
                }
                let destLink = buildFiguresDir.appendingPathComponent(leaf)
                if fm.fileExists(atPath: destLink.path) {
                    try? fm.removeItem(at: destLink)
                }
                try? fm.createSymbolicLink(at: destLink, withDestinationURL: file)
            }
        }
    }

    public static func validatedTextFileLeaf(_ rawName: String, allowedExtensions: Set<String> = ["bib", "sty", "cls", "tex", "bst", "cfg"]) -> String? {
        guard !rawName.contains("/"),
              !rawName.contains("\\"),
              !rawName.contains(":"),
              !rawName.contains("\0") else {
            return nil
        }
        let hasControl = rawName.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        guard !hasControl else { return nil }
        let leaf = (rawName as NSString).lastPathComponent
        guard !leaf.isEmpty, leaf != ".", leaf != ".." else {
            return nil
        }
        let ext = URL(fileURLWithPath: leaf).pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else { return nil }
        return leaf
    }

    private static func validatedSearchDirectoryPath(for dir: URL) -> String? {
        guard dir.isFileURL else { return nil }
        let path = dir.standardizedFileURL.path
        guard !path.isEmpty,
              !path.contains(":"),
              !path.contains("\r"),
              !path.contains("\n"),
              !path.contains("\0") else {
            return nil
        }
        return path
    }

    private static func validatedNonSymlinkSearchDirectoryPath(for dir: URL) -> String? {
        guard let path = validatedSearchDirectoryPath(for: dir) else { return nil }
        let std = dir.standardizedFileURL
        let vals = try? std.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard vals?.isSymbolicLink != true, vals?.isDirectory == true else {
            return nil
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: std.path),
           (attrs[.type] as? FileAttributeType) == .typeSymbolicLink {
            return nil
        }
        return path
    }

    private func stageFontFiles(from fontDirectories: [URL], into buildDir: URL) {
        let allowedExtensions: Set<String> = ["ttf", "otf", "ttc"]
        let fm = FileManager.default

        // Clean up previous font symlinks so deleted fonts do not remain staged
        if let existingItems = try? fm.contentsOfDirectory(
            at: buildDir,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) {
            for item in existingItems {
                let ext = item.pathExtension.lowercased()
                guard allowedExtensions.contains(ext) else { continue }
                let values = try? item.resourceValues(forKeys: [.isSymbolicLinkKey])
                if values?.isSymbolicLink == true {
                    try? fm.removeItem(at: item)
                }
            }
        }

        // Create fresh symlinks for each regular, non-symlink font binary in the provided directories
        for dir in fontDirectories where dir.isFileURL {
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for fontFile in files {
                let ext = fontFile.pathExtension.lowercased()
                guard allowedExtensions.contains(ext) else { continue }
                let values = try? fontFile.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
                let destLink = buildDir.appendingPathComponent(fontFile.lastPathComponent)
                if !fm.fileExists(atPath: destLink.path) {
                    try? fm.createSymbolicLink(at: destLink, withDestinationURL: fontFile)
                }
            }
        }
    }

    public static func injectFontEnvironment(fontDirectories: [URL], into env: inout [String: String]) {
        let searchEntries = fontDirectories.compactMap { dir -> String? in
            guard dir.isFileURL else { return nil }
            let path = dir.standardizedFileURL.path
            guard !path.isEmpty,
                  !path.contains(":"),
                  !path.contains("\r"),
                  !path.contains("\n"),
                  !path.contains("\0") else {
                return nil
            }
            return path
        }
        guard !searchEntries.isEmpty else { return }
        let prefix = searchEntries.joined(separator: ":")
        for key in ["OPENTYPEFONTS", "TTFONTS", "OSFONTDIR"] {
            if let existing = env[key], !existing.isEmpty {
                env[key] = "\(prefix):\(existing)"
            } else {
                env[key] = "\(prefix):"
            }
        }
    }

    public static func parseDiagnostics(stderr: String, stdout: String, logFile: String) -> [LaTeXDiagnostic] {
        var results: [LaTeXDiagnostic] = []
        var seenKeys = Set<String>()

        func appendUnique(line: Int?, severity: DiagnosticSeverity, message: String, raw: String) {
            let cleanMsg = message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanMsg.isEmpty else { return }
            // Ignore generic boilerplate error wrapper from tectonic if we already have the specific error
            if cleanMsg == "something bad happened inside XeTeX; its output follows:" ||
               cleanMsg == "the XeTeX engine had an unrecoverable error" ||
               cleanMsg == "halted on potentially-recoverable error as specified" {
                return
            }
            let key = "\(severity.rawValue)-\(line ?? -1)-\(cleanMsg)"
            if seenKeys.insert(key).inserted {
                results.append(LaTeXDiagnostic(line: line, severity: severity, message: cleanMsg, rawLine: raw))
            }
        }

        // 1. Parse Tectonic stderr format:
        // error: document.tex:14: Undefined control sequence.
        // warning: document.tex:22: ...
        let tectonicRegex = try? NSRegularExpression(pattern: #"^(error|warning):\s*(?:[^:]+:(\d+):)?\s*(.+)$"#, options: [.anchorsMatchLines])
        let stderrNS = stderr as NSString
        if let matches = tectonicRegex?.matches(in: stderr, range: NSRange(location: 0, length: stderrNS.length)) {
            for match in matches {
                let kind = stderrNS.substring(with: match.range(at: 1)).lowercased()
                var lineNum: Int?
                if match.range(at: 2).location != NSNotFound {
                    lineNum = Int(stderrNS.substring(with: match.range(at: 2)))
                }
                let msg = stderrNS.substring(with: match.range(at: 3))
                let raw = stderrNS.substring(with: match.range)
                appendUnique(
                    line: lineNum,
                    severity: kind == "error" ? .error : .warning,
                    message: msg,
                    raw: raw
                )
            }
        }

        // 2. Parse TeX log file for `! ...` errors with subsequent `l.<number>` lines, and LaTeX/Package warnings
        let logLines = logFile.components(separatedBy: .newlines)
        var idx = 0
        while idx < logLines.count {
            let line = logLines[idx]
            if line.hasPrefix("! ") {
                let errorMsg = String(line.dropFirst(2))
                var foundLine: Int?
                // Look ahead up to 12 lines for `l.123 ...`
                for lookahead in (idx + 1)..<min(idx + 14, logLines.count) {
                    let candidate = logLines[lookahead]
                    if candidate.hasPrefix("l.") {
                        let digits = candidate.dropFirst(2).prefix { $0.isNumber }
                        if let parsed = Int(digits) {
                            foundLine = parsed
                            break
                        }
                    }
                }
                appendUnique(line: foundLine, severity: .error, message: errorMsg, raw: line)
            } else if line.contains("Warning:") || line.hasPrefix("Overfull \\hbox") || line.hasPrefix("Underfull \\hbox") {
                var lineNum: Int?
                if let range = line.range(of: #"on input line (\d+)"#, options: .regularExpression) {
                    let sub = line[range]
                    let digits = sub.filter { $0.isNumber }
                    lineNum = Int(digits)
                } else if let range = line.range(of: #"lines (\d+)--(\d+)"#, options: .regularExpression) {
                    let sub = line[range]
                    let firstDigits = sub.drop { !$0.isNumber }.prefix { $0.isNumber }
                    lineNum = Int(firstDigits)
                }
                let severity: DiagnosticSeverity = (line.hasPrefix("Overfull") || line.hasPrefix("Underfull")) ? .info : .warning
                appendUnique(line: lineNum, severity: severity, message: line, raw: line)
            } else if line.hasPrefix("note: downloading ") {
                appendUnique(line: nil, severity: .info, message: line, raw: line)
            }
            idx += 1
        }

        // Also capture package download notifications from stderr
        for raw in stderr.components(separatedBy: .newlines) where raw.hasPrefix("note: downloading ") {
            appendUnique(line: nil, severity: .info, message: String(raw.dropFirst("note: ".count)), raw: raw)
        }

        return results.sorted { a, b in
            let rankA = a.severity == .error ? 0 : (a.severity == .warning ? 1 : 2)
            let rankB = b.severity == .error ? 0 : (b.severity == .warning ? 1 : 2)
            if rankA != rankB { return rankA < rankB }
            return (a.line ?? Int.max) < (b.line ?? Int.max)
        }
    }
}
