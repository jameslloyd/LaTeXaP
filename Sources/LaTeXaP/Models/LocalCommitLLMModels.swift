import Foundation

public enum LocalLLMBackendPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case managedGGUF
    case localOllama
    case heuristicOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic:
            return "Automatic (On-Device Metal GGUF or Local Ollama)"
        case .managedGGUF:
            return "Built-In Apple Silicon Metal Model (GGUF)"
        case .localOllama:
            return "Local Ollama Server (127.0.0.1:11434)"
        case .heuristicOnly:
            return "LaTeX Diff Analyzer Only (No LLM)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .automatic: return "Automatic"
        case .managedGGUF: return "Metal GGUF"
        case .localOllama: return "Local Ollama"
        case .heuristicOnly: return "Diff Heuristic"
        }
    }
}

public enum LocalGGUFModelPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case qwen25_1_5b_q4km
    case qwen25_0_5b_q4km
    case qwen3_0_6b_q4km

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .qwen25_1_5b_q4km:
            return "Qwen 2.5 1.5B Instruct (Recommended)"
        case .qwen25_0_5b_q4km:
            return "Qwen 2.5 0.5B Instruct (Compact)"
        case .qwen3_0_6b_q4km:
            return "Qwen 3 0.6B (Ultra-Compact)"
        }
    }

    public var shortName: String {
        switch self {
        case .qwen25_1_5b_q4km:
            return "Qwen2.5-1.5B"
        case .qwen25_0_5b_q4km:
            return "Qwen2.5-0.5B"
        case .qwen3_0_6b_q4km:
            return "Qwen3-0.6B"
        }
    }

    public var approxSizeLabel: String {
        switch self {
        case .qwen25_1_5b_q4km:
            return "1.04 GB"
        case .qwen25_0_5b_q4km:
            return "468 MB"
        case .qwen3_0_6b_q4km:
            return "378 MB"
        }
    }

    public var licenseLabel: String {
        "Apache-2.0"
    }

    public var fileName: String {
        switch self {
        case .qwen25_1_5b_q4km:
            return "qwen2.5-1.5b-instruct-q4_k_m.gguf"
        case .qwen25_0_5b_q4km:
            return "qwen2.5-0.5b-instruct-q4_k_m.gguf"
        case .qwen3_0_6b_q4km:
            return "Qwen3-0.6B-Q4_K_M.gguf"
        }
    }

    public var downloadURL: URL {
        switch self {
        case .qwen25_1_5b_q4km:
            return URL(string: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf")!
        case .qwen25_0_5b_q4km:
            return URL(string: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf")!
        case .qwen3_0_6b_q4km:
            return URL(string: "https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q4_K_M.gguf")!
        }
    }

    public var expectedSHA256: String {
        switch self {
        case .qwen25_1_5b_q4km:
            return "6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e"
        case .qwen25_0_5b_q4km:
            return "74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db"
        case .qwen3_0_6b_q4km:
            return "ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a"
        }
    }

    public var expectedBytes: Int64 {
        switch self {
        case .qwen25_1_5b_q4km:
            return 1_117_320_736
        case .qwen25_0_5b_q4km:
            return 491_400_032
        case .qwen3_0_6b_q4km:
            return 396_705_472
        }
    }

    public var usesNoThinkDirective: Bool {
        switch self {
        case .qwen3_0_6b_q4km:
            return true
        case .qwen25_1_5b_q4km, .qwen25_0_5b_q4km:
            return false
        }
    }
}

public enum LocalLlamaRuntimeRelease {
    public static let buildTag = "b13539"
    public static let archiveName = "llama-b13539-bin-macos-arm64.tar.gz"
    public static let downloadURL = URL(string: "https://github.com/ggml-org/llama.cpp/releases/download/b13539/llama-b13539-bin-macos-arm64.tar.gz")!
    public static let expectedSHA256 = "c740a4bcd97b1a20062ded702324369ec2b155a497dca9f2da6ba5e182b8f333"
    public static let expectedBytes: Int64 = 17_870_066
}

public enum LocalLLMInstallState: Equatable, Sendable {
    case unsupportedArchitecture
    case notInstalled
    case installing(progress: Double, stepDescription: String)
    case ready(preset: LocalGGUFModelPreset)
    case failed(message: String)

    public var isInstalling: Bool {
        if case .installing = self { return true }
        return false
    }

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

public struct ProjectGitDiffRaw: Equatable, Sendable {
    public let projectDisplayName: String
    public let projectRelativePath: String
    public let changedFiles: [GitFileChange]
    public let unifiedDiff: String
    public let untrackedExcerpts: [String: String]

    public init(
        projectDisplayName: String,
        projectRelativePath: String,
        changedFiles: [GitFileChange],
        unifiedDiff: String,
        untrackedExcerpts: [String: String] = [:]
    ) {
        self.projectDisplayName = projectDisplayName
        self.projectRelativePath = projectRelativePath
        self.changedFiles = changedFiles
        self.unifiedDiff = unifiedDiff
        self.untrackedExcerpts = untrackedExcerpts
    }
}

public struct CommitMessageSuggestion: Equatable, Sendable {
    public let subject: String
    public let details: String?
    public let engineBadge: String
    public let isLLMGenerated: Bool

    public init(
        subject: String,
        details: String? = nil,
        engineBadge: String,
        isLLMGenerated: Bool
    ) {
        self.subject = subject
        self.details = details
        self.engineBadge = engineBadge
        self.isLLMGenerated = isLLMGenerated
    }

    public var combinedCommitMessage: String {
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if let details = details?.trimmingCharacters(in: .whitespacesAndNewlines), !details.isEmpty {
            return "\(cleanSubject)\n\n\(details)"
        }
        return cleanSubject
    }
}

public struct LaTeXCommitDiffSummary: Equatable, Sendable {
    public let projectName: String
    public let changedFiles: [GitFileChange]
    public let touchedSections: [String]
    public let addedBibKeys: [String]
    public let citedKeysAdded: [String]
    public let addedFigures: [String]
    public let modifiedTablesCount: Int
    public let modifiedMathBlocksCount: Int
    public let addedLineCount: Int
    public let removedLineCount: Int
    public let semanticBadges: [String]
    public let promptContext: String
    public let heuristicSuggestion: CommitMessageSuggestion

    public init(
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
        semanticBadges: [String],
        promptContext: String,
        heuristicSuggestion: CommitMessageSuggestion
    ) {
        self.projectName = projectName
        self.changedFiles = changedFiles
        self.touchedSections = touchedSections
        self.addedBibKeys = addedBibKeys
        self.citedKeysAdded = citedKeysAdded
        self.addedFigures = addedFigures
        self.modifiedTablesCount = modifiedTablesCount
        self.modifiedMathBlocksCount = modifiedMathBlocksCount
        self.addedLineCount = addedLineCount
        self.removedLineCount = removedLineCount
        self.semanticBadges = semanticBadges
        self.promptContext = promptContext
        self.heuristicSuggestion = heuristicSuggestion
    }
}
