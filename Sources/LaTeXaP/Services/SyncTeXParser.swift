import Foundation
import zlib

public struct SyncTeXBox: Sendable, Equatable {
    public let page: Int        // 1-indexed page number
    public let inputID: Int
    public let line: Int        // 1-indexed source line
    public let xPt: Double      // PDF points from left
    public let yTopPt: Double   // SyncTeX points from TOP of page
    public let widthPt: Double
    public let heightPt: Double
    public let depthPt: Double

    public init(
        page: Int,
        inputID: Int,
        line: Int,
        xPt: Double,
        yTopPt: Double,
        widthPt: Double,
        heightPt: Double,
        depthPt: Double
    ) {
        self.page = page
        self.inputID = inputID
        self.line = line
        self.xPt = xPt
        self.yTopPt = yTopPt
        self.widthPt = widthPt
        self.heightPt = heightPt
        self.depthPt = depthPt
    }
}

public struct SyncTeXBackwardHit: Sendable, Equatable {
    public let line: Int
    public let inputID: Int
    public let inputPath: String?

    public init(line: Int, inputID: Int, inputPath: String?) {
        self.line = line
        self.inputID = inputID
        self.inputPath = inputPath
    }
}

public struct SyncTeXData: Sendable {
    private struct IndexedLineCandidate: Sendable {
        let box: SyncTeXBox
        let firstIndex: Int
    }

    private struct LineLookupIndex: Sendable {
        let firstPositiveWidthBoxByLine: [Int: SyncTeXBox]
        let widestBoxByLine: [Int: IndexedLineCandidate]
        let sortedLines: [Int]

        func search(line: Int) -> SyncTeXBox? {
            if let exactPositive = firstPositiveWidthBoxByLine[line] {
                return exactPositive
            }
            if let exactAny = widestBoxByLine[line] {
                return exactAny.box
            }
            guard !sortedLines.isEmpty else { return nil }

            var low = 0
            var high = sortedLines.count
            while low < high {
                let mid = (low + high) / 2
                if sortedLines[mid] < line {
                    low = mid + 1
                } else {
                    high = mid
                }
            }

            let lowerCand: (dist: Int, entry: IndexedLineCandidate)? = {
                guard low > 0 else { return nil }
                let l = sortedLines[low - 1]
                guard let entry = widestBoxByLine[l] else { return nil }
                return (abs(l - line), entry)
            }()

            let upperCand: (dist: Int, entry: IndexedLineCandidate)? = {
                guard low < sortedLines.count else { return nil }
                let u = sortedLines[low]
                guard let entry = widestBoxByLine[u] else { return nil }
                return (abs(u - line), entry)
            }()

            switch (lowerCand, upperCand) {
            case let (a?, b?):
                if a.dist != b.dist {
                    return a.dist < b.dist ? a.entry.box : b.entry.box
                }
                if a.entry.box.widthPt != b.entry.box.widthPt {
                    return a.entry.box.widthPt > b.entry.box.widthPt ? a.entry.box : b.entry.box
                }
                return a.entry.firstIndex <= b.entry.firstIndex ? a.entry.box : b.entry.box
            case let (a?, nil):
                return a.entry.box
            case let (nil, b?):
                return b.entry.box
            case (nil, nil):
                return nil
            }
        }
    }

    public let inputs: [Int: String]
    public let boxes: [SyncTeXBox]

    private let globalLineIndex: LineLookupIndex
    private let lineIndexByInputID: [Int: LineLookupIndex]
    private let normalizedInputPaths: [Int: String]
    private let boxesByPage: [Int: [SyncTeXBox]]

