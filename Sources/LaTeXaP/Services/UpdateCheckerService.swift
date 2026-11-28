import Foundation

public struct AppReleaseUpdate: Equatable, Sendable {
    public let latestVersion: String
    public let tagName: String
    public let htmlURL: URL
    public let downloadURL: URL

    public init(
        latestVersion: String,
        tagName: String,
        htmlURL: URL,
        downloadURL: URL? = nil
    ) {
        self.latestVersion = latestVersion
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.downloadURL = downloadURL ?? UpdateCheckerService.defaultDownloadURL(forTag: tagName)
    }
}

public enum UpdateInstallError: LocalizedError, Equatable, Sendable {
    case invalidDownloadURL(String)
    case downloadFailed(String)
    case extractionFailed(String)
    case invalidAppBundle(String)
    case installationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDownloadURL(let msg):
            return "Invalid update download URL: \(msg)"
        case .downloadFailed(let msg):
            return "Failed to download release archive: \(msg)"
        case .extractionFailed(let msg):
            return "Failed to extract update archive: \(msg)"
        case .invalidAppBundle(let msg):
            return "Extracted update did not contain a valid LaTeXaP.app bundle: \(msg)"
        case .installationFailed(let msg):
            return "Failed to install update: \(msg)"
        }
    }
}

public enum UpdateCheckStatus: Equatable, Sendable {
    case updateAvailable(AppReleaseUpdate)
    case upToDate(currentVersion: String, latestTag: String?)
    case failed(String)
}

public enum UpdateCheckerService {
    private static let latestReleaseEndpoint = URL(string: "https://api.github.com/repos/jameslloyd/LaTeXaP/releases/latest")!
    public static let releasesPageURL = URL(string: "https://github.com/jameslloyd/LaTeXaP/releases")!

    public static func defaultDownloadURL(forTag tagName: String) -> URL {
        let safeTag = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "latest"
        return URL(string: "https://github.com/jameslloyd/LaTeXaP/releases/download/\(safeTag)/LaTeXaP-macOS.zip")
            ?? URL(string: "https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-macOS.zip")!
    }

