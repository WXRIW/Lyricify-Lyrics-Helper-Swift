import Foundation

public enum LyricifySyllableGenerator {
    public static func generate(_ lyricsData: LyricsData, newline: String = "\n") -> String {
        SyllableGenerator.generate(lyricsData, type: .lyricifySyllable, newline: newline)
    }
}
public enum QrcGenerator {
    public static func generate(_ lyricsData: LyricsData, newline: String = "\n") -> String {
        SyllableGenerator.generate(lyricsData, type: .qrc, newline: newline)
    }
}
public enum KrcGenerator {
    public static func generate(_ lyricsData: LyricsData, newline: String = "\n") -> String {
        SyllableGenerator.generate(lyricsData, type: .krc, newline: newline)
    }
}
public enum YrcGenerator {
    public static func generate(_ lyricsData: LyricsData, newline: String = "\n") -> String {
        SyllableGenerator.generate(lyricsData, type: .yrc, newline: newline)
    }
}
private enum SyllableGenerator {
    static func generate(_ lyricsData: LyricsData, type: LyricsTypes, newline: String) -> String {
        guard let lines = lyricsData.lines, !lines.isEmpty else { return "" }
        var output = ""
        func append(_ line: Line, isSubLine: Bool = false) {
            guard line.isSyllable else { return }
            if type == .lyricifySyllable {
                let base = isSubLine ? 6 : 3
                output += "[\(base + line.alignment.rawValue)]"
            } else {
                output += "[\(line.startTime.map(String.init) ?? ""),\(line.duration.map(String.init) ?? "")]"
            }
            for item in line.syllables.flatMap(\.leaves) {
                switch type {
                case .lyricifySyllable, .qrc: output += "\(item.text)(\(item.startTime),\(item.duration))"
                case .krc: output += "<\(CanonicalTimeArithmetic.subtract(item.startTime, line.startTime ?? 0)),\(item.duration),0>\(item.text)"
                case .yrc: output += "(\(item.startTime),\(item.duration),0)\(item.text)"
                default: break
                }
            }
            output += newline
        }
        for line in lines where line.isSyllable {
            append(line)
            if let subLine = line.subLine, subLine.isSyllable { append(subLine, isSubLine: true) }
        }
        return output
    }
}