    public init(inputs: [Int: String] = [:], boxes: [SyncTeXBox] = []) {
        self.inputs = inputs
        self.boxes = boxes

        var normInputs: [Int: String] = [:]
        normInputs.reserveCapacity(inputs.count)
        for (id, rawPath) in inputs {
            normInputs[id] = Self.normalizeSyncTeXPath(rawPath)
        }
        self.normalizedInputPaths = normInputs

        var firstPosByLine: [Int: SyncTeXBox] = [:]
        var widestByLine: [Int: IndexedLineCandidate] = [:]
        var perInputFirstPos: [Int: [Int: SyncTeXBox]] = [:]
        var perInputWidest: [Int: [Int: IndexedLineCandidate]] = [:]
        var byPage: [Int: [SyncTeXBox]] = [:]

        let estimatedLines = min(boxes.count, 4_096)
        firstPosByLine.reserveCapacity(estimatedLines)
        widestByLine.reserveCapacity(estimatedLines)

        for (idx, box) in boxes.enumerated() {
            if box.widthPt > 0 {
                if firstPosByLine[box.line] == nil {
                    firstPosByLine[box.line] = box
                }
                if perInputFirstPos[box.inputID]?[box.line] == nil {
                    perInputFirstPos[box.inputID, default: [:]][box.line] = box
                }
            }
            if let existing = widestByLine[box.line] {
                if box.widthPt > existing.box.widthPt {
                    widestByLine[box.line] = IndexedLineCandidate(box: box, firstIndex: idx)
                }
            } else {
                widestByLine[box.line] = IndexedLineCandidate(box: box, firstIndex: idx)
            }

            if let existingInFile = perInputWidest[box.inputID]?[box.line] {
                if box.widthPt > existingInFile.box.widthPt {
                    perInputWidest[box.inputID]?[box.line] = IndexedLineCandidate(box: box, firstIndex: idx)
                }
            } else {
                perInputWidest[box.inputID, default: [:]][box.line] = IndexedLineCandidate(box: box, firstIndex: idx)
            }

            if box.line > 0 {
                byPage[box.page, default: []].append(box)
            }
        }

        self.globalLineIndex = LineLookupIndex(
            firstPositiveWidthBoxByLine: firstPosByLine,
            widestBoxByLine: widestByLine,
            sortedLines: widestByLine.keys.sorted()
        )

        var builtPerInput: [Int: LineLookupIndex] = [:]
        builtPerInput.reserveCapacity(perInputWidest.count)
        for (inputID, widestMap) in perInputWidest {
            builtPerInput[inputID] = LineLookupIndex(
                firstPositiveWidthBoxByLine: perInputFirstPos[inputID] ?? [:],
                widestBoxByLine: widestMap,
                sortedLines: widestMap.keys.sorted()
            )
        }
        self.lineIndexByInputID = builtPerInput
        self.boxesByPage = byPage
    }

    public static func normalizeSyncTeXPath(_ rawPath: String) -> String {
        var cleaned = rawPath.replacingOccurrences(of: "\\", with: "/")
        while cleaned.contains("/./") {
            cleaned = cleaned.replacingOccurrences(of: "/./", with: "/")
        }
        while cleaned.contains("//") {
            cleaned = cleaned.replacingOccurrences(of: "//", with: "/")
        }
        if cleaned.hasPrefix("./") {
            cleaned.removeFirst(2)
        }
        return cleaned
    }

    /// Resolves the SyncTeX `inputID` corresponding to a project-relative `.tex` subfile (or `nil` for the root main document).
    public func resolveInputID(forRelativeFile relativeFile: String?, mainFileLeaf: String = "main.tex") -> Int? {
        guard !normalizedInputPaths.isEmpty else { return nil }

        if let relativeFile, !relativeFile.isEmpty {
            let normTarget = Self.normalizeSyncTeXPath(relativeFile)
            let suffixWithSlash = "/" + normTarget
            if let exactID = normalizedInputPaths.first(where: { _, path in
                path == normTarget || path.hasSuffix(suffixWithSlash)
            })?.key {
                return exactID
            }
            let targetLeaf = (normTarget as NSString).lastPathComponent
            let leafMatches = normalizedInputPaths.filter { _, path in
                (path as NSString).lastPathComponent == targetLeaf
            }
            if leafMatches.count == 1 {
                return leafMatches.first?.key
            }
            return nil
        } else {
            // Root main TeX file staged by Tectonic as `document.tex` or direct `mainFileLeaf`
            let candidates = ["document.tex", mainFileLeaf]
            for leaf in candidates {
                let slashLeaf = "/" + leaf
                if let matchID = normalizedInputPaths.sorted(by: { $0.key < $1.key }).first(where: { _, path in
                    path == leaf || path.hasSuffix(slashLeaf)
                })?.key {
                    return matchID
                }
            }
            return nil
        }
    }

