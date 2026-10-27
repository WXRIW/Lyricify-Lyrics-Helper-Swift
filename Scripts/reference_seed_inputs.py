#!/usr/bin/env python3
"""Recreate self-authored inputs. This never copies upstream song lyrics."""
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parents[1] / "Tests/LyricifyLyricsHelperTests/Fixtures/Reference"
INPUTS = ROOT / "Inputs"
INPUTS.mkdir(parents=True, exist_ok=True)
cases = []

def case(name, kind, text, encoding="utf-8"):
    path = INPUTS / (name + ".txt")
    path.write_bytes(text.encode(encoding))
    cases.append({"id": name, "input": "Inputs/" + path.name, "rawType": kind})

def macro(name, body):
    return json.dumps({"message": {"body": {"macro_calls": {name: {"message": {"header": {"status_code": 200}, "body": body}}}}}})

case("lys-basic", "LyricifySyllable", "[type:LyricifySyllable]\n[ti:Synthetic]\n[4]North (1000,400)star(1400,600)\n[7]Echo(1100,500)\n[4]Next(3000,400)\n")
case("lys-qrc-mixed", "LyricifySyllable", "[1000,1000]North (1000,400)star(1400,600)\n[4]Next(3000,400)\n")
case("lyl-basic", "LyricifyLines", "[type:LyricifyLines]\n[ti:Synthetic]\n[ar:Test Author]\n[1000,2000]North star\n[3000,3400]Next\n")
case("lrc-offset-positive", "Lrc", "[ti:Synthetic]\n[offset:500]\n[00:01.000]North star\n[00:03.25]Next\n")
case("lrc-offset-negative", "Lrc", "[offset:-500]\n[00:01.000]North\n")
case("lrc-offset-late", "Lrc", "[00:01.000]North\n[offset:500]\n[00:02.000]East\n[offset:100]\n[00:03.000]South\n")
case("lrc-whitespace-duplicates", "Lrc", "[00:02.00]  Z  \r\n[00:01.00][00:01.00]甲\u3000乙\r\n[00:01.00]\r\n[00:03.1234]e\u0301😀\r\n", "utf-8-sig")
case("lrc-utf16", "Lrc", "[00:00.000]😀 Test\n[00:01.000]乙\n", "utf-16")
case("lrc-empty", "Lrc", "")
case("qrc-basic", "Qrc", "[ti:Synthetic]\n[1000,1000]North (1000,400)star(1400,600)\n[3000,400]Next(3000,400)\n")
case("krc-basic", "Krc", "[ti:Synthetic]\n[hash:synthetic]\n[1000,1000]<0,400,0>North <400,600,0>star\n[3000,400]<0,400,0>Next\n")
case("yrc-basic", "Yrc", '{"t":0,"c":[{"tx":"Synthetic credit"}]}\n[1000,1000](1000,400,0)North (1400,600,0)star\n[3000,400](3000,400,0)Next\n')
ns = 'xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal"'
body = '<body><div><p begin="1s" end="3s" itunes:key="L1"><span begin="1s" end="1.5s">甲</span><span begin="1.5s" end="2s">乙</span><span ttm:role="x-bg"><span begin="1.2s" end="2.1s">丙</span></span></p></div></body>'
head = '<head><metadata><itunes:transliterations><itunes:transliteration xml:lang="zh-Latn-pinyin"><itunes:text for="L1"><span begin="1s" end="1.5s">jiǎ</span><span begin="1.5s" end="2s">yǐ</span><span ttm:role="x-bg"><span begin="1.2s" end="2.1s">bǐng</span></span></itunes:text></itunes:transliteration><itunes:transliteration xml:lang="ja-Latn"><itunes:text for="L1"><span begin="1s" end="2s">kou otsu</span></itunes:text></itunes:transliteration></itunes:transliterations></metadata></head>'
case("ttml-multilingual-background", "Ttml", f'<tt {ns} xml:lang="zh">{head}{body}</tt>')
case("ttml-line-unsynced", "Ttml", f'<tt {ns}><body><div><p>Unclocked</p><p begin="0s">Zero</p><p begin="1000ms" end="2000ms">Timed</p></div></body></tt>')
case("ttml-entities-unicode", "Ttml", f'<tt {ns}><body><div><p begin="1s" end="2s"><span begin="1s" end="2s"> é😀 &amp; 甲　乙 </span></p></div></body></tt>')
case("ttml-empty-pronunciation", "Ttml", f'<tt {ns}><head><metadata><itunes:transliterations><itunes:transliteration xml:lang="ja-Latn"><itunes:text for="L1"></itunes:text></itunes:transliteration></itunes:transliterations></metadata></head>{body}</tt>')
duplicate = body.replace('</div>', '<p begin="4s" end="5s" itunes:key="L1">丙</p></div>')
case("ttml-duplicate-key", "Ttml", f'<tt {ns}>{head}{duplicate}</tt>')
case("ttml-dtd", "Ttml", f'<!DOCTYPE tt [<!ENTITY demo "Synthetic">]><tt {ns}><body><div><p begin="1s" end="2s">&demo;</p></div></body></tt>')
case("ttml-malformed", "Ttml", '<tt><body>')
for mode in ["LINE_SYNCED", "SYLLABLE_SYNCED", "UNSYNCED"]:
    lines = [{"startTimeMs": "1000", "endTimeMs": "2000", "words": "North star", "syllables": []}, {"startTimeMs": "3000", "endTimeMs": "0", "words": "Next", "syllables": []}]
    if mode == "SYLLABLE_SYNCED":
        lines[0]["syllables"] = [{"startTimeMs": "1000", "endTimeMs": "1400", "numChars": "6"}, {"startTimeMs": "1400", "endTimeMs": "2000", "numChars": "4"}]
    text = json.dumps({"lyrics": {"syncType": mode, "lines": lines, "provider": "Synthetic", "providerLyricsId": "fixture", "providerDisplayName": "Test", "language": "en", "alternatives": []}})
    case("spotify-" + mode.lower().replace("_", "-"), "Spotify", text)
rich = json.dumps([{"ts": 1.001, "te": 2.005, "x": "North star", "l": [{"c": "North ", "o": 0}, {"c": "star", "o": .333333}]}])
case("musixmatch-rich", "Musixmatch", macro("track.richsync.get", {"richsync": {"richsync_body": rich, "richsync_language": "en"}}))
case("musixmatch-subtitle", "Musixmatch", macro("track.subtitles.get", {"subtitle_list": [{"subtitle": {"subtitle_body": "[00:01.000]North star\n", "subtitle_language": "en"}}]}))
case("qrc-full-unhandled", "QrcFull", '<?xml version="1.0"?><QrcInfos><LyricInfo><Lyric_1 LyricContent="[1000,1000]North(1000,1000)" /></LyricInfo></QrcInfos>')
case("yrc-full-unhandled", "YrcFull", json.dumps({"yrc": {"lyric": "[1000,1000](1000,1000,0)North\n"}}))
case("apple-json-unhandled", "AppleJson", json.dumps({"data": [{"id": "synthetic", "type": "songs", "relationships": {"syllable-lyrics": {"data": [{"attributes": {"ttml": f'<tt {ns}>{body}</tt>'}}]}}}]}))
case("unknown-empty", "Unknown", "")
manifest = {"schemaVersion": 1, "upstreamCommit": "3fc579b029c24a1f54ebb2fd002ee3624c85c7e7", "cases": cases}
(ROOT / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"Wrote {len(cases)} synthetic inputs")
