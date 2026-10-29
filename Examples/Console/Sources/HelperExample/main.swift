import Foundation
import LyricifyLyricsHelper

let synthetic = "[offset:500]\n[00:01.000]North star\n[00:03.000]Next"
guard let lyrics = try ParseHelper.parseLyrics(synthetic) else { fatalError("Synthetic LRC was not recognized") }
print(GenerateHelper.generateString(lyrics, lyricsType: .lyricifyLines) ?? "")
print("Milliseconds:", lyrics.lines?.first?.startTime ?? 0)
assert(lyrics.lines?.first?.startTime == 500)