    /// O(1) exact / O(log L) nearest-line Forward Search scoped to an optional project-relative subfile (`nil` = root `.tex`).
    public func forwardSearch(relativeFile: String?, line: Int, mainFileLeaf: String = "main.tex") -> SyncTeXBox? {
        guard !boxes.isEmpty else { return nil }

        if let relativeFile, !relativeFile.isEmpty {
            guard let inputID = resolveInputID(forRelativeFile: relativeFile, mainFileLeaf: mainFileLeaf),
                  let subIndex = lineIndexByInputID[inputID] else {
                return nil
            }
            return subIndex.search(line: line)
        }

        if let mainID = resolveInputID(forRelativeFile: nil, mainFileLeaf: mainFileLeaf),
           let mainIndex = lineIndexByInputID[mainID],
           let hit = mainIndex.search(line: line) {
            return hit
        }
        return globalLineIndex.search(line: line)
    }

    /// O(1) exact / O(log L) nearest-line Forward Search: given a 1-based source line, find the best matching PDF box.
    public func forwardSearch(line: Int) -> SyncTeXBox? {
        guard !boxes.isEmpty else { return nil }
        return globalLineIndex.search(line: line)
    }

    /// Page-partitioned Backward Search returning both the source line and SyncTeX input file metadata.
    public func backwardSearchHit(page: Int, xPt: Double, yTopPt: Double) -> SyncTeXBackwardHit? {
        guard let pageBoxes = boxesByPage[page], !pageBoxes.isEmpty else { return nil }

        var bestBox: SyncTeXBox?
        var bestScore = Double.greatestFiniteMagnitude

        for box in pageBoxes {
            let minX = box.xPt
            let maxX = box.xPt + max(box.widthPt, 8.0)
            let minY = box.yTopPt - max(box.heightPt, 10.0)
            let maxY = box.yTopPt + max(box.depthPt, 4.0)

            let dx: Double
            if xPt < minX { dx = minX - xPt }
            else if xPt > maxX { dx = xPt - maxX }
            else { dx = 0 }

            let dy: Double
            if yTopPt < minY { dy = minY - yTopPt }
            else if yTopPt > maxY { dy = yTopPt - maxY }
            else { dy = 0 }

            // Vertical distance matters much more than horizontal distance in lines of text
            let score = (dy * 4.0) * (dy * 4.0) + dx * dx
            if score < bestScore {
                bestScore = score
                bestBox = box
            }
        }
        guard let winner = bestBox else { return nil }
        return SyncTeXBackwardHit(
            line: winner.line,
            inputID: winner.inputID,
            inputPath: normalizedInputPaths[winner.inputID] ?? inputs[winner.inputID]
        )
    }

    /// Page-partitioned Backward Search: given a 1-based page number and point in SyncTeX top-left coordinates (xPt, yTopPt),
    /// find the closest source line without scanning boxes from other pages.
    public func backwardSearch(page: Int, xPt: Double, yTopPt: Double) -> Int? {
        backwardSearchHit(page: page, xPt: xPt, yTopPt: yTopPt)?.line
    }

    /// Maps a SyncTeX `Input:` path back to a project-relative subfile path (`nil` if it refers to the root `main.tex`/`document.tex` or an external CTAN macro file).
    public static func resolveProjectSubfileRelativePath(
        fromSyncTeXInputPath rawInputPath: String?,
        mainFileLeaf: String = "main.tex",
        knownProjectRelativePaths: Set<String>
    ) -> String? {
        guard let rawInputPath, !rawInputPath.isEmpty else { return nil }
        let norm = normalizeSyncTeXPath(rawInputPath)
        let leaf = (norm as NSString).lastPathComponent
        if leaf == "document.tex" || (leaf == mainFileLeaf && !knownProjectRelativePaths.contains(where: { $0 != mainFileLeaf && $0.hasSuffix("/" + mainFileLeaf) })) {
            return nil
        }

        // Match longest suffix first so `chapters/part1/intro.tex` beats `intro.tex`
        let sortedKnown = knownProjectRelativePaths.sorted { $0.count > $1.count }
        for candidate in sortedKnown where candidate != mainFileLeaf {
            if norm == candidate || norm.hasSuffix("/" + candidate) {
                return candidate
            }
        }
        return nil
    }
}

