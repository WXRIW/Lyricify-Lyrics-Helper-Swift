import Foundation

public enum OffsetHelper {
    /// Matches upstream: a positive offset subtracts milliseconds, and only
    /// the supplied line is changed. A SubLine is not implicitly shifted.
    public static func addOffset(_ lines: inout [Line], offset: Int) {
        lines = lines.map { $0.mapTimes(recursive: false) { CanonicalTimeArithmetic.subtract($0, offset) } }
    }
    public static func addOffset(_ line: inout Line, offset: Int) { line = line.mapTimes(recursive: false) { CanonicalTimeArithmetic.subtract($0, offset) } }
    public static func addOffset(_ line: inout LineInfo, offset: Int) {
        line.startTime = line.startTime.map { CanonicalTimeArithmetic.subtract($0, offset) }; line.endTime = line.endTime.map { CanonicalTimeArithmetic.subtract($0, offset) }
    }
    public static func addOffset(_ line: inout SyllableLineInfo, offset: Int) {
        line.syllables = line.syllables.map { $0.mapTimes { CanonicalTimeArithmetic.subtract($0, offset) } }
    }
    public static func offsetting(_ lyrics: LyricsData, by offset: Int, includingSubLines: Bool = false) -> LyricsData {
        var result = lyrics; result.lines = lyrics.lines?.map { $0.mapTimes(recursive: includingSubLines) { CanonicalTimeArithmetic.subtract($0, offset) } }; return result
    }
}
