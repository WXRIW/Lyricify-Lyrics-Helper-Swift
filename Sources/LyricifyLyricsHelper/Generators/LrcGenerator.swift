import Foundation

public enum LrcGenerator {
    public enum EndTimeOutputType: Int, Codable, Sendable { case none, huge, all }
    public enum SubLinesOutputType: Int, Codable, Sendable { case inMainLine, inDiffLine }
    public static func generate(_ lyricsData: LyricsData, endTimeOutputType: EndTimeOutputType = .huge, subLinesOutputType: SubLinesOutputType = .inMainLine, newline: String = "\n") -> String {
        guard let lines = lyricsData.lines, !lines.isEmpty else { return "" }
        var output = ""
        func append(_ line: Line, withSub: Bool, index: Int) {
            let start = withSub ? line.startTimeWithSubLine : line.startTime
            if let start { output += "[\(StringHelper.formatTimeMsToTimestampString(start))]\(withSub ? line.fullText : line.text)" + newline }
            let end = withSub ? line.endTimeWithSubLine : line.endTime
            guard let end, !(line.endTime.map { $0 <= 0 } ?? false) else { return }
            let shouldAppend: Bool
            switch endTimeOutputType {
            case .none: shouldAppend = false
            case .all: shouldAppend = true
            case .huge: shouldAppend = index + 1 >= lines.count || (lines[index + 1].startTimeWithSubLine.map { CanonicalTimeArithmetic.subtract($0, end) > 5000 } ?? false)
            }
            if shouldAppend { output += "[\(StringHelper.formatTimeMsToTimestampString(end))]" + newline }
        }
        for (index, line) in lines.enumerated() {
            append(line, withSub: subLinesOutputType == .inMainLine, index: index)
            if subLinesOutputType == .inDiffLine, let subLine = line.subLine { append(subLine, withSub: false, index: index) }
        }
        return output
    }
}