public enum SyncTeXParser {
    private static let spToPt: Double = 65536.0 * 72.27 / 72.0 // ~65781.76

    public static func parse(synctexGzURL: URL) -> SyncTeXData? {
        guard let compressed = try? Data(contentsOf: synctexGzURL),
              let decompressed = gunzip(data: compressed) else {
            return nil
        }
        return parse(decompressedData: decompressed)
    }

    public static func parse(text: String) -> SyncTeXData {
        parse(decompressedData: Data(text.utf8))
    }

    /// High-throughput zero-line-allocation UTF-8 byte scanner for decompressed SyncTeX streams.
    public static func parse(decompressedData: Data) -> SyncTeXData {
        guard !decompressedData.isEmpty else { return SyncTeXData() }

        return decompressedData.withUnsafeBytes { rawBuffer -> SyncTeXData in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return SyncTeXData()
            }
            let total = rawBuffer.count

            var inputs: [Int: String] = [:]
            var boxes: [SyncTeXBox] = []
            boxes.reserveCapacity(min(65_536, max(256, total / 36)))
            var currentPage: Int = 1

            let invSpToPt = 1.0 / spToPt
            var cursor = 0

            while cursor < total {
                // Find end of current line (\n or \r\n)
                let lineStart = cursor
                var lineEnd = cursor
                while lineEnd < total && base[lineEnd] != 0x0A && base[lineEnd] != 0x0D {
                    lineEnd += 1
                }
                cursor = lineEnd
                while cursor < total && (base[cursor] == 0x0A || base[cursor] == 0x0D) {
                    cursor += 1
                }

                guard lineStart < lineEnd else { continue }
                let first = base[lineStart]

                // Fast dispatch on first byte
                switch first {
                case 0x68, 0x76, 0x28, 0x67, 0x78, 0x24, 0x6B: // 'h', 'v', '(', 'g', 'x', '$', 'k'
                    var p = lineStart + 1
                    guard let inputID = parseASCIIInt(base, from: &p, limit: lineEnd),
                          p < lineEnd, base[p] == 0x2C else { continue } // ','
                    p += 1
                    guard let lineNum = parseASCIIInt(base, from: &p, limit: lineEnd),
                          lineNum > 0 else { continue }
                    // Optional ",column" before ':'
                    while p < lineEnd && base[p] != 0x3A { p += 1 } // ':'
                    guard p < lineEnd else { continue }
                    p += 1

                    guard let xSp = parseASCIIDouble(base, from: &p, limit: lineEnd),
                          p < lineEnd, base[p] == 0x2C else { continue }
                    p += 1
                    guard let ySp = parseASCIIDouble(base, from: &p, limit: lineEnd) else { continue }

                    var wSp: Double = 0
                    var hSp: Double = 0
                    var dSp: Double = 0

                    if p < lineEnd && base[p] == 0x3A {
                        p += 1
                        if let w = parseASCIIDouble(base, from: &p, limit: lineEnd) {
                            wSp = w
                            if p < lineEnd && base[p] == 0x2C {
                                p += 1
                                if let h = parseASCIIDouble(base, from: &p, limit: lineEnd) {
                                    hSp = h
                                    if p < lineEnd && base[p] == 0x2C {
                                        p += 1
                                        if let d = parseASCIIDouble(base, from: &p, limit: lineEnd) {
                                            dSp = d
                                        }
                                    }
                                }
                            }
                        }
                    }

                    boxes.append(
                        SyncTeXBox(
                            page: currentPage,
                            inputID: inputID,
                            line: lineNum,
                            xPt: xSp * invSpToPt,
                            yTopPt: ySp * invSpToPt,
                            widthPt: max(0, wSp * invSpToPt),
                            heightPt: max(8, hSp * invSpToPt),
                            depthPt: max(2, dSp * invSpToPt)
                        )
                    )

                case 0x7B: // '{' -> page open "{12"
                    var p = lineStart + 1
                    if let page = parseASCIIInt(base, from: &p, limit: lineEnd), p == lineEnd {
                        currentPage = page
                    }

                case 0x49: // 'I' -> "Input:<id>:<path>"
                    if lineEnd - lineStart > 7,
                       base[lineStart + 1] == 0x6E, // 'n'
                       base[lineStart + 2] == 0x70, // 'p'
                       base[lineStart + 3] == 0x75, // 'u'
                       base[lineStart + 4] == 0x74, // 't'
                       base[lineStart + 5] == 0x3A { // ':'
                        var p = lineStart + 6
                        if let id = parseASCIIInt(base, from: &p, limit: lineEnd),
                           p < lineEnd, base[p] == 0x3A {
                            let pathStart = p + 1
                            if pathStart < lineEnd {
                                let slice = UnsafeBufferPointer(start: base + pathStart, count: lineEnd - pathStart)
                                let pathStr = String(decoding: slice, as: UTF8.self)
                                if !pathStr.isEmpty {
                                    inputs[id] = pathStr
                                }
                            }
                        }
                    }

                default:
                    continue
                }
            }

            return SyncTeXData(inputs: inputs, boxes: boxes)
        }
    }

    @inline(__always)
    private static func parseASCIIInt(
        _ base: UnsafePointer<UInt8>,
        from idx: inout Int,
        limit: Int
    ) -> Int? {
        guard idx < limit else { return nil }
        var negative = false
        if base[idx] == 0x2D { // '-'
            negative = true
            idx += 1
        } else if base[idx] == 0x2B { // '+'
            idx += 1
        }
        guard idx < limit, base[idx] >= 0x30, base[idx] <= 0x39 else { return nil }
        var value = 0
        while idx < limit {
            let b = base[idx]
            guard b >= 0x30 && b <= 0x39 else { break }
            value = value &* 10 &+ Int(b - 0x30)
            idx += 1
        }
        return negative ? -value : value
    }

    @inline(__always)
    private static func parseASCIIDouble(
        _ base: UnsafePointer<UInt8>,
        from idx: inout Int,
        limit: Int
    ) -> Double? {
        guard idx < limit else { return nil }
        var negative = false
        if base[idx] == 0x2D {
            negative = true
            idx += 1
        } else if base[idx] == 0x2B {
            idx += 1
        }
        var intPart: Int64 = 0
        var hasDigits = false
        while idx < limit {
            let b = base[idx]
            guard b >= 0x30 && b <= 0x39 else { break }
            intPart = intPart &* 10 &+ Int64(b - 0x30)
            hasDigits = true
            idx += 1
        }
        var result = Double(intPart)
        if idx < limit && base[idx] == 0x2E { // '.'
            idx += 1
            var fracScale = 0.1
            while idx < limit {
                let b = base[idx]
                guard b >= 0x30 && b <= 0x39 else { break }
                result += Double(b - 0x30) * fracScale
                fracScale *= 0.1
                hasDigits = true
                idx += 1
            }
        }
        guard hasDigits else { return nil }
        return negative ? -result : result
    }

    public static func gunzip(data: Data) -> Data? {
        guard !data.isEmpty else { return nil }

        var stream = z_stream()
        var status: Int32 = data.withUnsafeBytes { rawBufferPointer in
            guard let baseAddress = rawBufferPointer.bindMemory(to: Bytef.self).baseAddress else {
                return Z_DATA_ERROR
            }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: baseAddress)
            stream.avail_in = uInt(data.count)
            // 15 + 32 enables automatic gzip/zlib header detection
            return inflateInit2_(&stream, MAX_WBITS + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        }

        guard status == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var decompressed = Data(capacity: data.count * 4)
        let chunkSize = 65_536
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        repeat {
            let count = buffer.count
            status = buffer.withUnsafeMutableBytes { outBuffer in
                stream.next_out = outBuffer.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(count)
                return inflate(&stream, Z_SYNC_FLUSH)
            }
            let have = chunkSize - Int(stream.avail_out)
            if have > 0 {
                decompressed.append(buffer, count: have)
            }
        } while status == Z_OK

        return status == Z_STREAM_END ? decompressed : nil
    }
}
