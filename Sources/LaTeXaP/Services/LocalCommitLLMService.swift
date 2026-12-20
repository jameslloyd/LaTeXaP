import CryptoKit
import Darwin
import Foundation

public enum LocalCommitLLMError: LocalizedError, Equatable, Sendable {
    case unsupportedArchitecture
    case unsafeStorageDirectory(String)
    case nonLoopbackEndpointRejected(String)
    case downloadFailed(String)
    case checksumMismatch(expected: String, actual: String)
    case archiveExtractionFailed(String)
    case runtimeNotInstalled
    case inferenceFailed(String)
    case inferenceTimedOut

    public var errorDescription: String? {
        switch self {
        case .unsupportedArchitecture:
            return "On-device Metal GGUF inference requires an Apple Silicon (arm64) Mac."
        case .unsafeStorageDirectory(let detail):
            return "Refused to use unsafe local LLM storage path: \(detail)"
        case .nonLoopbackEndpointRejected(let host):
            return "Rejected non-local Ollama host '\(host)'. Diffs never leave this Mac."
        case .downloadFailed(let reason):
            return "Download failed: \(reason)"
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 verification failed (expected \(expected.prefix(12))…, got \(actual.prefix(12))…)."
        case .archiveExtractionFailed(let detail):
            return "Failed to unpack Apple Silicon Metal runtime: \(detail)"
        case .runtimeNotInstalled:
            return "Local Apple Silicon LLM model is not installed yet."
        case .inferenceFailed(let reason):
            return "Local LLM generation failed: \(reason)"
        case .inferenceTimedOut:
            return "Local LLM generation timed out."
        }
    }
}

public protocol CommitMessageGenerating: Sendable {
    var isAppleSiliconNative: Bool { get }
    func storageDirectoryURL() async -> URL
    func installedPresets() async -> Set<LocalGGUFModelPreset>
    func currentInstallState(for preset: LocalGGUFModelPreset) async -> LocalLLMInstallState
    func detectLocalOllamaModels() async -> [String]
    func installModelPreset(
        _ preset: LocalGGUFModelPreset,
        onProgress: @Sendable @escaping (LocalLLMInstallState) -> Void
    ) async throws
    func deleteModelPreset(_ preset: LocalGGUFModelPreset) async throws
    func generateCommitSuggestion(
        for summary: LaTeXCommitDiffSummary,
        preference: LocalLLMBackendPreference,
        ggufPreset: LocalGGUFModelPreset,
        preferredOllamaModel: String?
    ) async -> CommitMessageSuggestion
}

