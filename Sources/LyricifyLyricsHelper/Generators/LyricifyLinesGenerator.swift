import Foundation

public enum LyricifyLinesGenerator {
    public enum SubLinesOutputType: Int, Codable, Sendable { case inMainLine, inDiffLine }
    public static func generate(_ lyricsData: LyricsData, subLinesOutputType: SubLinesOutputType = .inMainLine, newline: String = "\n") -> String {
        guard let lines = lyricsData.lines, !lines.isEmpty else { return "" }
        var output = ""
        func append(_ line: Line, withSub: Bool) {
            guard let start = withSub ? line.startTimeWithSubLine : line.startTime else { return }
            let end = (withSub ? line.endTimeWithSubLine : line.endTime) ?? 0
            output += "[\(start),\(end)]\(withSub ? line.fullText : line.text)" + newline
        }
        for line in lines {
            append(line, withSub: subLinesOutputType == .inMainLine)
            if subLinesOutputType == .inDiffLine, let subLine = line.subLine { append(subLine, withSub: false) }
        }
        return output
    }
}
