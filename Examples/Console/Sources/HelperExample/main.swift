import Foundation
import LyricifyLyricsHelper

let synthetic = "[offset:500]\n[00:01.000]North star\n[00:03.000]Next"
let result = try ParseHelper.parseDetailed(synthetic)
guard let lyrics = result.lyrics else { fatalError("Synthetic LRC was not recognized") }
print(GenerateHelper.generateString(lyrics, lyricsType: .lyricifyLines) ?? "")
print("Canonical milliseconds:", lyrics.lines?.first?.startTime ?? 0)
print("Source seconds:", result.source.lines[0].start)
print("Unconsumed source offset:", result.source.sourceOffset)
assert(lyrics.lines?.first?.startTime == 500)
assert(result.source.lines[0].start == 1)
assert(result.source.sourceOffset == -0.5)
