import Foundation

public struct CompilationResult: Sendable {
    public let success: Bool
    public let pdfURL: URL?
    public let pdfData: Data?
    public let synctexURL: URL?
    public let synctexData: SyncTeXData?
    public let diagnostics: [LaTeXDiagnostic]
    public let logOutput: String
    public let durationMs: Int
    public let fastPass: Bool

    public init(
        success: Bool,
        pdfURL: URL?,
        pdfData: Data? = nil,
        synctexURL: URL? = nil,
        synctexData: SyncTeXData?,
        diagnostics: [LaTeXDiagnostic],
        logOutput: String,
        durationMs: Int,
        fastPass: Bool = false
    ) {
        self.success = success
        self.pdfURL = pdfURL
        self.pdfData = pdfData
        self.synctexURL = synctexURL
        self.synctexData = synctexData
        self.diagnostics = diagnostics
        self.logOutput = logOutput
        self.durationMs = durationMs
        self.fastPass = fastPass
    }
}

public actor TectonicService {
    private let workspaceDir: URL
    private var currentProcess: Process?
    private var lastPreambleSignature: Int?
    private var lastAdditionalFilesSignature: Int?
    private var lastStructureSignature: Int?
    private var lastDocumentDirectoryPath: String?
    private var lastCompileSucceeded: Bool = false
    private var lastStagedFontsFingerprint: String?
    private var lastStagedFiguresFingerprint: String?
    private var lastStagedAdditionalPaths: Set<String> = []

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
        assetSearchDirectories: [URL] = [],
        forceFull: Bool = false,
        draftMode: Bool = false,
        parseSyncTeXImmediately: Bool = true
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

        let effectiveSource = draftMode ? Self.applyDraftClassOption(to: source) : source
        let preambleSig = Self.computePreambleSignature(source: effectiveSource, draftMode: draftMode)
        let additionalSig = Self.computeAdditionalFilesSignature(additionalTextFiles)
        let structureSig = Self.computeStructureSignature(source: effectiveSource)
        let docDirPath = documentDirectory?.standardizedFileURL.path

        let preambleChanged = (lastPreambleSignature != preambleSig)
        let additionalChanged = (lastAdditionalFilesSignature != additionalSig)
        let structureChanged = (lastStructureSignature != structureSig)
        let docDirChanged = (lastDocumentDirectoryPath != docDirPath)

        stageFontFiles(from: fontDirectories, into: buildDir)
        stageAdditionalTextFiles(additionalTextFiles, into: buildDir, forceWrite: additionalChanged || !lastCompileSucceeded)
        stageFigureAssets(from: assetSearchDirectories, documentDirectory: documentDirectory, into: buildDir)

        let texFileURL = buildDir.appendingPathComponent("document.tex")
        let pdfFileURL = buildDir.appendingPathComponent("document.pdf")
        let logFileURL = buildDir.appendingPathComponent("document.log")
        let synctexURL = buildDir.appendingPathComponent("document.synctex.gz")
        let auxFileURL = buildDir.appendingPathComponent("document.aux")

        // Only wipe auxiliary files when preamble or document folder changes (e.g. switching biblatex/natbib or document class)
        if preambleChanged || docDirChanged {
            for ext in ["aux", "bbl", "bcf", "blg", "log", "out", "run.xml", "toc", "lof", "lot"] {
                try? FileManager.default.removeItem(at: buildDir.appendingPathComponent("document.\(ext)"))
            }
        } else {
            try? FileManager.default.removeItem(at: logFileURL)
        }

        do {
            try effectiveSource.write(to: texFileURL, atomically: true, encoding: .utf8)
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

        let auxExists = FileManager.default.fileExists(atPath: auxFileURL.path)
        let canFastPass = !forceFull
            && lastCompileSucceeded
            && auxExists
            && !preambleChanged
            && !additionalChanged
            && !structureChanged
            && !docDirChanged
        let useOnlyCached = lastCompileSucceeded && !preambleChanged

        var usedFastPass = canFastPass
        var runOutput = await runTectonicProcess(
            tectonicPath: tectonicPath,
            buildDir: buildDir,
            texFileURL: texFileURL,
            documentDirectory: documentDirectory,
            fontDirectories: fontDirectories,
            assetSearchDirectories: assetSearchDirectories,
            fastPass: usedFastPass,
            onlyCached: useOnlyCached
        )

        if runOutput.exitCode != 0
            && (useOnlyCached || usedFastPass)
            && Self.shouldRetryFullCompile(stderr: runOutput.stdErrStr) {
            usedFastPass = false
            runOutput = await runTectonicProcess(
                tectonicPath: tectonicPath,
                buildDir: buildDir,
                texFileURL: texFileURL,
                documentDirectory: documentDirectory,
                fontDirectories: fontDirectories,
                assetSearchDirectories: assetSearchDirectories,
                fastPass: false,
                onlyCached: false
            )
        }

        let stdOutStr = runOutput.stdOutStr
        let stdErrStr = runOutput.stdErrStr
        let exitCode = runOutput.exitCode
        let texLogStr = (try? String(contentsOf: logFileURL, encoding: .utf8)) ?? ""

        let combinedConsole = [stdOutStr, stdErrStr, texLogStr]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n--- TeX Transcript (document.log) ---\n")

        let elapsedNs = DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds
        let durationMs = Int(elapsedNs / 1_000_000)

        let diagnostics = Self.parseDiagnostics(stderr: stdErrStr, stdout: stdOutStr, logFile: texLogStr)
        let pdfExists = exitCode == 0 && FileManager.default.fileExists(atPath: pdfFileURL.path)
        let pdfData = pdfExists ? (try? Data(contentsOf: pdfFileURL)) : nil
        let hasSyncTeXFile = pdfExists && FileManager.default.fileExists(atPath: synctexURL.path)
        let synctexData = (hasSyncTeXFile && parseSyncTeXImmediately)
            ? SyncTeXParser.parse(synctexGzURL: synctexURL)
            : nil

        if pdfExists {
            lastPreambleSignature = preambleSig
            lastAdditionalFilesSignature = additionalSig
            lastStructureSignature = structureSig
            lastDocumentDirectoryPath = docDirPath
            lastCompileSucceeded = true
        } else {
            lastCompileSucceeded = false
        }

        return CompilationResult(
            success: pdfExists,
            pdfURL: pdfExists ? pdfFileURL : nil,
            pdfData: pdfData,
            synctexURL: hasSyncTeXFile ? synctexURL : nil,
            synctexData: synctexData,
            diagnostics: diagnostics,
            logOutput: combinedConsole,
            durationMs: durationMs,
            fastPass: pdfExists && usedFastPass
        )
    }

    private func runTectonicProcess(
        tectonicPath: String,
        buildDir: URL,
        texFileURL: URL,
        documentDirectory: URL?,
        fontDirectories: [URL],
        assetSearchDirectories: [URL],
        fastPass: Bool,
        onlyCached: Bool
    ) async -> (exitCode: Int32, stdOutStr: String, stdErrStr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tectonicPath)
        process.currentDirectoryURL = documentDirectory ?? buildDir
        var args = [
            "-X",
            "--color", "never",
            "compile",
            "--keep-intermediates",
            "--synctex",
            "--keep-logs"
        ]
        if onlyCached {
            args.append("--only-cached")
        }
        if fastPass {
            args.append(contentsOf: ["--pass", "tex", "--reruns", "0"])
        }
        args.append(contentsOf: ["--outdir", buildDir.path])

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

        final class PipeDrainState: @unchecked Sendable {
            private let lock = NSLock()
            private var outData = Data()
            private var errData = Data()
            func storeOut(_ d: Data) { lock.lock(); outData = d; lock.unlock() }
            func storeErr(_ d: Data) { lock.lock(); errData = d; lock.unlock() }
            func strings() -> (String, String) {
                lock.lock()
                defer { lock.unlock() }
                return (
                    String(data: outData, encoding: .utf8) ?? "",
                    String(data: errData, encoding: .utf8) ?? ""
                )
            }
        }
        let drainState = PipeDrainState()
        let drainGroup = DispatchGroup()
        drainGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            drainState.storeOut(data)
            drainGroup.leave()
        }
        drainGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            drainState.storeErr(data)
            drainGroup.leave()
        }

        let (exitCode, stdOutStr, stdErrStr): (Int32, String, String) = await withCheckedContinuation { continuation in
            process.terminationHandler = { proc in
                let status = proc.terminationStatus
                drainGroup.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    let (outS, errS) = drainState.strings()
                    continuation.resume(returning: (status, outS, errS))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: (-1, "", ""))
            }
        }

        self.currentProcess = nil
        return (exitCode, stdOutStr, stdErrStr)
    }

    private func stageAdditionalTextFiles(
        _ additionalTextFiles: [String: String],
        into buildDir: URL,
        forceWrite: Bool = true
    ) {
        let fm = FileManager.default
        let allowedExtensions: Set<String> = ["bib", "sty", "cls", "tex", "ltx", "tikz", "def", "clo", "bst", "cfg"]
        let reservedNames: Set<String> = ["document.tex", "document.pdf", "document.log", "document.synctex.gz"]
        let resolvedBuildRoot = buildDir.standardizedFileURL.resolvingSymlinksInPath().path
        let buildRootPrefix = resolvedBuildRoot.hasSuffix("/") ? resolvedBuildRoot : resolvedBuildRoot + "/"

        var currentValidPaths = Set<String>()
        for rawName in additionalTextFiles.keys {
            if let validRel = Self.validatedRelativeTextFilePath(rawName, allowedExtensions: allowedExtensions),
               !reservedNames.contains(validRel.lowercased()) {
                currentValidPaths.insert(validRel)
            }
        }

        // Remove any previously staged additional text file that is no longer present (including references.bib)
        var staleCandidates = lastStagedAdditionalPaths.subtracting(currentValidPaths)
        if !currentValidPaths.contains("references.bib") {
            staleCandidates.insert("references.bib")
        }
        for staleRel in staleCandidates {
            let staleURL = buildDir.appendingPathComponent(staleRel).standardizedFileURL
            let resolvedParent = staleURL.deletingLastPathComponent().resolvingSymlinksInPath().path
            if (resolvedParent == resolvedBuildRoot || resolvedParent.hasPrefix(buildRootPrefix)),
               fm.fileExists(atPath: staleURL.path) {
                try? fm.removeItem(at: staleURL)
            }
        }

        for (rawName, content) in additionalTextFiles {
            guard let validRel = Self.validatedRelativeTextFilePath(rawName, allowedExtensions: allowedExtensions),
                  !reservedNames.contains(validRel.lowercased()) else {
                continue
            }
            let destURL = buildDir.appendingPathComponent(validRel).standardizedFileURL
            let parentDir = destURL.deletingLastPathComponent()
            if parentDir.path != buildDir.standardizedFileURL.path {
                try? fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            }
            let parentLinkVals = try? parentDir.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard parentLinkVals?.isSymbolicLink != true else { continue }
            let resolvedParent = parentDir.resolvingSymlinksInPath().path
            guard resolvedParent == resolvedBuildRoot || resolvedParent.hasPrefix(buildRootPrefix) else {
                continue
            }
            if let linkVals = try? destURL.resourceValues(forKeys: [.isSymbolicLinkKey]),
               linkVals.isSymbolicLink == true {
                continue
            }
            if !forceWrite && fm.fileExists(atPath: destURL.path) {
                continue
            }
            try? content.write(to: destURL, atomically: true, encoding: .utf8)
        }
        lastStagedAdditionalPaths = currentValidPaths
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

        guard !candidateDirs.isEmpty else {
            lastStagedFiguresFingerprint = nil
            return
        }

        let currentFingerprint = Self.directoryListingFingerprint(for: candidateDirs, allowedExtensions: allowedExtensions)
        if currentFingerprint == lastStagedFiguresFingerprint,
           fm.fileExists(atPath: buildFiguresDir.path) {
            return
        }

        // Clean stale staged symlinks inside buildDir/figures only when asset directories actually changed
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
        lastStagedFiguresFingerprint = currentFingerprint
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

    public static func validatedRelativeTextFilePath(
        _ rawPath: String,
        allowedExtensions: Set<String> = ["bib", "sty", "cls", "tex", "ltx", "tikz", "def", "clo", "bst", "cfg"]
    ) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("\\"),
              !trimmed.contains("\\"),
              !trimmed.contains(":"),
              !trimmed.contains("\0") else {
            return nil
        }
        let hasControl = trimmed.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        guard !hasControl else { return nil }

        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty,
              parts.count <= 6,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") }) else {
            return nil
        }
        let leaf = parts.last ?? ""
        let ext = URL(fileURLWithPath: leaf).pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else { return nil }
        return parts.joined(separator: "/")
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
        let fileDirs = fontDirectories.filter(\.isFileURL)
        let currentFingerprint = Self.directoryListingFingerprint(for: fileDirs, allowedExtensions: allowedExtensions)
        if currentFingerprint == lastStagedFontsFingerprint {
            return
        }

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
        for dir in fileDirs {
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
        lastStagedFontsFingerprint = currentFingerprint
    }

    private static func directoryListingFingerprint(for directories: [URL], allowedExtensions: Set<String>) -> String {
        let fm = FileManager.default
        var entries: [String] = []
        for dir in directories {
            let dirPath = dir.standardizedFileURL.path
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                entries.append("\(dirPath):empty")
                continue
            }
            for file in files {
                let ext = file.pathExtension.lowercased()
                guard allowedExtensions.contains(ext) else { continue }
                let vals = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                guard vals?.isRegularFile == true, vals?.isSymbolicLink != true else { continue }
                let mtime = vals?.contentModificationDate?.timeIntervalSince1970 ?? 0
                let size = vals?.fileSize ?? 0
                entries.append("\(file.standardizedFileURL.path)|\(size)|\(mtime)")
            }
        }
        entries.sort()
        return entries.joined(separator: ";")
    }

    private static func stripTeXComment(_ line: String) -> Substring {
        let utf8 = Array(line.utf8)
        for idx in utf8.indices where utf8[idx] == UInt8(ascii: "%") {
            var backslashes = 0
            var j = idx
            while j > 0 && utf8[j - 1] == UInt8(ascii: "\\") {
                backslashes += 1
                j -= 1
            }
            if backslashes % 2 == 0 {
                if let strIdx = String.Index(utf16Offset: 0, in: line) as String.Index? {
                    _ = strIdx
                }
                let prefixData = Data(utf8[..<idx])
                if let decoded = String(data: prefixData, encoding: .utf8) {
                    return Substring(decoded)
                }
            }
        }
        return Substring(line)
    }

    public static func computePreambleSignature(source: String, draftMode: Bool) -> Int {
        var hasher = Hasher()
        hasher.combine(draftMode)
        let preamble: Substring
        if let range = source.range(of: "\\begin{document}") {
            preamble = source[..<range.lowerBound]
        } else {
            preamble = Substring(source)
        }
        for rawLine in preamble.split(separator: "\n", omittingEmptySubsequences: false) {
            let cleaned = stripTeXComment(String(rawLine)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                hasher.combine(cleaned)
            }
        }
        return hasher.finalize()
    }

    private static func computeAdditionalFilesSignature(_ files: [String: String]) -> Int {
        var hasher = Hasher()
        for key in files.keys.sorted() {
            hasher.combine(key)
            hasher.combine(files[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        }
        return hasher.finalize()
    }

    public static func computeStructureSignature(source: String) -> Int {
        let structuralPrefixes = [
            "\\cite", "\\nocite", "\\parencite", "\\textcite", "\\autocite", "\\footcite",
            "\\bibliography", "\\printbibliography", "\\addbibresource",
            "\\label", "\\ref", "\\eqref", "\\pageref", "\\autoref", "\\cref", "\\Cref",
            "\\section", "\\subsection", "\\subsubsection", "\\chapter", "\\part", "\\caption",
            "\\tableofcontents", "\\listoffigures", "\\listoftables",
            "\\input", "\\include", "\\bibitem"
        ]
        var hasher = Hasher()
        let body: Substring
        if let range = source.range(of: "\\begin{document}") {
            body = source[range.lowerBound...]
        } else {
            body = Substring(source)
        }
        for rawLine in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let active = String(stripTeXComment(String(rawLine)))
            var searchStart = active.startIndex
            while searchStart < active.endIndex,
                  let bsIdx = active[searchStart...].firstIndex(of: "\\") {
                let tail = active[bsIdx...]
                if structuralPrefixes.contains(where: { tail.hasPrefix($0) }) {
                    if let closeBrace = tail.firstIndex(of: "}") {
                        let nextIdx = active.index(after: closeBrace)
                        hasher.combine(String(tail[..<nextIdx]).trimmingCharacters(in: .whitespaces))
                        searchStart = nextIdx
                    } else {
                        hasher.combine(String(tail.prefix(96)).trimmingCharacters(in: .whitespaces))
                        searchStart = active.index(after: bsIdx)
                    }
                } else {
                    searchStart = active.index(after: bsIdx)
                }
            }
        }
        return hasher.finalize()
    }

    /// Injects `draft` into `\documentclass` on the exact same line so diagnostic and SyncTeX line numbers never shift.
    public static func applyDraftClassOption(to source: String) -> String {
        var lines = source.components(separatedBy: "\n")
        for i in lines.indices {
            let active = String(stripTeXComment(lines[i]))
            guard let range = active.range(of: "\\documentclass") else { continue }
            let offset = active.distance(from: active.startIndex, to: range.upperBound)
            let line = lines[i]
            guard let lineAfterCmd = line.index(line.startIndex, offsetBy: offset, limitedBy: line.endIndex) else {
                continue
            }
            let suffix = line[lineAfterCmd...]
            let trimmed = suffix.drop { $0 == " " || $0 == "\t" }
            let wsCount = suffix.count - trimmed.count
            let insertAt = line.index(lineAfterCmd, offsetBy: wsCount)
            if trimmed.first == "[" {
                var modified = line
                let afterBracket = modified.index(after: insertAt)
                modified.insert(contentsOf: "draft,", at: afterBracket)
                lines[i] = modified
                break
            } else if trimmed.first == "{" {
                var modified = line
                modified.insert(contentsOf: "[draft]", at: insertAt)
                lines[i] = modified
                break
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func shouldRetryFullCompile(stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("only-cached")
            || lower.contains("not found in cache")
            || lower.contains("cannot fetch")
            || lower.contains("network")
            || lower.contains("file ended while scanning use of")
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