    public static func isAllowedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        if host == "github.com" {
            return url.path.lowercased().hasPrefix("/jameslloyd/latexap/releases/")
        }
        if host == "objects.githubusercontent.com" || host.hasSuffix(".githubusercontent.com") {
            return true
        }
        return false
    }

    /// Silently checks GitHub Releases for a newer semantic version.
    /// Never throws or interrupts the user; returns `nil` on network failure or when already up to date.
    public static func checkForUpdate(currentVersion: String) async -> AppReleaseUpdate? {
        if case .updateAvailable(let update) = await checkForUpdateInteractive(currentVersion: currentVersion) {
            return update
        }
        return nil
    }

    /// Checks GitHub Releases interactively and reports whether an update is available, up to date, or failed.
    public static func checkForUpdateInteractive(currentVersion: String) async -> UpdateCheckStatus {
        var request = URLRequest(url: latestReleaseEndpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("LaTeXaP/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        let session = URLSession(configuration: config)

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failed("Invalid response received from GitHub.")
            }
            guard http.statusCode == 200 else {
                return .failed("GitHub API returned HTTP \(http.statusCode).")
            }
            return evaluateReleaseJSON(data: data, currentVersion: currentVersion)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    public static func evaluateReleaseJSON(data: Data, currentVersion: String) -> UpdateCheckStatus {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String,
              let htmlURLString = json["html_url"] as? String,
              let htmlURL = URL(string: htmlURLString)
        else {
            return .failed("Could not parse release metadata from GitHub.")
        }

        let isDraft = (json["draft"] as? Bool) ?? false
        if isDraft {
            return .upToDate(currentVersion: normalizeVersion(currentVersion), latestTag: nil)
        }

        let cleanRemote = normalizeVersion(tagName)
        let cleanCurrent = normalizeVersion(currentVersion)

        if isVersion(cleanRemote, newerThan: cleanCurrent) {
            let assetDownloadURL = extractAssetDownloadURL(from: json, tagName: tagName)
            return .updateAvailable(
                AppReleaseUpdate(
                    latestVersion: cleanRemote,
                    tagName: tagName,
                    htmlURL: htmlURL,
                    downloadURL: assetDownloadURL
                )
            )
        }

        return .upToDate(currentVersion: cleanCurrent, latestTag: tagName)
    }

    private static func extractAssetDownloadURL(from json: [String: Any], tagName: String) -> URL {
        if let assets = json["assets"] as? [[String: Any]] {
            // Prefer LaTeXaP-macOS.zip or any LaTeXaP*.zip asset
            let preferredAsset = assets.first(where: {
                ($0["name"] as? String)?.lowercased() == "latexap-macos.zip"
            }) ?? assets.first(where: {
                guard let name = ($0["name"] as? String)?.lowercased() else { return false }
                return name.hasPrefix("latexap") && name.hasSuffix(".zip")
            })
            if let urlStr = preferredAsset?["browser_download_url"] as? String,
               let parsedURL = URL(string: urlStr),
               isAllowedDownloadURL(parsedURL) {
                return parsedURL
            }
        }
        return defaultDownloadURL(forTag: tagName)
    }

    /// Resolves the target `.app` bundle URL to update on disk.
    public static func resolveTargetAppBundleURL(
        mainBundleURL: URL = Bundle.main.bundleURL,
        fallbackAppURL: URL = URL(fileURLWithPath: "/Applications/LaTeXaP.app")
    ) -> URL {
        let stdMain = mainBundleURL.standardizedFileURL
        if stdMain.pathExtension.lowercased() == "app" {
            return stdMain
        }
        return fallbackAppURL.standardizedFileURL
    }

    /// Downloads the release `.zip` archive, extracts and validates `LaTeXaP.app`, and installs it.
    /// When `relaunch` is `true`, spawns a detached background helper that swaps the `.app` bundle and relaunches LaTeXaP.
    public static func downloadAndInstallUpdate(
        _ update: AppReleaseUpdate,
        targetAppURL: URL? = nil,
        relaunch: Bool = true
    ) async throws -> URL {
        guard isAllowedDownloadURL(update.downloadURL) else {
            throw UpdateInstallError.invalidDownloadURL(update.downloadURL.absoluteString)
        }

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)

        var request = URLRequest(url: update.downloadURL)
        request.setValue("LaTeXaP-Updater", forHTTPHeaderField: "User-Agent")

        let tempZipURL: URL
        let response: URLResponse
        do {
            (tempZipURL, response) = try await session.download(for: request)
        } catch {
            throw UpdateInstallError.downloadFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: tempZipURL)
            throw UpdateInstallError.downloadFailed("HTTP \(http.statusCode)")
        }

        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaP-AutoUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagedZip = stagingDir.appendingPathComponent("LaTeXaP-update.zip")
        try? FileManager.default.removeItem(at: stagedZip)
        try FileManager.default.moveItem(at: tempZipURL, to: stagedZip)

        return try installUpdateFromZip(
            zipURL: stagedZip,
            stagingDirectory: stagingDir,
            targetAppURL: targetAppURL ?? resolveTargetAppBundleURL(),
            relaunch: relaunch
        )
    }

    /// Extracts a downloaded release `.zip`, validates the `LaTeXaP.app` bundle, and installs it to `targetAppURL`.
    public static func installUpdateFromZip(
        zipURL: URL,
        stagingDirectory: URL? = nil,
        targetAppURL: URL,
        relaunch: Bool = false
    ) throws -> URL {
        let fm = FileManager.default
        let workDir = stagingDirectory ?? fm.temporaryDirectory
            .appendingPathComponent("LaTeXaP-Install-\(UUID().uuidString)", isDirectory: true)
        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

        var shouldCleanupWorkDir = !relaunch
        defer {
            if shouldCleanupWorkDir {
                try? fm.removeItem(at: workDir)
            }
        }

        // 1. Extract archive via /usr/bin/ditto
        let dittoProc = Process()
        dittoProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        dittoProc.arguments = ["-x", "-k", zipURL.path, extractDir.path]
        let errPipe = Pipe()
        dittoProc.standardError = errPipe
        do {
            try dittoProc.run()
            dittoProc.waitUntilExit()
        } catch {
            throw UpdateInstallError.extractionFailed(error.localizedDescription)
        }
        guard dittoProc.terminationStatus == 0 else {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw UpdateInstallError.extractionFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // 2. Validate extracted LaTeXaP.app bundle and executable
        let extractedApp = extractDir.appendingPathComponent("LaTeXaP.app", isDirectory: true)
        let extractedBinary = extractedApp.appendingPathComponent("Contents/MacOS/LaTeXaP")
        let extractedPlist = extractedApp.appendingPathComponent("Contents/Info.plist")
        guard fm.fileExists(atPath: extractedApp.path),
              fm.fileExists(atPath: extractedBinary.path),
              fm.fileExists(atPath: extractedPlist.path) else {
            throw UpdateInstallError.invalidAppBundle("Missing Contents/MacOS/LaTeXaP inside archive.")
        }

        // Reject symlinked app bundle root
        if let vals = try? extractedApp.resourceValues(forKeys: [.isSymbolicLinkKey]),
           vals.isSymbolicLink == true {
            throw UpdateInstallError.invalidAppBundle("Refusing symlinked application bundle.")
        }

        // 3. Clear extended attributes / quarantine on extracted bundle
        let xattrProc = Process()
        xattrProc.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattrProc.arguments = ["-cr", extractedApp.path]
        try? xattrProc.run()
        xattrProc.waitUntilExit()

        let destinationApp = targetAppURL.standardizedFileURL
        let destinationParent = destinationApp.deletingLastPathComponent()
        if !fm.fileExists(atPath: destinationParent.path) {
            do {
                try fm.createDirectory(at: destinationParent, withIntermediateDirectories: true)
            } catch {
                throw UpdateInstallError.installationFailed("Cannot create destination directory \(destinationParent.path).")
            }
        }
        guard fm.isWritableFile(atPath: destinationParent.path) else {
            throw UpdateInstallError.installationFailed("Destination folder '\(destinationParent.path)' is not writable.")
        }

        if relaunch {
            let pid = ProcessInfo.processInfo.processIdentifier
            let helperProc = Process()
            helperProc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            // Positional parameters avoid any shell injection
            let script = """
            target_pid="$1"
            src_app="$2"
            dst_app="$3"
            work_dir="$4"
            for _ in {1..40}; do
              if ! kill -0 "$target_pid" 2>/dev/null; then
                break
              fi
              sleep 0.15
            done
            rm -rf "$dst_app"
            /usr/bin/ditto "$src_app" "$dst_app"
            /usr/bin/xattr -cr "$dst_app" 2>/dev/null || true
            /usr/bin/open -n "$dst_app"
            rm -rf "$work_dir"
            """
            helperProc.arguments = [
                "-c",
                script,
                "latexap-updater",
                "\(pid)",
                extractedApp.path,
                destinationApp.path,
                workDir.path
            ]
            do {
                try helperProc.run()
                shouldCleanupWorkDir = false
            } catch {
                throw UpdateInstallError.installationFailed(error.localizedDescription)
            }
            return destinationApp
        } else {
            // Synchronous swap (used when relaunch == false or in unit tests)
            do {
                if fm.fileExists(atPath: destinationApp.path) {
                    _ = try fm.replaceItemAt(destinationApp, withItemAt: extractedApp)
                } else {
                    try fm.moveItem(at: extractedApp, to: destinationApp)
                }
            } catch {
                throw UpdateInstallError.installationFailed(error.localizedDescription)
            }
            return destinationApp
        }
    }

    public static func parseReleaseJSON(data: Data, currentVersion: String) -> AppReleaseUpdate? {
        if case .updateAvailable(let update) = evaluateReleaseJSON(data: data, currentVersion: currentVersion) {
            return update
        }
        return nil
    }

    public static func normalizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("v") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    /// Compares two dotted numeric version strings (e.g. "0.1.2" > "0.1.1" or "0.2" > "0.1.1").
    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let candParts = normalizeVersion(candidate)
            .split(separator: ".")
            .map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let currParts = normalizeVersion(current)
            .split(separator: ".")
            .map { Int($0.prefix(while: \.isNumber)) ?? 0 }

        let maxCount = max(candParts.count, currParts.count)
        for idx in 0..<maxCount {
            let cVal = idx < candParts.count ? candParts[idx] : 0
            let curVal = idx < currParts.count ? currParts[idx] : 0
            if cVal != curVal {
                return cVal > curVal
            }
        }
        return false
    }
}