public actor LocalCommitLLMService: CommitMessageGenerating {
    public static let defaultOllamaBaseURL = URL(string: "http://127.0.0.1:11434")!

    private let baseDirectory: URL
    private let ollamaBaseURL: URL
    private let urlSession: URLSession

    // Warm 3-minute idle-expiring loopback Metal llama-server state (<200ms commit suggestions, 0 MB idle RAM)
    private let warmIdleTimeoutNanoseconds: UInt64 = 180_000_000_000
    private var warmServerProcess: Process?
    private var warmServerPreset: LocalGGUFModelPreset?
    private var warmServerPort: UInt16?
    private var warmServerAPIKey: String?
    private var warmServerIdleTask: Task<Void, Never>?

    public nonisolated var isAppleSiliconNative: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    public init(
        storageDirectory: URL? = nil,
        ollamaBaseURL: URL = LocalCommitLLMService.defaultOllamaBaseURL,
        urlSession: URLSession = .shared
    ) {
        if let storageDirectory {
            self.baseDirectory = storageDirectory.standardizedFileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.baseDirectory = appSupport
                .appendingPathComponent("LaTeXaP", isDirectory: true)
                .appendingPathComponent("LocalLLM", isDirectory: true)
                .standardizedFileURL
        }
        self.ollamaBaseURL = ollamaBaseURL
        self.urlSession = urlSession
    }

    public func storageDirectoryURL() async -> URL {
        baseDirectory
    }

    private var modelsDirectory: URL {
        baseDirectory.appendingPathComponent("models", isDirectory: true)
    }

    private var runtimeDirectory: URL {
        baseDirectory
            .appendingPathComponent("runtime", isDirectory: true)
            .appendingPathComponent("llama-\(LocalLlamaRuntimeRelease.buildTag)", isDirectory: true)
    }

    private var llamaCompletionExecutableURL: URL {
        runtimeDirectory.appendingPathComponent("llama-completion", isDirectory: false)
    }

    private var llamaServerExecutableURL: URL {
        runtimeDirectory.appendingPathComponent("llama-server", isDirectory: false)
    }

    deinit {
        warmServerIdleTask?.cancel()
        if let proc = warmServerProcess, proc.isRunning {
            proc.terminate()
        }
    }

    public func installedPresets() async -> Set<LocalGGUFModelPreset> {
        guard isAppleSiliconNative else { return [] }
        let fm = FileManager.default
        guard fm.fileExists(atPath: llamaCompletionExecutableURL.path),
              fm.isExecutableFile(atPath: llamaCompletionExecutableURL.path) else {
            return []
        }
        var result = Set<LocalGGUFModelPreset>()
        for preset in LocalGGUFModelPreset.allCases {
            let modelURL = modelsDirectory.appendingPathComponent(preset.fileName)
            if !Self.isSymbolicLink(modelURL),
               let vals = try? modelURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               vals.isRegularFile == true,
               Int64(vals.fileSize ?? 0) >= (preset.expectedBytes - 1024) {
                result.insert(preset)
            }
        }
        return result
    }

    public func currentInstallState(for preset: LocalGGUFModelPreset) async -> LocalLLMInstallState {
        guard isAppleSiliconNative else {
            return .unsupportedArchitecture
        }
        let installed = await installedPresets()
        if installed.contains(preset) {
            return .ready(preset: preset)
        }
        return .notInstalled
    }

    // MARK: - Security Validators

    public static func isValidLoopbackOllamaBaseURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    public static func computeSHA256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = try? handle.read(upToCount: 262_144)
            if let chunk, !chunk.isEmpty {
                hasher.update(data: chunk)
                return true
            }
            return false
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func verifySHA256(of fileURL: URL, expectedHex: String) throws -> Bool {
        let actual = try computeSHA256Hex(of: fileURL)
        return actual.caseInsensitiveCompare(expectedHex) == .orderedSame
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        let std = url.standardizedFileURL
        if let vals = try? std.resourceValues(forKeys: [.isSymbolicLinkKey]), vals.isSymbolicLink == true {
            return true
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: std.path),
           (attrs[.type] as? FileAttributeType) == .typeSymbolicLink {
            return true
        }
        return false
    }

    private func prepareSecureDirectories() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: baseDirectory.path), Self.isSymbolicLink(baseDirectory) {
            throw LocalCommitLLMError.unsafeStorageDirectory("Base LocalLLM folder cannot be a symlink.")
        }
        try fm.createDirectory(
            at: modelsDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try fm.createDirectory(
            at: runtimeDirectory.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        if Self.isSymbolicLink(modelsDirectory) || Self.isSymbolicLink(runtimeDirectory.deletingLastPathComponent()) {
            throw LocalCommitLLMError.unsafeStorageDirectory("LocalLLM subdirectories cannot be symlinks.")
        }
    }

    // MARK: - Model & Apple Silicon Metal Runtime Installer

    public func installModelPreset(
        _ preset: LocalGGUFModelPreset,
        onProgress: @Sendable @escaping (LocalLLMInstallState) -> Void
    ) async throws {
        guard isAppleSiliconNative else {
            throw LocalCommitLLMError.unsupportedArchitecture
        }
        try prepareSecureDirectories()
        let fm = FileManager.default

        // Step 1: Ensure Metal llama.cpp arm64 runtime is installed (0% -> 12%)
        let needsRuntime = !fm.isExecutableFile(atPath: llamaCompletionExecutableURL.path)
        if needsRuntime {
            onProgress(.installing(progress: 0.02, stepDescription: "Downloading Apple Silicon Metal engine (~17 MB)…"))
            try await downloadAndInstallMetalRuntime { frac in
                let mapped = 0.02 + frac * 0.10
                onProgress(.installing(progress: mapped, stepDescription: "Installing Apple Silicon Metal engine…"))
            }
        }

        try Task.checkCancellation()

        // Step 2: Ensure GGUF model weights are downloaded and SHA-256 verified (12% -> 100%)
        let destModelURL = modelsDirectory.appendingPathComponent(preset.fileName)
        if fm.fileExists(atPath: destModelURL.path) {
            if (try? Self.verifySHA256(of: destModelURL, expectedHex: preset.expectedSHA256)) == true {
                onProgress(.ready(preset: preset))
                return
            }
            try? fm.removeItem(at: destModelURL)
        }

        let partURL = modelsDirectory.appendingPathComponent("\(preset.fileName).\(UUID().uuidString).part")
        defer { try? fm.removeItem(at: partURL) }

        onProgress(.installing(
            progress: 0.13,
            stepDescription: "Downloading \(preset.shortName) (\(preset.approxSizeLabel))…"
        ))

        let digestHex = try await streamDownloadWithSHA256(
            from: preset.downloadURL,
            to: partURL,
            expectedBytes: preset.expectedBytes
        ) { frac in
            let pct = Int((frac * 100).rounded())
            let mapped = 0.13 + frac * 0.85
            onProgress(.installing(
                progress: mapped,
                stepDescription: "Downloading \(preset.shortName) (\(pct)% of \(preset.approxSizeLabel))…"
            ))
        }

        guard digestHex.caseInsensitiveCompare(preset.expectedSHA256) == .orderedSame else {
            throw LocalCommitLLMError.checksumMismatch(expected: preset.expectedSHA256, actual: digestHex)
        }

        onProgress(.installing(progress: 0.99, stepDescription: "Verifying SHA-256 integrity…"))
        if fm.fileExists(atPath: destModelURL.path) {
            try? fm.removeItem(at: destModelURL)
        }
        try fm.moveItem(at: partURL, to: destModelURL)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destModelURL.path)
        onProgress(.ready(preset: preset))
    }

    public func deleteModelPreset(_ preset: LocalGGUFModelPreset) async throws {
        if warmServerPreset == preset {
            shutdownWarmLlamaServer()
        }
        let modelURL = modelsDirectory.appendingPathComponent(preset.fileName)
        guard !Self.isSymbolicLink(modelURL) else {
            throw LocalCommitLLMError.unsafeStorageDirectory("Refused to delete symlinked model file.")
        }
        if FileManager.default.fileExists(atPath: modelURL.path) {
            try FileManager.default.removeItem(at: modelURL)
        }
    }

    private func downloadAndInstallMetalRuntime(
        onFraction: @Sendable @escaping (Double) -> Void
    ) async throws {
        let fm = FileManager.default
        let stagingDir = baseDirectory.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stagingDir) }

        let archiveURL = stagingDir.appendingPathComponent(LocalLlamaRuntimeRelease.archiveName)
        let digest = try await streamDownloadWithSHA256(
            from: LocalLlamaRuntimeRelease.downloadURL,
            to: archiveURL,
            expectedBytes: LocalLlamaRuntimeRelease.expectedBytes,
            onFraction: onFraction
        )
        guard digest.caseInsensitiveCompare(LocalLlamaRuntimeRelease.expectedSHA256) == .orderedSame else {
            throw LocalCommitLLMError.checksumMismatch(
                expected: LocalLlamaRuntimeRelease.expectedSHA256,
                actual: digest
            )
        }

        let unpackDir = stagingDir.appendingPathComponent("unpacked", isDirectory: true)
        try fm.createDirectory(at: unpackDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let tarRes = try await Self.runSubprocess(
            executable: URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: ["-xzf", archiveURL.path, "-C", unpackDir.path],
            timeoutSeconds: 30
        )
        guard tarRes.exitCode == 0 else {
            throw LocalCommitLLMError.archiveExtractionFailed(tarRes.stderr)
        }

        let extractedFolder = unpackDir.appendingPathComponent("llama-\(LocalLlamaRuntimeRelease.buildTag)", isDirectory: true)
        let candidateExe = extractedFolder.appendingPathComponent("llama-completion")
        guard fm.fileExists(atPath: candidateExe.path) else {
            throw LocalCommitLLMError.archiveExtractionFailed("Expected llama-completion binary missing from archive.")
        }

        // Validate extracted items: allow intra-folder relative dylib symlinks, reject escaping symlinks
        try validateExtractedRuntimeFolder(extractedFolder)

        // Clear quarantine flags and ad-hoc sign regular Mach-O dylibs/binaries for arm64 execution policy
        _ = try? await Self.runSubprocess(
            executable: URL(fileURLWithPath: "/usr/bin/xattr"),
            arguments: ["-cr", extractedFolder.path],
            timeoutSeconds: 15
        )
        try await adHocSignExtractedBinaries(in: extractedFolder)

        if fm.fileExists(atPath: runtimeDirectory.path) {
            try? fm.removeItem(at: runtimeDirectory)
        }
        try fm.moveItem(at: extractedFolder, to: runtimeDirectory)
    }

    private func validateExtractedRuntimeFolder(_ folder: URL) throws {
        let fm = FileManager.default
        let resolvedRoot = folder.resolvingSymlinksInPath().path
        let rootPrefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"

        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey]) else {
            throw LocalCommitLLMError.archiveExtractionFailed("Could not inspect unpacked runtime directory.")
        }

        for case let itemURL as URL in enumerator {
            if Self.isSymbolicLink(itemURL) {
                let target = try fm.destinationOfSymbolicLink(atPath: itemURL.path)
                if target.hasPrefix("/") || target.contains("..") {
                    throw LocalCommitLLMError.unsafeStorageDirectory("Archive contained escaping symlink '\(target)'.")
                }
                let resolvedTarget = itemURL.deletingLastPathComponent()
                    .appendingPathComponent(target)
                    .resolvingSymlinksInPath()
                    .path
                if resolvedTarget != resolvedRoot && !resolvedTarget.hasPrefix(rootPrefix) {
                    throw LocalCommitLLMError.unsafeStorageDirectory("Symlink resolved outside runtime folder.")
                }
            }
        }
    }

    private func adHocSignExtractedBinaries(in folder: URL) async throws {
        let fm = FileManager.default
        let contents = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
        // Sign dylibs first, then executables
        let regularFiles = contents.filter { !Self.isSymbolicLink($0) }
        let dylibs = regularFiles.filter { $0.lastPathComponent.contains(".dylib") }
        let executables = regularFiles.filter {
            $0.lastPathComponent == "llama-completion" ||
            $0.lastPathComponent == "llama-cli" ||
            $0.lastPathComponent == "llama-server"
        }

        for target in dylibs + executables {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            _ = try? await Self.runSubprocess(
                executable: URL(fileURLWithPath: "/usr/bin/codesign"),
                arguments: ["--force", "--sign", "-", target.path],
                timeoutSeconds: 15
            )
        }
    }

    private func streamDownloadWithSHA256(
        from url: URL,
        to destinationURL: URL,
        expectedBytes: Int64,
        onFraction: @Sendable @escaping (Double) -> Void
    ) async throws -> String {
        guard url.scheme?.lowercased() == "https" else {
            throw LocalCommitLLMError.downloadFailed("Only HTTPS model/runtime URLs are permitted.")
        }
        let fm = FileManager.default
        fm.createFile(atPath: destinationURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        let (asyncBytes, response) = try await urlSession.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw LocalCommitLLMError.downloadFailed("HTTP \(http.statusCode) from \(url.host ?? "server").")
        }

        let totalExpected = max(expectedBytes, response.expectedContentLength)
        var hasher = SHA256()
        var buffer = Data()
        buffer.reserveCapacity(262_144)
        var receivedBytes: Int64 = 0
        var lastReportedPct = -1

        for try await byte in asyncBytes {
            buffer.append(byte)
            if buffer.count >= 262_144 {
                try Task.checkCancellation()
                hasher.update(data: buffer)
                try handle.write(contentsOf: buffer)
                receivedBytes += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)

                if totalExpected > 0 {
                    let frac = min(1.0, max(0.0, Double(receivedBytes) / Double(totalExpected)))
                    let pct = Int((frac * 100).rounded())
                    if pct > lastReportedPct {
                        lastReportedPct = pct
                        onFraction(frac)
                    }
                }
            }
        }

        if !buffer.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: buffer)
            try handle.write(contentsOf: buffer)
            receivedBytes += Int64(buffer.count)
            buffer.removeAll()
        }
        onFraction(1.0)

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Local Ollama Loopback Detection & Generation

    public func detectLocalOllamaModels() async -> [String] {
        guard Self.isValidLoopbackOllamaBaseURL(ollamaBaseURL) else {
            return []
        }
        let tagsURL = ollamaBaseURL.appendingPathComponent("api/tags")
        var req = URLRequest(url: tagsURL)
        req.timeoutInterval = 1.0

        guard let (data, resp) = try? await urlSession.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return []
        }

        let names = models.compactMap { $0["name"] as? String }
            .filter { !$0.lowercased().contains("embed") }
        return Self.rankOllamaModelsForCommitMessages(names)
    }

    private static func rankOllamaModelsForCommitMessages(_ models: [String]) -> [String] {
        models.sorted { lhs, rhs in
            func score(_ name: String) -> Int {
                let lower = name.lowercased()
                if lower.contains("qwen") { return 0 }
                if lower.contains("llama") { return 1 }
                if lower.contains("gemma") || lower.contains("phi") || lower.contains("mistral") { return 2 }
                if lower.contains("phonon") { return 9 }
                return 4
            }
            let s1 = score(lhs)
            let s2 = score(rhs)
            return s1 == s2 ? lhs < rhs : s1 < s2
        }
    }

    // MARK: - Commit Message Suggestion Generation

    public func generateCommitSuggestion(
        for summary: LaTeXCommitDiffSummary,
        preference: LocalLLMBackendPreference,
        ggufPreset: LocalGGUFModelPreset,
        preferredOllamaModel: String?
    ) async -> CommitMessageSuggestion {
        if preference == .heuristicOnly {
            return summary.heuristicSuggestion
        }

        switch preference {
        case .managedGGUF:
            if let ggufResult = try? await runManagedGGUFGeneration(summary: summary, preset: ggufPreset) {
                return ggufResult
            }
            return summary.heuristicSuggestion

        case .localOllama:
            if let ollamaResult = try? await runOllamaGeneration(summary: summary, preferredModel: preferredOllamaModel) {
                return ollamaResult
            }
            return summary.heuristicSuggestion

        case .automatic:
            if let ggufResult = try? await runManagedGGUFGeneration(summary: summary, preset: ggufPreset) {
                return ggufResult
            }
            // Fall back to any other installed GGUF preset before checking Ollama
            for altPreset in LocalGGUFModelPreset.allCases where altPreset != ggufPreset {
                if let altResult = try? await runManagedGGUFGeneration(summary: summary, preset: altPreset) {
                    return altResult
                }
            }
            if let ollamaResult = try? await runOllamaGeneration(summary: summary, preferredModel: preferredOllamaModel) {
                return ollamaResult
            }
            return summary.heuristicSuggestion

        case .heuristicOnly:
            return summary.heuristicSuggestion
        }
    }

    private func runManagedGGUFGeneration(
        summary: LaTeXCommitDiffSummary,
        preset: LocalGGUFModelPreset
    ) async throws -> CommitMessageSuggestion {
        guard isAppleSiliconNative else {
            throw LocalCommitLLMError.unsupportedArchitecture
        }
        let fm = FileManager.default
        let modelURL = modelsDirectory.appendingPathComponent(preset.fileName)
        guard !Self.isSymbolicLink(modelURL),
              fm.fileExists(atPath: modelURL.path) else {
            throw LocalCommitLLMError.runtimeNotInstalled
        }

        // Fast path: use warm 3-minute idle-expiring loopback `llama-server` (~120-200ms after first load)
        if fm.isExecutableFile(atPath: llamaServerExecutableURL.path),
           let warmResult = try? await runWarmLlamaServerGeneration(summary: summary, preset: preset, modelURL: modelURL) {
            return warmResult
        }

        // Fallback path: one-shot `llama-completion` subprocess
        let exeURL = llamaCompletionExecutableURL
        guard fm.isExecutableFile(atPath: exeURL.path) else {
            throw LocalCommitLLMError.runtimeNotInstalled
        }

        let tempFolder = fm.temporaryDirectory
            .appendingPathComponent("latexap-commit-llm-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: tempFolder) }

        let promptURL = tempFolder.appendingPathComponent("prompt.txt")
        let chatML = Self.buildChatMLPrompt(
            diffPromptContext: summary.promptContext,
            useNoThinkDirective: preset.usesNoThinkDirective
        )
        guard let promptData = chatML.data(using: .utf8) else {
            throw LocalCommitLLMError.inferenceFailed("Unable to encode prompt as UTF-8.")
        }
        fm.createFile(atPath: promptURL.path, contents: promptData, attributes: [.posixPermissions: 0o600])

        let args = [
            "-m", modelURL.path,
            "-f", promptURL.path,
            "-n", "96",
            "-c", "2048",
            "-ngl", "99",
            "--temp", "0.2",
            "-r", "<|im_end|>",
            "--no-display-prompt",
            "--simple-io"
        ]

        let output = try await Self.runSubprocess(
            executable: exeURL,
            arguments: args,
            workingDirectory: runtimeDirectory,
            extraEnvironment: ["DYLD_LIBRARY_PATH": runtimeDirectory.path],
            timeoutSeconds: 10.0
        )

        guard output.exitCode == 0 else {
            throw LocalCommitLLMError.inferenceFailed(output.stderr)
        }

        return Self.sanitizeCommitSuggestion(
            rawOutput: output.stdout,
            engineBadge: "\(preset.shortName) • Metal",
            fallbackSubject: summary.heuristicSuggestion.subject
        )
    }

    // MARK: - Warm 3-Minute Idle-Expiring Loopback Metal `llama-server`

    public func shutdownWarmLlamaServer() {
        warmServerIdleTask?.cancel()
        warmServerIdleTask = nil
        if let proc = warmServerProcess, proc.isRunning {
            proc.terminate()
        }
        warmServerProcess = nil
        warmServerPreset = nil
        warmServerPort = nil
        warmServerAPIKey = nil
    }

    private func resetWarmServerIdleTimer() {
        warmServerIdleTask?.cancel()
        let timeoutNs = warmIdleTimeoutNanoseconds
        warmServerIdleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: timeoutNs)
            guard !Task.isCancelled else { return }
            await self?.shutdownWarmLlamaServer()
        }
    }

    private static func allocateEphemeralLoopbackPort() -> UInt16? {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else { return nil }

        var assigned = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &assigned) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &len)
            }
        }
        guard nameRes == 0 else { return nil }
        return UInt16(bigEndian: assigned.sin_port)
    }

    private func ensureWarmLlamaServerRunning(
        preset: LocalGGUFModelPreset,
        modelURL: URL
    ) async throws -> (port: UInt16, apiKey: String) {
        if let proc = warmServerProcess,
           proc.isRunning,
           warmServerPreset == preset,
           let port = warmServerPort,
           let key = warmServerAPIKey {
            resetWarmServerIdleTimer()
            return (port, key)
        }

        shutdownWarmLlamaServer()

        guard let port = Self.allocateEphemeralLoopbackPort() else {
            throw LocalCommitLLMError.inferenceFailed("Could not allocate local loopback port.")
        }
        let apiKey = UUID().uuidString.replacingOccurrences(of: "-", with: "") +
            UUID().uuidString.replacingOccurrences(of: "-", with: "")

        let proc = Process()
        proc.executableURL = llamaServerExecutableURL
        proc.currentDirectoryURL = runtimeDirectory
        proc.arguments = [
            "-m", modelURL.path,
            "--host", "127.0.0.1",
            "--port", String(port),
            "-c", "2048",
            "-ngl", "99",
            "--log-disable"
        ]
        var env = ProcessInfo.processInfo.environment
        env["DYLD_LIBRARY_PATH"] = runtimeDirectory.path
        env["LLAMA_API_KEY"] = apiKey
        proc.environment = env
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice

        try proc.run()
        warmServerProcess = proc
        warmServerPreset = preset
        warmServerPort = port
        warmServerAPIKey = apiKey

        // Poll 127.0.0.1:<port>/health up to 6.5s
        let healthURL = URL(string: "http://127.0.0.1:\(port)/health")!
        var isHealthy = false
        for _ in 0..<100 {
            try Task.checkCancellation()
            guard proc.isRunning else { break }
            var req = URLRequest(url: healthURL)
            req.timeoutInterval = 0.4
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            if let (_, resp) = try? await urlSession.data(for: req),
               let http = resp as? HTTPURLResponse,
               http.statusCode == 200 {
                isHealthy = true
                break
            }
            try? await Task.sleep(nanoseconds: 65_000_000)
        }

        guard isHealthy, proc.isRunning else {
            shutdownWarmLlamaServer()
            throw LocalCommitLLMError.inferenceFailed("Warm Metal llama-server did not become healthy in time.")
        }

        resetWarmServerIdleTimer()
        return (port, apiKey)
    }

    private func runWarmLlamaServerGeneration(
        summary: LaTeXCommitDiffSummary,
        preset: LocalGGUFModelPreset,
        modelURL: URL
    ) async throws -> CommitMessageSuggestion {
        let (port, apiKey) = try await ensureWarmLlamaServerRunning(preset: preset, modelURL: modelURL)
        defer { resetWarmServerIdleTimer() }

        let endpoint = URL(string: "http://127.0.0.1:\(port)/v1/chat/completions")!
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 8.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let userPrompt = Self.buildUserInstructionPrompt(
            diffPromptContext: summary.promptContext,
            useNoThinkDirective: preset.usesNoThinkDirective
        )
        let body: [String: Any] = [
            "messages": [
                ["role": "system", "content": Self.systemInstructionPrompt],
                ["role": "user", "content": userPrompt]
            ],
            "temperature": 0.2,
            "max_tokens": 96,
            "stream": false
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await urlSession.data(for: req)
        guard let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw LocalCommitLLMError.inferenceFailed("Unexpected response from warm Metal llama-server.")
        }

        return Self.sanitizeCommitSuggestion(
            rawOutput: content,
            engineBadge: "\(preset.shortName) • Metal",
            fallbackSubject: summary.heuristicSuggestion.subject
        )
    }

    private func runOllamaGeneration(
        summary: LaTeXCommitDiffSummary,
        preferredModel: String?
    ) async throws -> CommitMessageSuggestion {
        guard Self.isValidLoopbackOllamaBaseURL(ollamaBaseURL) else {
            throw LocalCommitLLMError.nonLoopbackEndpointRejected(ollamaBaseURL.host ?? "unknown")
        }

        let detected = await detectLocalOllamaModels()
        guard !detected.isEmpty else {
            throw LocalCommitLLMError.runtimeNotInstalled
        }

        let chosenModel: String = {
            if let pref = preferredModel?.trimmingCharacters(in: .whitespacesAndNewlines),
               !pref.isEmpty,
               detected.contains(pref) {
                return pref
            }
            return detected[0]
        }()

        let generateURL = ollamaBaseURL.appendingPathComponent("api/generate")
        var req = URLRequest(url: generateURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 10.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let isQwen3 = chosenModel.lowercased().contains("qwen3")
        let userPrompt = Self.buildUserInstructionPrompt(
            diffPromptContext: summary.promptContext,
            useNoThinkDirective: isQwen3
        )

        var payload: [String: Any] = [
            "model": chosenModel,
            "system": Self.systemInstructionPrompt,
            "prompt": userPrompt,
            "stream": false,
            "keep_alive": "2m",
            "options": [
                "temperature": 0.2,
                "num_predict": 96
            ]
        ]
        if isQwen3 {
            payload["think"] = false
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await urlSession.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let responseText = json["response"] as? String else {
            throw LocalCommitLLMError.inferenceFailed("Unexpected response from local Ollama daemon.")
        }

        return Self.sanitizeCommitSuggestion(
            rawOutput: responseText,
            engineBadge: "Ollama • \(chosenModel)",
            fallbackSubject: summary.heuristicSuggestion.subject
        )
    }

    // MARK: - Prompt Formatting & Output Sanitization

    public static let systemInstructionPrompt = """
    You write concise, specific Git commit messages for academic LaTeX papers.
    Rules:
    1. Output ONLY the commit message (one single-line imperative subject <= 72 characters).
    2. Start with a clear category prefix when appropriate: Revisions:, Draft:, Citations:, Figures:, Math:, Tables:, or Fix:.
    3. Name the specific LaTeX section, citation key, figure, or equation changed so the author can recognize this commit months later.
    4. Do NOT wrap in quotes or markdown backticks, and do NOT include explanations.
    """

    public static func buildUserInstructionPrompt(
        diffPromptContext: String,
        useNoThinkDirective: Bool
    ) -> String {
        let directive = useNoThinkDirective ? " /no_think" : ""
        return """
        Write a single-line Git commit message (max 72 chars) for these LaTeX project changes:\(directive)

        \(diffPromptContext)
        """
    }

    public static func buildChatMLPrompt(
        diffPromptContext: String,
        useNoThinkDirective: Bool
    ) -> String {
        let userContent = buildUserInstructionPrompt(
            diffPromptContext: diffPromptContext,
            useNoThinkDirective: useNoThinkDirective
        )
        return "<|im_start|>system\n\(systemInstructionPrompt)<|im_end|>\n<|im_start|>user\n\(userContent)<|im_end|>\n<|im_start|>assistant\n"
    }

    public static func sanitizeCommitSuggestion(
        rawOutput: String,
        engineBadge: String,
        fallbackSubject: String
    ) -> CommitMessageSuggestion {
        var cleaned = rawOutput

        // 1. Strip Qwen3 / reasoning <think>...</think> blocks (including unclosed <think> prefixes)
        if let thinkRegex = try? NSRegularExpression(pattern: #"<think>[\s\S]*?</think>"#, options: [.caseInsensitive]) {
            let ns = cleaned as NSString
            cleaned = thinkRegex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: ""
            )
        }
        if let openThinkRange = cleaned.range(of: "<think>", options: .caseInsensitive) {
            cleaned = String(cleaned[..<openThinkRange.lowerBound])
        }

        // 2. Strip ChatML / EOS markers and markdown code fences
        for token in ["<|im_end|>", "<|endoftext|>", "<|eot_id|>", "```text", "```gitcommit", "```"] {
            cleaned = cleaned.replacingOccurrences(of: token, with: "")
        }

        let rawLines = cleaned
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !rawLines.isEmpty else {
            return CommitMessageSuggestion(
                subject: fallbackSubject,
                details: nil,
                engineBadge: engineBadge,
                isLLMGenerated: false
            )
        }

        var subject = rawLines[0]

        // Strip common conversational prefixes emitted by small models
        let metaPrefixes = [
            "commit message:", "suggested commit message:", "git commit message:",
            "subject:", "message:", "commit:"
        ]
        for meta in metaPrefixes where subject.lowercased().hasPrefix(meta) {
            subject = String(subject.dropFirst(meta.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Strip leading markdown bullets or surrounding quotes/backticks
        while subject.hasPrefix("- ") || subject.hasPrefix("* ") {
            subject = String(subject.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        subject = subject.trimmingCharacters(in: CharacterSet(charactersIn: "\"'` "))
        if subject.hasSuffix(".") && !subject.hasSuffix("...") {
            subject.removeLast()
        }
        subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)

        if subject.count < 6 {
            return CommitMessageSuggestion(
                subject: fallbackSubject,
                details: nil,
                engineBadge: engineBadge,
                isLLMGenerated: false
            )
        }

        if subject.count > 72 {
            let candidate = String(subject.prefix(70))
            if let lastSpace = candidate.lastIndex(of: " "),
               candidate.distance(from: candidate.startIndex, to: lastSpace) >= 36 {
                subject = String(candidate[..<lastSpace]) + "…"
            } else {
                subject = String(subject.prefix(71)) + "…"
            }
        }

        let bulletDetails: [String] = rawLines
            .dropFirst()
            .filter { $0.hasPrefix("- ") || $0.hasPrefix("* ") }
            .prefix(3)
            .map { String($0.prefix(100)) }
        let details = bulletDetails.isEmpty ? nil : bulletDetails.joined(separator: "\n")

        return CommitMessageSuggestion(
            subject: subject,
            details: details,
            engineBadge: engineBadge,
            isLLMGenerated: true
        )
    }

    // MARK: - Subprocess Helper with Watchdog Timeout & Cancellation

    private struct SubprocessOutput: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private static func runSubprocess(
        executable: URL,
        arguments: [String],
        workingDirectory: URL? = nil,
        extraEnvironment: [String: String] = [:],
        timeoutSeconds: TimeInterval
    ) async throws -> SubprocessOutput {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }
        if !extraEnvironment.isEmpty {
            var env = ProcessInfo.processInfo.environment
            for (k, v) in extraEnvironment {
                env[k] = v
            }
            process.environment = env
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                final class ResumeGate: @unchecked Sendable {
                    private let lock = NSLock()
                    private var resumed = false
                    var timedOut = false
                    func tryResume(_ block: () -> Void) {
                        lock.lock()
                        defer { lock.unlock() }
                        guard !resumed else { return }
                        resumed = true
                        block()
                    }
                }
                let gate = ResumeGate()

                final class PipeCollector: @unchecked Sendable {
                    private let lock = NSLock()
                    private var stdoutData = Data()
                    private var stderrData = Data()

                    func setStdout(_ data: Data) {
                        lock.lock(); stdoutData = data; lock.unlock()
                    }
                    func setStderr(_ data: Data) {
                        lock.lock(); stderrData = data; lock.unlock()
                    }
                    func snapshot() -> (String, String) {
                        lock.lock()
                        defer { lock.unlock() }
                        return (
                            String(data: stdoutData, encoding: .utf8) ?? "",
                            String(data: stderrData, encoding: .utf8) ?? ""
                        )
                    }
                }
                let collector = PipeCollector()
                let ioGroup = DispatchGroup()
                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                    collector.setStdout(data)
                    ioGroup.leave()
                }
                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                    collector.setStderr(data)
                    ioGroup.leave()
                }

                let watchdog = DispatchWorkItem {
                    gate.timedOut = true
                    if process.isRunning {
                        process.terminate()
                    }
                }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(
                    deadline: .now() + timeoutSeconds,
                    execute: watchdog
                )

                process.terminationHandler = { proc in
                    watchdog.cancel()
                    ioGroup.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                        let (stdout, stderr) = collector.snapshot()
                        gate.tryResume {
                            if gate.timedOut {
                                continuation.resume(throwing: LocalCommitLLMError.inferenceTimedOut)
                            } else {
                                continuation.resume(returning: SubprocessOutput(
                                    exitCode: proc.terminationStatus,
                                    stdout: stdout,
                                    stderr: stderr
                                ))
                            }
                        }
                    }
                }

                do {
                    try process.run()
                } catch {
                    watchdog.cancel()
                    gate.tryResume {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }
}
